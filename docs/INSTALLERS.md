# Installation routes

## Android installation

Install the [signed stable APK](https://github.com/lgg/swipe-my-media/releases/latest/download/SwipeMyMedia-android.apk)
on Android 11 or later, or use [Add to Obtainium](https://apps.obtainium.imranr.dev/redirect?r=obtainium%3A%2F%2Fapp%2F%257B%2522id%2522%253A%2522io.github.lgg.swipemymedia%2522%252C%2522url%2522%253A%2522https%253A%252F%252Fgithub.com%252Flgg%252Fswipe-my-media%2522%252C%2522author%2522%253A%2522lgg%2522%252C%2522name%2522%253A%2522Swipe%2520My%2520Media%2522%252C%2522additionalSettings%2522%253A%2522%257B%255C%2522versionSource%255C%2522%253A%255C%2522source%255C%2522%252C%255C%2522versionExtractionRegEx%255C%2522%253A%255C%2522%255B0-9%255D%252B%255C%255C%255C%255C.%255B0-9%255D%252B%255C%255C%255C%255C.%255B0-9%255D%252B%255C%2522%252C%255C%2522matchGroupToUse%255C%2522%253A%255C%2522%25240%255C%2522%252C%255C%2522installedVersionMatch%255C%2522%253A%255C%2522name%255C%2522%252C%255C%2522versionDetection%255C%2522%253Atrue%252C%255C%2522useVersionCodeAsOSVersion%255C%2522%253Afalse%252C%255C%2522verifyLatestTag%255C%2522%253Atrue%252C%255C%2522fallbackToOlderReleases%255C%2522%253Atrue%252C%255C%2522apkFilterRegEx%255C%2522%253A%255C%2522SwipeMyMedia-android%255C%255C%255C%255C.apk%2524%255C%2522%252C%255C%2522trackOnly%255C%2522%253Afalse%257D%2522%257D) on an Android device with Obtainium installed.
The GitHub repository remains the source, the APK asset remains `SwipeMyMedia-android.apk`,
and Android uses its own stable tags (`android-v1.2.0` and later). The app's package ID
and release signing key are unchanged. Existing legacy tags remain available.

For an existing unconfigured Obtainium subscription, edit its source settings once:
- Version source: Release tag; version extraction regular expression: `[0-9]+\.[0-9]+\.[0-9]+`, match group `$0`.
- Compare with installed version name (not version code); enable Verify the latest tag and Fallback to older releases.
- APK filter: `SwipeMyMedia-android\.apk$`. Do not enable track-only mode.

This extracts `1.2.0` from `android-v1.2.0` and likewise `1.1.0` from the legacy tag
`v1.1.0`. The iOS-only release has no matching APK, and the stable latest release is
always Android. An existing subscription can be adjusted rather than duplicated.
The import uses Obtainium's documented [app configuration handler](https://github.com/ImranR98/Obtainium/blob/main/lib/pages/home.dart)
and [HTTPS redirect](https://github.com/ImranR98/apps.obtainium.imranr.dev/blob/main/src/pages/redirect.astro),
with settings from the [GitHub source](https://github.com/ImranR98/Obtainium/blob/main/lib/app_sources/github.dart)
and [version model](https://github.com/ImranR98/Obtainium/blob/main/lib/models/app.dart).
Actual installation/update of the signed 1.2.0 binary is verified after publication, not before.

## iOS installation routes

The landing page links only to the official stable IPA or the canonical public AltStore-compatible source. Signing, device compatibility and installation are controlled by the installed client; no signing credential or IPA is uploaded by this site.

| Client | Route | Evidence |
| --- | --- | --- |
| LiveContainer | IPA query, percent-encoded | [Upstream](https://github.com/LiveContainer/LiveContainer/issues/372) |
| AltStore Classic | Source query, percent-encoded | [Source guide](https://faq.altstore.io/developers/make-a-source) |
| SideStore | Source query, percent-encoded | [URL schema](https://docs.sidestore.io/docs/advanced/url-schema) |
| Feather | Raw canonical HTTPS source after /source/ | [Handler](https://github.com/claration/Feather/blob/main/Feather/FeatherApp.swift); current published feed inspected (2.10.1) |
| Ksign | Raw source | [Handler](https://github.com/Nyasami/Ksign/blob/main/Ksign/FeatherApp.swift) |
| NexStore | Raw source | [Handler](https://github.com/NexSideloading/NexStore/blob/main/NexStore/NexStoreApp.swift); feed inspected (1.1.1) |
| EnSign | Raw source | [Official URL scheme guide](https://github.com/cc158999/EnSign/blob/main/docs/url-scheme.md) |
| BatSign | Raw source | [Handler](https://github.com/8yy/BatSign/blob/main/Feather/FeatherApp.swift), [registered schemes](https://github.com/8yy/BatSign/blob/main/Feather/Resources/Info.plist); published feed inspected (0.0.4) |
| SignOs | Raw source | [Handler](https://github.com/ihateios/SignOs/blob/main/Feather/FeatherApp.swift), [registered schemes](https://github.com/ihateios/SignOs/blob/main/Feather/Resources/Info.plist); published feed inspected (1.0.0) |
| TrollStore | IPA query, percent-encoded | [Handler](https://github.com/opa334/TrollStore/blob/main/TrollStore/TSSceneDelegate.m); compatible firmware and installed TrollStore required |

RyukSign shares Feather's scheme; MultiStore shares SideStore's. BatSign additionally registers the SignOs and Feather schemes, and SignOs registers Feather. There is no reliable way for the webpage to select a client when iOS resolves an overlapping scheme. Use the distinct scheme where available, or copy the feed URL.

Reviewed the owner's [sideloading catalog](https://github.com/lgg/awesome-ios-sideloading) and project site. SwiftIPA registers a scheme but its RootTabView handler imports file URLs only; Wax and ForgeSign document manual sources/IPA import without verified custom source links. SideInstaller is a setup tool for other installers, not a general IPA source manager. SideKick has early-release functionality with no independently verified source/IPA URL handler. Scarlet and legacy ESign have no confirmed current official route for this feed; do not guess their scheme or assume discontinued clients remain functional. All such clients can use direct IPA or the copied source if compatible. Desktop tools use Download IPA.

The [Feather direct-install advisory](https://github.com/claration/Feather/security/advisories/GHSA-r8pm-8xc6-rwhq) is why Feather and its derivatives use source imports instead of automatic IPA downloads. Source schema, URL encoding and dynamic release selection are tested; the individual third-party clients were not launched on physical devices. This is not a security certification of any installer.

Independent releases: the GitHub latest release remains the latest APK-bearing release. iOS-only release tags are intentionally not marked latest; their actual IPA URL and version appear in the iOS source. Obtainium's GitHub source skips release entries with no matching APK unless track-only mode is enabled ([implementation](https://github.com/ImranR98/Obtainium/blob/main/lib/app_sources/github.dart)); existing unconfigured subscriptions should use the version extraction settings above.

The README links to `https://lgg.github.io/swipe-my-media/#ios`, which selects the iOS tab even on a desktop or Android device and resolves the actual verified IPA tag. A partially populated split metadata document is rejected rather than using a misleading legacy tag.
