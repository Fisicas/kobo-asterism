# Test and package the page turners

Use a clean checkout, Git, Python 3.12 and Lupa 2.8 with LuaJIT 2.1. Run these commands at the repository root. Use a local copy of KOReader v2026.07.1 that has the [paired Aleph prerequisite](../../CONTRIBUTING.md). Keep the Kobo disconnected from the test environment.

```powershell
py -3.12 -X utf8 -B addons/page-turners/tests/run.py --koreader ..\koreader
py -3.12 -X utf8 -B tests/check.py --koreader ..\koreader --aleph ..\aleph.koplugin
py -3.12 -X utf8 -B addons/page-turners/build.py ..\page-turner-downloads
```

Without `--koreader`, the add-on test runner skips the Preview 5 navigation integration. All other add-on checks use mock input, UI and service data. The integration test runs Preview 5's quick panel with its navigation fixture and a simulated dialog rebuild. It does not validate physical taps, radio link behavior, E Ink layout or timing on the device.

The packager checks [v0.6 file hashes](v0.6/), reads a fixed list of files from Git HEAD, creates a new output directory and reads each ZIP back. The installer is manual. The ZIPs contain the Lua sources, install notes, license and notices. They exclude logs, settings, reader patches unrelated to the shortcut, the launcher and all device images.

## Input and power management

- The v0.6 Spotlight test checks the exact input name in sysfs and on each open descriptor. The underlying [KOReader Kobo input scan](https://github.com/koreader/koreader/blob/v2026.07.1/frontend/device/kobo/device.lua#L874-L876) excludes keyboards. A remote can therefore work in stock Kobo while the reader ignores its events. The late input in the successful test explains why checking only at startup is unreliable.
- v0.7 uses a user-selected Linux Bluetooth input (`BUS_BLUETOOTH`, events 0 through 31). It checks the opened name, bus, vendor, product, version and available unique ID, and compares the key capabilities on reattachment. A stable mapping remains local in `spotlight_verified_remote_v07`. Missing or ambiguous identifiers limit use to the tested file descriptor. The identifier is a matching hint, not an authentication mechanism.
- [Supported codes](v0.7/spotlight.koplugin/turner_input.lua) cover selected Linux key and button presses. Release and repeat events are ignored. There is no exclusive grab, global keymap edit, background discovery or radio management in v0.7. An attached reader polls every 200 ms. Missing-device checks back off over 1, 2, 4, 8, 15 and 30 seconds and then wait for activity. Suspend and document close stop polling.
- [Exit guard](reference/exit-guard.patch) is a historical source diff against the [v2026.07.1 Kobo launcher](https://github.com/koreader/koreader/blob/v2026.07.1/platform/kobo/koreader.sh). Its original LF file has SHA-256 `bb33c29c88ed982f2b7a8620ad0d3dbb42973693319be2b1961c70decde7c3b8`. Applying the diff in an isolated LF checkout with Git line-ending conversion off reproduced `aab2d4b398b5f5bb7a8dc33aa9d9a1844d0a16fd4eea81b12a2f3566441dfaaa`. Windows CRLF conversion changes this result. Keep that diff out of the plugin packages and leave the device launcher alone.
- The v0.6 MediaTek D-Bus destination, object paths, service methods and fields were informed by [onatbas/bluetooth.koplugin](https://github.com/onatbas/bluetooth.koplugin/blob/main/main.lua) (reviewed blob `91570782bdaa8687172c670f1170c6a48307afbb`) and [OGKevin's MediaTek adapter](https://github.com/OGKevin/kobo.koplugin/blob/main/src/lib/bluetooth/adapters/mtk_adapter.lua). [Report 242](https://github.com/OGKevin/kobo.koplugin/issues/242) suggested handling up and down. The observed Spotlight page codes were 105 and 106.

## Spotlight v0.10

The tests use the KOReader power and chapter handlers, the paired Aleph browser and the managed Unified library patch. The suite simulates unavailable or delayed native reports, partial setup, single and paired controls, a passive test, reader handoff and suspend. Supply the complete KOReader tree with Aleph to run these checks.

The listener verifies the SPOTLIGHT input name. Its separate HID++ path checks the Linux Bluetooth bus, Logitech vendor ID and B503 or B506 product ID before requesting temporary reporting of long presses. It releases the flags it enabled on normal shutdown. One automatic retry covers missing controls. Further attempts require activity or a new session. No persistent button remapping or motion stream is requested.

Protocol references include [Projecteur event handling](https://github.com/gbin/Projecteur/blob/develop/src/spotlight.cc), [Bluetooth report setup](https://github.com/gbin/Projecteur/blob/develop/src/device-hidpp.cc), [Solaar control names](https://github.com/pwr-Solaar/Solaar/blob/master/lib/logitech_receiver/special_keys.py) and [reporting flags](https://github.com/pwr-Solaar/Solaar/blob/master/lib/logitech_receiver/hidpp20.py).

## Physical acceptance for a new model

Record the reader model, firmware, KOReader and add-on versions. Confirm stock connectivity, test each intended button twice and compare numeric codes. Check single-step movement in both directions, optional light toggle, an open menu, suspend and wake, disconnect, reconnect and removal. Record failures as well as successes. Keep addresses and raw settings or logs private.
