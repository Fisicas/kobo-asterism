"""Create local review packages from tracked bytes only. No upload or install."""
from pathlib import Path
import argparse, hashlib, json, subprocess, zipfile
from manage import ROOT, hash_file, require, read_manifest

def git(*args):
    return subprocess.check_output(["git","-C",str(ROOT),*args])

def archive(path,files):
    with zipfile.ZipFile(path,"x",compression=zipfile.ZIP_DEFLATED) as z:
        for name,contents in sorted(files.items()):
            info=zipfile.ZipInfo(name,(2026,12,15,0,0,0))
            z.writestr(info,contents,compress_type=zipfile.ZIP_DEFLATED)
    with zipfile.ZipFile(path) as z:
        require(z.testzip() is None,"CRC failure")
        require(all(z.read(k)==v for k,v in files.items()),"Readback failure")

def main():
    cli=argparse.ArgumentParser(description=__doc__)
    cli.add_argument("output",type=Path)
    cli.add_argument("--sky",type=Path)
    args=cli.parse_args()
    require(not git("status","--porcelain"),"Commit and review changes before packaging")
    manifest=read_manifest(ROOT)
    names=git("ls-files","-z").decode("utf8").strip("\0").split("\0")
    files={n:(ROOT/n).read_bytes() for n in names}
    for name,digest in manifest["files"].items():
        require(hashlib.sha256(files["reader/"+name]).hexdigest()==digest,"Reader checksum mismatch "+name)
    require(all(Path(name).suffix.lower() not in (".tsv",".key",".db",".sqlite",".exe",".zip",".epub",".pdf",".log") for name in names),"Unexpected tracked data")
    binary=ROOT/"tools/cache-builder/Asterism Cache Builder.exe"
    require(binary.is_file(),"Run the Windows build script first")
    builder={n:v for n,v in files.items() if n.startswith(("tools/cache-builder/","notices/","compat/","assets/brand/","docs/","reader/")) or n in ("LICENSE","CREDITS.md","CONTRIBUTING.md","packs/roman-daily/IMAGE_CREDITS.md","packs/roman-daily/images.json")}
    builder["tools/cache-builder/Asterism Cache Builder.exe"]=binary.read_bytes()
    out=args.output
    out.mkdir(parents=True,exist_ok=False)
    archive(out/("kobo-asterism-"+manifest["version"]+".zip"),files)
    archive(out/("cache-builder-"+manifest["builder"]+"-win-x64.zip"),builder)
    if args.sky:
        art={n:files["packs/roman-daily/"+n] for n in ("images.json","IMAGE_CREDITS.md")}
        for item in json.loads(art["images.json"])["images"]:
            name=item["file"]
            require(Path(name).name==name,"Unexpected photo path")
            data=(args.sky/name).read_bytes()
            require(hashlib.sha256(data).hexdigest()==item["sha256"],"Wrong image "+name)
            art[name]=data
        archive(out/"roman-daily-1072x1448.zip",art)
    (out/"BUILD.json").write_text(json.dumps(dict(source=git("rev-parse","HEAD").decode().strip(),
        aleph=manifest["aleph"],loader=manifest["files"]["patches/2-zzzzz-asterism-covers.lua"],
        builder_executable=hash_file(binary)),indent=2)+"\n",encoding="utf8",newline="\n")
    lines=[hash_file(p)+"  "+p.name+"\n" for p in sorted(out.iterdir())]
    (out/"SHA256SUMS.txt").write_text("".join(lines),encoding="ascii",newline="\n")
    print("Verified",len(lines)-1,"local packages from",len(names),"tracked files")
if __name__=="__main__":
    main()
