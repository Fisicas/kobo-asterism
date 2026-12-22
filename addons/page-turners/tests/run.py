"""Offline add-on checks. Use Python 3.12 and Lupa 2.8 (LuaJIT 2.1)."""
import argparse
from pathlib import Path
import runpy
from lupa.luajit21 import LuaRuntime

tests = Path(__file__).resolve().parent
addon = tests.parent
repo = addon.parents[1]


def shortcut(kr):
    """Run the reader panel and navigation fixture with the extra patch loaded."""
    lua = LuaRuntime()
    g = lua.globals()
    g.testRoot = (repo / "reader/patches").as_posix()
    g.koreaderRoot = kr.resolve().as_posix() + "/"
    g.patch17 = g.testRoot + "/2-zzzzzzz-asterism-cwa.lua"
    g.shortcut = (addon / "patches/2-zzzzzzzz-page-turner.lua").as_posix()
    source = (repo / "tests/navigation.lua").read_text("utf8")
    before = 'edge("south")\nlocal chip=top()'
    assert source.count(before) == source.count("dofile(patch17)") == 1
    source = source.replace("dofile(patch17)", "dofile(patch17)\ndofile(shortcut)")
    source = source.replace(before, """
dialog.reinit = dialog.init
ui.setDirty = noop
local hits = 0
reader.spotlight = {quickAction=function(_, op) assert(op=="status") hits=hits+1 end}
edge("south")
assert(#P.panel.buttons==6 and P.panel[1].ignore=="height" and not P.panel.movable.alpha)
press("Page turner")
drain()
assert(not P.panel and hits==1)
edge("south")
press("Page turner")
L.device.screen_saver_mode=true
drain()
assert(hits==1)
L.device.screen_saver_mode=false
edge("south")
press("More")
drain()
assert(not pcall(press,"Page turner"))
press("Back")
drain()
press("Page turner")
drain()
assert(hits==2 and closing==5 and top()==browser)
ui:show(reader)
edge("south")
press("Page turner")
drain()
assert(hits==3 and closing==6 and top()==reader)
ui:close(reader)
closing=0 -- start the original fixture's independent counter
reader.spotlight=nil
print("PASS Asterism shortcut, single registration, More, Back, suspend and missing plugin")
""" + before)
    lua.execute(source)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--koreader", type=Path, help="KOReader tree with Aleph for shortcut tests")
    args = parser.parse_args()
    if not __debug__:
        raise RuntimeError("Run without optimization")
    for name in ("check.py", "verify.py", "test_bus.py", "test_handoff.py"):
        runpy.run_path(str(tests / name))
    lua = LuaRuntime()
    lua.globals().folder = (addon / "v0.7/spotlight.koplugin").as_posix()
    for path in addon.rglob("*.lua"):
        lua.execute("assert(loadfile(...))", path.as_posix())
    lua.execute((tests / "turners.lua").read_text("utf8"))
    if args.koreader:
        import os, subprocess, sys
        shortcut(args.koreader)
        env = {**os.environ, "KOREADER_TEST_ROOT": str(args.koreader.resolve())}
        for name in ("check", "test_light", "test_handoff", "verify", "test_bus", "test_remote", "test_hid", "test_recovery"):
            path = addon / "v0.10/tests" / (name + ".py")
            subprocess.run([sys.executable, "-X", "utf8", "-B", str(path)], env=env, check=True)
    else:
        print("SKIP shortcut and Spotlight v0.10 tests (supply --koreader)")


if __name__ == "__main__":
    main()
