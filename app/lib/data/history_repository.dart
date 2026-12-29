import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../models/phase_result.dart';
import '../models/session_record.dart';
import '../models/tremor_result.dart';

/// Saves and loads sessions in a SQLite database on the phone.
/// All database code lives here, so screens never write SQL.
class HistoryRepository {
  Database? _db;

  /// Goes up by 1 after every save or delete, so the History screen knows to reload.
  final ValueNotifier<int> changes = ValueNotifier<int>(0);

  Future<Database> _database() async => _db ??= await _open();

  Future<Database> _open() async {
    final path = p.join(await getDatabasesPath(), 'tremortrack.db');
    return openDatabase(
      path,
      version: 1,
      // Needed so deleting a session also deletes its results (ON DELETE CASCADE)
      onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE sessions (
            id         INTEGER PRIMARY KEY AUTOINCREMENT,
            kind       TEXT    NOT NULL,          -- 'monitoring' or 'test'
            started_at INTEGER NOT NULL,          -- ms since 1970
            ended_at   INTEGER NOT NULL,
            label      TEXT    NOT NULL DEFAULT ''
          )''');
        await db.execute('''
          CREATE TABLE live_results (
            id           INTEGER PRIMARY KEY AUTOINCREMENT,
            session_id   INTEGER NOT NULL REFERENCES sessions(id) ON DELETE CASCADE,
            seq          INTEGER NOT NULL,
            t_ms         INTEGER NOT NULL,
            freq_hz      REAL    NOT NULL,
            rms_acc_mg   REAL    NOT NULL,
            rms_gyro_dps REAL    NOT NULL,
            band_pct     INTEGER NOT NULL,
            tremor       INTEGER NOT NULL,        -- 0 or 1
            severity     INTEGER NOT NULL,
            received_at  INTEGER NOT NULL
          )''');
        await db.execute('''
          CREATE TABLE phase_results (
            id            INTEGER PRIMARY KEY AUTOINCREMENT,
            session_id    INTEGER NOT NULL REFERENCES sessions(id) ON DELETE CASCADE,
            phase         TEXT    NOT NULL,       -- 'rest', 'flex', 'ext'
            mean_freq_hz  REAL    NOT NULL,
            rms_acc_mg    REAL    NOT NULL,
            peak_power    REAL    NOT NULL,
            stability_pct REAL    NOT NULL,
            valid_s       REAL    NOT NULL
          )''');
        await db.execute('CREATE INDEX idx_live_session ON live_results(session_id)');
        await db.execute('CREATE INDEX idx_phase_session ON phase_results(session_id)');
      },
    );
  }

  // ---------------- Save ----------------

  Future<int> saveMonitoring({
    required DateTime startedAt,
    required DateTime endedAt,
    required String label,
    required List<TremorResult> results,
  }) async {
    final db = await _database();
    // Transaction: either the session and all its results are saved, or nothing is.
    final id = await db.transaction((txn) async {
      final sessionId = await txn.insert('sessions', {
        'kind': SessionKind.monitoring.name,
        'started_at': startedAt.millisecondsSinceEpoch,
        'ended_at': endedAt.millisecondsSinceEpoch,
        'label': label,
      });
      final batch = txn.batch();
      for (final r in results) {
        batch.insert('live_results', {
          'session_id': sessionId,
          'seq': r.seq,
          't_ms': r.tMs,
          'freq_hz': r.freqHz,
          'rms_acc_mg': r.rmsAccMg,
          'rms_gyro_dps': r.rmsGyroDps,
          'band_pct': r.bandPct,
          'tremor': r.tremor ? 1 : 0,
          'severity': r.severity,
          'received_at': r.received.millisecondsSinceEpoch,
        });
      }
      await batch.commit(noResult: true);
      return sessionId;
    });
    changes.value++;
    return id;
  }

  Future<int> saveTest({
    required DateTime startedAt,
    required DateTime endedAt,
    required String label,
    required List<PhaseResult> phases,
  }) async {
    final db = await _database();
    final id = await db.transaction((txn) async {
      final sessionId = await txn.insert('sessions', {
        'kind': SessionKind.test.name,
        'started_at': startedAt.millisecondsSinceEpoch,
        'ended_at': endedAt.millisecondsSinceEpoch,
        'label': label,
      });
      for (final ph in phases) {
        await txn.insert('phase_results', {
          'session_id': sessionId,
          'phase': ph.phase.name,
          'mean_freq_hz': ph.meanFreqHz,
          'rms_acc_mg': ph.rmsAccMg,
          'peak_power': ph.peakPower,
          'stability_pct': ph.stabilityPct,
          'valid_s': ph.validS,
        });
      }
      return sessionId;
    });
    changes.value++;
    return id;
  }

  // ---------------- Load ----------------

  Future<List<SessionRecord>> listSessions() async {
    final db = await _database();
    // Both tests are stored as kind 'test'; a cup test is one that has a 'cup' phase.
    // So the database layout stays the same and old sessions keep working.
    final rows = await db.rawQuery('''
      SELECT s.*, EXISTS(
        SELECT 1 FROM phase_results p WHERE p.session_id = s.id AND p.phase = 'cup'
      ) AS is_cup
      FROM sessions s ORDER BY s.started_at DESC''');
    return rows
        .map((row) => SessionRecord(
              id: row['id'] as int,
              kind: row['is_cup'] == 1
                  ? SessionKind.cupTest
                  : SessionKind.values.byName(row['kind'] as String),
              startedAt: DateTime.fromMillisecondsSinceEpoch(row['started_at'] as int),
              endedAt: DateTime.fromMillisecondsSinceEpoch(row['ended_at'] as int),
              label: row['label'] as String,
            ))
        .toList();
  }

  Future<List<TremorResult>> loadLiveResults(int sessionId) async {
    final db = await _database();
    final rows = await db.query('live_results',
        where: 'session_id = ?', whereArgs: [sessionId], orderBy: 'id');
    return rows
        .map((row) => TremorResult(
              seq: row['seq'] as int,
              tMs: row['t_ms'] as int,
              freqHz: (row['freq_hz'] as num).toDouble(),
              rmsAccMg: (row['rms_acc_mg'] as num).toDouble(),
              rmsGyroDps: (row['rms_gyro_dps'] as num).toDouble(),
              bandPct: row['band_pct'] as int,
              tremor: (row['tremor'] as int) == 1,
              severity: row['severity'] as int,
              received: DateTime.fromMillisecondsSinceEpoch(row['received_at'] as int),
            ))
        .toList();
  }

  Future<List<PhaseResult>> loadPhaseResults(int sessionId) async {
    final db = await _database();
    final rows = await db.query('phase_results',
        where: 'session_id = ?', whereArgs: [sessionId], orderBy: 'id');
    return rows
        .map((row) => PhaseResult(
              phase: TestPhase.values.byName(row['phase'] as String),
              meanFreqHz: (row['mean_freq_hz'] as num).toDouble(),
              rmsAccMg: (row['rms_acc_mg'] as num).toDouble(),
              peakPower: (row['peak_power'] as num).toDouble(),
              stabilityPct: (row['stability_pct'] as num).toDouble(),
              validS: (row['valid_s'] as num).toDouble(),
            ))
        .toList();
  }

  // ---------------- Delete ----------------

  Future<void> deleteSession(int id) async {
    final db = await _database();
    await db.delete('sessions', where: 'id = ?', whereArgs: [id]); // results go too (CASCADE)
    changes.value++;
  }
}