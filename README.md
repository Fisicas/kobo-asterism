# Asterism for Kobo

![Asterism for Kobo with the Expanse reading order and a second Home page under a Roman sky](assets/brand/hero.png)

*Home background — [Carina Nebula Complex, NASA, STScI and Caltech/IPAC](packs/roman-daily/IMAGE_CREDITS.md).*

**[Download Asterism for Kobo 2.0.0 Preview 6](https://github.com/Fisicas/kobo-asterism/releases/tag/v2.0.0-review.6)**

Start with the reader ZIP and the [paired Aleph plugin](https://github.com/Fisicas/aleph.koplugin/tree/ccf078b6476762a6cbc07a8815b6a11c080a52ef) from the release. The Windows cache builder and the Roman image pack are optional.

**New in the source tree since Preview 6.** The swipe-down panel [rotates counterclockwise first](docs/CONTROLS.md#rotate-from-the-swipe-down-panel). If your second Home page disappears in landscape, you can [copy your portrait Insights widgets](docs/CUSTOMIZE.md#keep-insights-in-landscape) to the empty page.

[Check compatibility](docs/SETUP.md) · [Prepare covers](tools/cache-builder/README.md) · [Customize](docs/CUSTOMIZE.md) · [Build and test](CONTRIBUTING.md)

**[Touch maps](docs/CONTROLS.md)** · [Single taps](docs/CONTROLS.md#single-taps) · [Touch and hold](docs/CONTROLS.md#touch-and-hold) · [Two fingers](docs/CONTROLS.md#two-fingers) · [Swipes](docs/CONTROLS.md#one-finger-swipes)

Asterism extends [KOReader](https://github.com/koreader/koreader) and [Aleph](https://github.com/lara-2-ko/aleph.koplugin) on Kobo. Browse a shelf of large PDFs offline, jump back to a reference without losing your page, then put the reader to sleep under the same sky you saw on Home.

This preview targets **Kobo Clara Colour (393), firmware 4.46.23852 and KOReader v2026.07.1**. We tested the reading features on a Clara Colour development setup. The packaged preview passed installation and rollback simulations. A clean install of these exact packages on hardware is still pending.

## Turn pages with a presentation remote

[![Kobo displaying A Journey to the Moon beside a Logitech Spotlight with Frontlight, Next page and Previous page marked](addons/page-turners/assets/kobo-spotlight-v0.6.png)](addons/page-turners/)

*The original Spotlight v0.6 illustration shows the button layout. In v0.10, tap the top button for 10-point brightness steps or hold it for off or full brightness.*

**[Download Spotlight v0.10](https://github.com/Fisicas/kobo-asterism/releases/download/v2.0.0-review.6/spotlight-v0.10.zip)** · [Install and test](addons/page-turners/#install) · [All button combinations](addons/page-turners/#spotlight-v010-controls)

Tap the center arrow to advance or the lower arrow to go back. Hold either arrow to jump between chapters or to the end or beginning of a list. Hold **Top + Next** for downloaded books or **Next + Back** for Aleph Home.

Connect in stock Kobo first. Install one page turner at a time. [Other Bluetooth remotes](addons/page-turners/#test-another-remote) can use the separate v0.7 preview.

## Find the right gesture

Open **More → Tap maps** on the reader or select a guide below. A quick tap at the top opens KOReader. A downward swipe from the top center opens Asterism.

<p align="center">
  <a href="docs/CONTROLS.md#single-taps"><img src="reader/data/asterism-maps-r17/02%20-%20Reader%20taps.png" width="23%" alt="Single taps"></a>
  <a href="docs/CONTROLS.md#touch-and-hold"><img src="reader/data/asterism-maps-r17/04%20-%20Touch%20and%20hold.png" width="23%" alt="Touch and hold"></a>
  <a href="docs/CONTROLS.md#two-fingers"><img src="reader/data/asterism-maps-r17/01%20-%20Two%20thumbs.png" width="23%" alt="Two fingers"></a>
  <a href="docs/CONTROLS.md#one-finger-swipes"><img src="reader/data/asterism-maps-r17/03%20-%20Swipes.png" width="23%" alt="One-finger swipes"></a>
</p>

## Read without status text

On first use, including an upgrade, Asterism hides Aleph’s reading statistics and KOReader’s status bars. Your later choices persist. [Restore indicators or customize the page](docs/CUSTOMIZE.md#reading-page).

## Browse covers without opening the textbook

Connect over USB and run the Windows cache builder once. It matches editions against your own Calibre library and prepares small JPEGs for the grid. The reader loads a local index and reuses cover paths. A PDF and its workbook can keep their distinct covers even if their titles are nearly identical.

For new Calibre-Web downloads in the Kobo’s CWA folder, Asterism saves available catalog artwork beside the book in its `.sdr` folder. It preserves existing custom covers. If the image is missing from the cache, Asterism asks Aleph for it while connected. Give the cover time to appear before going offline. Books without catalog artwork can still display a title tile.

The compact grid uses images up to 320 pixels on their longest edge. Full artwork stays available for detail views. When a cached image fails, the reader tries another local image or displays a title. It avoids opening the book to draw the tile. A repeat build checks for changes and can repair a damaged thumbnail.

<p align="center">
  <img src="assets/gallery/expanse.png" width="31%" alt="The Expanse with novellas in fractional reading order">
  <img src="assets/gallery/spice-and-wolf.png" width="31%" alt="Eight illustrated Spice and Wolf volumes">
  <img src="assets/gallery/physics.png" width="31%" alt="All three volumes of Understanding Physics">
</p>

*Earlier device captures show Aleph’s series views with Asterism installed. Every visible book has artwork. These screens illustrate appearance only. No universal latency or battery improvement is claimed.*

## One sky on Home and sleep

The optional [Roman collection](packs/roman-daily/IMAGE_CREDITS.md) pairs six portrait images with captions. Asterism checks the local date when the screen is already active. The default day changes at 06:00. A sleeping reader can wait until its next refresh. Use your own pictures or keep the existing wallpaper.

## Read, compare and return

| When you want to… | Try this |
| --- | --- |
| Switch textbooks | Pin a local reference and use the recent-book strip in the pull-down panel. |
| Examine an equation | Preview a scientific PDF preset and save a local clip. |
| Return Home | Swipe down and tap **Return to menu**, or tap opposite sides of the top quarter together. |
| Capture a page | Touch both halves of the lower third together. The panel also has a screenshot button. |
| Browse Calibre-Web | Compare the remote catalogue and local files. Refresh series and labeled shelves without overwriting personal collections. |
| Simplify Home | Keep Current or preview Minimal, Library and Study. [See a second Home page](assets/gallery/insights.png). |

The Windows tool needs a matching local Calibre database. The paired Aleph fork adds a separate, optional network command for missing Calibre-Web thumbnails. See [data flow and privacy](docs/PRIVACY.md) before enabling network features.

## Credits

Independent project. Aleph and KOReader supply the reader, underlying catalogue, layouts and many screens shown here. [Powered by BookOrbit](https://github.com/bookorbit/bookorbit). This is a modified version of BookOrbit and is not an official BookOrbit release. Modified 2026-12-22. See [licensing and image credits](CREDITS.md), [changes](CHANGELOG.md) and [known limitations](NEXT.md).
