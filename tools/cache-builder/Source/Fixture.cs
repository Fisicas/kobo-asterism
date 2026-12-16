#if FIXTURE
using System;
using System.Drawing;
using System.Drawing.Imaging;
using System.IO;
using System.Linq;
using System.Runtime.InteropServices;
using System.Windows.Forms;
namespace Asterism {
internal static class Fixture {
    [DllImport("winsqlite3.dll",CallingConvention=CallingConvention.Cdecl)]static extern int sqlite3_open(byte[] file,out IntPtr db);
    [DllImport("winsqlite3.dll",CallingConvention=CallingConvention.Cdecl)]static extern int sqlite3_exec(IntPtr db,byte[] sql,IntPtr callback,IntPtr ctx,IntPtr msg);
    [DllImport("winsqlite3.dll",CallingConvention=CallingConvention.Cdecl)]static extern int sqlite3_close(IntPtr db);
    internal static readonly string Root=Path.Combine(Path.GetTempPath(),"Ast-"+Guid.NewGuid().ToString("N").Substring(0,16));
    const string A="11111111-1111-4111-a111-111111111111",B="22222222-2222-4222-a222-222222222222";
    static string Lib=Root+"/Library", K=Root+"/.adds/koreader/", G=K+"cache/asterism/grid10/";
    static string One=G+"11/"+A+".jpg",Two=G+"22/"+B+".jpg",Idx=G+"index.tsv";
    static void Write(string p,string s){Directory.CreateDirectory(Path.GetDirectoryName(p));File.WriteAllText(p,s,Util.Utf);}
    static void Cover(string path,Color color,int w=420,int h=700){
        Directory.CreateDirectory(Path.GetDirectoryName(path));
        using(var image=new Bitmap(w,h)){
            using(var g=Graphics.FromImage(image))g.Clear(color);
            image.Save(path,ImageFormat.Jpeg);
        }
    }
    static int passed;
    static void Test(bool ok,string name){
        if(!ok)throw new Exception("Failed "+name);passed++;Console.WriteLine("PASS  "+name);
    }
    static string Run(bool apply,bool fail=false){
        return new Builder(s=>{},(n,s)=>{if(fail&&s.StartsWith("Writing and verifying 2 "))throw new IOException("Injected");}).Run(Lib,Root,apply);
    }
    static void Stop(Action fn,string match){
        try{fn();}catch(Exception ex){if(ex.Message.Contains(match)){Test(true,"Refused or rolled back  "+match);return;}throw;}
        throw new Exception("Expected failure "+match);
    }
    static void RunAll(){
        string database=Lib+"/metadata.db",l=Root+"/CWA/test.pdf",catalog=K+"cache/aleph/cweb/catalogue.lua",link=K+"patches/asterism-links.tsv";
        Directory.CreateDirectory(Lib);
        IntPtr db;
        Test(sqlite3_open(Util.Utf.GetBytes(database+"\0"),out db)==0,"Temporary SQLite database");
        try{
            string sql="create table books(id int,uuid text,path text,title text,series_index real);create table series(id int,name text);create table books_series_link(book int,series int);insert into series values(1,'Test series');insert into books_series_link values(1,1);create table data(book int,format text,name text,uncompressed_size int);"+
                "insert into books values(1,'"+A+"','A','Same',0.5),(2,'"+B+"','B','Same',1);"+
                "insert into data values(1,'PDF','test',9000),(2,'EPUB','book',1200);";
            Test(sqlite3_exec(db,Util.Utf.GetBytes(sql+"\0"),IntPtr.Zero,IntPtr.Zero,IntPtr.Zero)==0,"Two editions with identical titles");
        }finally{sqlite3_close(db);}
        string initial=Util.HashFile(database);
        Write(Root+"/.kobo/version","test");Write(K+"patches/2-zzzzz-asterism-covers.lua","test-loader");
        Write(catalog,"return {catalogue={books={{uuid='"+A+"',thumb='thumb1'},{uuid='"+B+"',thumb='thumb2'}}}}");
        Write(l,new string('z',9000));Write(Lib+"/A/test.pdf",new string('z',9000));
        long modified=new DateTimeOffset(File.GetLastWriteTimeUtc(l)).ToUnixTimeSeconds();
        string key=Util.Token("/mnt/onboard/CWA/test.pdf",modified,9000);
        Write(K+"settings/aleph_index.lua","return {books={{path='/mnt/onboard/CWA/test.pdf',size=9000,modified="+modified+"}}}");
        string ledger=new string('a',64)+"\n"+A+"\t9000\t"+Util.Fingerprint(l)+"\t-\ttest.pdf\n";
        Write(K+"settings/asterism-scope.txt",new string('a',64));
        Cover(Lib+"/A/cover.jpg",Color.Blue);Cover(Lib+"/B/cover.jpg",Color.Green,150,200);
        Test(Run(false).Contains("5 files would change")&&!Directory.Exists(G),"Preview leaves cache absent");
        Test(Run(true).Contains("5 files written")&&File.ReadAllText(Idx).Contains(key),"First build and link");
        Test(File.ReadAllText(G+"series.tsv").Contains(A+"\t"+key+"\t0.5\tTest series"),"Series UUID and fractional position");
        Test(File.ReadAllText(G+"links.tsv").Contains(A+"\t9000\t"+Util.Fingerprint(l)),"Fresh install without private ledger");
        Write(K+"settings/asterism-scope.txt",new string('b',64));
        Stop(()=>Run(true),"another account");
        Write(K+"settings/asterism-scope.txt",new string('a',64));
        Write(link,ledger);
        var currentMap=File.ReadAllText(G+"series.tsv");
        Write(G+"series.tsv","unrelated");Stop(()=>Run(true),"Unrecognized series");Write(G+"series.tsv",currentMap);
        using(var im=Image.FromFile(One))Test(im.Width==192&&im.Height==320,"Portrait aspect ratio");
        using(var im=Image.FromFile(Two))Test(im.Width==150&&im.Height==200,"No upscaling");
        var sha=Util.HashFile(One);var second=Util.HashFile(Two);var index=Util.HashFile(Idx);
        Test(Run(true).Contains("No writes"),"Repeat build");
        File.Delete(One);Test(Run(true).Contains("1 file written")&&Util.HashFile(One)==sha,"Replace missing JPEG");
        var damaged=File.ReadAllBytes(One);damaged[50]^=1;File.WriteAllBytes(One,damaged);
        Test(Run(true).Contains("1 file written")&&Util.HashFile(One)==sha,"Repair same-length corruption");
        Cover(Lib+"/A/cover.jpg",Color.Red);Cover(Lib+"/B/cover.jpg",Color.Purple);
        Stop(()=>Run(true,true),"Injected");
        Test(Util.HashFile(One)==sha && Util.HashFile(Two)==second && Util.HashFile(Idx)==index,"Previous bytes restored after failure");
        Run(true);Test(Util.HashFile(One)!=sha && Util.HashFile(Two)!=second,"Refresh changed artwork");
        File.Delete(Lib+"/A/cover.jpg");
        Test(Run(true).Contains("No writes"),"Missing source retains valid thumbnail");
        File.Delete(One);Stop(()=>Run(true),"No usable art");
        Cover(Lib+"/A/cover.jpg",Color.Red);Run(true);
        Write(link,ledger.Replace("9000","8999"));Stop(()=>Run(true),"disagrees");
        File.Delete(link);Test(Run(true).Contains("No writes"),"Unique full-file SHA-256 match");
        Write(G+"imports/"+key+".txt",A+"\t-");File.Delete(Lib+"/A/test.pdf");
        Test(Run(true).Contains("No writes"),"Receipt with no source book");
        Write(G+"imports/"+key+".txt",B+"\t-");Stop(()=>Run(true),"ambiguous local edition");
        Stop(()=>Util.Under(Root,"../outside"),"Invalid path");
        Write(catalog,"return {books=os.execute('false')}");Stop(()=>Run(true),"Unsupported expression");
        Test(Util.HashFile(database)==initial&&Util.HashFile(l)==Util.Sha(Util.Utf.GetBytes(new string('z',9000))),"Source library and local book unchanged");
        using(var form=new MainWindow()){
            form.CreateControl();
            Test(form.Controls.OfType<Button>().Count()==5 && form.Controls.OfType<Button>().Any(b=>b.Text=="Build and verify"),"WinForms controls initialized");
        }
    }
    [STAThread] public static int Main(){
        try{RunAll();Console.WriteLine(passed+" checks passed.");return 0;}
        catch(Exception e){Console.WriteLine(e);return 1;}
        finally{if(Directory.Exists(Root))Directory.Delete(Root,true);}
    }
}
}
#endif
