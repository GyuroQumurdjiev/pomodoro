# Pomodoro

Free cross-platform productivity timer with optional Dropbox synchronization. No dedicated server is required.

**[Launch the iPhone/iPad web app](https://gyuroqumurdjiev.github.io/pomodoro/)** · **[Download repository ZIP](https://github.com/GyuroQumurdjiev/pomodoro/archive/refs/heads/main.zip)** · **[Apple Watch source and release checklist](watchOS/README.md)**

## Contents

- [Choose your platform](#choose-your-platform)
- [Create a Dropbox developer application](#create-a-dropbox-developer-application)
- [Connect Windows, iPhone and iPad](#connect-windows-iphone-and-ipad)
- [Connect Apple Watch](#connect-apple-watch)
- [Synchronize and verify](#synchronize-and-verify)
- [Develop and build the web app](#develop-and-build-the-web-app)
- [Build Apple Watch in Xcode](#build-apple-watch-in-xcode)
- [Publish on the App Store](#publish-on-the-app-store)
- [Troubleshooting and privacy](#troubleshooting-and-privacy)
- [Open source and licensing](#open-source-and-licensing)

## Choose your platform

| Platform | Installation | Status |
| --- | --- | --- |
| Windows | Run the separately distributed Pomodoro v5.2 desktop executable | Existing desktop release; executable and Python source are not included in this repository |
| iPhone / iPad | Install the hosted web app through Safari | Existing web release |
| Apple Watch | Build native SwiftUI source on a Mac with Xcode | Development preview; not yet compiled against Apple SDKs or tested on real hardware |

Dropbox is optional. Each installation can keep its own local history without signing into anything. To share history, tasks, goals, settings and the active timer across devices, use the same Dropbox account **and the same Dropbox application key** on every device. The native watch preview is intended to use this same data format, but must be tested before connecting an account containing valuable history.

### Install on iPhone or iPad

1. Open Safari directly and visit https://gyuroqumurdjiev.github.io/pomodoro/.
2. Tap Share, scroll down and choose **Add to Home Screen**. If hidden, look under Edit Actions.
3. Enable **Open as Web App** if the option is available and tap Add.
4. Launch Pomodoro from the new Home Screen icon.
5. Connect Dropbox using the steps below, if desired.

The installed web app can operate offline after its resources have been cached. Browser storage may be removed by clearing website data. The countdown uses an end timestamp, but web browsers may suspend execution and audio when the app is in the background.

## Create a Dropbox developer application

If you already have a working Dropbox app key for Pomodoro, reuse it. Do not create a new key for every device.

1. Sign in at [Dropbox App Console](https://www.dropbox.com/developers/apps).
2. Choose **Create app**.
3. Select **Scoped access**.
4. Select **App folder**, not Full Dropbox. This limits access to the application folder.
5. Choose a unique name, such as Pomodoro Sync, and create the app.
6. In the **Permissions** tab enable the following scopes and click **Submit**:

   | Scope | Purpose |
   | --- | --- |
   | `files.metadata.read` | Read file metadata and revision |
   | `files.content.read` | Download the synchronized data |
   | `files.content.write` | Upload merged records |

7. Return to **Settings** and copy the **App key**. This is the public client identifier, not the App secret.
8. No redirect URI is required for the manual authorization-code flow used by these versions. Pomodoro uses OAuth 2.0 PKCE with offline access to obtain a refresh token. Do not generate or paste a developer access token in place of the authorization code.

For personal use, a developer-mode Dropbox app is sufficient subject to Dropbox account and app limits. Before public distribution, the publisher must check the app's user limits and apply for production access if required. See [Dropbox OAuth guide](https://developers.dropbox.com/oauth-guide) and [Dropbox developer documentation](https://www.dropbox.com/developers/documentation).

**Never share an App secret, access token, refresh token, authorization code, personal history or signing certificate in GitHub or in a public issue.** A public app key alone does not grant access to anyone's Dropbox account.

## Connect Windows, iPhone and iPad

If migrating an existing desktop history, export a backup first and connect the Windows installation containing the original records before connecting other devices.

1. Open Pomodoro and select **Devices**.
2. Enter the Dropbox **App key** from the developer console.
3. On Windows, if the iPad/iPhone app URL is requested, use `https://gyuroqumurdjiev.github.io/pomodoro/`. This is also the installation QR destination.
4. Click or tap **Connect Dropbox**, then **Open Dropbox**.
5. Sign into your Dropbox account in the browser, review the permissions and choose **Allow**.
6. Dropbox displays a short-lived authorization code. Copy the complete code and return to the same Pomodoro installation that started the connection.
7. Paste it into the authorization-code field and complete the connection. Confirm the local-data merge if prompted.
8. Enable automatic synchronization if desired and choose an interval (the web app offers 15, 30, 60 or 120 seconds).
9. Press **Sync now** and wait for the in-app status to report successful synchronization.

Repeat on each additional device using the same public key and Dropbox account. Each connection requires its own newly generated authorization code; do not reuse codes across devices. A new user should connect their own Dropbox account, not the original developer's account.

## Connect Apple Watch

**Preview only:** first build, sign and test on a real watch using a disposable Dropbox account. Back up your production data before testing integration.

1. Open the native Pomodoro watch app.
2. Go to **Settings & Dropbox**.
3. Enter the same public Dropbox app key used by the other devices.
4. Tap **Connect Dropbox**. The watch generates a PKCE challenge.
5. If the **Open Dropbox** link works, authorize directly. Otherwise open [Watch pairing](https://gyuroqumurdjiev.github.io/pomodoro/watchOS/pair.html) on the paired iPhone.
6. In the pairing page, enter the public app key and the challenge displayed by the watch. Tap **Authorize on Dropbox**.
7. Sign in to the intended Dropbox account and allow access. Copy the authorization code shown by Dropbox.
8. Enter the code in the watch app's **Authorization code** field (use the iPhone keyboard input prompt if available). Tap **Finish connection**.
9. Tap **Sync now** and confirm the status reads Synced. Foreground automatic synchronization is attempted approximately every 30 seconds.

The pairing page does not ask for a password, token or App secret. Authorization occurs on Dropbox itself. Keep the watch app's current connection request open until you have entered its code; starting another request replaces the challenge/verifier pair.

Enable notifications when prompted, or tap **Enable alerts** in settings. Check the Apple Watch notification, haptics, silent mode and Focus settings. Native system notifications are designed to fire when the app is suspended, but real-device tests are mandatory before release. Continuous background Dropbox polling is not supported; a timer changed on another device while the watch is suspended may leave an older notification scheduled.

## Synchronize and verify

The applications use the app-folder file `/pomodoro-v5-state.json` (schema 1). In the Dropbox website it normally appears under Apps / your Dropbox application name. It stores Pomodoro history, task records, goals, timing settings and timer state. Personal appearance preferences and notification settings are not necessarily shared.

The v5.2 protocol merges records by stable identifiers and logical timestamps, using revision-conditional uploads to avoid blindly overwriting newer cloud data. It is not a real-time collaboration service.

Recommended first test:

1. Back up your existing history; sync the device containing the original data first.
2. On the second device, press **Sync now** and check task names and session totals.
3. Add a single manual Pomodoro to a test task on the second device and sync.
4. Sync the first device; verify that the count increases by exactly one.
5. Repeat synchronization; verify there are no duplicate sessions.
6. Switch off the PC and verify that the iPhone and iPad can still synchronize through Dropbox.
7. In a disposable account, repeat the test with the watch, including an offline session followed by reconnecting.

Use only one device to control an active timer at a time until synchronization catches up. For the watch, separately verify completion alerts with its screen off, pause/reset cancellation, task assignment and restart recovery.

## Develop and build the web app

The root directory is the static web application: `index.html`, `app.js`, `config.js`, `manifest.webmanifest`, `sw.js`, icons and sound assets.

Clone the repository:

```bash
git clone https://github.com/GyuroQumurdjiev/pomodoro.git
cd pomodoro
python -m http.server 8000
```

Open http://localhost:8000/ in a desktop browser. Use localhost or HTTPS for secure-context APIs such as Web Crypto and service workers, rather than opening the HTML file directly. Browser developer tools (F12 on many desktop browsers) show the console, network requests and application storage. Never post screenshots containing OAuth credentials.

To deploy the web app on GitHub Pages: repository Settings → Pages → Deploy from a branch → main / (root) → Save. If using a fork, use its own Pages URL and adjust public site/pairing links as appropriate. The app key can be entered in Devices; no private credentials belong in config.js. When updating static assets, version the service-worker cache and test upgrades without deleting users' local storage.

The Windows native wrapper and executable are not present in this repository; a Windows build cannot be generated from this web checkout alone.

## Build Apple Watch in Xcode

The watch app is a standalone SwiftUI development preview. It targets watchOS 10 or later in the current project configuration. It is not a signed executable, and the generated Xcode project is not checked in.

### Prerequisites

- A Mac running a version of macOS and Xcode supported for current App Store submissions.
- Xcode with the watchOS SDK and a simulator installed.
- Homebrew and XcodeGen (for project generation).
- An Apple account for local development; an active Apple Developer Program membership for App Store distribution.
- A real Apple Watch for testing haptics and background notifications.

### Generate and open the project

Run on the Mac:

```bash
git clone https://github.com/GyuroQumurdjiev/pomodoro.git
cd pomodoro/watchOS
brew install xcodegen
xcodegen generate
open PomodoroWatch.xcodeproj
```

If using the downloaded ZIP instead, enter the extracted repository's watchOS folder and run the last three commands. If Homebrew is not installed, see https://brew.sh/; XcodeGen instructions: https://github.com/yonaskolb/XcodeGen.

**Open PomodoroWatch.xcodeproj**, not the individual Swift file. XcodeGen reads project.yml and creates the Xcode project using PomodoroWatch/PomodoroWatch.swift.

### Configure signing and run as a developer

1. In Xcode → Settings → Accounts, sign in with the developer's own Apple account.
2. Select the PomodoroWatch project and its app target.
3. Open Signing & Capabilities, enable Automatically manage signing and select the developer's team.
4. Set a unique bundle identifier owned by that team (replace the placeholder org.pomodoro.watch in project.yml and regenerate if appropriate).
5. Add the required AppIcon asset in the target's asset catalog. Use an opaque 1024 × 1024 icon and confirm its distribution rights. The existing root icon is a reference; an App Store-ready watch icon asset has not been supplied.
6. Select a watchOS simulator and press Command+B (build), then Command+R (run).
7. Resolve any build errors, test the interface, and then pair a real watch with the Mac/Xcode through the connected iPhone as required by Xcode. Follow device prompts to trust the developer and enable Developer Mode if required.
8. Select the physical watch as the run destination and press Command+R. Test notification permission and wrist alerts with the screen off.

Developer Mode is for local development builds; ordinary App Store users do not need to enable it.

### Release checklist

Read the [watchOS release gate](watchOS/README.md#release-gate-not-yet-passed). The current source implements basic timer controls, task management, local history and goals, optional Dropbox synchronization, and scheduling of system notifications. It has not been compiled or run against Apple SDKs in the authoring environment. Watch face complication, custom sounds, themes and full desktop-style graphs are not implemented. Do not claim full feature parity or submit before testing and addressing defects.

## Publish on the App Store

An existing paid Apple Developer Program member can be the publisher. There is no separate per-app Apple submission fee for a free app under their active membership. The publisher remains responsible for review, compliance, support and updates.

1. Complete all real-device and Dropbox integration tests; finalize icon, version and build number.
2. Sign in to [App Store Connect](https://appstoreconnect.apple.com/) with the publisher's account.
3. Register the bundle identifier and create an app record for the standalone watchOS app as supported by App Store Connect. Select the unique matching bundle ID and a SKU.
4. Configure the app name, category, age rating, description, screenshots, support URL and privacy policy URL.
5. Set the price to **Free**. No paid subscription or backend is needed by this design.
6. In Xcode choose a suitable generic watchOS/device distribution destination, then Product → Archive.
7. In Organizer select Distribute App → App Store Connect, validate and upload the build.
8. Optionally distribute through TestFlight first. External testing may require beta review and builds expire after 90 days.
9. Complete the privacy questionnaire and export-compliance questions accurately, including optional Dropbox integration. Provide review notes and a safe way to test synchronization if needed. Do not expose production accounts or secrets.
10. Submit the build for App Review and release it after approval. Users can then install it from the Apple Watch App Store without a Mac or developer membership.

Privacy draft: https://gyuroqumurdjiev.github.io/pomodoro/watchOS/privacy.html — the publisher must review and finalize it, including a working support/privacy contact. Apple does not require the app to be open source. Verify current requirements at [App Review Guidelines](https://developer.apple.com/app-store/review/guidelines/), [App Store Connect Help](https://developer.apple.com/help/app-store-connect/) and [Apple Developer Program](https://developer.apple.com/programs/).

## Troubleshooting and privacy

| Issue | What to check |
| --- | --- |
| Dropbox authorization fails | App key rather than secret, correct scopes submitted, fresh code from the same device's connection request |
| Dropbox says app is unavailable | App development/production status, account eligibility and user limits |
| Missing history | Same Dropbox account AND same app key; sync original device first; check status and internet connection |
| Sync conflict or offline | Retain local data and retry; export a backup before troubleshooting; do not delete the cloud file to fix a conflict |
| Add to Home Screen missing | Open in Safari directly; scroll sharing options or Edit Actions |
| Web timer silent in background | Browser suspension; web audio cannot guarantee delivery while suspended |
| Watch alert missing | Notification permission, haptics, Focus, device state; test with screen off on real hardware |
| Watch build fails | Xcode/watchOS SDK, generated project, signing team, bundle ID and asset catalog; see watchOS README |

Each user's data is stored locally and, if enabled, in their own Dropbox app folder. GitHub hosts application source, not personal history. Disconnecting Dropbox removes the local connection but does not erase cloud history; revoke access in Dropbox settings if needed. Back up before clearing browser/app data. Do not post private history or tokens in public issues.

## Open source and licensing

The native watchOS source is released under the [MIT license](watchOS/LICENSE), with its license notice included in the repository. The web application source is publicly visible. Existing third-party sound/icon assets and any separately distributed Windows source must have their licensing and redistribution rights confirmed before claiming that everything is MIT-licensed.

No ads, analytics or developer-operated data server are implemented in the watch preview. Optional Dropbox storage is governed by Dropbox's terms and privacy policy. Contributions and bug reports are welcome through GitHub; remove secrets and personal information before posting.
