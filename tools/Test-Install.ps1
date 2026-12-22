#Requires -Version 5.1
[CmdletBinding()]
param(
    [string]$CfgSource = (Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'Assetto Corsa\cfg')
)

$ErrorActionPreference = 'Stop'

function Assert-Test($Condition, $Message) {
    if (!$Condition) { throw $Message }
}

function Get-TreeHashes($Root) {
    $snapshot = @{}
    foreach ($file in Get-ChildItem -LiteralPath $Root -Recurse -File -Force) {
        $relative = $file.FullName.Substring($Root.Length).TrimStart('\')
        $snapshot[$relative] = (Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash
    }
    return $snapshot
}

function Assert-TreeHashes($Root, $Expected) {
    $actual = Get-TreeHashes $Root
    Assert-Test ($actual.Count -eq $Expected.Count) "File count differs in $Root"
    foreach ($name in $Expected.Keys) {
        Assert-Test ($actual[$name] -ceq $Expected[$name]) "Bytes differ in $name"
    }
}

# The copied scripts only see fake roots. Simulate the game process to make
# this test independent of whatever the user is running on the real machine.
$fixtureGameRunning = $false
function Get-Process {
    [CmdletBinding()]
    param([string[]]$Name)
    if ($fixtureGameRunning -and $Name -contains 'acs') {
        [pscustomobject]@{ ProcessName = 'acs' }
    }
}

$source = Split-Path -Parent $PSScriptRoot
$temp = [IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')
$testRoot = Join-Path $temp ('NoctisRealism-Test-' + [Guid]::NewGuid().ToString('N'))
$project = Join-Path $testRoot 'project'
$ac = Join-Path $testRoot 'ac'
$cfg = Join-Path $testRoot 'cfg'
$mod = Join-Path $project 'mod'
$lf = [string][char]10
$crlf = [Environment]::NewLine
$utf8Bom = [Text.UTF8Encoding]::new($true)
$utf8 = [Text.UTF8Encoding]::new($false)

try {
    foreach ($path in @(
        $cfg, (Join-Path $cfg 'extension'), (Join-Path $project 'config'),
        (Join-Path $mod 'apps\noctis-fixture'), (Join-Path $mod 'obsolete'),
        (Join-Path $ac 'extension\config'), (Join-Path $ac 'apps\noctis-fixture')
    )) {
        [void][IO.Directory]::CreateDirectory($path)
    }
    foreach ($relative in 'install.ps1', 'uninstall.ps1', 'config\profiles.json', 'config\Install.Common.ps1') {
        [IO.File]::Copy((Join-Path $source $relative), (Join-Path $project $relative))
    }
    $profileData = Get-Content -LiteralPath (Join-Path $project 'config\profiles.json') -Raw | ConvertFrom-Json
    $edits = @($profileData.balanced) + @($profileData.quality) + @($profileData.performance)
    foreach ($relative in ($edits.file | Select-Object -Unique)) {
        # Omit one file on purpose to exercise creation and removal of a missing override.
        if ($relative -eq 'extension/smart_mirror.ini') { continue }
        $original = Join-Path $CfgSource $relative
        Assert-Test ([IO.File]::Exists($original)) "Missing live config fixture: $original"
        [IO.File]::Copy($original, (Join-Path $cfg $relative))
    }
    $manifest = Join-Path $ac 'extension\config\data_manifest.ini'
    [IO.File]::WriteAllText($manifest, "[VERSION]$($crlf)SHADERS_PATCH=0.3.1$($crlf)SHADERS_PATCH_BUILD=4302", $utf8)
    $relativePayload = 'apps\noctis-fixture\fixture.txt'
    $payload = Join-Path $ac $relativePayload
    $payloadSource = Join-Path $mod $relativePayload
    $oldSource = Join-Path $mod 'obsolete\old.txt'
    [IO.File]::WriteAllText($payloadSource, 'payload v1', $utf8)
    [IO.File]::WriteAllText($oldSource, 'old payload', $utf8)
    [IO.File]::WriteAllText($payload, 'foreign payload', $utf8)
    $acWithForeign = Get-TreeHashes $ac

    $weatherPath = Join-Path $cfg 'extension\weather_fx.ini'
    $weather = [IO.File]::ReadAllText($weatherPath) -replace '\r\n|\r', $lf
    $quoted = '  IMPLEMENTATION = "original=a;#b"  ; keep this comment'
    $weather = $weather.TrimEnd([char]10) + "$($lf); accent " + [char]233 + "$($lf)[basic]$($lf)$quoted"
    [IO.File]::WriteAllText($weatherPath, $weather, $utf8Bom)

    $graphicsPath = Join-Path $cfg 'extension\graphics_adjustments.ini'
    $graphics = [IO.File]::ReadAllText($graphicsPath) -replace '(?im)^[ \t]*CUSTOM_KERNEL[ \t]*=[^\r\n]*(?:\r\n|\n|\r|$)', ''
    [IO.File]::WriteAllText($graphicsPath, $graphics, [Text.Encoding]::Unicode)
    $baseline = Get-TreeHashes $cfg
    $install = Join-Path $project 'install.ps1'
    $uninstall = Join-Path $project 'uninstall.ps1'
    $statePath = Join-Path $project 'state\install.json'
    $backupPath = Join-Path $project 'backups'

    $fixtureGameRunning = $true
    foreach ($entryPoint in $install, $uninstall) {
        $refusedRunning = $false
        try { & $entryPoint -AcRoot $ac -CfgRoot $cfg }
        catch {
            if ($_.Exception.Message -notlike '*Close Assetto Corsa*') { throw }
            $refusedRunning = $true
        }
        Assert-Test $refusedRunning 'The game process guard did not refuse the operation.'
    }
    $fixtureGameRunning = $false

    $refused = $false
    try { & $install -AcRoot $ac -CfgRoot $cfg }
    catch {
        if ($_.Exception.Message -notlike '*foreign file*') { throw }
        $refused = $true
    }
    Assert-Test $refused 'Install accepted a foreign file.'
    Assert-TreeHashes $ac $acWithForeign
    Assert-TreeHashes $cfg $baseline
    Assert-Test (!(Test-Path -LiteralPath $statePath)) 'Foreign file refusal created state.'
    [IO.File]::Delete($payload)
    $acBaseline = Get-TreeHashes $ac

    & $install -AcRoot $ac -CfgRoot $cfg -WhatIf -WarningVariable previewWarnings
    Assert-TreeHashes $ac $acBaseline
    Assert-TreeHashes $cfg $baseline
    Assert-Test (!(Test-Path -LiteralPath $statePath) -and !(Test-Path -LiteralPath $backupPath)) 'Install WhatIf wrote state or backups.'
    Assert-Test (!$previewWarnings.Count) 'Install WhatIf failed to read the valid CSP manifest.'

    & $install -AcRoot $ac -CfgRoot $cfg -FilesOnly | Out-Null
    Assert-TreeHashes $cfg $baseline
    Assert-Test ([IO.File]::ReadAllText($payload) -ceq 'payload v1') 'FilesOnly did not copy the payload.'
    Assert-Test (!(Test-Path -LiteralPath $backupPath)) 'FilesOnly created config backups.'

    & $install -AcRoot $ac -CfgRoot $cfg | Out-Null
    $firstBackup = Get-ChildItem -LiteralPath $backupPath -Directory | Select-Object -First 1
    $balanced = Get-TreeHashes $cfg
    $expectedBackup = @{}
    foreach ($name in $baseline.Keys) {
        if ($balanced[$name] -cne $baseline[$name]) { $expectedBackup[$name] = $baseline[$name] }
    }
    Assert-TreeHashes $firstBackup.FullName $expectedBackup
    $savedWeather = [IO.File]::ReadAllText($weatherPath)
    Assert-Test ($savedWeather.Contains('  IMPLEMENTATION = noctis_realism  ; keep this comment')) 'Duplicate key or inline comment was mishandled.'
    Assert-Test (!$savedWeather.EndsWith($lf) -and !$savedWeather.Contains([char]13)) 'LF or end-of-file style changed.'
    Assert-Test (([IO.File]::ReadAllBytes($weatherPath)[0..2] -join ',') -eq '239,187,191') 'UTF-8 BOM changed.'
    Assert-Test (([IO.File]::ReadAllBytes($graphicsPath)[0..1] -join ',') -eq '255,254') 'UTF-16 BOM changed.'
    Assert-Test ([IO.File]::Exists((Join-Path $cfg 'extension\smart_mirror.ini'))) 'Missing config file was not created.'

    & $install -AcRoot $ac -CfgRoot $cfg | Out-Null
    Assert-TreeHashes $cfg $balanced
    [IO.File]::Delete($oldSource)
    [IO.File]::WriteAllText($payloadSource, 'payload v2', $utf8)
    & $install -AcRoot $ac -CfgRoot $cfg -Profile quality | Out-Null
    Assert-Test (!([IO.Directory]::Exists((Join-Path $ac 'obsolete')))) 'Obsolete mod file or its directory survived the upgrade.'
    Assert-Test ([IO.File]::ReadAllText($payload) -ceq 'payload v2') 'Upgrade did not replace our payload.'
    Assert-Test ([IO.File]::ReadAllText($graphicsPath) -match '(?m)^CUSTOM_KERNEL=1') 'Quality-only key was never set.'

    $videoPath = Join-Path $cfg 'video.ini'
    $quality = Get-TreeHashes $cfg
    $qualityAc = Get-TreeHashes $ac
    $qualityState = (Get-FileHash -LiteralPath $statePath).Hash
    [IO.File]::WriteAllText($payloadSource, 'payload v3', $utf8)
    $fileLock = [IO.File]::Open($videoPath, 'Open', 'Read', 'Read')
    $blocked = $false
    try { & $install -AcRoot $ac -CfgRoot $cfg -Profile performance | Out-Null }
    catch {
        if ($_.Exception.Message -notlike '*video.ini*permissions*') { throw }
        $blocked = $true
    } finally {
        $fileLock.Dispose()
    }
    Assert-Test $blocked 'An open config file did not block the installation.'
    Assert-TreeHashes $cfg $quality
    Assert-TreeHashes $ac $qualityAc
    Assert-Test ((Get-FileHash -LiteralPath $statePath).Hash -eq $qualityState) 'A failed upgrade changed install state.'

    & $install -AcRoot $ac -CfgRoot $cfg -Profile performance | Out-Null
    Assert-Test ([IO.File]::ReadAllText($graphicsPath) -notmatch '(?m)^CUSTOM_KERNEL=') 'Quality-only key did not return to absent.'
    $extraFx = [IO.File]::ReadAllText((Join-Path $cfg 'extension\extra_fx.ini'))
    Assert-Test ($extraFx -match '(?m)^STEPS_HIZ=60\r?$') 'Performance did not apply its ray step count.'

    $videoText = [IO.File]::ReadAllText($videoPath)
    Assert-Test ($videoText -match '(?m)^AASAMPLES=4\r?$' -and $videoText -match '(?m)^SIZE=2048\r?$') 'Performance lost 4x MSAA or 2K mirrors.'
    $weatherEdit = [IO.File]::ReadAllText($weatherPath).Replace(
        '  IMPLEMENTATION = noctis_realism  ; keep this comment',
        '  IMPLEMENTATION = "my=weather"  ; keep this comment'
    )
    [IO.File]::WriteAllText($weatherPath, $weatherEdit, $utf8Bom)
    [IO.File]::WriteAllText($payload, 'local mod edit', $utf8)
    $dirty = Get-TreeHashes $cfg
    $dirtyAc = Get-TreeHashes $ac
    & $uninstall -Force -WhatIf
    Assert-TreeHashes $cfg $dirty
    Assert-TreeHashes $ac $dirtyAc

    & $uninstall | Out-Null
    $expectedWeather = $weather.Replace($quoted, '  IMPLEMENTATION = "my=weather"  ; keep this comment')
    Assert-Test ([IO.File]::ReadAllText($weatherPath) -ceq $expectedWeather) 'Uninstall did not preserve only the user-modified key.'
    Assert-Test ([IO.File]::ReadAllText($payload) -ceq 'local mod edit') 'Uninstall removed a modified mod file.'
    $partial = $baseline.Clone()
    $partial['extension\weather_fx.ini'] = (Get-FileHash -LiteralPath $weatherPath).Hash
    Assert-TreeHashes $cfg $partial
    Assert-Test ([IO.File]::Exists($statePath)) 'State for the kept setting and file was lost.'

    & $uninstall -Force | Out-Null
    Assert-TreeHashes $cfg $baseline
    Assert-TreeHashes $ac $acBaseline
    Assert-Test (!(Test-Path -LiteralPath (Split-Path -Parent $statePath))) 'Completed uninstall left its empty state directory.'
    Assert-Test ([IO.Directory]::Exists($firstBackup.FullName)) 'Uninstall deleted the backup.'
    Assert-Test ([IO.Directory]::Exists((Join-Path $ac 'apps\noctis-fixture'))) 'Uninstall deleted a pre-existing directory.'
    Write-Output 'PASS: game guard, collision refusal, WhatIf, files-only install, backups, upgrade, rollback, profile switch, user edits, and byte-identical config restore.'
} finally {
    $resolved = [IO.Path]::GetFullPath($testRoot)
    if ([IO.Path]::GetDirectoryName($resolved) -eq $temp -and
        [IO.Path]::GetFileName($resolved) -match '^NoctisRealism-Test-[a-f0-9]{32}$' -and
        [IO.Directory]::Exists($resolved)) {
        [IO.Directory]::Delete($resolved, $true)
    }
}
