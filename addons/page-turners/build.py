"""Package only the optional page-turner sources. No USB, install or upload."""
import argparse
from hashlib import sha256
from pathlib import Path
import subprocess
from zipfile import ZIP_DEFLATED, ZipFile, ZipInfo

ROOT = Path(__file__).resolve().parents[2]
BASE = "addons/page-turners/"
FOLDER = "spotlight.koplugin/"
SHORTCUT = "2-zzzzzzzz-page-turner.lua"
TAG = "v2.0.0-review.6"
LINK = f"https://github.com/Fisicas/kobo-asterism/tree/{TAG}/{BASE}"
FROZEN = {
    "main.lua": "af1389891183460db5b8111480a8962ebd3105a7291346dfdf397ff743a07c95",
    "_meta.lua": "938aa0c71aea0e544272270f7bf7c54179547444cb0edc7b18bb519a4960029f",
    "spotlight_mtk.lua": "5b7483ea58eb5b140177046aa12c6b63dfffcf761c02d7624c6777130564dfca",
}
VERIFIED = {
    "_meta.lua": "73efc2a380ee8f6f95a261df4bedb0e62ffd05776d36e6dae61a627147b8407a",
    "main.lua": "2029b0b29ad8fd4fabc003844ab6718384ab09209405ff4958a4c4bc27f2ae04",
    "spotlight_mtk.lua": "5b7483ea58eb5b140177046aa12c6b63dfffcf761c02d7624c6777130564dfca",
}
NOTICES = ("LICENSE", "notices/NOTICE", "notices/ADDITIONAL_TERMS.md",
           "notices/MODIFICATIONS.md", "notices/THIRD_PARTY_NOTICES.md",
           "notices/ZENOS_NOTICE.md", "notices/LICENSE-GPL-3.0.md")


def git(*args):
    return subprocess.check_output(["git", "-C", str(ROOT), *args])


def read(name):
    return git("show", "HEAD:" + name)


def payload(version, names):
    return {FOLDER + name: read(BASE + version + "/" + FOLDER + name) for name in names}


def package(out, name, files, guide):
    path = out / (name + ".zip")
    text = (guide + "\n\nFull instructions and source\n" + LINK +
            "\n\nIndependent Asterism add-on. AGPL-3.0-only. See LICENSE and notices/.\n"
            "Powered by BookOrbit (https://github.com/bookorbit/bookorbit).\n")
    files = {**files, "INSTALL.txt": text.encode(), **{n: read(n) for n in NOTICES}}
    with ZipFile(path, "x") as z:
        for filename, data in sorted(files.items()):
            info = ZipInfo(filename, (2026, 12, 21, 0, 0, 0))
            info.create_system = 3
            info.external_attr = 0o100644 << 16
            z.writestr(info, data, compress_type=ZIP_DEFLATED, compresslevel=9)
    with ZipFile(path) as z:
        if z.testzip() or z.namelist() != sorted(files) or any(z.read(n) != v for n, v in files.items()):
            raise RuntimeError("ZIP verification failed for " + name)
    return sha256(path.read_bytes()).hexdigest() + "  " + path.name + "\n"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path)
    out = parser.parse_args().output
    if git("status", "--porcelain"):
        raise RuntimeError("Use a clean checkout")
    baseline = payload("v0.6", FROZEN)
    for n, expected in FROZEN.items():
        if sha256(baseline[FOLDER + n]).hexdigest() != expected:
            raise RuntimeError("Hardware-tested file changed: " + n)
    spotlight = payload("v0.10", VERIFIED)
    for n, expected in VERIFIED.items():
        if sha256(spotlight[FOLDER + n]).hexdigest() != expected:
            raise RuntimeError("Verified v0.10 file changed: " + n)
    preview = payload("v0.7", ["main.lua", "_meta.lua", "turner_input.lua"])
    shortcut = {SHORTCUT: read(BASE + "patches/" + SHORTCUT)}
    out.mkdir(parents=True, exist_ok=False)
    common = (
        "Close KOReader. Back up any old spotlight.koplugin folder to your computer.\n"
        "Copy only the new spotlight.koplugin folder into .adds/koreader/plugins/.\n"
        "Install one version at a time. Safely eject, connect in stock Kobo, then launch KOReader.\n"
        "Test before reading. Open Tools (suitcase) > More tools > "
    )
    lines = [
        package(out, "spotlight-v0.10", spotlight,
                "Spotlight v0.10 for Kobo Clara Colour\n\n" + common +
                "Bluetooth & Spotlight\n> Input test / Bluetooth status > Test buttons (10 s).\n"
                "Actions are paused during the test. Dismiss the result before trying live controls.\n"
                "Tap the arrows for pages. Hold for chapters or first/last page in a list.\n"
                "Tap Top for brightness steps. Hold Top for off/full.\n"
                "With Aleph and Asterism, hold Top + Next for downloaded books or Next + Back for Home.\n"
                "Use stock Bluetooth and skip experimental radio controls.\n"
                "When returning to stock after Bluetooth use, choose Exit > Reboot the device."),
        package(out, "spotlight-v0.6", baseline,
                "Spotlight v0.6 for Kobo Clara Colour\n\n" + common +
                "Bluetooth & Spotlight\n> Input test / Bluetooth status > Test buttons (10 s).\n"
                "Check Back (105), Next (106) and Light (272). Skip experimental radio controls.\n"
                "When returning to stock after Bluetooth use, choose Exit > Reboot the device."),
        package(out, "page-turners-v0.7", preview,
                "Bluetooth page turners v0.7 preview. Simulation-tested only.\n\n" + common +
                "Bluetooth page turners\n> Test buttons in an open book. Select your remote only.\n"
                "Press Back twice, then Forward twice. Follow the prompts for Frontlight or skip it.\n"
                "Check the numbers and tap Enable. Disable and clear mapping before uninstalling.\n"
                "When returning to stock after Bluetooth use, choose Exit > Reboot the device."),
        package(out, "asterism-page-turner-shortcut", shortcut,
                "Optional Asterism Preview 5 or 6 shortcut. Simulation-tested only.\n\n"
                "Install one version of the page turner plugin first. Close KOReader.\n"
                f"Copy only {SHORTCUT} into .adds/koreader/patches/.\n"
                "Eject and restart KOReader. Swipe down from the top center and tap Page turner.\n"
                "To remove the shortcut, close KOReader and remove just this patch file."),
    ]
    (out / "SHA256SUMS.txt").write_text("".join(lines), "utf8", newline="\n")
    print("".join(lines), end="")


if __name__ == "__main__":
    main()
