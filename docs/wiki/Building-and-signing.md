# Building and signing

Use macOS with Xcode 27.2 and the iOS SDK. The deployment target is iOS 27.0. Open `SDKShift.xcodeproj`; `project.yml` is the XcodeGen source and must remain consistent with the checked-in project.

## Personal device build

Use your own unique bundle ID, development team and registered App Group. Copy `Config/Signing.example.xcconfig` to `Config/LocalSigning.xcconfig` (ignored), then fill in the values locally. Do not commit profiles or signing keys.

```sh
xcodebuild -project SDKShift.xcodeproj -scheme SDKShift -configuration Release \
  -destination 'generic/platform=iOS' -derivedDataPath build/personal \
  -xcconfig Config/LocalSigning.xcconfig build
```

Register/enable the App Groups capability for your signing profile. The default source entitlement is `group.$(PRODUCT_BUNDLE_IDENTIFIER)`; the engine resolves its actual App Group from the signed entitlements. Connect and trust the phone and enable Developer Mode. Install with Xcode or `devicectl`; running is a separate action.

For an in-place update keep the same bundle ID, team and compatible App Group. Export/back up recovery data first. Uninstalling may remove the app's originals and history. Renew expired development signing without uninstalling. Free provisioning commonly lasts seven days and has active-app quotas; signing tools may occupy one of those slots.

Paid Apple Developer Program development profiles normally last up to one year. Rebuild with the paid membership and inspect both the profile and signing certificate expiration dates; an existing free profile does not extend automatically. Internal TestFlight builds have a separate 90-day lifetime, and SDKShift's private API/exploit dependency makes acceptance through Apple's distribution service uncertain.

Before changing signing teams, verify the application identifier prefix and App Group as well as the bundle ID. Back up the complete app container, including preferences and the raw statistics history. The statistics CSV/JSON exports are reports, not a complete recovery backup or a supported import format. Verify saved payloads after an in-place update, without launching unless explicitly requested.

## Unsigned package

```sh
./build-unsigned-ipa.sh
```

Output is a fresh `build/unsigned-*/SDKShift-unsigned.ipa`. The script does not delete existing build folders. Re-sign the IPA with your certificate and an authorised App Group before installing. A valid signature does not prove exploit support for your OS build.

## Simulator preview

Debug simulator builds accept `--statistics-preview` and optional `--statistics-preview-days=1`, `=2`, `=30` or `=90`. They open Statistics with a visible sample-data banner and never invoke the cache engine. Physical-device and Release builds cannot enable this fixture. Use synthetic data for screenshots.

Run `./Tests/run-checks.sh` for the standalone regression suites. CI also compiles an unsigned simulator build. Tests do not modify a phone's SDK tags.
