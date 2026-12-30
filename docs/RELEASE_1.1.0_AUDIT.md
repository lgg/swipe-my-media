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
