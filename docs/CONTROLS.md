# Touch controls on Kobo

Open **More → Tap maps** in the Asterism panel for these same four guides offline. Each map is 1072 × 1448 pixels, the size of a Clara Colour in portrait. Tap a map below to enlarge it.

[Single taps](#single-taps) · [Touch and hold](#touch-and-hold) · [Two fingers](#two-fingers) · [Swipes](#one-finger-swipes) · [Spotlight buttons](../addons/page-turners/#spotlight-v010-controls)

The examples use **Center**, reader controls **On**, and **Wide** screenshots. Asterism supplies the panel, edge routing and paired-touch shortcuts. KOReader and Aleph supply the reading gestures. Your existing gesture settings stay in place. Links, selections, dialogs, rotation and right-to-left reading can change what happens.

## Rotate from the swipe-down panel

From upright portrait, tap **Rotate** for 90° counterclockwise. Reopen the panel and tap **Rotate** to return to upright portrait, even after a long reading session.

For 90° clockwise, tap **Rotate** again within 10 seconds of returning from counterclockwise landscape. After 10 seconds, the next tap goes counterclockwise again. Returning from clockwise landscape resets the sequence immediately. The screen stays put until you tap.

This sequence applies only to the swipe-down button. Aleph's widget and two-finger rotation shortcut keep their own behavior. [Keep Insights in landscape](CUSTOMIZE.md#keep-insights-in-landscape).

## Single taps

**Touch once and lift promptly.** In the default reader timing, lift before the half-second hold begins. For example, tap near the top center for KOReader's menu. Pull down from the same spot for Asterism.

[<img src="../reader/data/asterism-maps-r17/02%20-%20Reader%20taps.png" width="410" alt="Single taps. The upper band opens the menu, the bottom opens settings, and the left quarter goes back.">](../reader/data/asterism-maps-r17/02%20-%20Reader%20taps.png)

| Where in a book | Action in the example profile |
| --- | --- |
| Left quarter of the reading area | Previous page |
| Remaining three quarters | Next page |
| Top eighth, extending to the top fifth across the middle half | KOReader menu |
| Bottom eighth, extending to the bottom fifth across the middle half | Reading settings |
| Upper left corner | Toggle Page Flip |
| Upper right corner | Toggle bookmark |
| Lower left corner | Toggle frontlight |

The corner targets take priority over bands in this example. Each measures one eighth of the width and height. If using double taps, configure those separately in KOReader. Two quick taps with one finger are a different gesture from two fingers touching together.

## Touch and hold

**Rest one finger on a corner without sliding.** KOReader v2026.07.1 recognizes a hold after **500 ms by default**. The delay is adjustable. Lift before repeating.

[<img src="../reader/data/asterism-maps-r17/04%20-%20Touch%20and%20hold.png" width="410" alt="Optional holds in the two top corners. Left opens Aleph and right opens Calibre-Web.">](../reader/data/asterism-maps-r17/04%20-%20Touch%20and%20hold.png)

To reproduce this profile, open a book, open KOReader's **Taps and gestures** settings and find the gesture manager's corner holds. Choose the reading context. Note any existing actions before changing them.

| Assign this hold | Choose this action | Portrait target |
| --- | --- | --- |
| Top left | **Aleph: open** | x 0–133, y 0–180 |
| Top right | **Aleph: Calibre-Web library** | x 938–1071, y 0–180 |

The second shortcut needs a configured Calibre-Web library. Holding on text can select a word or open a dictionary. To close the current book and return Home, use the two-finger tap below.

## Two fingers

**Touch both sides of the same band together.** A slight stagger is fine if both contacts overlap while still in the tap state. Each half is 536 pixels wide. The rings mark examples. The whole shaded halves work.

[<img src="../reader/data/asterism-maps-r17/01%20-%20Two%20thumbs.png" width="410" alt="Upper quarter returns Home on lift. Lower third captures on contact. Start a pinch in the middle.">](../reader/data/asterism-maps-r17/01%20-%20Two%20thumbs.png)

| Start zone | When it fires | Result |
| --- | --- | --- |
| Top quarter, y 0–361 | First lift after a brief, steady pair | Return to the last Aleph Home page from a book or the main Library. The book closes normally. |
| Bottom third, y 966–1447 | As soon as both fingers touch | One screenshot in the storage root's **Screenshots** folder. Lift both before repeating. |
| Middle band, y 362–965 | As you move | Space for a two-finger swipe, pinch or spread without either paired shortcut. |

In the example reader profile, swipe two fingers left for bookmarks or right for contents. Up brightens and down dims. Enabling **Study → Previous gesture** gives a two-finger upward swipe starting 30–63% down the screen to the previous document instead. For PDF fit changes, enter Page Flip and pinch or spread horizontally in the middle.

On the Aleph board, two fingers together in the **same lower-left corner** can toggle Night mode. A diagonal two-finger swipe down and right can rotate the display. Both are optional. To avoid a screenshot, start the swipe in the middle band.

## One-finger swipes

**Start in the intended strip and move in one direction.** The start point chooses the control. These zones use the Center profile on Home, Library, Unified library and in a book.

[<img src="../reader/data/asterism-maps-r17/03%20-%20Swipes.png" width="410" alt="Top center opens Asterism, left edge adjusts brightness, right edge adjusts warmth. Swipe across for pages.">](../reader/data/asterism-maps-r17/03%20-%20Swipes.png)

| Start zone | Motion | Action |
| --- | --- | --- |
| Top eighth, middle 60% · x 215–857, y 0–180 | Down | Open Asterism. A slow pull needs 4.5% of the screen height, or 66 pixels here. |
| Open panel header | Up | Dismiss the panel |
| Left 20% · x 0–214 | Up or down | Brighter or dimmer |
| Right 20% · x 858–1071 | Up or down | Warmer or cooler, if supported |
| Reading area or book grid | Left or right | Next or previous page in the example layout |
| Bottom center in a book | Up | Aleph Page Browser when enabled |
| Reading area | Short diagonal | Full refresh if assigned in KOReader |

Coordinates start at zero in the upper left. On rotation, the gesture code uses the displayed width and height. The optional Right profile keeps its narrower pull-down area. Off disables the panel gesture. [Customize Asterism](CUSTOMIZE.md) · [Remote setup and troubleshooting](../addons/page-turners/)
