# Asterism Cache Builder 0.2.0

Portable, unsigned Windows x64 preview for Windows 10/11 with .NET Framework 4.8 and Windows SQLite. The executable does not install the reader extensions. It does not need a Calibre-Web password, administrator privileges or an internet connection.

1. Complete [reader setup](../../docs/SETUP.md) and open Unified library once. Refresh Aleph's remote catalogue and local book list after new imports. Pause Calibre imports during the scan.
2. Connect over USB. Run **Asterism Cache Builder.exe** on the PC. Choose the correct reader and local Calibre folder containing `metadata.db`. A URL is insufficient. The library must match the cached catalogue UUIDs.
3. Use **Preview only**. Resolve mismatches before continuing. Then choose **Build and verify**. The tool stages changes and reads them back. Rerun to confirm **Already current**. Preview after any interruption.
4. Safely eject after all transfers. Restart KOReader to reload the index. Check the first two pages offline, then open a book detail view.

### Where do the pictures come from?

The builder checks Calibre’s `cover.jpg` and compatible local artwork. The grid uses aspect-preserving JPEGs at quality 86 with a maximum 320 px long edge, without enlargement. The tool retains valid thumbnails when the available source is weak. It does not extract page images. A missing usable source can block the update. To override a cover, place your JPEG in `Overrides\<lowercase-UUID>.jpg` next to the executable.

Matching uses identifiers and receipts, or compares whole-file SHA-256 for candidates of the same size and format. A first run can read large books. Later grid browsing uses the prepared index. The tool refuses ambiguous editions, stale timestamps and unexpected source files. Rescan the local index if times disagree.

Files live in `.adds/koreader/cache/asterism/grid10`. The index maps editions to thumbnails. A scoped installation also gets a series table and a fresh-install links table when no legacy ledger is present. Existing personal ledgers stay in place. Treat the entire cache and `%LOCALAPPDATA%\Asterism\Reports` as private.

### Build locally

From the repository root in PowerShell run `.\tools\cache-builder\Source\Test.ps1` and then `.\tools\cache-builder\Source\Build.ps1`. The executable is produced under `tools\cache-builder`. Use `--check` for a command-line preview or `--sync` to apply. Specify `--library` and `--device` explicitly. Exit codes 0, 1 and 2 mean complete, stopped or invalid arguments.
