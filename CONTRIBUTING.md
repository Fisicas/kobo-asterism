# Build and test offline

Use a disposable checkout, an unpacked KOReader Kobo v2026.07.1 tree, and the exact combined Aleph commit in [compat/manifest.json](compat/manifest.json). Keep the KOReader source tree's plugin directory populated with its Aleph plugin for navigation tests. The separate `--aleph` directory supplies the paired prerequisite files. Use Python 3.12 with Lupa 2.8 and its LuaJIT 2.1 runtime. Windows desktop tests require .NET Framework 4.8 and Windows SQLite.

```powershell
py -3.12 -B tests/check.py --koreader ..\koreader --aleph ..\aleph.koplugin
.\tools\cache-builder\Source\Test.ps1
.\tools\cache-builder\Source\Build.ps1
```

Add `--sky ..\roman-daily` to check the optional image pack. Tests operate on generated readers. No USB drive, credentials, personal EPUBs, database or live network is required. With the builder compiled, run `py -3.12 -B scripts/package.py ..\output` from a clean Git checkout. The output directory must be new. Pass `--sky` separately to include the verified pack. Never pack a device tree.

The [page-turner test and build commands](addons/page-turners/DEVELOPMENT.md) use the same KOReader tree. Generate the four reference diagrams with Python 3.12, Pillow 12.3.0 and Segoe UI on Windows using python scripts/render_maps.py. The diagram labels follow the menu order. Existing image filenames remain stable for incoming links.

## Architecture

- KOReader loads numbered Lua patches in order. `2-asterism.lua` establishes shared preferences and module gates. Helper files without a numeric prefix are loaded on demand. Runtime code is maintained directly in `reader/patches`.
- `2-zzzzz-asterism-covers.lua` connects Aleph’s rendering path to grid10. `index.tsv` rows contain UUID, source image alias, local lookup key and JPEG byte count, separated by tabs. The key is derived from the device path, modification timestamp and file size. It locates a previously matched edition, never proves its identity. A failed grid decode can fall back to full-size art or title text.
- The C# builder verifies source files and database identities separately. `links.tsv` starts with the account scope and stores UUID, size, head/tail fingerprint, artwork alias and local filename. `series.tsv` has a versioned scope header and records UUID, key, numeric position and series name. Keep each format compatible or introduce a new schema.
- The series loader respects local metadata. The CWA module projects cached remote shelves and series into Aleph views. The unified library combines local matches, download receipts and the OPDS catalogue. A failed refresh should retain the last good snapshot.
- The sky module checks the civil day at redraw and sleep. No extra alarm is necessary. The navigation test replays touch events on both input protocols in four orientations.

For a first change, edit a layout in `asterism-layouts.lua`, then review the resulting diff. Update only the affected digest in `compat/manifest.json` after inspection. Use `Get-FileHash -Algorithm SHA256` and lowercase hex. A cover loader change also requires updating the builder fingerprint and testing both together. Never regenerate the entire compatibility list to silence a failure. Use LF for source. Regenerate the vector and raster brand material with `scripts/brand.ps1` in PowerShell 7 on Windows using Georgia and Segoe UI.

Keep commits focused. Use synthetic fixtures for tests. Never submit database copies, reader settings, real reports, device backups or credentials. Reproduce problems privately before sharing minimal examples.
