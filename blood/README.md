# OpenCode Blood

The OpenCode mobile app written in [Blood](https://github.com/anomalyco/blood).

| Folder | What |
| --- | --- |
| [libs/oc_client/](libs/oc_client/) | OpenCode API and live updates, shared by every platform |
| [apps/mobile/app/](apps/mobile/app/) | App state and actions, shared by iOS and Android |
| [apps/mobile/ios/](apps/mobile/ios/) | iOS app (Objective-C, UIKit) |
| [apps/mobile/android/](apps/mobile/android/) | Android app (placeholder, no UI yet) |

`scripts/blood-rev` pins the Blood version. On a Mac with Blood and `xcodegen` installed, build the
core for the iOS simulator and run its tests with:

```sh
apps/mobile/scripts/build-sim.sh ios-sim-arm64
```

Copied from `anomalyco/opencode-blood` at `ff60653`. The folders keep the same layout as there, so
changes can be carried across.
