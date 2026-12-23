"""Offline tests. Run from a source checkout. Point --koreader at the extracted KOReader tree."""
from pathlib import Path as P
import tempfile, shutil, json, sys, argparse, hashlib, re, os
from unittest.mock import patch
root=P(__file__).resolve().parents[1]
sys.path.insert(0,str(root/"scripts"))
import manage as m

def test_device(kr,aleph,sky):
    with tempfile.TemporaryDirectory() as temp:
        tmp=P(temp)
        d=tmp/'reader'
        ko=d/'.adds/koreader'
        def put(p,b):
            p.parent.mkdir(parents=True,exist_ok=True)
            p.write_bytes(b)
        def reject(fn):
            try:fn()
            except (ValueError,OSError):return
            raise AssertionError('Unsafe change accepted')
        version=d/'.kobo/version'
        put(version,b'fake,reader,4.46.23852,x,y,393')
        put(ko/'git-rev',(kr/'git-rev').read_bytes())
        for n in m.read_manifest(root)['requires']:
            src=aleph/P(n).name if n.startswith('plugins/') else kr/n
            put(ko/n,src.read_bytes())
        for n in ('CWA/demo.pdf','Screenshots/demo.png','.adds/koreader/settings/aleph_index.lua',
                  '.adds/koreader/cache/asterism/grid10/index.tsv','.adds/koreader/patches/another.lua'):
            put(d/n,b'preserve')
        def snapshot():return {p.relative_to(d):m.hash_file(p) for p in d.rglob('*') if p.is_file()}
        initial=snapshot()
        op=lambda:m.plan(d,'install',sky=sky)
        changes=op()
        assert initial==snapshot() and len(changes)==(32 if sky else 26)
        file=ko/'plugins/aleph.koplugin/aleph_missing_covers.lua'
        original=file.read_bytes()
        file.unlink()
        reject(op)
        put(file,original)
        put(version,b'fake,reader,4.46.23852,x,y,999')
        reject(op)
        put(version,b'fake,reader,4.46.23852,x,y,393')
        stock=ko/'plugins/aleph.koplugin/aleph_cweb.lua'
        saved=stock.read_bytes()
        put(stock,b'incompatible stock file')
        reject(op)
        put(stock,saved)
        disabled=ko/'patches/.patches_disabled'
        put(disabled,b'')
        reject(op)
        disabled.unlink()
        first=changes[0][0]
        put(first,b'unmanaged')
        reject(op)
        first.unlink()
        write=m.replace
        def broken(path,data):
            if path==changes[4][0]:raise OSError('injected')
            write(path,data)
        with patch.object(m,'replace',broken):
            reject(lambda:m.apply(op()))
        assert initial==snapshot()
        m.apply(op())
        assert not op()
        installed=snapshot()
        saved=first.read_bytes()
        put(first,b'modified')
        reject(op)
        reject(lambda:m.plan(d,'remove'))
        put(first,saved)
        other=tmp/'next'
        for sub in ('reader','compat','packs'):shutil.copytree(root/sub,other/sub)
        meta=m.read_manifest(other)
        p=other/'reader/patches/2-asterism.lua'
        put(p,p.read_bytes()+b'\n-- simulated upgrade\n')
        meta['files']['patches/2-asterism.lua']=m.hash_file(p)
        (other/'compat/manifest.json').write_text(json.dumps(meta))
        reject(lambda:m.plan(d,'install',source=other))
        m.apply(m.plan(d,'install',source=other,previous=root))
        assert snapshot()!=installed
        m.apply(m.plan(d,'install',previous=other))
        assert snapshot()==installed
        m.apply(m.plan(d,'remove'))
        assert snapshot()==initial and not m.plan(d,'remove')
        print("PASS clean install, no-op, missing helper, wrong model, conflict, rollback, upgrade, downgrade, uninstall, user data",bool(sky))

def main():
    parser=argparse.ArgumentParser()
    parser.add_argument('--koreader',type=P,required=True)
    parser.add_argument('--aleph',type=P,required=True)
    parser.add_argument('--sky',type=P)
    args=parser.parse_args()
    if not __debug__:raise RuntimeError('Run without optimization')
    from lupa.luajit21 import LuaRuntime
    kr=args.koreader.resolve()
    import subprocess
    subprocess.run([sys.executable, "-X", "utf8", "-B", str(root/"tests/touch.py")],
                   env={**os.environ, "KOREADER_TEST_ROOT": str(kr)}, check=True)
    r=root/'reader/patches'
    l=LuaRuntime()
    for p in r.glob('*.lua'):l.execute('assert(loadfile(...))',p.as_posix())
    print('PASS Lua syntax',len(list(r.glob('*.lua'))))
    for name in ('weather','navigation','insights','reader','clean_page','retention'):
        lua=LuaRuntime()
        g=lua.globals()
        g.testRoot=r.as_posix()
        g.koreaderRoot=kr.as_posix()+'/'
        g.weatherFile=(r/'asterism-weather.lua').as_posix()
        g.patch17=(r/'2-zzzzzzz-asterism-cwa.lua').as_posix()
        lua.execute((root/'tests'/(name+'.lua')).read_text('utf8'))
    loader=m.hash_file(r/'2-zzzzz-asterism-covers.lua')
    assert loader in (root/'tools/cache-builder/Source/Match.cs').read_text('utf8')
    test_device(kr,args.aleph,None)
    if args.sky:test_device(kr,args.aleph,args.sky)
if __name__=='__main__':main()
