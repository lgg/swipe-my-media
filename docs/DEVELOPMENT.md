# Development

Swipe My Media contains independent native iOS and Android apps with shared design
tokens and conformance fixtures in `shared/`.

## Android

Minimum Android 11 (API 30), compile/target SDK 35. Install JDK 17, Gradle 8.11.1
and the Android SDK. In `android/`, run:

```sh
gradle :app:testDebugUnitTest :app:lintDebug :app:assembleDebug
```

With a compatible emulator or device, run `gradle :app:connectedDebugAndroidTest`.
Release signing uses only the project's persistent production signing key in
GitHub Actions. Never generate an alternative production key or expose secrets.

## iOS

Minimum iOS/iPadOS 16. Use Xcode 26.3 and XcodeGen. In `ios/`:

```sh
xcodegen generate
xcodebuild -resolvePackageDependencies -project SwipeMyMedia.xcodeproj -scheme SwipeMyMedia
xcodebuild -project SwipeMyMedia.xcodeproj -scheme SwipeMyMedia -showdestinations
```

Select an installed iOS simulator destination for the scheme's tests.
A release IPA is intended for user-side signing, not App Store distribution.

## Rules

Keep disk and media operations safe, transactional, reversible where supported,
and honest about native permission failures. Use no private OS APIs. Preserve
global media identity and lifetime accounting. No ads or network requirement for
core processing. Use original icons and shared design tokens. Keep English UI
strings in localization resources and shared fixtures aligned.

During an implementation cycle, do not trigger intermediate GitHub Actions.
Run final checks only after the complete scope is implemented and audited. Verify
the exact source revision and promote verified artifacts without redundant builds.

The production key is PKCS12 and is read from the four configured GitHub signing
secrets. The pipeline verifies the APK certificate and, for subsequent releases,
compares it with the previous published APK. Promotion accepts only a successful
native verification run with the identical Git tree and never rebuilds it.
