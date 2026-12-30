# iOS installation routes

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

Independent releases: the GitHub latest release remains the latest APK-bearing release. iOS-only release tags are intentionally not marked latest; their actual IPA URL and version appear in the iOS source. Obtainium's GitHub source skips release entries with no matching APK unless track-only mode is enabled ([implementation](https://github.com/ImranR98/Obtainium/blob/main/lib/app_sources/github.dart)); existing normal repository subscriptions need no change.

The README links to `https://lgg.github.io/swipe-my-media/#ios`, which selects the iOS tab even on a desktop or Android device and resolves the actual verified IPA tag. A partially populated split metadata document is rejected rather than using a misleading legacy tag.
