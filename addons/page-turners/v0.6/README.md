# Logitech Spotlight v0.6

The working baseline for a **Logitech Spotlight presentation remote** on one Kobo Clara Colour (393), firmware 4.46.23852, KOReader v2026.07.1 with Aleph 1.5.0 and Asterism. **Test the buttons before reading.** This version has fixed mappings and recognizes the input name `SPOTLIGHT` only.

![Illustration of the Kobo and Spotlight with the three button functions](../assets/kobo-spotlight-v0.6.png)

1. With KOReader closed, copy this [spotlight.koplugin](spotlight.koplugin) folder into `.adds/koreader/plugins/` on the Kobo. Back up any previous folder on your computer first. Eject safely.
2. Connect the remote in the regular Kobo Bluetooth settings. Check both arrows in a Kobo book. Start KOReader and wake the remote with a short press.
3. Choose **Tools (suitcase) → More tools → Bluetooth & Spotlight → Input test / Bluetooth status → Test buttons (10 s)**. Press each button once. Wait for the result. In Asterism Preview 5 you can open the KOReader menu by swiping down from the top center and tapping **More → KOReader**.
4. Check the labels below. Close the menus and try a book. To uninstall, remove only the plugin folder with KOReader closed and restore any previous copy.

| Button | Expected test label | Action in an open book |
| --- | --- | --- |
| Large center arrow | Next (106) | Forward one page |
| Lower arrow | Back (105) | Back one page |
| Top pointer | Light (272) | Toggle the frontlight |

The test suppresses plugin actions for ten seconds. The fixed mappings work automatically outside the test. The recorded test showed Back (105) and Next (106) alternating. Both worked in PDF and EPUB. The top button sent 272 in EPUB and the tester confirmed the light changed. This was a single device test. The reader first saw the input 23 seconds after opening a book, during the manual test. Wake the remote and repeat the test if it takes time to appear. Pairing and reconnecting from inside KOReader remain unverified. There was no plugin radio command in the successful run.

## What was preserved

These are the exact three files from the working build. SHA-256 values are for the files inside the folder.

```text
af1389891183460db5b8111480a8962ebd3105a7291346dfdf397ff743a07c95  main.lua
938aa0c71aea0e544272270f7bf7c54179547444cb0edc7b18bb519a4960029f  _meta.lua
5b7483ea58eb5b140177046aa12c6b63dfffcf761c02d7624c6777130564dfca  spotlight_mtk.lua
```

The test setup also had a custom launcher. The [exit guard diff](../reference/exit-guard.patch) records the two changes to [KOReader's v2026.07.1 Kobo launcher](https://github.com/koreader/koreader/blob/v2026.07.1/platform/kobo/koreader.sh) for reproducibility. The marker triggers a device reboot on exit after use of experimental MediaTek management. The passive test and page turns do not need that change. Leave the launcher alone and use stock Kobo for Bluetooth. Avoid the advanced radio commands, including **Forget & re-pair**. Never set the guard flag by itself. When returning to stock after Bluetooth use, choose **Exit → Reboot the device** as a precaution. See [KOReader issue 12739](https://github.com/koreader/koreader/issues/12739).

The graphic is an AI-generated illustration. The private device captures, logs and personal Asterism configuration are excluded. This independent add-on uses the [repository license](../../../LICENSE). See [project credits](../../../CREDITS.md). The MediaTek interface work drew on [onatbas/bluetooth.koplugin](https://github.com/onatbas/bluetooth.koplugin) and the page key mappings on [OGKevin/kobo.koplugin discussion 242](https://github.com/OGKevin/kobo.koplugin/issues/242).
