# Draw the Asterism mark and README layouts from vector paths. Windows PowerShell or pwsh.
$ErrorActionPreference='Stop'
Add-Type -AssemblyName PresentationCore,WindowsBase,PresentationFramework
$base=Split-Path $PSScriptRoot
$dest=Join-Path $base 'assets/brand'
$paper='#FFF8E8';$blue='#88D7FA';$gold='#FFD479';$navy='#0C1C32'
$book='M1,13 C6,13 11,15 14.8,19 L14.8,30 C11,26 6,24 1,24 Z M31,13 C26,13 21,15 17.2,19 L17.2,30 C21,26 26,24 31,24 Z'
$stars='M17,0 L18.7,5.3 24,7 18.7,8.7 17,14 15.3,8.7 10,7 15.3,5.3 Z M5.5,4 L6.6,7 9.5,8 6.6,9 5.5,12 4.5,9 1.5,8 4.5,7 Z M27.5,6 L28.4,8.6 31,9.5 28.4,10.4 27.5,13 26.6,10.4 24,9.5 26.6,8.6 Z'
function Get-Ink($hex){ [Windows.Media.BrushConverter]::new().ConvertFromString($hex) }
function New-Art($width,$height){
    $script:visual=[Windows.Media.DrawingVisual]::new()
    $script:pen=$visual.RenderOpen()
    $script:canvas=[Windows.Media.Imaging.RenderTargetBitmap]::new($width,$height,96,96,[Windows.Media.PixelFormats]::Pbgra32)
}
function Save-Art($name){
    $pen.Close(); $canvas.Render($visual)
    $enc=[Windows.Media.Imaging.PngBitmapEncoder]::new()
    $enc.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($canvas))
    $stream=[IO.File]::Create((Join-Path $dest $name))
    try {$enc.Save($stream)} finally {$stream.Dispose()}
}
function Add-Mark($x,$y,$size,$color,$accent){
    $pen.PushTransform([Windows.Media.TranslateTransform]::new($x,$y))
    $pen.PushTransform([Windows.Media.ScaleTransform]::new(($size/32),($size/32)))
    $pen.DrawGeometry((Get-Ink $color),$null,[Windows.Media.Geometry]::Parse($book))
    $pen.DrawGeometry((Get-Ink $accent),$null,[Windows.Media.Geometry]::Parse($stars))
    $pen.Pop();$pen.Pop()
}
function Add-Words($words,$x,$y,$size,$color,$font='Segoe UI'){
    $format=[Windows.Media.FormattedText]::new($words,[Globalization.CultureInfo]::InvariantCulture,[Windows.FlowDirection]::LeftToRight,[Windows.Media.Typeface]::new($font),$size,(Get-Ink $color),1.0)
    $pen.DrawText($format,[Windows.Point]::new($x,$y))
}
function Add-Page($name,$x,$y,$width){
    $uri=[Uri]::new((Join-Path $base "assets/gallery/$name.png"))
    $img=[Windows.Media.Imaging.BitmapImage]::new($uri)
    $h=$width*$img.PixelHeight/$img.PixelWidth
    $pen.DrawRoundedRectangle((Get-Ink '#436078'),$null,[Windows.Rect]::new(($x-12),($y-12),($width+24),($h+24)),17,17)
    $pen.DrawRoundedRectangle((Get-Ink '#071322'),$null,[Windows.Rect]::new(($x-10),($y-10),($width+20),($h+20)),16,16)
    $pen.DrawImage($img,[Windows.Rect]::new($x,$y,$width,$h))
}
function Add-Field($w,$h){
    $wash=[Windows.Media.LinearGradientBrush]::new([Windows.Media.ColorConverter]::ConvertFromString($navy),[Windows.Media.ColorConverter]::ConvertFromString('#20445B'),30)
    $pen.DrawRectangle($wash,$null,[Windows.Rect]::new(0,0,$w,$h))
    $rand=[Random]::new(480)
    for($i=0;$i -lt 240;$i++){
        $x=$rand.Next($w);$y=$rand.Next($h)
        if($x -lt 650 -and $y -gt 105 -and $y -lt $h-115){continue}
        $s=$rand.NextDouble()*1.6+0.4
        $pen.DrawEllipse((Get-Ink '#9AC3E4'),$null,[Windows.Point]::new($x,$y),$s,$s)
    }
}
foreach($variant in 'mark','ink','reverse'){
    $tone=if($variant -eq 'reverse'){'#ffffff'}elseif($variant -eq 'ink'){'#000000'}else{$navy}
    $accent=if($variant -eq 'mark'){'#207CA3'}else{$tone}
    $svg="<svg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 32 32' width='128' height='128'><title>Asterism for Kobo</title><path fill='$tone' d='$book'/><path fill='$accent' d='$stars'/></svg>"
    [IO.File]::WriteAllText((Join-Path $dest "$variant.svg"),$svg)
}
$sizes=16,24,32,64,128,256
foreach($n in $sizes){New-Art $n $n;Add-Mark 0 0 $n $navy '#207CA3';Save-Art "icon-$n.png"}
$ico=[IO.BinaryWriter]::new([IO.File]::Create((Join-Path $dest 'asterism.ico')))
try {
    $ico.Write([uint16]0);$ico.Write([uint16]1);$ico.Write([uint16]$sizes.Count);$pos=6+16*$sizes.Count
    foreach($n in $sizes){
        $length=(Get-Item (Join-Path $dest "icon-$n.png")).Length
        $ico.Write([byte]($n%256));$ico.Write([byte]($n%256));$ico.Write([uint16]0)
        $ico.Write([uint16]1);$ico.Write([uint16]32);$ico.Write([int]$length);$ico.Write([int]$pos);$pos+=$length
    }
    foreach($n in $sizes){$ico.Write([IO.File]::ReadAllBytes((Join-Path $dest "icon-$n.png")))}
} finally {$ico.Dispose()}
New-Art 1600 900;Add-Field 1600 900
Add-Mark 86 148 106 $paper $gold
Add-Words 'Asterism' 76 273 112 $paper 'Georgia'
Add-Words 'FOR KOBO' 87 410 30 $blue 'Segoe UI Semibold'
Add-Words 'Fast covers, even offline.' 83 538 39 $paper
Add-Words 'A new sky each day.' 83 596 39 $paper
Add-Words 'KOReader   +   Aleph' 87 751 26 $blue 'Segoe UI Semibold'
Add-Page 'expanse' 630 154 438;Add-Page 'insights' 1110 154 438
Save-Art 'hero.png'
New-Art 1280 640;Add-Field 1280 640
Add-Mark 112 101 92 $paper $gold
Add-Words 'Asterism' 103 214 107 $paper 'Georgia'
Add-Words 'FOR KOBO' 113 339 27 $blue 'Segoe UI Semibold'
Add-Words 'Fast covers. A new sky each day.' 110 452 36 $paper
Add-Page 'expanse' 773 68 373
Save-Art 'social.png'
New-Art 1280 640;Add-Field 1280 640
Add-Words 'ALEPH    /    KOREADER' 100 106 27 $blue 'Segoe UI Semibold'
Add-Words 'Calibre-Web' 94 180 95 $paper 'Georgia'
Add-Words 'contributions' 94 285 95 $paper 'Georgia'
Add-Words 'DjVu downloads and missing covers' 100 472 35 $gold
Add-Page 'physics' 827 100 326
Save-Art 'aleph-social.png'
