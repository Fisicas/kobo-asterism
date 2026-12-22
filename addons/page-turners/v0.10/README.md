# Spotlight v0.10 for Kobo

[Download the plugin](https://github.com/Fisicas/kobo-asterism/releases/download/v2.0.0-review.6/spotlight-v0.10.zip) · [Install or revert](../#install) · [Button guide](../#spotlight-v010-controls) · [Touch maps](../../../docs/CONTROLS.md)

![Kobo displaying A Journey to the Moon beside the Spotlight's three labeled buttons](../assets/kobo-spotlight-v0.6.png)

*Original v0.6 illustration. The button positions carry over to v0.10. The top button now steps the light on a tap and switches between off and full on a hold.*

The three Lua files in this directory match the version tested on a Clara Colour development device. Verify the ZIP against the release's SHA256SUMS.txt. The installation folder is **spotlight.koplugin**. The reader and shortcut are separate downloads.

| File | SHA-256 |
| --- | --- |
| main.lua | 2029b0b29ad8fd4fabc003844ab6718384ab09209405ff4958a4c4bc27f2ae04 |
| _meta.lua | 73efc2a380ee8f6f95a261df4bedb0e62ffd05776d36e6dae61a627147b8407a |
| spotlight_mtk.lua | 5b7483ea58eb5b140177046aa12c6b63dfffcf761c02d7624c6777130564dfca |

Use the Kobo's built-in Bluetooth settings. The MediaTek management controls require a separate launcher guard and remain experimental. The ZIP leaves the launcher untouched. [Implementation and offline tests](../DEVELOPMENT.md) · [Credits](../../../CREDITS.md)
