# Change record

## Unreleased

- The swipe-down **Rotate** button turns counterclockwise first. Return to portrait and tap it again within 10 seconds for clockwise landscape. The button checks elapsed time on demand.
- From landscape Home, **Copy portrait Insights** fills an empty custom Insights page after confirmation. It checks that all widgets fit and preserves existing landscape widgets.

## 2.0.0-review.6 and Spotlight v0.10 · 2026-12-22

Fisicas separated the Center pull-down gesture from side lighting controls in books and Unified library, and added four portrait guides. The optional Logitech Spotlight plugin adds brightness steps, chapter and list jumps, paired buttons and temporary HID++ reporting. The paired Aleph revision, earlier remote plugins, cover loader and cache builder source stay unchanged.

## Optional Bluetooth page turners · 2026-12-21

[Spotlight v0.6](addons/page-turners/v0.6/) preserves the three plugin files tested on a Clara Colour. [Page turners v0.7](addons/page-turners/) adds a two-press setup for other connected Bluetooth remotes. A separate Preview 5 shortcut opens the button test settings from the swipe-down panel. The v0.7 plugin and shortcut have passed simulations only. The Asterism reader and paired Aleph release are unchanged.

## 2.0.0-review.5 · 2026-12-21

Hide Aleph’s book margins and KOReader’s status bars once on first use or upgrade. Later reading preferences persist.

New Calibre-Web downloads keep available artwork beside the book for offline reading. Asterism preserves custom covers and accounts for two-second timestamp precision on FAT storage. The Windows cache builder accepts both revision 10 and revision 11 cover loaders.

## 2.0.0-review.4 · 2026-12-15

Detect two overlapping upper contacts even if the reader assigns different touch slots. Return on the first lift using the same close path as Return to menu. A hold, pinch or active dialog cancels the shortcut. The lower screenshot gesture is unchanged.

## 2.0.0-review.3 · 2026-12-15

Paired with the scrollable legal notices fix. Open Aleph settings, then About and Legal notices. The BookOrbit button displays the address when the reader cannot launch a browser.

## 2.0.0-review.2 · 2026-12-15

Identified Carina in the Home screenshot, clarified media rights and added weather and location credit links in the interface. The Windows package now includes the complete source tree and matching guides. No artwork or book data changed.

## 2.0.0-review.1 · 2026-12-15

First portable review of the Asterism 1.9.0 revision 17 work. Includes 21 Lua files, three portrait tap maps, daily Home and sleep rotation, modular layouts, study tools, unified library, account-specific shelf and series views, gestures and Windows cache builder 0.2.0.

New for this review are a clean installer with verified ownership, a fresh-account initialization path, manual-first CWA refresh and network location defaults, and portable offline tests. Existing personal deployments require a separate migration review.
