# 1.1.0 pre-CI audit

Scope: issues #13–#23. This is a source-level audit. Native tests/build/signing take place during final CI. No release or merge is part of this verification.

## Requirement-to-code trace (pass 1)

| Issue | Android (Compose) | iOS (SwiftUI) | Acceptance focus |
| --- | --- | --- | --- |
| #13 | AnalysisReview, SwipeApp, Analysis, LocalAnalysis, AppController | AnalysisView, SwipeRoot, Analysis, LocalAnalysis, AppModel | Exact groups, separate recommendation/selection, all-file vs extra vs selected size, stale revisions, all-copies warning, safe queue, thumbnail fallback |
| #14 | SwipeApp, Settings, Icons, MainActivity | SwipeRoot, SettingsView, Icons | Common insets, adaptive rows, typography, scroll gutter, themed vector controls; native viewer exception |
| #15 | SwipeApp, Catalogs, LibraryDatabase | SwipeRoot, Catalogs, LibraryDatabase | Shared summary, live queue navigation, visible media scopes, compact list/grid, progress zero/partial/complete, settings persistence |
| #16 | AppController, MediaStoreLibrary, LibraryDatabase, RefreshGate, IndexTiming | AppModel, PhotoLibrary, LibraryDatabase, RefreshGate, IndexTiming | Provider generation, recheck absence, stable identity/revision, completion holds 30/10, pending/failure/limited access, observers independent of reminders |
| #17 | Settings, core Settings, ThresholdReminder, localization/search | SettingsView, core Settings, ThresholdReminder, localization/search | Sections, native preferences, choice controls, search/wizard, opt-in and current-scope reminder checks |
| #18 | Settings, AppController | SettingsView, AppModel | Dedicated About, dynamic version, author/project links, General setup/resets, confirmation semantics |
| #19 | SwipeApp, Completion | SwipeRoot, Completion | Center single compact card, symmetric equal-height peer rows, preserved achievement rules |
| #20 | SwipeApp, MainActivity | SwipeRoot | Stable centered feedback; Android system-bar theme, preserved gestures and action semantics |
| #21 | SwipeApp, AnalysisReview, TrashRequests, AppController, LibraryDatabase | SwipeRoot, AnalysisView, AppModel, LibraryDatabase | Cross-filter selection, counts/bytes, explicit UNSORTED, individual preference, native trash verification, no artificial selection cap |
| #22 | SwipeApp, Settings | SwipeRoot, SettingsView | Three blocks, live mappings, isolated practice, in-app Settings link |
| #23 | Workflows, release-intent, release_plan, verification_provenance, promote_release, site_publication, generate_release_metadata, verify_publication | Same delivery contract | Seven scopes, exact provenance and scope expansion, independent versions and installer metadata, stable latest APK, immutable artifacts, site preservation |

## Failure-oriented integration review (pass 2)

- MediaStore generation changes during enumeration or absence validation cannot authorize destructive reconciliation. Debounced retries, direct absence after settling, duplicate provider identity deduplication and revision-keyed previews address the concrete editor-race hazards. PhotoKit late progress is rejected by generation. Track meaningful changes until a stable full-access completion; no-op notifications do not restart hold timers.
- Current duplicate membership is rebuilt from current rows/revisions; obsolete groups and date filters do not leave misleading actions. Reminders validate updated eligibility before/during work, independently of live observers.
- Shared metric value/label alignment, adaptive media-card columns, centered achievement rows, local video thumbnail fallback and revision-aware viewer were revisited. Inset and native accessibility behavior retained.
- Exact verification scope expansion runs only newly needed jobs. Previous runs, source tree, required jobs and job attempts are checked before reuse; publication scope remains separate from verification impact. Published site inventory/hashes survive native-only updates; app metadata is preserved on site-only publication. Previous APK checksum and signer are checked against the most recent stable APK-bearing tag. No unselected binaries are published.
- The previous reported Android crash is not proven reproduced: there is no device or original crash trace available. Concrete races were addressed; native behavior and visual appearance across hardware/theme/font/navigation modes need actual device validation. Mobile MCP was not used. No issue is marked closed before required verification.


## Re-audit following CI runs 17–18: independent component recovery

