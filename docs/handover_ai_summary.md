
# TreMoRy – AI Summary Handover

> **Feature removed (30 Dec 2026)** on a doctor's advice. The files named below are no longer in the
> app. The last version with the feature is the Git tag `with-ai-summary`.

## 1. Overview

The AI Summary feature provides a simple English explanation of tremor measurements collected by the TreMoRy application.

The feature is available in:
- Monitoring Detail Screen
- Posture-Hold Test Results Screen

The summary is generated only when the user presses the Generate AI Summary button.

## 2. AI Provider

- Provider: Groq
- Model: openai/gpt-oss-20b
- API: Chat Completions
- Temperature: 0.2
- Maximum completion tokens: 800
- Request timeout: 45 seconds

Groq was selected for prototype development and demonstration.

Hugging Face was initially tested but was replaced after encountering an HTTP 402 Payment Required response.

## 3. File Structure

| File | Purpose |
|---|---|
| lib/ai/summary_service.dart | Abstract interface for the AI service |
| lib/ai/groq_summary_service.dart | Handles API requests and responses |
| lib/ai/summary_prompt.dart | Converts tremor measurements into structured prompts |
| lib/ai/ai_summary_card.dart | Displays the AI summary, loading state and error messages |
| test/summary_prompt_test.dart | Unit tests for prompt generation |

## 4. Modified Existing Files

- lib/screens/results_screen.dart
- lib/screens/monitoring_detail_screen.dart
- pubspec.yaml
- pubspec.lock
- android/app/src/main/AndroidManifest.xml

The HTTP package was added for API communication.

Android Internet permission was added to support network access in release builds.

No changes were made to the firmware, BLE protocol or database structure.

## 5. API Key Setup

Create a Groq API key at:

https://console.groq.com/keys

Open PowerShell in the app directory.

Enter the API key securely:

```powershell
$secure = Read-Host "Paste Groq API key" -AsSecureString
$ptr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($secure)
$env:GROQ_API_KEY = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($ptr)
[Runtime.InteropServices.Marshal]::ZeroFreeBSTR($ptr)
Remove-Variable secure
```

Run the application:

```powershell
flutter pub get
flutter run --dart-define=GROQ_API_KEY=$env:GROQ_API_KEY
```

The API key must not be hardcoded or committed to GitHub.

The environment variable must be configured again when opening a new terminal unless it has been configured separately.

## 6. Offline Behaviour

The AI Summary feature requires an internet connection.

When a network connection failure is detected, the application displays:

"AI summary needs an internet connection."

The following functions remain available offline:

- Live monitoring
- Posture-hold test
- Session history
- CSV export
- PDF export

The user can generate a summary again after reconnecting to the internet.

## 7. Data Privacy and Medical Safety

Only numerical tremor measurements and measurement descriptions are included in the AI prompt.

Volunteer codes, names and session dates are not included.

The AI is instructed to:

- Describe only the supplied measurements.
- Avoid inventing measurements.
- Avoid medical diagnosis.
- Avoid grading medical conditions.
- Avoid assumptions about the user's health.

For posture-hold tests, frequency is not reported when amplitude is below 15 mg (milli-g).

The following disclaimer is displayed independently of the AI response:

"AI-generated summary, not a diagnosis. For an accurate assessment, consult a doctor."

AI-generated summaries may contain inaccuracies and must not replace the original measured values or professional medical assessment.

## 8. Testing Results

| Test | Status |
|---|---|
| Monitoring AI summary in Demo Mode | Passed |
| Posture-hold test AI summary in Demo Mode | Passed |
| Offline error handling | Passed |
| Internet reconnection | Passed |
| Offline core functions in Demo Mode | Passed |
| Original unit tests (17) | Passed |
| AI prompt unit tests (6) | Passed |
| Static analysis | 0 errors, 0 warnings |

A total of 23 unit tests passed.

Static analysis reported 25 existing informational issues, with no additional issues from the AI implementation at the time of analysis.

### AI Unit Test Coverage

1. Frequency below the 15 mg threshold.
2. Frequency at the 15 mg threshold.
3. Missing posture-hold phase results.
4. Monitoring measurement inclusion.
5. Monitoring without detected tremor.
6. Medical safety instructions in both prompts.

These tests verify prompt construction, not the accuracy of AI-generated responses.

## 9. Current Limitations

- AI Summary requires internet access.
- API availability and usage limits depend on Groq.
- AI responses may vary or contain inaccurate statements.
- Generated summaries are not permanently stored.
- Real hardware testing is pending.
- Release APK testing is pending.
- The API key supplied through dart-define can be extracted from a compiled application.

The current implementation is intended for prototype development and demonstration using simulated data.

A secure backend and appropriate privacy review are recommended before production deployment or processing real patient measurements.

## 10. Git Integration

Development branch: ai-summary

The AI Summary feature should be reviewed and tested before merging into the main branch.

## Physical Android Device Testing

**Date:** 15 December 2026  
**Device:** Xiaomi Android smartphone  
**Build:** Release APK (52.6 MB)  
**Mode:** Demo Mode

| Test | Result |
|---|---|
| Release APK installation | Passed |
| Live Monitoring | Passed |
| Monitoring AI Summary | Passed |
| Posture-Hold Test | Passed |
| Test Results AI Summary | Passed |
| History storage and retrieval | Passed |
| CSV and PDF export | Passed |
| Offline functionality | Passed |
| AI Summary offline error handling | Passed |
| Internet reconnection and AI recovery | Passed |
| Real hardware and BLE integration | Pending |

All software tests in Demo Mode were completed successfully on a physical Android device. Real hardware testing is scheduled for 16 December 2026 with Victor.

The release APK is intended for personal testing only because the API key is embedded at build time. The API key and APK must not be committed to GitHub.