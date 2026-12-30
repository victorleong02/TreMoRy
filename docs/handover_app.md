# TremorTrack app: handover for the AI summary feature

> **Kept as a record (30 Dec 2026).** The AI summary was built and later removed on a doctor's advice
> (last version: Git tag `with-ai-summary`). The app now also has a Cup test and uses protocol v3.
> See `README.md` for the current state.

Prepared 9 Dec 2026 (Victor -> Zaim). State: firmware 0.6.0, BLE protocol v2.
Read together with `README.md` and `docs/ble_protocol.md`.

## 1. What the app does now

| Tab | What it shows |
|---|---|
| Live | Start/Stop monitoring: frequency (Hz), amplitude (mg = milli-g), band power, % time with tremor, episodes, 30 s charts. Stop -> save to History. |
| Test | Posture-hold test run by the device: get ready 5 s, rest 30 s, get ready 5 s, flexion hold 30 s, get ready 5 s, extension hold 30 s. Results table, CSV and PDF export. |
| History | Saved sessions (SQLite on the phone): monitoring detail screen and test results screen. |

The first screen (Connect) finds a `TreMoRy-XXXX` device over Bluetooth, or opens **Demo mode**.

## 2. Setup (Windows)
1. Install Git, VS Code, the Flutter SDK (3.50 or newer) and Android Studio (Android SDK + an emulator).
2. `flutter doctor` must show no errors for Android.
3. `git clone` the repository, then double-click `TreMoRy.code-workspace` and install the
   recommended extensions (Flutter, Dart; PlatformIO only if you touch the firmware).
4. In a terminal: `cd app`, `flutter pub get`, start the emulator, `flutter run`.
5. On the Connect screen tap **Demo mode**.

## 3. Working without the device: Demo mode
`lib/data/mock_tremor_source.dart` is a fake device. It sends the same protocol messages as the
real firmware (R live results every 0.5 s, S status, H test results), so every screen works on
the emulator. The emulator has no real Bluetooth: the real device needs an Android phone.

## 4. Code map (`app/lib`)

| Path | Role |
|---|---|
| `main.dart` | App start, opens the Connect screen |
| `data/tremor_source.dart` | Interface for "a device": streams of results, status, errors, phase results; start/stop |
| `data/ble_tremor_source.dart` | Real device over Bluetooth (flutter_blue_plus) |
| `data/mock_tremor_source.dart` | Demo mode |
| `data/history_repository.dart` | SQLite: tables sessions, live_results, phase_results |
| `models/tremor_result.dart` | One live result (R message) |
| `models/phase_result.dart` | One test phase result (H message) |
| `models/session_record.dart` | Saved session + `MonitoringSummary` (statistics of a monitoring session) |
| `models/device_status.dart` | Device state, test steps, error texts |
| `screens/` | connect, home_shell (tabs), live, test, results, history, monitoring_detail |
| `utils/` | csv_export, pdf_report, format (dates, `mgNote`) |
| `test/` | Unit tests for the protocol parsers (`flutter test`) |

## 5. Data available for an AI summary

**Test** (`List<PhaseResult>`, phases rest / flex / ext), shown in `screens/results_screen.dart`:
`meanFreqHz`, `rmsAccMg`, `peakPower`, `stabilityPct`, `validS`, and `hasTremorAmplitude`
(false below 15 mg: then the frequency is shown as "--" and must not be described as a tremor frequency).

**Monitoring session** (`MonitoringSummary.fromResults(results)` in `models/session_record.dart`),
shown in `screens/monitoring_detail_screen.dart`:
`percentTremor`, `episodes`, `medianFreqHz` (null if no tremor), `meanTremorRmsMg` (null if no
tremor), `maxRmsMg`, `windows`, `lost`.

## 6. Suggested structure
- New folder `lib/ai/`: `summary_service.dart` (an abstract class with `Future<String> summarise(...)`)
  and `hf_summary_service.dart` (the Hugging Face call; add the `http` package).
- Keep the prompt-building in a pure function (numbers in, text out) so it can be unit-tested,
  like `utils/csv_export.dart`.
- UI: an "AI summary" card with a **Generate AI summary** button on the results screen and the
  monitoring detail screen. It runs only when tapped, shows a spinner, and shows a plain message when offline.

## 7. Rules (team and clinic decisions, 9 Dec 2026)
1. **Offline first.** Bluetooth, live, test, history, CSV and PDF must keep working without
   internet. Only the AI card needs internet (Wi-Fi or mobile data). Offline: show
   "AI summary needs an internet connection."
2. **No scale, no diagnosis.** The doctor does not want a severity scale. The AI text describes
   the measured values; it does not grade or diagnose. Final wording to be confirmed with the doctor.
3. **The app shows the numbers and the disclaimer, not the model.** Display the measured values
   from the data directly, and always end with the fixed text: "AI-generated summary, not a
   diagnosis. For an accurate assessment, consult a doctor." Models can get numbers wrong.
4. **Privacy.** Send only numbers (frequencies, amplitudes, percentages). Never the volunteer code,
   names or dates.
5. **Token.** Never put the Hugging Face token in the code or in git. Pass it at build time:
   `flutter run --dart-define=HF_TOKEN=...` and read it with `const String.fromEnvironment('HF_TOKEN')`.
   Use a read-only token. A token built into an APK can be extracted: do not share the APK publicly.
6. **Internet permission.** Debug builds have it automatically; release builds need
   `<uses-permission android:name="android.permission.INTERNET"/>` in
   `android/app/src/main/AndroidManifest.xml`.
7. **"mg" always means milli-g** and must be labelled that way (clinic request): use `mgNote`
   from `utils/format.dart`.
8. **Do not change the firmware or the BLE protocol.** If you need something from the device,
   ask Victor: a protocol change needs a new protocol version on both sides.
9. **Git.** Work on a branch `ai-summary` and open a pull request to `main`. `main` must always
   be demo-ready.

## 8. Before opening the pull request
- Demo mode: run one test and one monitoring session; generate both AI summaries.
- Airplane mode on: everything except the AI card still works; the AI card shows the offline message.
- `flutter analyze` (no errors or warnings) and `flutter test` (all pass).
- Check on a real phone with the device together with Victor (Bluetooth cannot run on the emulator).