import 'package:flutter_test/flutter_test.dart';
import 'package:tremortrack/models/tremor_result.dart';

void main() {
  test('parses the example R message from ble_protocol.md', () {
    final r = TremorResult.fromProtocol('R,152,76000,5.08,34.2,7.9,97,1,0');
    expect(r.seq, 152);
    expect(r.tMs, 76000);
    expect(r.freqHz, 5.08);
    expect(r.rmsAccMg, 34.2);
    expect(r.rmsGyroDps, 7.9);
    expect(r.bandPct, 97);
    expect(r.tremor, isTrue);
    expect(r.severity, 0);
  });

  test('tremor flag 0 is parsed as false', () {
    final r = TremorResult.fromProtocol('R,3,6500,9.38,3.0,0.2,16,0,0');
    expect(r.tremor, isFalse);
  });

  test('rejects a message of another type', () {
    expect(() => TremorResult.fromProtocol('S,IDLE'), throwsFormatException);
  });

  test('rejects a message with missing fields', () {
    expect(() => TremorResult.fromProtocol('R,1,500,5.08'), throwsFormatException);
  });
}