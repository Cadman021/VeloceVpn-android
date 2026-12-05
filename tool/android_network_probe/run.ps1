param(
    [ValidateSet('suite', 'dns', 'socks', 'watch', 'watch4', 'resolve')]
    [string]$Mode = 'suite',
    [string[]]$ProbeArguments = @(),
    [string]$Serial = '',
    [string]$SdkRoot = '',
    [ValidatePattern('^[A-Za-z0-9_-]+$')]
    [string]$OutputName = 'probe',
    [switch]$RequireVpn
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

$projectRoot = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
$outputDir = Join-Path $projectRoot 'build\network-probe'
$classesDir = Join-Path $outputDir 'classes'
$dexDir = Join-Path $outputDir 'dex'
New-Item -ItemType Directory -Force -Path $classesDir, $dexDir | Out-Null

if (!$SdkRoot) { $SdkRoot = $env:ANDROID_HOME }
if (!$SdkRoot) { $SdkRoot = $env:ANDROID_SDK_ROOT }
if (!$SdkRoot) { $SdkRoot = Join-Path $env:LOCALAPPDATA 'Android\Sdk' }
$adb = Join-Path $SdkRoot 'platform-tools\adb.exe'
$androidJar = Join-Path $SdkRoot 'platforms\android-36\android.jar'
$d8 = Join-Path $SdkRoot 'build-tools\36.0.0\d8.bat'
foreach ($dependency in @($adb, $androidJar, $d8)) {
    if (!(Test-Path $dependency)) { throw "Missing Android SDK dependency: $dependency" }
}

if (!$Serial) {
    $devices = @(& $adb devices | Where-Object { $_ -match '^\S+\s+device$' })
    if ($devices.Count -ne 1) { throw 'Connect one authorized device or specify -Serial.' }
    $Serial = ($devices[0] -split '\s+')[0]
}
$target = @('-s', $Serial)
$uid = (& $adb @target shell id -u).Trim()
if ($LASTEXITCODE -ne 0 -or $uid -ne '2000') {
    throw 'Run the probe as the ordinary adb shell UID (2000), not root or the excluded VPN app UID.'
}
$routes = @(& $adb @target shell 'ip route get 1.1.1.1 uid 2000; ip -6 route get 2606:4700:4700::1111 uid 2000' 2>&1)
$routeText = $routes -join "`n"
Write-Output $routeText
if ($RequireVpn -and ([regex]::Matches($routeText, 'dev tun\d+').Count -ne 2)) {
    throw 'Both IPv4 and IPv6 routes for the probe UID must enter the VPN before testing.'
}
foreach ($argument in $ProbeArguments) {
    if ($argument -notmatch '^[A-Za-z0-9.:\[\]_-]+$') { throw 'Unsafe probe argument.' }
}

& javac --release 8 -cp $androidJar -d $classesDir (Join-Path $PSScriptRoot 'NetworkProbe.java')
if ($LASTEXITCODE -ne 0) { throw 'Probe compilation failed.' }
$classFiles = @(Get-ChildItem $classesDir -Filter '*.class' | ForEach-Object { $_.FullName })
& $d8 --lib $androidJar --output $dexDir @classFiles
if ($LASTEXITCODE -ne 0) { throw 'DEX compilation failed.' }
$remoteDex = '/data/local/tmp/veloce-network-probe.dex'
& $adb @target push (Join-Path $dexDir 'classes.dex') $remoteDex
if ($LASTEXITCODE -ne 0) { throw 'Probe upload failed.' }

$probeCommand = @()
if ($Mode -ne 'suite') { $probeCommand += $Mode }
$probeCommand += $ProbeArguments
$lines = @(& $adb @target shell env "CLASSPATH=$remoteDex" timeout 120 app_process /system/bin NetworkProbe @probeCommand)
$probeExit = $LASTEXITCODE
$outputPath = Join-Path $outputDir "$OutputName.jsonl"
[IO.File]::WriteAllLines($outputPath, [string[]]$lines, [Text.UTF8Encoding]::new($false))
$lines | Write-Output
Write-Output "Saved local results to $outputPath"
exit $probeExit
