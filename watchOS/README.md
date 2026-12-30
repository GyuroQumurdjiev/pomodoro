# Pomodoro Watch — native open-source development preview

Standalone SwiftUI watchOS app, MIT-licensed source. Existing web application is untouched. No paid backend, analytics, ads or purchases. Optional Dropbox sync uses the existing schema 1 /pomodoro-v5-state.json with revision-conditional uploads. Do not use a production account until the tests below pass.

## Build
On a Mac with current App Store-supported Xcode:
1. Clone this repo and cd watchOS.
2. Install XcodeGen (brew install xcodegen), run xcodegen generate, then open PomodoroWatch.xcodeproj.
3. Choose a unique bundle identifier and your signing team; automatic signing. Add a 1024px opaque AppIcon asset in Xcode (see existing root icon-512.png; confirm rights before reuse).
4. Build and run on watchOS simulator and a real watch. This project has not been compiled against Apple SDKs in the authoring environment.
5. For Dropbox: use the same scoped app-folder key as v5.2, scopes files.metadata.read, files.content.read, files.content.write. On watch tap Connect Dropbox; if the link cannot open, visit https://gyuroqumurdjiev.github.io/pomodoro/watchOS/pair.html on iPhone, enter public key and displayed challenge, authorize, then enter the code on watch (iPhone keyboard can assist). Never enter app secret or refresh token. Connecting merges local data with the selected account.
6. Confirm Dropbox production approval/user limits before public release.

## Release gate (not yet passed)
- Build, sign, run; fix compiler or SDK issues.
- Test focus and break alerts with screen off, another app active, disconnected phone, silent mode and Focus. System notification settings control delivery/haptics. No unrestricted background process.
- Test restart, pause/reset cancellation, task assignment, repeat sync, conflict retry, offline recovery and account disconnect using a disposable Dropbox account. Foreground sync only; cross-device changes while watch suspended may leave an older scheduled alert.
- Test comparison with v5.2; confirm break/cycle behavior and no duplicate counts. No complication, custom sounds, themes, or full desktop graphs yet. This is not feature parity or a submission-ready release.
- Verify assets rights; add production icon and screenshots, review privacy disclosures, add support contact and privacy policy link in app.
- In App Store Connect create watch-only app record, set price Free, archive and upload from Xcode, submit for review. Publisher owns listing and ongoing maintenance. Do not share signing credentials in GitHub.

Source: https://github.com/GyuroQumurdjiev/pomodoro
Privacy draft: https://gyuroqumurdjiev.github.io/pomodoro/watchOS/privacy.html
Apple review: https://developer.apple.com/app-store/review/guidelines/
