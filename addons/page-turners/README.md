# Bluetooth page turners for KOReader on Kobo

![A Journey to the Moon on Kobo beside a Logitech Spotlight with frontlight, next and previous buttons labeled](assets/kobo-spotlight-v0.6.png)

*The original v0.6 artwork identifies the three buttons. Spotlight v0.10 adds brightness steps, chapter jumps and two-button holds.*

**[Download Spotlight v0.10](https://github.com/Fisicas/kobo-asterism/releases/download/v2.0.0-review.6/spotlight-v0.10.zip)** · [Install](#install) · [Button test](#test-the-spotlight) · [Touch maps](../../docs/CONTROLS.md) · [Checksums](https://github.com/Fisicas/kobo-asterism/releases/download/v2.0.0-review.6/SHA256SUMS.txt)

Use the Kobo's Bluetooth menu to connect before opening KOReader. **Choose one plugin.** All versions install to the same folder.

| Download | Best for |
| --- | --- |
| [Spotlight v0.10](https://github.com/Fisicas/kobo-asterism/releases/download/v2.0.0-review.6/spotlight-v0.10.zip) | Logitech Spotlight with taps, holds and two-button shortcuts. Tested on Clara Colour. |
| [Spotlight v0.6](https://github.com/Fisicas/kobo-asterism/releases/download/page-turners-v0.7/spotlight-v0.6.zip) | The original page turns and a single-press frontlight toggle. [Original instructions](v0.6/) |
| [Page turners v0.7](https://github.com/Fisicas/kobo-asterism/releases/download/page-turners-v0.7/page-turners-v0.7.zip) | [Other Bluetooth remotes](#test-another-remote). Map two or three buttons. Simulation-tested preview. |
| [Optional Asterism shortcut](https://github.com/Fisicas/kobo-asterism/releases/download/v2.0.0-review.6/asterism-page-turner-shortcut.zip) | Adds **Page turner** to the swipe-down panel on Preview 5 or 6. Requires one of the plugins above. |

## Spotlight v0.10 controls

### Short press

| Button | Action |
| --- | --- |
| Top pointer | Dim by 10 percentage points per tap. At zero, further taps brighten in steps of 10. A page turn or menu resets the direction toward dimming. |
| Next · center arrow | Advance one page |
| Back · lower arrow | Go back one page |

### Hold one button

Keep the button down until the action fires. Release before repeating. The Spotlight can send its own long-press signal. For ordinary keys that report the full press duration, the threshold is **550 ms or longer**. No precisely timed release is needed.

| Button | In a book | In a library list |
| --- | --- | --- |
| Top | Switch the light off. Hold again from off for 100%. One tap then gives 90%. | Same |
| Next | Next chapter | Last page |
| Back | Start of this chapter. Hold again at the start to reach the preceding chapter. | First page |

Chapter jumps follow KOReader's active table of contents, including any visible subheadings. A book with no entries has no chapter targets. In Downloaded, Recently Added, Unified library or Calibre-Web, jumps keep the current list and filters. Remote jumps stop at the last loaded page. On Aleph Home the arrows navigate widget pages.

### Hold two buttons

Press both together in a book or on the main Aleph board. Keep them down together until the view changes, then release both.

| Pair | Destination |
| --- | --- |
| **Top + Next** | Downloaded library on this device |
| **Next + Back** | Aleph Home, returning to the last Home page in the session |

These two destinations use the paired Aleph and Asterism navigation features. Install the [reader package and its paired plugin](../../docs/SETUP.md) for the full experience. The separate panel shortcut only opens remote settings.

## Install

You need [KOReader for Kobo](https://github.com/koreader/koreader/wiki/Installation-on-Kobo-devices) and a remote that the Kobo can connect to as an input device. Asterism is optional. The tested setup used a **Clara Colour (393), firmware 4.46.23852, KOReader v2026.07.1, Aleph 1.5.0 and Asterism**.

1. Close KOReader and connect the Kobo to your computer by USB. Open the Kobo drive. Show hidden files if you can't see `.adds`.
2. Extract **one** plugin ZIP on the computer. All versions use the same folder name. If you already have `spotlight.koplugin`, move the old folder to a backup on your computer first. Mixing versions can leave old files behind.
3. Copy the extracted `spotlight.koplugin` folder into `.adds/koreader/plugins/`. Check that the file is at `.adds/koreader/plugins/spotlight.koplugin/main.lua`, with only one `spotlight.koplugin` in the path.
4. **Optional for Asterism Preview 5 or 6.** Extract the shortcut ZIP and copy only `2-zzzzzzzz-page-turner.lua` into `.adds/koreader/patches/`. Skip this if your swipe-down panel already has **Bluetooth & Spotlight**.
5. Safely eject and unplug. In the regular Kobo interface, connect the remote under **Bluetooth**. Reuse an existing pairing. Try both directions in a stock book if supported. Launch KOReader and wake the remote with a short press.

The add-on needs no firmware update, launcher replacement or changes to your library. Leave the pairing in place. Use the Kobo's own Bluetooth controls to connect.

## Open settings

**With the shortcut**, swipe down from the top center and tap **Page turner**. If you already have the older **Bluetooth & Spotlight** panel, select **Status** there. Either route takes you to the test controls.

**Without the shortcut**, open KOReader's top menu. In Asterism, swipe down from the top center and tap **More → KOReader**. Tap the **suitcase** icon for **Tools**, then **More tools**.

| Installed version | From More tools |
| --- | --- |
| v0.10 or v0.6 | **Bluetooth & Spotlight → Input test / Bluetooth status → Test buttons (10 s)** |
| v0.7 | **Bluetooth page turners → Test buttons → your remote** |

## Test the Spotlight

Start **Test buttons (10 s)**. Tap Back, Next and Top. In v0.10, run a second test holding each button separately for about one to two seconds. **The test pauses all remote actions. Dismiss the result before trying live controls.**

| Button | Tap code | Native hold in v0.10 |
| --- | --- | --- |
| Lower arrow | Back (105) | Back HOLD |
| Center arrow | Next (106) | Next HOLD |
| Top pointer | Light (272) | Light HOLD |

**HID++** summarizes which long-press controls were set up. A **HOLD** label confirms an actual native event. **Key ms** reports the longest ordinary press in Top, Next, Back order. A dash means no ordinary release was measured. A short synthetic click can coexist with a native hold.

Close the menus. Test Next and Back in a book, then hold Next in a multipage library. If the display stays put, [troubleshoot the input](#if-it-doesnt-work).

## Test another remote

Use **v0.7**. It works with one selected Bluetooth input at a time. A page turner that emits arrows, Page Up/Down, volume keys, media keys or mouse buttons is a candidate. Different remotes can send different numbers.

1. Open a book, choose **Test buttons** and select your remote. Only select a device you intend to use for page turning. Avoid typing during setup.
2. Press the button you want for **Back**. Read its code, then press the same button again. Wait for the prompt to change before each press.
3. Do the same for **Forward**. Assign a third button to **Frontlight** or tap **Skip frontlight**.
4. Check the summary. For example, a two-button page turner might show **Back (104) · Forward (109)**. The two codes must be different and must repeat consistently. Choose **Cancel** if anything looks wrong.
5. Tap **Enable**, close the menus and try both directions. If the Kobo reports no unique interface, enablement lasts only in that book until sleep or disconnect.

An unsupported button shows its number. Duplicate or inconsistent codes require another try. A test step expires after 30 seconds of inactivity. The plugin does not turn pages during setup. Other input handlers can still respond. Avoid assigning a second plugin to the same remote.

## If it doesn't work

| What you see | What to try |
| --- | --- |
| Taps work but holds fail | Wake the remote with a tap and wait a few seconds. Run the hold test again. If you see only brief clicks and no HOLD label, the reader may lack the separate long-press interface. Try the on-screen controls. |
| Saved in Bluetooth, missing in KOReader | Wake the remote and allow about 30 seconds. Retry the test or tap **Refresh**. In the successful run the input first appeared 23 seconds after the book opened. A saved pairing alone cannot deliver button presses. |
| No input after waiting | Reboot to stock Kobo and check the connection there. Keep the pairing. The add-on cannot restore a lost radio link. |
| Input opens but no codes appear | Try a short press. A composite device may offer several entries. Test another interface belonging to that remote. v0.7 needs a Bluetooth input with distinct supported key presses on one interface. Touch-only remotes and USB receivers are outside its scope. |
| Codes appear but pages stay put | Close dialogs and return to a book. For v0.7, complete both presses for each button and tap **Enable**. Check whether your temporary mapping expired. |
| One press turns twice | Check for a built-in handler or another keyboard or remote plugin already handling the same device. Disable the duplicate mapping. |
| Shortcut missing | Use the suitcase menu. Confirm the single plugin folder, restart KOReader and check that external plugins are enabled. The optional shortcut targets Preview 5 and 6. |

**Returning to the regular Kobo interface.** After Bluetooth use on this MediaTek model, choose **KOReader main menu → Exit → Reboot the device** as a precaution. A warm return to Nickel has a [reported crash risk](https://github.com/koreader/koreader/issues/12739). The tested setup had a conditional reboot guard. The downloads leave the launcher untouched. Skip the Spotlight plugins’ experimental scan, power, reset and connect options. v0.10 requests temporary hold reports and attempts to restore the flags it enabled when the session closes. v0.7 contains no radio controls.

## Remove or switch versions

In v0.7, choose **Disable and clear mapping** to clear the saved remote without deleting the Kobo's Bluetooth pairing. Close KOReader. Back up and remove only `.adds/koreader/plugins/spotlight.koplugin` and, if installed, the optional shortcut file. Restore your backup or install a different version. Eject safely and restart KOReader.

## Testing and credits

- **[v0.10](v0.10/)** passed the user’s live controls check on the Clara Colour development setup. A clean installation of all public packages together still needs hardware confirmation.
- **v0.6** passed a physical test of forward and back in PDF and EPUB, plus the frontlight in EPUB. [Baseline files and hashes](v0.6/) · [Frozen tag](https://github.com/Fisicas/kobo-asterism/tree/spotlight-v0.6/addons/page-turners/v0.6)
- **v0.7 and the shortcut** have passed offline simulations only. Other devices, long-term battery impact and reliable sleep recovery remain unverified. The reader checks for missing inputs with bounded retries. Neither button test starts a Bluetooth scan.
- **Privacy.** v0.6 and v0.10 log input status and codes. v0.10 also logs hold diagnostics. v0.7 saves one confirmed mapping locally when a distinct identifier is available. This can include the Bluetooth address. Keep settings, captures and logs private. For a compatibility report, share the model, firmware, KOReader version and button labels with codes.
- [Build and test instructions](DEVELOPMENT.md) · [KOReader input handling](https://github.com/koreader/koreader/blob/v2026.07.1/frontend/device/kobo/device.lua#L874-L876) · [MediaTek interface reference](https://github.com/onatbas/bluetooth.koplugin) · [OGKevin's Kobo plugin](https://github.com/OGKevin/kobo.koplugin) and [key report](https://github.com/OGKevin/kobo.koplugin/issues/242).
- The artwork is an AI-generated illustration. This independent project has no affiliation with Logitech or Kobo. [License](../../LICENSE) · [Credits and notices](../../CREDITS.md) · [Powered by BookOrbit](https://github.com/bookorbit/bookorbit).
