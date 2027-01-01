# Changelog

## 1.2.0 — Android

- Compact aligned Home and Statistics metrics, refined media filters and viewer progress.
- Three independent review display modes, catalog-aware date grouping and exact selected-only sorting resets.
- Unified Settings controls, compact About branding, Guide improvements and multi-level Back navigation.
- Independent Android release with preconfigured Obtainium imports using numeric release versions. iOS remains on its separately released version.

## 1.1.0

- Cross-platform media review, deletion queue selection and confirmed return to unsorted
- Refined Home, Statistics, Guide, Achievements, Settings and indexing feedback
- Independent Android, iOS and website verification and publication

## 1.0.4

- Preserve Android sorting history, pending deletion decisions and queues when access to a media type is revoked; distinguish full-library access from the current sorting filter.
- Refresh selected media on return from iOS Settings, and route media access actions according to the current authorization.
- Persist completed navigation drops before the settling animation; cancel unfinished or stale drops, smooth midpoint transitions and keep the lifted row within its list.
- Improve settings search aliases, focus dismissal, empty results and scrolling to selected settings.
- Let wizard actions wrap on narrow screens with larger accessibility text.

## 1.0.3

- Polish media permission controls on both platforms: show a clear success state for full access, distinguish limited access, and update after system Settings.
- Refine Settings search with an inline clear icon, deliberate spacing and keyboard dismissal outside the field.
- Keep iOS vertical scroll indicators clear of content and wizard actions; preserve Android scroll and navigation behavior.
- Replace abrupt navigation reordering with a lifted, finger-following row, animated insertion, edge scrolling and preference-aware haptic feedback on iOS and Android.
- Verify the existing default navigation order and preserve customized orders on update.

## 1.0.2

- Restore explicit iOS setting labels and buttons; align first-run preferences, date/time choices, reminder time and navigation drag sorting on both platforms.
- Add feedback, author and project links; use a compact iOS navigation menu.
- Make swipe feedback legible on media, with configurable action labels enabled by default; clearly distinguish system trash from positive actions.
- Reconcile PhotoKit changes by affected asset identifiers rather than rebuilding the entire library after each screenshot.
- Repair Android missing catalog dates using embedded metadata and explicitly identified import or modification dates without resetting sorting history.
- Audit and optimize local series and duplicate analysis, including long series, cancellation and repeated work.

## 1.0.1

- Restore readable Android onboarding and viewer controls in both themes; add concise welcome and setup guidance on both platforms.
- Confirm swipe and navigation resets, scroll the complete Home header, and keep sorted-media review accessible without redundant catalog text.
- Serialize media-change reconciliation and preserve session progress on both platforms.
- Improve the website footer and expand verified iOS installer deep links.

## v1.0.0

Initial native iOS and Android release.
