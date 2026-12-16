"""Manage only a reviewed Asterism file set. Python 3.11+. No network or device discovery."""
import argparse, hashlib, json, os, shutil, tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
RECEIPT = "data/asterism-installed.json"

def require(ok, reason):
    if not ok:
        raise ValueError(reason)

def hash_file(path):
    with path.open("rb") as fp:
        return hashlib.file_digest(fp, "sha256").hexdigest()

def checked(root, name):
    path = root
    for part in name.split("/"):
        require(part not in ("", ".", "..") and not set(part).intersection("\\:"), "Unsafe path")
        path = path / part
        require(not path.is_symlink() and not (path.exists() and
                getattr(path.stat(), "st_file_attributes", 0) & 1024), "Linked path refused")
    return path

def read_manifest(root):
    return json.loads((root / "compat/manifest.json").read_text("utf8"))

def replace(path, data):
    if data is None:
        path.unlink()
        return
    path.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile(dir=path.parent, delete=False) as f:
        temp = Path(f.name)
        try:
            f.write(data)
            f.flush()
            os.fsync(f.fileno())
        except Exception:
            f.close()
            temp.unlink(missing_ok=True)
            raise
    try:
        os.replace(temp, path)
    finally:
        temp.unlink(missing_ok=True)

def plan(root, action, source=ROOT, previous=None, sky=None):
    root = root.absolute()
    ko = checked(root, ".adds/koreader")
    m = read_manifest(source)
    v = checked(root, ".kobo/version").read_text("utf8").strip().split(",")
    require(len(v)>=6 and v[2]==m["firmware"] and v[-1][-3:]==m["device"], "Unsupported Kobo model or firmware")
    require(ko.is_dir(), "Missing KOReader")
    if action=="install":
        require(not checked(ko,"patches/.patches_disabled").exists(),"KOReader user patches are disabled")
        require(checked(ko,"git-rev").read_text("utf8").strip()==m["koreader"],"Wrong KOReader revision")
        for name, digest in m["requires"].items():
            p = checked(ko, name)
            require(p.is_file() and hash_file(p)==digest, "Missing or incompatible prerequisite "+name)
    tracked = dict(m["files"])
    files = {}
    for name, digest in tracked.items():
        require(name.startswith(("patches/","data/asterism-maps-")), "Unexpected payload")
        p = checked(source/"reader",name)
        require(hash_file(p)==digest, "Altered payload "+name)
        files[name] = p
    marker = checked(ko, RECEIPT)
    owned = {}
    if marker.exists():
        receipt = json.loads(marker.read_text("utf8"))
        prior = read_manifest(previous) if previous else m
        require(receipt["files"]==prior["files"], "Use the installed package or specify its trusted --previous directory")
        owned = dict(prior["files"])
        for name in owned:
            require(name.startswith(("patches/","data/asterism-maps-")), "Invalid previous payload")
    art = {}
    info = json.loads((source/"packs/roman-daily/images.json").read_text("utf8"))
    skyhash = {"roman-daily/"+i["file"]:i["sha256"] for i in info["images"]}
    if marker.exists() and receipt.get("sky"):
        require(receipt["sky"]==skyhash, "Unknown sky pack")
        owned.update(skyhash)
        art = skyhash
    if action=="install" and sky:
        for name,digest in skyhash.items():
            p=checked(sky,name.split("/",1)[1])
            require(hash_file(p)==digest,"Incorrect photo "+name)
            files[name]=p
        art=skyhash
    for name, digest in owned.items():
        p = checked(ko,name)
        require(p.is_file() and hash_file(p)==digest, "Owned file changed or missing. Inspect "+name)
    desired = {**tracked,**art} if action=="install" else {}
    changes=[]
    for name in sorted(set(owned)|set(desired),key=lambda s:(s.startswith("patches/2-"),s)):
        p=checked(ko,name)
        require(name in owned or not p.exists(),"Unmanaged file. Inspect "+name)
        require(not (name.startswith("patches/2-") and (p.with_suffix(".disabled").exists() or p.with_suffix(".lua.disabled").exists())), "Disabled patch "+name)
        if desired.get(name)==owned.get(name):
            continue
        before=p.read_bytes() if p.exists() else None
        after=files[name].read_bytes() if name in desired else None
        if after is not None:
            require(hashlib.sha256(after).hexdigest()==desired[name],"Payload changed")
        changes.append((p,before,after))
    old=marker.read_bytes() if marker.is_file() else None
    new=json.dumps({"files":tracked,"sky":art,"version":m["version"]},sort_keys=True).encode() if desired else None
    if new!=old:
        changes.append((marker,old,new))
    require(action=="remove" or not changes or shutil.disk_usage(root).free>sum(len(x or b"")+32768 for _,_,x in changes)+16*1024**2, "Not enough free space")
    return changes

def apply(changes):
    done=[]
    try:
        for path,before,after in changes:
            require((path.read_bytes() if path.exists() else None)==before,"File changed during preview")
            replace(path,after)
            done.append((path,before))
            require((path.read_bytes() if path.exists() else None)==after,"Readback failed")
    except Exception as error:
        failed=[]
        for path,data in reversed(done):
            try:
                replace(path,data)
                require((path.read_bytes() if path.exists() else None)==data,"Rollback mismatch")
            except Exception:
                failed.append(path.name)
        if failed:
            raise RuntimeError("Rollback incomplete. Inspect "+repr(failed)) from error
        raise

if __name__=="__main__":
    cli=argparse.ArgumentParser(description=__doc__)
    cli.add_argument("action",choices=["install","remove"])
    cli.add_argument("device",type=Path)
    cli.add_argument("--previous",type=Path,help="Trusted previous release directory")
    cli.add_argument("--sky",type=Path,help="Extracted, credited Roman pack directory")
    cli.add_argument("--apply",action="store_true",help="Without this option only preview")
    args=cli.parse_args()
    try:
        changes=plan(args.device,args.action,previous=args.previous,sky=args.sky)
        for path,before,after in changes:
            print("Remove" if after is None else "Update" if before is not None else "Add",path.name)
        if args.apply:
            apply(changes)
        print("Verified" if args.apply else "Preview only",len(changes),"changes")
    except (ValueError,OSError,KeyError,RuntimeError) as err:
        cli.exit(1,"Stopped. "+str(err)+"\n")
