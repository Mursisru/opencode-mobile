# TestFlight Setup (`OpenCode Blood`)

Standalone TestFlight app (separate from the production `ai.opencode.mobilecode` app).

## 1. One-time App Store Connect setup (Ryan)
Create a new iOS app in App Store Connect under **Anomaly (`5NZ4Q7NXJ4`)**:
- **Name:** `OpenCode Blood`
- **Primary Language:** English (U.S.)
- **Bundle ID:** `ai.opencode.blood`
- **SKU:** `ai.opencode.blood`
- **Marketing Version:** `1.0`
- **Export Compliance:** `ITSAppUsesNonExemptEncryption = false` is already set in `ios/Info.plist`.

Then copy the new numeric **Apple ID (`appId`)** into `appstoreconnect.json`.

## 2. Local archive dry-run (unsigned)
```sh
CODE_SIGNING_ALLOWED=NO REBUILD_BLOOD=0 ./scripts/archive-testflight.sh
```

## 3. Upload to TestFlight (after `appId` is set)
```sh
./scripts/testflight-upload.sh
```
Uses `asc` + `2password` with the same `OpenCode TestFlight Admin` App Store Connect API key (`5AU9UZ3558`) as `opencode-ios`.

## 4. Personal USB dev installs (unchanged)
`scripts/deploy-device.sh` continues to override `DEVELOPMENT_TEAM=4BQS8DEV3B` and `BUNDLE_ID=com.hearnapps.opencode-blood` so local device installs work independently of TestFlight.