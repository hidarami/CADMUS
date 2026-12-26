#requires -Version 7.0
# Run the same checks as CI sequentially, keeping long Windows runs observable.
param(
    [string] $FlutterSdk = $env:FLUTTER_SDK,
    [ValidateRange(1, 86400)] [int] $TimeoutSeconds = 600
)

$ErrorActionPreference = 'Stop'
$root = (Resolve-Path "$PSScriptRoot/../..").Path
$flutter = if ($FlutterSdk) {
    (Get-Item -LiteralPath (Join-Path $FlutterSdk 'bin/flutter.bat')).FullName
} else {
    (Get-Command flutter.bat -CommandType Application).Source
}

function Invoke-CadmusCheck([string] $Command) {
    Write-Host "Running flutter $Command"
    $timer = [Diagnostics.Stopwatch]::StartNew()
    $process = Start-Process -FilePath $env:ComSpec -WorkingDirectory $root `
        -ArgumentList "/d /s /c `"`"$flutter`" $Command`"" -NoNewWindow -PassThru
    try {
        while (-not $process.WaitForExit(1000)) {
            $seconds = [int][Math]::Floor($timer.Elapsed.TotalSeconds)
            if ($seconds -ge $TimeoutSeconds) {
                throw "flutter $Command exceeded $TimeoutSeconds seconds"
            }
            if ($seconds % 15 -eq 0) {
                Write-Host "Still running after ${seconds}s (process tree rooted at PID $($process.Id))"
            }
        }
        Write-Host "Finished in $([Math]::Round($timer.Elapsed.TotalSeconds, 1))s"
        if ($process.ExitCode -ne 0) { exit $process.ExitCode }
    } finally {
        # Stop only this command and its descendants on timeout or Ctrl+C.
        if (-not $process.HasExited) { $process.Kill($true) }
        $process.Dispose()
    }
}

Invoke-CadmusCheck 'analyze --no-pub --no-fatal-infos --no-fatal-warnings'
Invoke-CadmusCheck 'test --no-pub --reporter expanded --concurrency=1'
