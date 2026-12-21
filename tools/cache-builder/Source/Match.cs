using System;
using System.IO;
using System.Linq;
using System.Collections.Generic;
using System.Text.RegularExpressions;
namespace Asterism {
internal sealed partial class Builder {
    const string Loader="patches/2-zzzzz-asterism-covers.lua", Grid="cache/asterism/grid10/";
    const string LoaderSha="61ec3d68b4dad4ff5666683ed398483c060bdcd4c83859fef3361f58ab698c18";
    string lib,root,ko,deviceId,account;
    readonly List<string> bindings=new List<string>();
    bool freshLinks;
    Dictionary<string,Book> books;
    Dictionary<string,string> inputs=new Dictionary<string,string>();
    Dictionary<string,string[]> old=new Dictionary<string,string[]>();
    string K(string rel){return Util.Under(ko,rel);}
    string Read(string file,bool optional=false){
        string p=K(file);
        if(optional&&!File.Exists(p)){inputs[p]="-";return "";}
        var bytes=Util.Bytes(p,64L<<20);inputs[p]=Util.Sha(bytes);
        return Util.Utf.GetString(bytes).TrimStart('\uFEFF');
    }
    static string Digest(string p){return File.Exists(p)?Util.HashFile(p):"-";}
    static bool ImageName(string name){return Regex.IsMatch(name,@"\A(-|[0-9a-f]{12}\.img)\z");}
    void Identify(){
#if FIXTURE
        Util.Require(root==Fixture.Root,"Test drive mismatch.");
#else
        Util.Require(Path.GetPathRoot(root)==root && root.Length==3 && root[1]==':',"Select the root of a mounted Kobo drive.");
        var d=new DriveInfo(root);
        Util.Require(d.IsReady && d.DriveType==DriveType.Removable && d.VolumeLabel=="KOBOeReader","Expected a removable KOBOeReader drive.");
#endif
        string version=Util.HashFile(Util.Under(root,".kobo/version"));
        Util.Require(deviceId==null||deviceId==version,"Kobo changed during run.");deviceId=version;
        ko=Util.Under(root,".adds/koreader");
        var loaderHash=Digest(K(Loader));
        Util.Require(loaderHash==
#if FIXTURE
            Util.Sha(Util.Utf.GetBytes("test-loader")),
#else
            LoaderSha || loaderHash=="cb1b7781499ec9621631c9ebc7af29797cb70c161e16f778fd63422a041d78eb",
#endif
            "Requires the compatible Asterism revision 10 or 11 cover loader. Check the installation first.");
    }
    void Alias(Book b,string img){
        Util.Require(ImageName(img),"Invalid cached cover identifier.");
        if(img=="-")return;
        Util.Require(b.Image=="-" || b.Image==img,"Conflicting Aleph cover keys. Check the active catalogue and links.");
        b.Image=img;
    }
    void Match(){
        var data=LuaData.Parse(Read("cache/aleph/cweb/catalogue.lua"));
        Table cat=data.Sub("catalogue")??data, urls=cat.Sub("urls"), t=urls==null?null:urls.Sub("thumb");
        Util.Require(cat.Sub("books")!=null&&cat.Sub("books").Count>0,"Aleph catalogue missing. Browse Calibre-Web on the reader first.");
        foreach(Table e in cat.Sub("books").Values){
            Book b;
            Util.Require(books.TryGetValue(Util.Id(e.Str("uuid")),out b)&&!b.Listed,"Aleph and Calibre do not match. Check the library and refresh Aleph's catalogue.");
            b.Listed=true;
            string url=e.Str("thumb"), part=e.Str("~thumb");
            if(part!=null){
                Util.Require(t!=null && t.Str("1")!=null && t.Str("2")!=null,"Unknown Aleph thumbnail encoding.");
                url=t.Str("1")+part+t.Str("2");
            }
            Alias(b,Util.CoverName(url));
        }
        foreach(var line in Read(Grid+"index.tsv",true).Split(new[]{'\r','\n'},StringSplitOptions.RemoveEmptyEntries)){
            string[] row=line.Split('\t');int size;
            Util.Require(row.Length==4 && row[0]==Util.Id(row[0]) && ImageName(row[1]) &&
                Regex.IsMatch(row[2],@"\A(-|[0-9a-f]{32})\z") && int.TryParse(row[3],out size)&&size>32,"Unexpected grid index. Inspect the existing file before retrying.");
            old.Add(row[0],row);
        }
        string[] ledger=Read("patches/asterism-links.tsv",true).Split(new[]{'\r','\n'},StringSplitOptions.RemoveEmptyEntries);
        if(ledger.Length>0 && Regex.IsMatch(ledger[0],@"\A[0-9a-f]{64}\z"))account=ledger[0];
        if(ledger.Length>0)Util.Require(account!=null,"Invalid library scope.");
        else {
            string scope=Read("settings/asterism-scope.txt",true);
            if(scope.Length>0){
                Util.Require(Regex.IsMatch(scope,@"\A[0-9a-f]{64}\z"),"Invalid account scope. Open Unified library again.");
                account=scope;freshLinks=true;
            }
        }
        var links=new Dictionary<string,string[]>(StringComparer.OrdinalIgnoreCase);
        foreach(var line in ledger.Skip(1)){
            string[] a=line.Split('\t');
            Util.Require(a.Length==5 && ImageName(a[3]),"Unexpected Asterism link format.");
            links.Add(a[4],a);
        }
        Table local=LuaData.Parse(Read("settings/aleph_index.lua")).Sub("books");
        Util.Require(local!=null,"Aleph local index missing.");
        const string prefix="/mnt/onboard/CWA/";
        foreach(Table e in local.Values){
            string path=e.Str("path");if(path==null||!path.StartsWith(prefix,StringComparison.Ordinal))continue;
            string name=path.Substring(prefix.Length),file=Util.Under(root,"CWA/"+name);
            var f=new FileInfo(file);
            long mod=long.Parse(e.Str("modified")),size=long.Parse(e.Str("size"));
            Util.Require(f.Exists && f.Length==size && new DateTimeOffset(f.LastWriteTimeUtc).ToUnixTimeSeconds()==mod,
                "Local book or timestamp differs from Aleph. Rescan the library on the Kobo and retry. Check the computer time zone.");
            string key=Util.Token(path,mod,size),fmt=f.Extension.TrimStart('.').ToLowerInvariant();
            string[] a;Book b=null;
            if(links.TryGetValue(name,out a)){
                Util.Require(a[1]==size.ToString() && a[2]==Util.Fingerprint(file) && books.TryGetValue(Util.Id(a[0]),out b),"Local file disagrees with its saved link. Review the book before updating.");
                Alias(b,a[3]);
            }else{
                string receipt=Read(Grid+"imports/"+key+".txt",true).TrimEnd('\r','\n');
                if(receipt.Length>0){
                    var pair=receipt.Split('\t');Util.Require(pair.Length==2 && books.TryGetValue(Util.Id(pair[0]),out b),"Unexpected download receipt.");
                    Alias(b,pair[1]);
                }else{
                    string hash=null;
                    foreach(var candidate in books.Values.Where(x=>x.Sizes.ContainsKey(fmt)&&x.Sizes[fmt]==size)){
                        string p=Util.Under(lib,candidate.Dir+"/"+candidate.Data[fmt]);
                        if(!File.Exists(p))continue;
                        if(hash==null)hash=Util.HashFile(file);
                        if(hash!=Util.HashFile(p))continue;
                        Util.Require(b==null,"Multiple editions match the same book. Resolve the duplicate first.");b=candidate;
                    }
                }
            }
            Util.Require(b!=null && b.Key=="-" && b.Data.ContainsKey(fmt),"Missing or ambiguous local edition. Check the book's format and link.");
            if(freshLinks){
                Util.Require(name.IndexOfAny(new[]{'/','\\','\t','\n','\r'})<0,"Expected a flat CWA download folder.");
                bindings.Add(b.Id+"\t"+size+"\t"+Util.Fingerprint(file)+"\t"+b.Image+"\t"+name);
            }
            b.Key=key;b.Format=fmt;
        }
        foreach(var row in old.Values){
            Book b;
            Util.Require(books.TryGetValue(row[0],out b) && (b.Listed||b.Key!="-") && (row[2]=="-"||b.Key!="-"),
                "An existing cache entry would lose its link. Verify the catalogue and rescan local books.");
            Alias(b,row[1]);
        }
        var included=books.Values.Where(b=>b.Listed||b.Key!="-").ToArray();
        Util.Require(!included.Where(b=>b.Image!="-").GroupBy(b=>b.Image).Any(g=>g.Count()>1),"Ambiguous cover lookup in Aleph catalogue.");
        Note("Calibre records "+books.Count+"   |   Aleph catalogue "+included.Count(b=>b.Listed)+"   |   In scope "+included.Length);
        Note("Verified local links "+included.Count(b=>b.Key!="-")+"   "+String.Join(", ",included.Where(b=>b.Key!="-").GroupBy(b=>b.Format).Select(g=>g.Count()+" "+g.Key.ToUpperInvariant())));
    }
}
}
