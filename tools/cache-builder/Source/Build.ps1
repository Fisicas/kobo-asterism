$ErrorActionPreference='Stop'
Push-Location -LiteralPath $PSScriptRoot
try {
    $cc="$env:WINDIR\Microsoft.NET\Framework64\v4.0.30319\csc.exe"
    $manifest = Get-Content -Raw -LiteralPath '..\..\..\compat\manifest.json' | ConvertFrom-Json
    $expected = $manifest.files.'patches/2-zzzzz-asterism-covers.lua'
    $actual = (Get-FileHash '..\..\..\reader\patches\2-zzzzz-asterism-covers.lua').Hash
    if(!$expected -or $expected -ne $actual -or !(Select-String -LiteralPath .\Match.cs -SimpleMatch $expected -Quiet)){throw 'Cover loader hash mismatch'}
    & $cc /nologo /optimize+ /platform:x64 /target:winexe /win32icon:"..\..\..\assets\brand\asterism.ico" /out:"..\Asterism Cache Builder.exe" /r:System.Drawing.dll /r:System.Windows.Forms.dll Data.cs Match.cs Engine.cs App.cs
    if($LASTEXITCODE -ne 0){throw 'Compilation failed'}
} finally { Pop-Location }
