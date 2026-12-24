# Swipe My Media — approved visual design

This document supplements Issue #1. The owner approved the complete product requirements and visual direction on 2026-12-25. The first release is v1.0.0, English only.

## AMOLED Minimalism

- Pure-black AMOLED background (#000000); dark surfaces #18181B; softened primary dark-theme text #E7E7E7; softened default emerald accent #26B96A. The latter two deliberately replace pure white and the earlier overly bright green. Light background #FAFAFA; adapt secondary colors and contrast to themes and the user-selected accent. Use native system typography, compact rounded surfaces and restrained motion. Default system theme; optional native Liquid Glass only on supported iOS versions as specified in #1.
- Every app-owned icon, including navigation, overflow, sorting actions, settings, media, playback, album, achievements, undo, sharing and empty/error/loading states where icons are needed, must be an original custom-designed/generated asset from a coherent visual family. No stock icon library, built-in/default glyph for app-owned controls, copied icons, emoji, Unicode/character-code substitutes, or arbitrary icon-font glyphs. Native OS-owned system dialogs/controls remain native. Use accessible names for icon-only controls; make their purpose clear without visible redundant labels. Custom symbols should cover normal, selected and disabled states where applicable.
- No decorative filler, redundant captions, duplicated titles, explanatory labels next to obvious icons, or needless text. Preserve necessary content, user decisions, statuses, error/permission messages and accessibility. Minimalism applies throughout, not only on Home.

## Brand mark

The selected design is variant A: two tilted overlapping photo cards, off-white rear-card and mountain/sun motif, emerald front-card outline and rightward swipe arrow, on solid black. The approved visual direction is preserved in the standalone production master asset [app-icon.png](../shared/assets/app-icon.png). Use it consistently for iOS, Android, README, Pages, source metadata, story preview/export and product presentation. Generate platform-required sizes/masks and Android adaptive icon layers from the master without clipping or redesign. The opaque black background is intentional; the platform applies its own launcher mask. No lettering baked into the icon.

## Screen compositions

- Home: compact header with current overall progress bar, percentage left and processed/total right. Two centered historical-stat columns below (sorted count; trashed count and volume). Compact Shuffle, Series Duel, Duplicates entries; horizontal media-scope selector; catalog mode, order and grid/list controls. Completed catalogs at bottom by default. Keep overall progress for the complete active eligible source independent of temporary media-type scope. Catalog/session progress remains scope-specific. Configurable bottom navigation; hide/move controls as specified in #1.
- Immersive viewer: maximum aspect-fit media area; unobtrusive exit, undo, optional top progress, compact creation date/time, size and iOS availability indicator. Action buttons and album strip off by default. Card follows finger with restrained tilt/action cue; complete gesture commits exactly the mapped action, incomplete gesture springs back. Keep green, trash red #FF453A, album blue #409CFF, skip orange #FF9F0A, favorite pink #F472B6 (adapt contrast); colors follow actions, not swipe directions. Custom icons and accessible alternative actions.
- Albums: small cover grid, search, create, pins, most-recent default; native platform semantics per #1. Settings: themed category tabs, all-category search, purposeful labels and clearly colored toggle state; avoid redundant captions. Guide, history, achievements are independent pages.
- Duplicates: exact-byte groups, group count and known extra-copy volume; grid with suggested retained asset, unselected extra copies by default, individual/fullscreen inspection and explicit Select extra copies action. Suggest retention using favorites, album memberships and addition date; allow user override. Never auto-mark or auto-trash; confirm selected items into normal global deletion queue. Similar media stay in Series Duel.

## Story exports (all three approved)

Generate 1080 x 1920 image fully on-device with app icon + name once at top, first-person headline, truthful lifetime unique sorted, photos/videos sent to trash and known total trash volume. Never include personal images. No redundant "Created with Swipe My Media" footer on ANY variation. Native sharing/saving; horizontally swipe preview to switch composition and headline. Variants:

1. AMOLED Minimal: black, centered headline "My media library is finally organized!", centered emerald sorted count / label, centered trash volume / label, two centered photo/video counters.
2. Emerald: emerald background, dark statistic panel; center headline "I finally brought order to my media library.", sorted-media count and label, trash-volume count and label. Photo and video counts visible.
3. Clean White: soft light background, centered headline "My digital memories. Finally in order.", centered sorted-media count and label, centered trash-volume count AND label "Sent to trash"; separate photo/video counters.
Use the final app palette, accessible contrast, dynamic locale-safe layout and safe margins. No duplicate brand text or unnecessary wording.

## Remaining approved behavior

- Size catalogs: Top 10, Top 50 and Top 100 largest; ≥1 GB, 100 MB–<1 GB, 10 MB–<100 MB, <10 MB, unknown size. Non-overlapping ranges; known values only for rankings; unknown size sorts last in either direction, never zero; missing creation date goes in Unknown Date and sorts last. Keep queue snapshot/skip/global semantics.
- Include videos, Include screenshots, Include screen recordings: all ON by default, persistent eligibility settings independent of temporary Home scope. Video exclusion also excludes screen recordings; scope selection when excluded offers explicit enablement, never silently changes settings.
- Durable multi-step undo, no arbitrary action-count cap; report unavailable reversals honestly after external changes. Already trashed assets are restored in the system gallery.
- Threshold reminders opt-in OFF; at most one qualifying notification per configured period, may repeat in a subsequent qualifying period; no catch-up bursts after skipped checks or exact-time promises.

Implement every functional/default requirement in Issue #1, not just these visual refinements. Do not copy other product interfaces or reference them in project materials.