The original global-SHA-only reuse policy did not meet the owner's clarified dependency contract. The corrected verification plan hashes the full tracked component inputs and actual job recipe. A passing job from an ancestor in the same verification pack is reusable even if a sibling failed, with its own immutable run/attempt/artifact/source identity; promotion checks the final tree, recomputes fingerprints/impact, checks the original plan against its source intent, and verifies the original artifact bytes. Failed/skipped/expired/unrelated jobs do not qualify. A retry of the same SHA still uses GitHub's failed-job retry rather than dispatching a duplicate CI run. A changed input is always rebuilt or rechecked; unchanged published components are never re-versioned or re-uploaded.

### Requirement-based re-audit and repairs

| Issue | Rechecked behavior and additional corrections |
| --- | --- |
| #13 | Exact-content grouping and deterministic recommendation, pending copies, all three size totals, stable selection and revision validation. Snapshot confirmed selection and enforce the surviving-copy guard inside the Android Room / iOS GRDB transaction unless the explicit all-copies warning was confirmed. Added regression tests for a survivor queued during confirmation. |
| #14 | Corrected nested iOS Settings, history, album, sorted review and wizard insets; corrected Android wizard inset. Headers preserve overflow and move configured inline navigation to a scrollable second row on narrow/large-text layouts, rather than compressing the title and touch targets. |
| #15 | Shared summary and compact catalog states, clickable queue and live counts, media filters and exact progress checked. Removed the duplicated historical trash-byte metric from both Statistics screens; detailed photo/video, album, catalog and achievement counts remain. |
| #16 | Rechecked MediaStore generation validation, pending refresh and lifecycle, PhotoKit change coalescing, hold timers (30s/10s), failure/limited states. Android determinate totals now use the same visible-source predicate as indexing (multi-volume remains indeterminate); tested hidden, out-of-source and case-mismatched paths. Both completion bars display the success icon. |
| #17 | Verified section order / search alias mapping, always-visible Batch size, existing controls and wizard semantics, individual-return persistence, opt-in reminders. Android selector now marks selected option both visually and semantically. No removable terminal periods in the authored base localization strings. |
| #18 | Verified compact dynamic About/version, feedback/project/author destinations, General setup/resets and confirmation semantics. |
| #19 | Centered single and balanced multiple achievement states; shared actual metric typography uses medium tabular digits where supported and centered wrapping. |
| #20 | Rechecked stable center viewer layer independent of translated media and effective Android window system-bar appearance. No filename or gesture behavior removed. |
| #21 | Rechecked cross-filter selection, native confirmation, request limits, selected-only queue and exact reconciliation. Android prunes stale return-confirmation IDs immediately and drains queued observer refresh after return; no new artificial request cap or second application dialog. |
| #22 | Same three-block order and live mappings, simulation isolation. Android Settings word now uses the native Compose clickable-link annotation instead of offset-only click handling; iOS retains its attributed in-app link. |
| #23 | Replaced the global SHA gate with component input proofs. Tested Android-only, iOS-only and site-only corrections against prior successes, all seven publication scopes, stale/failed/missing/expired jobs, mixed SHA and attempt, same-SHA retry/duplicate rejection, immutable release and resumable draft, prior metadata and independent version advancement. Fixed README's iOS link which incorrectly depended on GitHub Latest, added explicit iOS tab route and fail-closed split metadata. Post-deployment verification checks existing unselected assets using published digest and checksums, downloading them only when a digest is absent. |

### Independent second pass: failure and contract verification

Re-read the issue criteria against the repaired paths, then checked failure boundaries rather than repeating the UI walkthrough: stale/queued duplicate survivor, hidden source rows and count consistency, stale selected IDs, version/source/tag mismatch, immutable public asset scope and bytes, and exact prior job/attempt provenance. Cross-compared the actual prior and new native/site job blocks: the plan/concurrency changes alone do not modify those build recipes. Verified native app icon PNG headers and Git blob identities directly from the connector (1254×1254 master/brand/Android/site and 1024×1024 opaque iOS app icon). Tested installer route/deep-link behavior with independently advancing tags; malformed partial split metadata fails closed. Ran isolated Python/Node contract tests before CI; no native build can be claimed before CI actually runs. Real repairs affect Android, iOS and website/installer inputs in this audit, so those checks are warranted once in the new run. Subsequent isolated platform or site fixes must not repeat checks of equivalent unaffected inputs.

Physical-device screenshot-editor reproduction/logcat and actual visual/theme/font-size validation remain unavailable; the source fix and deterministic tests are not proof that the original physical-device crash is eliminated. Native builds, tests, signing and real platform-level verification are the next gates. No Mobile MCP, merge, or publication.
