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
verification plan with the identical final Git tree. Each published binary comes from an actually successful component job with an equivalent input fingerprint and independently validated original artifact provenance; promotion never rebuilds it.

## v1.0.2 regression scope (Issue #6)

The setup wizard covers persistent configuration, including date/time formats,
navigation ordering, swipe action labels and notification time. Operations
(reset, open settings, feedback, star) remain outside onboarding; conditional
story offers and platform-only controls appear only where applicable.
English is the sole supported language and is displayed as a locked choice.
 
PhotoKit keeps a fetch-result baseline and queues affected identifiers across
changes. A full reconciliation is required on initial access, authorization
changes or nonincremental details. Incremental work queries and reconciles
only those identifiers. Restricted/hidden items are not treated as proven
deleted. Cancelled work is retried and the main-actor view catches up even
if the previous worker wrote some rows before cancellation.
 
Android schema v2 adds date provenance without deleting existing data. The
priority is valid MediaStore capture date, supported EXIF/video metadata,
MediaStore import date, then modification date; the last two are labeled as
fallbacks and excluded from capture-time series matching. Unknown remains
unknown when no valid source is available. Generation-matched rows reuse
resolved dates. No filename-derived date guesses.
 
Series comparisons stop beyond the original 15-second window and preserve
the comparison threshold; duplicate groups require exact resource digests.
Native unit suites exercise date resolution, preference migration, locked Home
navigation, long series, revision safety and a 7,000-asset incremental fixture.
Physical iOS/Android UI, permission transitions, real PhotoKit notifications,
and OEM metadata still need owner acceptance; simulator/unit results do not
prove those device behaviors.

### Source-audit traceability

| Issue | Implementation / regression coverage |
| --- | --- |
| IOS-01–05, 08, 10 | Shared visible iOS selector labels, locked language, media access and independently bound direction/catalog controls; resource checks. |
| IOS-06–07, 11, AND-01 | Targeted copy, date/time previews, reminder time, setup preference inventory; both native settings stores. |
| IOS-09 | Enabled/disabled navigation lists, drag and accessible reorder actions, persisted Home invariant; native preference tests. |
| IOS-12–13 | Native iOS Menu, recognizable actions, feedback and author/project URLs; shared contract checks. |
| IOS-14 | Fetch baseline, coalesced IDs, targeted persistence/in-memory updates, completion state, generation and cancellation handling; plan and 7,000-row tests. |
| AND-02 | Non-destructive schema migration, capture/embedded/import/modified precedence, generation cache and viewer labels; date and state tests. |
| UX-01–02 | Live backed feedback, migrated label toggle, practice preview, red system trash and secondary clear; source contract plus native preference and state tests. |
| PERF-01 | Bounded recent series comparison, exact digest and post-group album lookup, cancellation-safe thumbnail reads, cached derived catalogs and targeted viewer progress; scale and revision tests. |

Static checks verify control wiring and resource references, not visual layout.
Manual acceptance should include narrow/large text layouts, theme changes,
native permission dialogs, reorder gestures, PhotoKit notification arrival and
real OEM date metadata.

## Scoped verification and promotion (1.1.0)

Set `release-intent.json` to the current master base SHA, with `publish` equal to the distributed products actually changed (`android`, `ios`, `website`) and `tags` mapping exactly the selected native components to their own stable platform-prefixed tags (`android-vX.Y.Z`, `ios-vX.Y.Z`); use `{}` for website-only or verification-only changes. Set the version/build only for affected apps. Each tag must match the corresponding actual app version. A combined native delivery uses one verified tree and two immutable release records, each with its own artifact and checksum manifest, even when both versions are identical. Existing legacy `vX.Y.Z` tags and historical verification records remain readable; no new native release uses a legacy tag. Example: Android 1.2.0 publishes `android-v1.2.0`, then iOS 1.2.0 publishes `ios-v1.2.0` without rebuilding Android or changing its version. Production Android files, iOS files, Pages content and bundled licenses determine publication; tests, shared fixtures/design sources, documentation and orchestration-only edits may require verification but never publish products on their own. Push the audited revision once to `verify/<pack>`; retry only failed jobs in that run. On merge, the master workflow compares the actual before/after trees, validates the intent and locates a successful exact-tree verification. A documentation-only merge stops at routing; no release, site deployment, or native build occurs. The workflow never builds applications. Native-only publication updates dependent installer metadata; website-only publication preserves both existing apps and source history. iOS-only tags are not marked GitHub latest, preserving the APK updater route. Manual dispatch remains optional for a verified publication retry; it is not required for normal delivery. Merge release packs sequentially after the preceding publication completes so their metadata updates cannot overtake each other.

For expanded same-SHA verification, dispatch Native verification on the existing verify branch with `prior_run_id` (latest successful run) and `additional_checks` (new checks only). Promotion follows the validated chain to each original artifact and attempt. For native-only publication the prior deployed website inventory and verified bytes are restored before deploying generated app metadata; `site-manifest.json` records website content hashes independently of app metadata.

### Component-input reuse across revisions

When a fix changes the global SHA, do not invalidate every component. Each plan records an exact final SHA/tree plus a SHA-256 fingerprint per Android, iOS, website and shared job. Native inputs are their complete tracked platform tree, common fixtures/licenses/local actions, unknown root build inputs, and the actual job runner/steps/global execution defaults. Website inputs include Pages assets, installer tests/metadata generation and documented installation routes. Shared contract tests cover native/site source and CI/release scripts; unrelated docs and release intent are planner-only. Changes to plan/promotion orchestration alone do not invalidate native builds or installer tests. A job recipe change invalidates that job. Earlier successful jobs on the same verification pack's ancestor commits can be reused even if another job failed; missing, skipped, expired, changed or unrelated inputs never qualify. Promotion independently recomputes inputs, validates original run/job attempt/artifact identity and embedded original SHA/tree/checksum, and records the origin and final verified tree in release.json. One new plan verifies the corrected tree and invokes only missing checks. Same-SHA expansion and failed-job retry remain supported. Verification concurrency is scoped to the pack branch to avoid overlapping component builds.

### Recover a verified publication interrupted after merge
An explicitly changed `release-recovery.json` may name the original merged master commit, successful CI run ID and sorted component scope. The repair PR uses a new empty-publication intent based on current master and completes its own shared verification. Routing permits recovery only if the original merge is in master's first-parent history, no distributed inputs have changed, and all three component fingerprints match. The exact original successful source tree is verified and tagged; verified original artifact bytes are reused. The repaired orchestration is also independently verified. The recovery request is inert on subsequent ordinary pushes. Once the publication succeeds both verified branches are cleaned up only if their ref still matches the expected SHA.
