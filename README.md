# My Running Total

Minimalist iOS 27.0 utility built to log numbers and maintain running sums in under three seconds.

## Features
- **Immediate numeric canvas**: Opens directly to the last active counter with a custom numeric keypad, live preview, Date & Note pills, optional target progress bar, and 4-second Undo toast.
- **Multiple counters**: Custom units (prefix/suffix), decimal precision (`0`, `1`, `2`, `Auto`), negative-total guard, reset cadences (`Never`, `Daily`, `Weekly`, `Monthly`), WCAG-accessible accent palette, and up to 3 quick presets.
- **History & ledger**: Period-grouped ledger with closing sums, running totals per row, inline editing, swipe-to-delete with Undo, and dynamic recalculation.
- **Widgets & Control Center**: Small, Medium Single, Medium 2×2, Lock Screen (Circular & Rectangular), and Control Center controls.
- **Shortcuts, Siri & Action Button**: `Add to Total`, `Get Total`, `Open Total`, and `Get History` AppIntents.
- **Local-first SwiftData + private CloudKit**: Exact base-10 `Decimal` math, additive soft-delete sync, and CSV/JSON export.

## Build & CI Setup
Modeled on [`hmatt1/ios-shortcut-launcher-widget`](https://github.com/hmatt1/ios-shortcut-launcher-widget):

1. In Apple Developer Portal (Team `FHMS65N3XS`), create Bundle IDs with **App Groups** (`group.com.hmatt1.myrunningtotal`) and **iCloud / CloudKit** (`iCloud.com.hmatt1.myrunningtotal`):
   - `com.hmatt1.myrunningtotal`
   - `com.hmatt1.myrunningtotal.Widget`
2. Create the two App Store provisioning profiles (reusing your existing Apple Distribution certificate):
   ```bash
   python3 Tools/setup-signing.py --list-certs
   python3 Tools/setup-signing.py --reuse-cert-id <CERT_ID>
   ```
3. Add GitHub Actions secrets (`IOS_DIST_CERT_P12_BASE64`, `IOS_DIST_CERT_PASSWORD`, `IOS_PROFILE_APP_BASE64`, `IOS_PROFILE_WIDGET_BASE64`, `APPSTORE_KEY_ID`, `APPSTORE_ISSUER_ID`, `APPSTORE_P8_KEY`).
4. Push to `main` to run `RunningTotalLogicTests`, archive, sign, and upload to TestFlight.
5. **One-time CloudKit Production Schema Deploy**: Before TestFlight/App Store builds sync across devices via iCloud, run a Debug build once (to auto-create `CD_Counter` and `CD_LedgerEntry` in the Development environment of `iCloud.com.hmatt1.myrunningtotal`), then open [CloudKit Console](https://icloud.developer.apple.com/) → `iCloud.com.hmatt1.myrunningtotal` → **Schema** → **Deploy Schema Changes…** to Production.

## Local development

Prerequisites (macOS):

- Xcode 27
- [`xcodegen`](https://github.com/yonaskolb/XcodeGen) and `ldid`, e.g. via Homebrew:

  ```bash
  brew install xcodegen ldid
  ```

Generate the Xcode project (the `.xcodeproj` is generated from `project.yml` and is not committed):

```bash
xcodegen generate
```

Run the Swift logic tests:

```bash
xcodebuild test -project MyRunningTotal.xcodeproj -scheme MyRunningTotal -only-testing:RunningTotalLogicTests -destination "platform=iOS Simulator,name=<SIM>,OS=latest"
```

(Replace `<SIM>` with an available iOS Simulator name.)

Install the Python tooling dependencies and run the Python tests:

```bash
pip install -r Tools/requirements.txt
python3 -m unittest discover -s Tools -p 'test_*.py'
```
