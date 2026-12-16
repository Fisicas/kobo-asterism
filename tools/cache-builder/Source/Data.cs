using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Text;
using System.Text.RegularExpressions;
using System.Security.Cryptography;
using System.Runtime.InteropServices;
using System.Globalization;

namespace Asterism {
internal static class Util {
    internal static readonly Encoding Utf = new UTF8Encoding(false,true);
    public static void Require(bool value,string why) { if(!value)throw new InvalidDataException(why); }
    public static string Hex(byte[] bytes) {return BitConverter.ToString(bytes).Replace("-","").ToLowerInvariant();}
    public static string Sha(byte[] b) { using(var h=SHA256.Create())return Hex(h.ComputeHash(b)); }
    public static string HashFile(string path) { using(var s=OpenRead(path))using(var h=SHA256.Create())return Hex(h.ComputeHash(s)); }
    public static FileStream OpenRead(string p) {return new FileStream(p,FileMode.Open,FileAccess.Read,FileShare.ReadWrite|FileShare.Delete);}
    public static string Token(string path,long mtime,long size) {
        using(var h=MD5.Create())return Hex(h.ComputeHash(Utf.GetBytes(String.Format(CultureInfo.InvariantCulture,"{0}:{1}:{2}",path,mtime,size))));
    }
    public static string Id(string s) {
        Guid g; Require(Guid.TryParseExact(s,"D",out g),"Missing or malformed catalog UUID.");return g.ToString("D");
    }
    public static string Under(string root,string relative) {
        Require(!String.IsNullOrEmpty(relative)&&!Path.IsPathRooted(relative)&&relative.IndexOf(':')<0,"Unexpected absolute path.");
        string p=Path.GetFullPath(root);
        foreach(string part in relative.Split('/','\\')) {
            Require(part.Length>0 && part!="." && part!=".." && part.TrimEnd(' ','.')==part && part.IndexOfAny(Path.GetInvalidFileNameChars())<0,"Invalid path segment in cache or metadata.");
            p=Path.Combine(p,part);
            if(File.Exists(p)||Directory.Exists(p))Require((File.GetAttributes(p)&FileAttributes.ReparsePoint)==0,"Linked files and folders are not supported.");
        }
        return p;
    }
    public static byte[] Bytes(string p,long limit) {
        using(var s=OpenRead(p)){
            Require(s.Length<=limit,"Input file is larger than the supported limit.");
            using(var br=new BinaryReader(s)){var data=br.ReadBytes((int)s.Length);Require(data.Length==s.Length,"Incomplete file read.");return data;}
        }
    }
    public static string Text(string p) { return Utf.GetString(Bytes(p,64L<<20)).TrimStart('\uFEFF'); }
    public static string CoverName(string url) {
        if(String.IsNullOrEmpty(url))return "-";
        byte[] b=Utf.GetBytes(new Regex(@"(/get/thumb)(/\d+)").Replace(url,"1_300x400$2",1));
        uint n=5381;
        foreach(byte v in b)n=unchecked(n*33+v);
        return n.ToString("x8")+(b.Length%65536).ToString("x4")+".img";
    }
    public static string Stamp(string file) {
        var f=new FileInfo(file);
        return f.Exists?f.Length+":"+f.LastWriteTimeUtc.Ticks:"-";
    }
    public static string Fingerprint(string path) {
        using(var f=OpenRead(path))using(var r=new BinaryReader(f)){
            var head=r.ReadBytes(4096); f.Position=Math.Max(0,f.Length-4096);
            return Sha(head.Concat(r.ReadBytes(4096)).ToArray());
        }
    }
}
// Parse the data-only table syntax emitted by Aleph. Never run device scripts.
internal class Table:Dictionary<string,object> {
    public string Str(string key){object o;return TryGetValue(key,out o)?o as string:null;}
    public Table Sub(string key){object o;return TryGetValue(key,out o)?o as Table:null;}
}
internal sealed class LuaData {
    string s; int i,fields;
    char Current {get{return i<s.Length?s[i]:'\0';}}
    void Space(){
        for(;;) {
            while(Char.IsWhiteSpace(Current))i++;
            if(Current!='-'||i+1>=s.Length||s[i+1]!='-')return;
            while(i<s.Length && Current!='\n')i++;
        }
    }
    bool Take(char c){Space();if(Current!=c)return false;i++;return true;}
    void Need(char c){Util.Require(Take(c),"Unexpected Aleph table syntax near offset "+i);}
    string Word(){
        Space();int a=i;
        while(Char.IsLetterOrDigit(Current)||Current=='_')i++;
        Util.Require(i>a,"Expected an Aleph field near offset "+i);return s.Substring(a,i-a);
    }
    string Quoted(){
        char q=s[i++];var b=new StringBuilder();
        while(i<s.Length) {
            char c=s[i++];
            if(c==q)return b.ToString();
            if(c=='\\'){
                Util.Require(i<s.Length,"Broken string escape.");
                c=s[i++];
                if(c>='0'&&c<='9'){
                    int n=c-'0';
                    for(int k=0;k<2&&Current>='0'&&Current<='9';k++)n=n*10+s[i++]-'0';
                    Util.Require(n<=255,"Invalid character escape.");c=(char)n;
                }else if(c=='n')c='\n';else if(c=='r')c='\r';else if(c=='t')c='\t';
            }
            b.Append(c);
        }
        throw new InvalidDataException("Unterminated Aleph field.");
    }
    object Value(int depth){
        Util.Require(depth<=48 && ++fields<3000000,"Aleph data exceeds the parser limits.");
        Space();
        if(Current=='"'||Current=='\'')return Quoted();
        if(Take('{')){
            Table t=new Table();int n=1;
            while(!Take('}')){
                string key=null;
                if(Take('[')){key=Value(depth+1) as string; Need(']');Need('=');Util.Require(key!=null,"Invalid data key.");}
                else if(Char.IsLetter(Current)||Current=='_'){
                    int a=i;string w=Word();if(Take('='))key=w;else i=a;
                }
                if(key==null)key=(n++).ToString(CultureInfo.InvariantCulture);
                t.Add(key,Value(depth+1));
                if(!Take(',')&&!Take(';')){Need('}');break;}
            }
            return t;
        }
        int start=i;
        while(i<s.Length && !Char.IsWhiteSpace(Current)&&",;}]" .IndexOf(Current)<0)i++;
        string token=s.Substring(start,i-start);
        double x;
        Util.Require(token=="nil"||token=="true"||token=="false"||Double.TryParse(token,NumberStyles.Float,CultureInfo.InvariantCulture,out x),"Unsupported expression in Aleph data at "+start);
        return token=="nil"?null:token;
    }
    public static Table Parse(string data){
        var p=new LuaData{s=data};
        Util.Require(p.Word()=="return","Unsupported Aleph data header.");
        var r=p.Value(0)as Table;p.Space();Util.Require(r!=null&&p.i==data.Length,"Trailing or invalid Aleph data.");return r;
    }
}
internal class Book {
    public string Id,Dir,Title,Image="-",Key="-",Format="-";
    public Dictionary<string,string> Data=new Dictionary<string,string>();
    public Dictionary<string,long> Sizes=new Dictionary<string,long>();
    public bool Listed;
    public string Series="",Position="";
}
internal static class Library {
    const string Dll="winsqlite3.dll";
    [DllImport(Dll,CallingConvention=CallingConvention.Cdecl)]static extern int sqlite3_open_v2(byte[] path,out IntPtr db,int flags,IntPtr vfs);
    [DllImport(Dll,CallingConvention=CallingConvention.Cdecl)]static extern int sqlite3_prepare_v2(IntPtr db,byte[] sql,int length,out IntPtr stmt,IntPtr tail);
    [DllImport(Dll,CallingConvention=CallingConvention.Cdecl)]static extern int sqlite3_step(IntPtr stmt);
    [DllImport(Dll,CallingConvention=CallingConvention.Cdecl)]static extern IntPtr sqlite3_column_text16(IntPtr stmt,int n);
    [DllImport(Dll,CallingConvention=CallingConvention.Cdecl)]static extern int sqlite3_finalize(IntPtr stmt);
    [DllImport(Dll,CallingConvention=CallingConvention.Cdecl)]static extern int sqlite3_close(IntPtr db);
    static string Col(IntPtr q,int n){return Marshal.PtrToStringUni(sqlite3_column_text16(q,n))??"";}
    static string State(string src){
        return Util.Stamp(src)+"|"+Util.Stamp(src+"-wal")+"|"+Util.Stamp(src+"-journal");
    }
    public static Dictionary<string,Book> Load(string library){
        string src=Util.Under(library,"metadata.db");
        Util.Require(File.Exists(src),"Choose the Calibre folder containing metadata.db.");
        var books=new Dictionary<string,Book>();
        string temp=Path.Combine(Path.GetTempPath(),"Asterism-"+Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(temp);
        IntPtr db=IntPtr.Zero,q=IntPtr.Zero;
        try{
            string file=Path.Combine(temp,"metadata.db");
            string before=State(src);
            if(File.Exists(src+"-journal"))using(var r=Util.OpenRead(src+"-journal"))
                Util.Require(r.Length==0||r.ReadByte()==0,"Calibre has an active journal. Retry once the write finishes.");
            foreach(string ext in new[]{"","-wal"})if(File.Exists(src+ext)){
                using(var r=Util.OpenRead(src+ext))using(var w=File.Create(file+ext))r.CopyTo(w);
                Util.Require(Util.HashFile(src+ext)==Util.HashFile(file+ext),"Calibre changed during snapshot. Retry.");
            }
            Util.Require(before==State(src),"Calibre changed during snapshot. Retry.");
            Util.Require(sqlite3_open_v2(Util.Utf.GetBytes(file+"\0"),out db,1,IntPtr.Zero)==0,"Could not open the private database snapshot.");
            const string sql="SELECT b.uuid,b.path,b.title,d.format,d.name,d.uncompressed_size,s.name,b.series_index FROM books b LEFT JOIN data d ON d.book=b.id LEFT JOIN books_series_link sl ON sl.book=b.id LEFT JOIN series s ON s.id=sl.series ORDER BY b.id";
            Util.Require(sqlite3_prepare_v2(db,Util.Utf.GetBytes(sql+"\0"),-1,out q,IntPtr.Zero)==0,"Calibre database format not recognized.");
            int code;
            while((code=sqlite3_step(q))==100){
                string id=Util.Id(Col(q,0)),dir=Col(q,1),format=Col(q,3).ToLowerInvariant();Book b;
                if(!books.TryGetValue(id,out b))books.Add(id,b=new Book{Id=id,Dir=dir,Title=Col(q,2)});
                Util.Require(b.Dir==dir,"Duplicate Calibre UUID.");
                string series=Col(q,6).Trim();
                if(series.Length>0){
                    double pos=0;
                    Util.Require(series.Length<=320 && !series.Any(char.IsControl) &&
                        double.TryParse(Col(q,7),NumberStyles.Float,CultureInfo.InvariantCulture,out pos) &&
                        !Double.IsNaN(pos)&&Math.Abs(pos)<1000000,"Invalid series or volume.");
                    string position=pos.ToString("R",CultureInfo.InvariantCulture);
                    Util.Require(b.Series=="" || (series==b.Series&&position==b.Position),"Ambiguous Calibre series.");
                    b.Series=series;b.Position=position;
                }
                if(format.Length>0){
                    b.Data.Add(format,Col(q,4)+"."+format);
                    long n;if(Int64.TryParse(Col(q,5),out n))b.Sizes[format]=n;
                }
            }
            Util.Require(code==101 && books.Count>0,"Incomplete or empty Calibre snapshot.");
            return books;
        }finally{
            if(q!=IntPtr.Zero)sqlite3_finalize(q);
            if(db!=IntPtr.Zero)sqlite3_close(db);
            foreach(string ext in new[]{"","-wal","-shm","-journal"})File.Delete(Path.Combine(temp,"metadata.db"+ext));
            Directory.Delete(temp);
        }
    }
}
}
