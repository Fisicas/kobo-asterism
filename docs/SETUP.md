# Install and recover

The source tree includes changes since Asterism 2.0.0 Preview 6. Keep the exact package or source revision you install for future updates. Test with a spare setup first. Do not point this installer at an earlier private prototype. It deliberately refuses unmanaged files, including matching copies. Keep a known working backup and disconnect safely after all USB writes finish.

| Dependency | Reviewed combination |
| --- | --- |
| Reader | Kobo Clara Colour 393, firmware 4.46.23852 |
| KOReader | [v2026.07.1](https://github.com/koreader/koreader/releases/tag/v2026.07.1), user patches enabled |
| Aleph | 1.5.0 based on [08dae32](https://github.com/lara-2-ko/aleph.koplugin/tree/08dae32bfd9a2ad631d373409ea6b5459fe8cf53), **plus** the two Calibre-Web contributions and the scrollable legal notices fix. The required local pairing is `ccf078b6476762a6cbc07a8815b6a11c080a52ef`. |
| Desktop | Python 3.11+ for the installer, Windows 10/11 x64 for the optional cache builder |

The exact [manifest](../compat/manifest.json) checks 19 prerequisite files including the missing-cover helper. Stock Aleph alone will stop at preview. Do not edit the hashes to work around this.

## First launch

1. Follow the [KOReader instructions for Kobo](https://github.com/koreader/koreader/wiki/Installation-on-Kobo-devices). Confirm KOReader opens normally. Use the Aleph guide from the paired checkout. For a fresh reader the plugin directory is `.adds/koreader/plugins/aleph.koplugin/`, with `main.lua` immediately inside. Use the source export without Git metadata. Do not merge it into an existing installation. Verify Aleph before adding extensions.
2. Extract the Asterism reader package on the PC. Compare its hash with the supplied SHA256SUMS using `Get-FileHash -Algorithm SHA256`. If using a source checkout, use its root. Exit KOReader and connect in USB file transfer mode.
3. Open PowerShell in the extracted directory. Replace `K:\` with the actual Kobo drive. Preview first. No changes are made without `--apply`.

```powershell
py -3.12 -B .\scripts\manage.py install K:\
py -3.12 -B .\scripts\manage.py install K:\ --apply
```

For the optional separate Roman pack, extract the six original PNGs and their credits together. Add `--sky "C:\Path\To\Roman"` to both commands, pointing to the directory containing the PNGs. Expected fresh previews list 26 files without the pack or 32 with it, including the receipt. Never continue after a mismatch.

4. Preview again. Expect zero changes. Safely eject when ready and restart KOReader. Open Aleph and swipe down from the top center. Try **Asterism** and **Return to menu** with Wi-Fi off. [Set up gestures, art and layouts](CUSTOMIZE.md).
5. Optional Calibre-Web setup uses your own read/download account. Configure Aleph with a server root ending in `/opds` and use `/mnt/onboard/CWA` as the download directory. Refresh the catalogue and local index. Open **More → Library** from the pull-down panel once with that account. This initializes a private scope identifier without asking the desktop tool for credentials. [Build covers](../tools/cache-builder/README.md) and check the result offline.

## Update, undo or remove

Upgrading from Preview 6 changes three reader patches and the receipt. From Preview 5, expect four changed reader patches, three replaced diagrams, a new hold diagram and an updated receipt. Keep the same Aleph build. The [optional Spotlight plugin and panel shortcut](../addons/page-turners/#install) have separate installation and removal steps.

- On the first enabled startup after updating, the [clean page defaults](CUSTOMIZE.md#reading-page) apply once. Settings and downloaded cover files remain after removal or downgrade.
- Keep the entire previous reader package. Preview an update from the new package with `install K:\ --previous "C:\Path\To\Previous"`. Inspect the list before adding `--apply`. Only select trusted packages. Downgrade by reversing the two packages if both support the active dependency set.
- To remove, first return Home and sleep wallpaper settings to an image you will keep. From the installed version, use `py -3.12 -B .\scripts\manage.py remove K:\`, then add `--apply` after checking the preview. This removes verified owned files and the receipt. Empty folders may remain. It leaves Aleph, KOReader, personal settings, libraries, account information, progress, screenshots and cache data on the device.
- If the reader cannot start, use USB mode and the same removal procedure from the PC. KOReader’s `.adds/koreader/patches/.patches_disabled` marker can temporarily suspend **all** patches at startup. Record whether that file already existed before changing anything. Restore only your own changes. Inspect any modified-file warning against a trusted backup.
- The installer checks each write and tries to undo caught failures. A power loss, disconnection or killed process can interrupt recovery. Stop and check the backup if the receipt or any owned file is missing. Do not reset the device.

For support, share only versions, the action attempted and a sanitized error. Never upload a device tree.
