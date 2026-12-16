param(
    [ValidateSet('Play', 'Validate', 'Benchmark', 'Export')][string]$Mode = 'Play',
    [string]$GodotExe = $env:GODOT_EXE,
    [ValidateRange(1, 1800)][int]$CheckTimeoutSeconds = 180,
    [string]$OutputDir = 'D:\VibeCoding\ChatGPT\霓虹街区发布\v0.7.0'
)

$ErrorActionPreference = 'Stop'
$project = Split-Path -Parent $PSScriptRoot
if (-not $GodotExe) {
    $candidates = @(
        'D:\Godot_v4.7.1-stable_win64.exe\Godot_v4.7.1-stable_win64_console.exe',
        'D:\Godot\godot.exe', 'C:\Godot\godot.exe'
    )
    $engineRoots = @([Environment]::GetFolderPath('Desktop'), 'D:\Godot', 'C:\Godot')
    $engineRoots += @(Get-ChildItem -LiteralPath 'D:\' -Directory -Filter 'Godot*' -ErrorAction SilentlyContinue | Select-Object -ExpandProperty FullName)
    foreach ($root in $engineRoots) {
        if (Test-Path -LiteralPath $root -PathType Container) {
            $candidates += @(Get-ChildItem -LiteralPath $root -File -Filter 'Godot*console.exe' -ErrorAction SilentlyContinue | Select-Object -ExpandProperty FullName)
            $candidates += @(Get-ChildItem -LiteralPath $root -File -Filter 'Godot*.exe' -ErrorAction SilentlyContinue | Select-Object -ExpandProperty FullName)
        }
    }
    $onPath = Get-Command godot -ErrorAction SilentlyContinue
    if ($onPath) { $candidates += $onPath.Source }
    $GodotExe = $candidates | Where-Object { Test-Path -LiteralPath $_ -PathType Leaf } | Select-Object -First 1
}
if (-not $GodotExe -or -not (Test-Path -LiteralPath $GodotExe -PathType Leaf)) {
    throw 'Godot not found. Set GODOT_EXE to your Godot 4.7.x executable.'
}

if ($Mode -eq 'Play') {
    $gui = $GodotExe -replace '_console\.exe$', '.exe'
    if (-not (Test-Path -LiteralPath $gui)) { $gui = $GodotExe }
    Start-Process -FilePath $gui -ArgumentList @('--path', ('"' + $project + '"'))
    exit 0
}

function Invoke-Engine([string]$Executable, [string[]]$Arguments, [string]$WorkingDirectory = $project) {
    $info = New-Object System.Diagnostics.ProcessStartInfo
    $info.FileName = $Executable
    # Native process arguments; no shell evaluates the project or output paths.
    $info.Arguments = ($Arguments | ForEach-Object { '"' + ($_ -replace '(\\*)"', '$1$1\"' -replace '(\\+)$', '$1$1') + '"' }) -join ' '
    $info.WorkingDirectory = $WorkingDirectory
    $info.UseShellExecute = $false
    $info.CreateNoWindow = $true
    $info.RedirectStandardOutput = $true
    $info.RedirectStandardError = $true
    $info.StandardOutputEncoding = [System.Text.Encoding]::UTF8
    $info.StandardErrorEncoding = [System.Text.Encoding]::UTF8
    $process = New-Object System.Diagnostics.Process
    $process.StartInfo = $info
    try {
        [void]$process.Start()
        $stdout = $process.StandardOutput.ReadToEndAsync()
        $stderr = $process.StandardError.ReadToEndAsync()
        if (-not $process.WaitForExit($CheckTimeoutSeconds * 1000)) {
            $process.Kill()
            $process.WaitForExit()
            throw "Process timed out after $CheckTimeoutSeconds seconds: $Executable"
        }
        return @{ Code = $process.ExitCode; Log = $stdout.Result + "`n" + $stderr.Result }
    } finally {
        $process.Dispose()
    }
}

function Invoke-Check([string]$Name, [string[]]$EngineArgs, [string]$Expected = '', [string]$Executable = $GodotExe, [string]$WorkingDirectory = $project) {
    Write-Host "Checking $Name ..."
    $result = Invoke-Engine $Executable $EngineArgs $WorkingDirectory
    $log = $result.Log
    if ($result.Code -ne 0 -or $log -match '(?m)(SCRIPT ERROR:|ERROR:|WARNING:|.* FAIL:)' -or ($Expected -and $log -notmatch $Expected)) {
        Write-Host $log
        throw "$Name failed (exit $($result.Code))."
    }
    $log -split "`n" | Where-Object { $_ -match '(PASS:|TOTAL:|BENCHMARK |EXPORT SMOKE)' } | ForEach-Object { Write-Host $_ }
    Write-Host "$Name PASS"
}

try {
    $version = Invoke-Engine $GodotExe @('--version')
    if ($version.Code -ne 0 -or $version.Log.Trim() -notmatch '^4\.7\.1\.stable') {
        throw "Expected Godot 4.7.1 stable; found: $($version.Log.Trim())"
    }
    Invoke-Check 'resource import' @('--headless', '--path', $project, '--import')
    if ($Mode -eq 'Benchmark') {
        Invoke-Check 'scale benchmark' @('--headless', '--path', $project, '--', '--benchmark') 'BENCHMARK TOTAL: 0 failures'
        exit 0
    }
    if ($Mode -eq 'Export') {
        [void](New-Item -ItemType Directory -Force -Path $OutputDir)
        $executable = Join-Path ([System.IO.Path]::GetFullPath($OutputDir)) 'NeonDistrict.exe'
        Invoke-Check 'Windows release export' @('--headless', '--path', $project, '--export-release', 'Windows Desktop', $executable)
        Invoke-Check 'export startup and assets' @('--headless', '--', '--export-smoke') 'EXPORT SMOKE: PASS' $executable (Split-Path -Parent $executable)
        Write-Host "Export verified: $executable"
        exit 0
    }
    Invoke-Check 'system selftests' @('--headless', '--path', $project, '--quit-after', '1200', '--', '--selftest') 'SELFTEST TOTAL: 0 failures'
    Invoke-Check 'integration regression' @('--headless', '--path', $project, '--quit-after', '1200', '--', '--integration-test') 'INTEGRATION TOTAL: \d+ checks, 0 failures'
    Invoke-Check 'engineering regression' @('--headless', '--path', $project, '--quit-after', '1200', '--', '--engineering-test') 'ENGINEERING TOTAL: \d+ checks, 0 failures'
    Invoke-Check 'game smoke run' @('--headless', '--path', $project, '--quit-after', '1200', '--fixed-fps', '60', '--', '--autostart', '--test-session')
    Write-Host 'All checks passed.'
    exit 0
} catch {
    Write-Host $_ -ForegroundColor Red
    exit 1
}
