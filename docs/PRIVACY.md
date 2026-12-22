# Data flow and privacy

| Feature | What crosses the network | What stays on disk |
| --- | --- | --- |
| Desktop builder | Nothing. It reads a temporary copy of the matching Calibre database and its journal. | Cover JPEGs, identifiers, series data, lookup files and a private report. |
| CWA refresh | The configured server receives account-authenticated catalogue, series and shelf requests. A successful book download can automatically request its missing thumbnail from that server. | Account-specific snapshots, receipts and a local series projection. Downloaded cover images may remain in the book’s .sdr folder after clearing caches or signing out. Remote shelves are labeled CWA. Personal KOReader collections remain separate. |
| Network location | Off by default for a new installation. Enabling network location contacts ipwho.is, which sees the public IP. Open-Meteo receives approximate coordinates. A VPN can change the city. | A weather cache and a network comparison key. A manually chosen town can be retained as fallback. |
| Manual weather | Open-Meteo receives the town query or weather coordinates. | Saved town, units and cached forecast. |
| Reading and sky | No network required for cached grids, local controls, wallpaper rotation or screenshots. | Progress, screenshots, notes, selected photos, exports and private settings. |
| [Optional page turners](../addons/page-turners/) | The input tests run locally. Use the Kobo Bluetooth settings for pairing. | Spotlight v0.6 and v0.10 log input codes and status locally. v0.10 also logs hold events and requests temporary HID++ button reporting for the connected remote. v0.7 can save one tested mapping with the device name, identifiers (possibly a Bluetooth address) and key capabilities in reader settings. Use **Disable and clear mapping** before removal. Keep logs, settings and screen captures private. |

Use a separate low-privilege account and HTTPS. Aleph credentials can be readable from storage. Never share the settings directory. Existing account preferences are retained. **CWA sync** requests a refresh. **More → Auto CWA** enables refresh attempts after waking or reconnecting. It defaults off in this distribution. Previously enabled shelf downloads are separate. Review followed shelves and other KOReader plugins independently.

The first Unified library visit records a digest of the server root and username in `settings/asterism-scope.txt`. The desktop tool never needs the password. The scope is a consistency check, not anonymization. With a different account, stop on any mismatch. Keep separate backups of account-specific caches and regenerate them from the correct catalogue. Never hand-edit the account digest to force a match.

Before lending or transferring a reader, remove saved accounts through their own controls and check settings, backups, cached artwork, screenshots, reader history, exports and reports. Removing the extensions alone leaves that information intact. For weather choose a manual place to stop IP lookup. Remove the weather widget or use offline mode to avoid automatic weather requests.

Read the [weather data license and provider limits](../CREDITS.md) before using the free services. Tapping a credit can open the corresponding provider or license site. [Open-Meteo](https://open-meteo.com/) supplies forecast and geocoding data. [IPWhois](https://ipwhois.io/) supplies network location. Review provider policies before enabling these services.
