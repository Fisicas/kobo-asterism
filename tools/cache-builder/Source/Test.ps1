$ErrorActionPreference='Stop'
Push-Location -LiteralPath $PSScriptRoot
try {
    $cc="$env:WINDIR\Microsoft.NET\Framework64\v4.0.30319\csc.exe"
    $test=Join-Path $env:TEMP ("AsterismTest-"+[guid]::NewGuid().ToString('N')+".exe")
    & $cc /nologo /optimize+ /platform:x64 /define:FIXTURE /main:Asterism.Fixture /out:$test /r:System.Drawing.dll /r:System.Windows.Forms.dll Data.cs Match.cs Engine.cs App.cs Fixture.cs
    if($LASTEXITCODE -ne 0){throw 'Compilation failed'}
    & $test
    if($LASTEXITCODE -ne 0){throw 'Fixture checks failed'}
} finally {
    if($test -and (Test-Path -LiteralPath $test)){Remove-Item -LiteralPath $test}
    Pop-Location
}
