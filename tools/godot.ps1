param(
    [ValidateSet('Play', 'Validate')][string]$Mode = 'Play',
    [string]$GodotExe = $env:GODOT_EXE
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

function Invoke-Check([string]$Name, [string[]]$EngineArgs, [string]$Expected = '') {
    Write-Host "Checking $Name ..."
    $output = @(& $GodotExe --headless --path $project @EngineArgs 2>&1)
    $code = $LASTEXITCODE
    $log = $output -join "`n"
    if ($code -ne 0 -or $log -match '(?m)(SCRIPT ERROR:|ERROR:|WARNING:|.* FAIL:)' -or ($Expected -and $log -notmatch $Expected)) {
        $output | ForEach-Object { Write-Host $_ }
        throw "$Name failed (exit $code)."
    }
    $output | Where-Object { "$_" -match '(PASS:|TOTAL:)' } | ForEach-Object { Write-Host $_ }
    Write-Host "$Name PASS"
}

try {
    Invoke-Check 'resource import' @('--import')
    Invoke-Check 'system selftests' @('--quit-after', '1200', '--', '--selftest') 'SELFTEST TOTAL: 0 failures'
    Invoke-Check 'integration regression' @('--quit-after', '1200', '--', '--integration-test') 'INTEGRATION TOTAL: \d+ checks, 0 failures'
    Invoke-Check 'game smoke run' @('--quit-after', '1200', '--fixed-fps', '60', '--', '--autostart', '--test-session')
    Write-Host 'All checks passed.'
    exit 0
} catch {
    Write-Host $_ -ForegroundColor Red
    exit 1
}
