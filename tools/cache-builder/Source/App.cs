using System;
using System.Drawing;
using System.IO;
using System.Linq;
using System.Windows.Forms;
using System.Threading.Tasks;
using System.Diagnostics;
using System.Reflection;
[assembly:AssemblyTitle("Asterism Cache Builder")]
[assembly:AssemblyVersion("0.2.1.0")]
[assembly:AssemblyDescription("Offline thumbnail builder for Asterism grid10")]
namespace Asterism {
internal static class App {
    internal static string[] Drives(){
        return DriveInfo.GetDrives().Where(d=>{
            try{return d.DriveType==DriveType.Removable && d.IsReady && d.VolumeLabel=="KOBOeReader";}
            catch(IOException){return false;}catch(UnauthorizedAccessException){return false;}
        }).Select(d=>d.Name).ToArray();
    }
    internal static string LibraryPath(){
        string home=Environment.GetFolderPath(Environment.SpecialFolder.UserProfile);
        return new[]{"Calibre/Library","Calibre Library"}.Select(s=>Path.GetFullPath(Path.Combine(home,s))).FirstOrDefault(p=>File.Exists(Path.Combine(p,"metadata.db")))??"";
    }
    internal static string Report(){
        string dir=Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),"Asterism","Reports");
        Directory.CreateDirectory(dir);
        return Path.Combine(dir,DateTime.Now.ToString("yyyyMMdd-HHmmss-fff")+"-"+Guid.NewGuid().ToString("N").Substring(0,6)+".txt");
    }
    public static string Execute(string lib,string device,bool apply,string report,Action<int,string> progress){
        using(var log=new StreamWriter(new FileStream(report,FileMode.CreateNew,FileAccess.Write,FileShare.Read),Util.Utf)){
            log.AutoFlush=true;
            log.WriteLine("Asterism Cache Builder 0.2.1  |  "+DateTime.Now.ToString("s")+"  |  "+(apply?"Build and verify":"Preview"));
            var watch=Stopwatch.StartNew();
            try{
                Util.Require(!String.IsNullOrWhiteSpace(lib),"Choose your Calibre folder containing metadata.db.");
                Util.Require(!String.IsNullOrWhiteSpace(device),"Connect one Kobo in USB file transfer mode and refresh.");
                using(var gate=new System.Threading.Mutex(false,@"Local\AsterismGrid10Builder")){
                    bool acquired;
                    try{acquired=gate.WaitOne(0);}catch(System.Threading.AbandonedMutexException){acquired=true;}
                    Util.Require(acquired,"Another cache builder is running. Please wait.");
                    try{return new Builder(log.WriteLine,progress).Run(lib,device,apply);}
                    finally{gate.ReleaseMutex();}
                }
            }catch(Exception e){log.WriteLine("Stopped. "+e.Message);throw;}
            finally{log.WriteLine("Elapsed seconds "+watch.Elapsed.TotalSeconds.ToString("0.0"));}
        }
    }
    [STAThread] static int Main(string[] args){
        if(args.Length==0){
            Application.EnableVisualStyles();Application.SetCompatibleTextRenderingDefault(false);
            Application.Run(new MainWindow());return 0;
        }
        try{
            if(args[0]!="--check"&&args[0]!="--sync")return 2;
            string library=LibraryPath(),drive=null;
            for(int i=1;i<args.Length;i+=2){
                if(i+1>=args.Length)return 2;
                if(args[i]=="--library")library=args[i+1];
                else if(args[i]=="--device")drive=args[i+1];
                else return 2;
            }
            var drives=Drives();
            if(drive==null && drives.Length==1)drive=drives[0];
            Execute(library,drive,args[0]=="--sync",Report(),(n,s)=>{});return 0;
        }catch{return 1;}
    }
}
internal sealed class MainWindow:Form {
    readonly Color ink=Color.FromArgb(25,44,66),accent=Color.FromArgb(0,101,99);
    readonly TextBox library=new TextBox();
    readonly ComboBox drive=new ComboBox();
    readonly Label status=new Label();
    readonly ProgressBar bar=new ProgressBar();
    Button sync,preview,browse,refresh,report;
    string last;
    bool busy;
    void Put(Control c,int x,int y,int w,int h){c.SetBounds(x,y,w,h);Controls.Add(c);}
    void TextAt(string s,int x,int y,int w,int height,float size,bool bold){
        Put(new Label{Text=s,Font=new Font("Segoe UI",size,bold?FontStyle.Bold:FontStyle.Regular),UseMnemonic=false},x,y,w,height);
    }
    Button ActionButton(string label,int x,int y,int w,Action fn,bool primary=false){
        var b=new Button{Text=label,FlatStyle=FlatStyle.Flat,BackColor=primary?accent:Color.White,ForeColor=primary?Color.White:ink,UseMnemonic=false,Cursor=Cursors.Hand};
        b.FlatAppearance.BorderColor=primary?accent:Color.FromArgb(197,207,216);
        Put(b,x,y,w,38);b.Click+=(s,e)=>fn();return b;
    }
    internal MainWindow(){
        AutoScaleDimensions=new SizeF(96,96);AutoScaleMode=AutoScaleMode.Dpi;
        Font=new Font("Segoe UI",10);BackColor=Color.FromArgb(245,248,250);ForeColor=ink;
        Text="Asterism Cache Builder";ClientSize=new Size(630,456);FormBorderStyle=FormBorderStyle.FixedDialog;
        StartPosition=FormStartPosition.CenterScreen;MaximizeBox=false;
        TextAt("ASTERISM    /    OFFLINE TOOLS",28,22,550,22,9,true);
        TextAt("Build covers and series",26,46,560,46,21,true);
        TextAt("Updates grid thumbnails, index and series map. Keep USB connected.",29,96,590,32,10,false);
        TextAt("Calibre library",29,138,370,23,10,true);
        library.Text=App.LibraryPath();Put(library,30,166,455,29);
        browse=ActionButton("Browse…",499,159,100,Choose);
        TextAt("Kobo drive",29,211,370,24,10,true);
        drive.DropDownStyle=ComboBoxStyle.DropDownList;Put(drive,30,239,455,30);
        refresh=ActionButton("Refresh",499,233,100,Reload);
        Put(bar,30,294,569,8);Put(status,29,315,575,62);status.UseMnemonic=false;
        sync=ActionButton("Build and verify",30,390,176,()=>Run(true),true);
        preview=ActionButton("Preview only",218,390,145,()=>Run(false));
        report=ActionButton("Open report",452,390,147,()=>Process.Start(Path.Combine(Environment.SystemDirectory,"notepad.exe"),"\""+last+"\""));
        report.Enabled=false;FormClosing+=(s,e)=>{e.Cancel=busy;};
        Reload();
    }
    void Reload(){
        drive.Items.Clear();drive.Items.AddRange(App.Drives());
        if(drive.Items.Count==1)drive.SelectedIndex=0;
        status.Text=drive.Items.Count==0?"Connect the Kobo in USB file transfer mode, then select Refresh.":
            drive.Items.Count>1?"Select the Kobo drive.":"Ready. Preview checks every thumbnail without writing to the Kobo.";
    }
    void Choose(){
        using(var dlg=new OpenFileDialog{Title="Choose the library's metadata.db",Filter="Calibre database|metadata.db",FileName="metadata.db"}){
            if(dlg.ShowDialog(this)==DialogResult.OK)library.Text=Path.GetDirectoryName(dlg.FileName);
        }
    }
    async void Run(bool apply){
        if(busy)return;
        busy=true;last=null;bar.Value=0;report.Enabled=false;
        string lib=library.Text.Trim().Trim('"'),root=drive.Text;
        var controls=new Control[]{library,drive,browse,refresh,sync,preview};
        foreach(var c in controls)c.Enabled=false;
        try{
            last=App.Report();
            status.Text=await Task.Run(()=>App.Execute(lib,root,apply,last,(n,s)=>Invoke(new Action(()=>{bar.Value=n;status.Text=s;}))));
        }catch(Exception e){status.Text="Stopped. "+e.Message;}
        finally{
            foreach(var c in controls)c.Enabled=true;
            report.Enabled=File.Exists(last);busy=false;
        }
    }
}
}
