using System;
using System.IO;
using System.Linq;
using System.Text;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Imaging;
using System.Drawing.Drawing2D;
using System.Runtime.InteropServices;
namespace Asterism {
internal sealed partial class Builder {
    readonly Action<string> Note;
    readonly Action<int,string> Progress;
    public Builder(Action<string> log,Action<int,string> progress){Note=log;Progress=progress;}
    static readonly ImageCodecInfo codec=ImageCodecInfo.GetImageEncoders().First(x=>x.MimeType=="image/jpeg");
    sealed class Art {public byte[] Bytes;public int W,H;public string Kind;}
    static Art Render(string path,string kind){
        using(var stream=new MemoryStream(Util.Bytes(path,64L<<20)))
        using(var src=Image.FromStream(stream,false,true)){
            Util.Require((long)src.Width*src.Height<=80000000,"Oversized artwork.");
            double scale=Math.Min(1.0,320.0/Math.Max(src.Width,src.Height));
            int w=Math.Max(1,(int)Math.Round(scale*src.Width)),h=Math.Max(1,(int)Math.Round(scale*src.Height));
            using(var bmp=new Bitmap(w,h,PixelFormat.Format24bppRgb))
            using(var g=Graphics.FromImage(bmp))
            using(var options=new EncoderParameters(1))
            using(var outstream=new MemoryStream()){
                g.InterpolationMode=InterpolationMode.HighQualityBicubic;g.PixelOffsetMode=PixelOffsetMode.HighQuality;
                g.DrawImage(src,0,0,w,h);
                options.Param[0]=new EncoderParameter(System.Drawing.Imaging.Encoder.Quality,86L);
                bmp.Save(outstream,codec,options);
                var bytes=outstream.ToArray();
                Util.Require(Valid(bytes),"Generated JPEG failed validation.");
                return new Art{Bytes=bytes,W=src.Width,H=src.Height,Kind=kind};
            }
        }
    }
    static bool Valid(byte[] bytes){
        if(bytes==null||bytes.Length<33||bytes[0]!=255||bytes[1]!=216||bytes[bytes.Length-2]!=255||bytes[bytes.Length-1]!=217)return false;
        try{
            using(var s=new MemoryStream(bytes))using(var im=Image.FromStream(s,false,true))
                return im.Width<=320&&im.Height<=320&&im.RawFormat.Guid==ImageFormat.Jpeg.Guid;
        }catch(ArgumentException){return false;}catch(OutOfMemoryException){return false;}
    }
    int warnings,blocked;
    void Warn(Book b,string why){warnings++;Note("Review "+b.Id+"  "+why);}
    Art TryArt(string path,string kind,Book b){
        if(!File.Exists(path))return null;
        try{return Render(path,kind);}
        catch(ArgumentException){}catch(OutOfMemoryException){}catch(InvalidDataException){}
        Warn(b,"Cannot decode "+kind);return null;
    }
    Art Source(Book b,byte[] prior){
        string folder=AppDomain.CurrentDomain.BaseDirectory;
        string manual=Util.Under(folder,"Overrides/"+b.Id+".jpg");
        if(File.Exists(manual)){
            var art=TryArt(manual,"Override",b);Util.Require(art!=null,"Invalid override. Check the report.");return art;
        }
        var best=TryArt(Util.Under(lib,b.Dir+"/cover.jpg"),"Calibre",b);
        if(best==null||best.W<180||best.H<240){
            var extra=TryArt(K("cache/asterism/catalog/"+b.Id+".png"),"Kobo PNG",b);
            if(extra!=null && (best==null||extra.W*extra.H>best.W*best.H))best=extra;
            if((best==null||best.W<180||best.H<240)&&b.Image!="-"){
                extra=TryArt(K("cache/aleph/cweb/"+b.Image),"Aleph artwork",b);
                if(extra!=null && (best==null||extra.W*extra.H>best.W*best.H))best=extra;
            }
            if(best==null||best.W<180||best.H<240){
                Warn(b,"Missing or small artwork. Supply Overrides/"+b.Id+".jpg for higher resolution.");
                string[] row;
                if(old.TryGetValue(b.Id,out row)&&prior!=null&&prior.Length.ToString()==row[3]&&Valid(prior))
                    return new Art{Bytes=prior,Kind="Retained JPEG"};
            }
        }
        return best;
    }
    class Change {
        public string Rel;public byte[] Prior,Next;
        public string Before {get{return Prior==null?"-":Util.Sha(Prior);}}
    }
    readonly List<Change> changes=new List<Change>();
    [DllImport("kernel32.dll",CharSet=CharSet.Unicode,SetLastError=true)]
    static extern bool MoveFileEx(string from,string to,uint flags);
    void Replace(Change c,bool rollback,Action moved){
        string dest=K(c.Rel);
        byte[] bytes=rollback?c.Prior:c.Next;
        string expected=rollback?Util.Sha(c.Next):c.Before;
        Util.Require(Digest(dest)==expected,"Cache changed while building. Run Preview again.");
        if(bytes==null){File.Delete(dest);return;}
        Directory.CreateDirectory(Path.GetDirectoryName(dest));
        string temp=Path.Combine(Path.GetDirectoryName(dest),Guid.NewGuid().ToString("N")+".tmp");
        using(var f=new FileStream(temp,FileMode.CreateNew,FileAccess.Write,FileShare.None)){
            try{f.Write(bytes,0,bytes.Length);f.Flush(true);}catch{f.Close();File.Delete(temp);throw;}
        }
        try{
            Util.Require(Util.HashFile(temp)==Util.Sha(bytes) && Digest(dest)==expected,"Staged file verification failed.");
            if(!MoveFileEx(temp,dest,expected=="-"?8u:9u))throw new System.ComponentModel.Win32Exception(Marshal.GetLastWin32Error());
            moved();
            Util.Require(Util.HashFile(dest)==Util.Sha(bytes),"Write verification failed.");
        }finally{if(File.Exists(temp))File.Delete(temp);}
    }
    void Commit(){
        Identify();
        foreach(var p in inputs)Util.Require(Digest(p.Key)==p.Value,"Kobo metadata changed during scan.");
        Util.Require(new DriveInfo(Path.GetPathRoot(root)).AvailableFreeSpace>changes.Sum(x=>x.Next.LongLength+32768)+(16L<<20),"Insufficient free space.");
        var done=new Stack<Change>();
        try{
            foreach(var c in changes){
                Progress(90+9*done.Count/changes.Count,"Writing and verifying "+(done.Count+1)+" / "+changes.Count);
                Replace(c,false,()=>done.Push(c));
            }
        }catch{
            int failed=0;
            foreach(var c in done){
                try{Identify();Replace(c,true,()=>{});}catch{failed++;}
            }
            Note("Rollback attempted for "+done.Count+" files. Unrestored "+failed+".");
            if(failed>0)throw new IOException("Rollback incomplete. Reconnect and run Preview before use.");
            throw;
        }
    }
    public string Run(string library,string drive,bool apply){
        lib=Path.GetFullPath(library);root=Path.GetFullPath(drive);
        Progress(1,"Checking Kobo and reading a private database copy");
        Identify();books=Library.Load(lib);
        Progress(4,"Verifying local book links");Match();
        var targets=books.Values.Where(b=>b.Listed||b.Key!="-").OrderBy(b=>b.Id,StringComparer.Ordinal).ToArray();
        var kinds=new Dictionary<string,int>();var lines=new StringBuilder();int seen=0;long total=0;
        foreach(var b in targets){
            if(seen%5==0)Progress(6+83*seen/targets.Length,"Checking covers   "+(seen+1)+" / "+targets.Length);
            seen++;
            string rel=Grid+b.Id.Substring(0,2)+"/"+b.Id+".jpg",p=K(rel);
            var prior=File.Exists(p)?Util.Bytes(p,4<<20):null;
            var art=Source(b,prior);
            if(art==null){blocked++;continue;}
            if(!kinds.ContainsKey(art.Kind))kinds.Add(art.Kind,0);kinds[art.Kind]++;
            byte[] bytes=art.Bytes;
            total+=bytes.Length;
            if(prior==null || Util.Sha(prior)!=Util.Sha(bytes)){
                Util.Require(prior==null || old.ContainsKey(b.Id) || art.Kind=="Override","Found an unindexed thumbnail. Inspect the grid before replacing "+b.Id+".");
                changes.Add(new Change{Rel=rel,Prior=prior,Next=bytes});
                Note((prior==null?"Create ":"Update ")+b.Id+"  "+art.Kind);
            }
            lines.Append(b.Id+"\t"+b.Image+"\t"+b.Key+"\t"+bytes.Length+"\n");
        }
        Note("Sources   "+String.Join("   |   ",kinds.Select(p=>p.Key+" "+p.Value)));
        Note("JPEG bytes "+total+"   |   SHA-256 matches "+(seen-blocked-changes.Count)+"   |   Missing sources "+blocked);
        Util.Require(blocked==0,"No usable art for "+blocked+" entries. Review the report. Nothing written.");
        byte[] index=Util.Utf.GetBytes(lines.ToString());
        Util.Require(index.Length<=524288,"Index exceeds the revision 10 limit. Nothing written.");
        int count=changes.Count;
        if(freshLinks){
            const string ledger=Grid+"links.tsv";
            string before=Read(ledger,true);
            Util.Require(inputs[K(ledger)]=="-"||before.StartsWith(account+"\n",StringComparison.Ordinal),"Existing local links belong to another account.");
            var bytes=Util.Utf.GetBytes(account+"\n"+String.Concat(bindings.OrderBy(x=>x,StringComparer.Ordinal).Select(x=>x+"\n")));
            Util.Require(bytes.Length<=1048576,"Local match file too large.");
            if(inputs[K(ledger)]!=Util.Sha(bytes)){
                var prior=File.Exists(K(ledger))?Util.Bytes(K(ledger),1048576):null;
                var delta=new Change{Rel=ledger,Prior=prior,Next=bytes};
                Util.Require(delta.Before==inputs[K(ledger)],"Local links changed during preview.");
                changes.Add(delta);
            }
        }
        if(account!=null){
            var table=new StringBuilder("AsterismSeries1\t"+account+"\n");
            int memberCount=0;
            foreach(var b in targets)if(b.Series!=""){
                table.Append(b.Id+"\t"+b.Key+"\t"+b.Position+"\t"+b.Series+"\n");
                memberCount++;
            }
            var text=table.ToString();var next=Util.Utf.GetBytes(text);
            Util.Require(next.Length<=524288,"Series map exceeds the size limit.");
            const string name=Grid+"series.tsv";
            string was=Read(name,true);
            bool modified=inputs[K(name)]!=Util.Sha(next);
            if(modified){
                Util.Require(inputs[K(name)]=="-"||was.StartsWith("AsterismSeries1\t"+account+"\n",StringComparison.Ordinal),"Unrecognized series file or library. Check the account.");
                byte[] prior=File.Exists(K(name))?Util.Bytes(K(name),524288):null;
                var patch=new Change{Rel=name,Prior=prior,Next=next};
                Util.Require(patch.Before==inputs[K(name)],"Series file changed during preview.");
                changes.Add(patch);
            }
            Note("Series members "+memberCount+"   |   "+(modified?"Write series.tsv":"Series map identical"));
        }else{
            Note("No account-scoped links. Series map skipped.");
        }
        bool update=inputs[K(Grid+"index.tsv")]!=Util.Sha(index);
        if(update){
            string file=K(Grid+"index.tsv");var prior=File.Exists(file)?Util.Bytes(file,524288):null;
            var c=new Change{Rel=Grid+"index.tsv",Next=index,Prior=prior};
            Util.Require(c.Before==inputs[file],"Index changed. Retry.");changes.Add(c);
        }
        Note("Index SHA-256 "+Util.Sha(index)+"  ("+(update?"changed":"identical")+")");
        Note("Planned writes "+count+" JPEGs and "+(update?1:0)+" index.");
        Identify();
        if(apply&&changes.Count>0)Commit();
        string result=seen+" covers checked. "+(changes.Count==0?"Already current. No writes.":changes.Count+(changes.Count==1?" file":" files")+(apply?" written and verified.":" would change."))+(warnings>0?" Review "+warnings+" warnings.":"");
        Note(result);Progress(100,result);return result;
    }
}
}
