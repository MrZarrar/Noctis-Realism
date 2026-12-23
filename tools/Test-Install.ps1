#Requires -Version 5.1
[CmdletBinding()]
param(
    [string]$CfgSource = (Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'Assetto Corsa\cfg')
)

$ErrorActionPreference = 'Stop'

function Assert-Test($Condition, $Message) {
    if (!$Condition) { throw $Message }
}

function Assert-Refused($Action, $Pattern) {
    try { & $Action | Out-Null }
    catch {
        if ($_.Exception.Message -notlike $Pattern) { throw }
        return
    }
    throw "Expected the operation to fail with '$Pattern'."
}

function New-TestZip($Path, $Entries) {
    $zip = [IO.Compression.ZipFile]::Open($Path, 'Create')
    try {
        foreach ($name in $Entries.Keys) {
            $entry = $zip.CreateEntry($name)
            if ($name.EndsWith('/')) { continue }
            $writer = [IO.StreamWriter]::new($entry.Open(), $utf8)
            try { $writer.Write($Entries[$name]) }
            finally { $writer.Dispose() }
        }
    } finally { $zip.Dispose() }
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
Add-Type -AssemblyName System.IO.Compression.FileSystem

try {
    foreach ($path in @(
        $cfg, (Join-Path $cfg 'extension'), (Join-Path $project 'config'),
        (Join-Path $mod 'apps\noctis-fixture'), (Join-Path $mod 'obsolete'),
        (Join-Path $ac 'extension\config'), (Join-Path $ac 'extension\weather\Pure LCS'),
        (Join-Path $ac 'apps\noctis-fixture')
    )) {
        [void][IO.Directory]::CreateDirectory($path)
    }
    foreach ($relative in 'install.ps1', 'uninstall.ps1', 'config\profiles.json', 'config\Install.Common.ps1', 'config\Install.Pure.ps1') {
        [IO.File]::Copy((Join-Path $source $relative), (Join-Path $project $relative))
    }
    $profilePath = Join-Path $project 'config\profiles.json'
    $profileData = Get-Content -LiteralPath $profilePath -Raw | ConvertFrom-Json
    if (!$profileData.PSObject.Properties['dlaa']) { $profileData | Add-Member -NotePropertyName dlaa -NotePropertyValue @() }
    $weatherEdit = @{ file = 'extension/weather_fx.ini'; section = 'BASIC'; key = 'IMPLEMENTATION'; value = 'noctis_realism' }
    $commonEdits = @(
        $weatherEdit,
        @{ file = 'video.ini'; section = 'VIDEO'; key = 'AASAMPLES'; value = '4' },
        @{ file = 'extension/smart_mirror.ini'; section = 'BASIC'; key = 'ENABLED'; value = '1' }
    )
    $mirror = @{ file = 'video.ini'; section = 'MIRROR'; key = 'SIZE'; value = '2048' }
    $profileData.balanced = $commonEdits + $mirror
    $profileData.quality = $commonEdits + @(
        @{ file = 'video.ini'; section = 'MIRROR'; key = 'SIZE'; value = '4096' },
        @{ file = 'extension/graphics_adjustments.ini'; section = 'ANTIALIASING'; key = 'CUSTOM_KERNEL'; value = '1' }
    )
    $profileData.performance = $commonEdits + @(
        $mirror,
        @{ file = 'extension/extra_fx.ini'; section = 'REFLECTIONS'; key = 'STEPS_HIZ'; value = '60' }
    )
    $profileData.dlaa = @(@{ file = 'video.ini'; section = 'VIDEO'; key = 'FIXTURE_DLAA'; value = '1' })
    $profileData | Add-Member -NotePropertyName fixture -NotePropertyValue @(
        @{ file = 'video.ini'; section = 'VIDEO'; key = 'FIXTURE_OTHER_PROFILE'; value = '1' }
    ) -Force
    $edits = @($profileData.balanced) + @($profileData.quality) + @($profileData.performance) + @($profileData.dlaa)
    $fixtureProfiles = [ordered]@{}
    foreach ($name in 'balanced', 'quality', 'performance', 'dlaa', 'fixture') { $fixtureProfiles[$name] = $profileData.$name }
    [IO.File]::WriteAllText($profilePath, ($fixtureProfiles | ConvertTo-Json -Depth 5), $utf8)
    foreach ($relative in ($edits.file | Select-Object -Unique)) {
        # Omit one file on purpose to exercise creation and removal of a missing override.
        if ($relative -eq 'extension/smart_mirror.ini') { continue }
        $original = Join-Path $CfgSource $relative
        Assert-Test ([IO.File]::Exists($original)) "Missing live config fixture: $original"
        [IO.File]::Copy($original, (Join-Path $cfg $relative))
    }
    $manifest = Join-Path $ac 'extension\config\data_manifest.ini'
    $cspText = "[VERSION]$($crlf)SHADERS_PATCH=0.3.2-preview67$($crlf)SHADERS_PATCH_BUILD=4372"
    [IO.File]::WriteAllText($manifest, $cspText, $utf8)
    $pureManifest = Join-Path $ac 'extension\weather\Pure LCS\manifest.ini'
    $pureText = "[ABOUT]$($crlf)VERSION=3.59"
    [IO.File]::WriteAllText($pureManifest, $pureText, $utf8)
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
    $pureStatePath = Join-Path $project 'state\pure.json'
    $backupPath = Join-Path $project 'backups'
    $zipPath = Join-Path $testRoot 'pure.zip'
    $zipEntries = [ordered]@{
        'Archive guide.txt' = 'fixture'
        'Pure 3.59/' = ''
        'Pure 3.59/manual.txt' = 'fixture'
        'Pure 3.59/extension/weather/Pure LCS/manifest.ini' = $pureText
        'Pure 3.59/apps/pure-fixture/new/nested/pure.txt' = 'installed'
        'Pure 3.59/apps/pure-fixture/same.txt' = 'same'
        'Pure 3.59/apps/pure-fixture/replace.txt' = 'pure'
        'Pure 3.59/apps/pure-fixture/restore.txt' = 'replacement'
        'Pure 3.59/apps/pure-fixture/empty/' = ''
        'Pure 3.59/apps/pure-fixture/skip.BAT' = 'fixture'
        'Pure 3.59/apps/pure-fixture/skip.cmd' = 'fixture'
        'Pure 3.59/apps/pure-fixture/skip.exe' = 'fixture'
        'Pure 3.59/apps/pure-fixture/skip.dll' = 'fixture'
        'Pure 3.59/apps/pure-fixture/skip.ps1' = 'fixture'
    }
    New-TestZip $zipPath $zipEntries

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

    [IO.File]::Delete($manifest)
    Assert-Refused { & $install -AcRoot $ac -CfgRoot $cfg -WhatIf } '*Could not read the CSP version and build*4372*'
    [IO.File]::WriteAllText($manifest, ($cspText.Replace('4372', '4302')), $utf8)
    Assert-Refused { & $install -AcRoot $ac -CfgRoot $cfg } '*build 4302*requires*4372*'
    [IO.File]::WriteAllText($manifest, $cspText, $utf8)
    [IO.File]::Delete($pureManifest)
    Assert-Refused { & $install -AcRoot $ac -CfgRoot $cfg } '*Pass -PureZip*'
    [IO.File]::WriteAllText($pureManifest, ($pureText.Replace('3.59', '3.58')), $utf8)
    Assert-Refused { & $install -AcRoot $ac -CfgRoot $cfg } '*Found Pure LCS 3.58*Pass -PureZip*'
    [IO.File]::WriteAllText($pureManifest, $pureText, $utf8)

    Assert-Refused { & $install -AcRoot $ac -CfgRoot $cfg -PureZip $zipPath } '*foreign file*'
    Assert-Test (!(Test-Path -LiteralPath $pureStatePath)) 'A mod payload conflict changed Pure state.'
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

    [IO.File]::WriteAllText($manifest, ($cspText.Replace('4372', '4302')), $utf8)
    [IO.File]::WriteAllText($pureManifest, ($pureText.Replace('3.59', '3.60')), $utf8)
    & $install -AcRoot $ac -CfgRoot $cfg -AllowOtherCsp -WhatIf -WarningVariable compatibilityWarnings
    Assert-Test ($compatibilityWarnings.Count -eq 2) 'Expected warnings for the CSP override and newer Pure version.'
    [IO.File]::WriteAllText($manifest, $cspText, $utf8)
    [IO.File]::WriteAllText($pureManifest, $pureText, $utf8)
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
    $recorded = Get-Content -LiteralPath $statePath -Raw | ConvertFrom-Json
    $videoKeys = ($recorded.Configs | Where-Object Path -eq 'video.ini').Keys.Key
    Assert-Test ($videoKeys -contains 'FIXTURE_DLAA' -and $videoKeys -contains 'FIXTURE_OTHER_PROFILE') 'The config plan skipped edits declared in another profile.'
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
    try { & $install -AcRoot $ac -CfgRoot $cfg -Profile performance -PureZip $zipPath | Out-Null }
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
    Assert-Test (!(Test-Path -LiteralPath $pureStatePath)) 'A failed mod transaction left Pure state.'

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

    [IO.File]::Delete($pureManifest)
    $pureApp = Join-Path $ac 'apps\pure-fixture'
    [void][IO.Directory]::CreateDirectory($pureApp)
    $same = Join-Path $pureApp 'same.txt'
    $replace = Join-Path $pureApp 'replace.txt'
    $restore = Join-Path $pureApp 'restore.txt'
    [IO.File]::WriteAllText($same, 'same', $utf8)
    [IO.File]::WriteAllText($replace, 'orig', $utf8)
    [IO.File]::WriteAllText($restore, 'original contents', $utf8)
    $beforePure = Get-TreeHashes $ac
    $beforePureBackups = Get-TreeHashes $backupPath
    & $install -AcRoot $ac -CfgRoot $cfg -FilesOnly -PureZip $zipPath -WhatIf
    Assert-TreeHashes $ac $beforePure
    Assert-TreeHashes $backupPath $beforePureBackups
    Assert-Test (!(Test-Path -LiteralPath $pureStatePath)) 'Pure WhatIf wrote state.'

    $badZip = Join-Path $testRoot 'traversal.zip'
    $zipEntries['Pure 3.59/../escape.txt'] = 'fixture'
    New-TestZip $badZip $zipEntries
    $zipEntries.Remove('Pure 3.59/../escape.txt')
    Assert-Refused { & $install -AcRoot $ac -CfgRoot $cfg -PureZip $badZip } '*Invalid path in the Pure zip*'
    Assert-Test (!(Test-Path -LiteralPath (Join-Path $testRoot 'escape.txt'))) 'A traversal entry escaped the AC root.'

    $overlapZip = Join-Path $testRoot 'overlap.zip'
    $zipEntries['Pure 3.59/apps/noctis-fixture/fixture.txt'] = 'fixture'
    New-TestZip $overlapZip $zipEntries
    $zipEntries.Remove('Pure 3.59/apps/noctis-fixture/fixture.txt')
    Assert-Refused { & $install -AcRoot $ac -CfgRoot $cfg -PureZip $overlapZip } '*overlaps a Noctis Realism or CSP file*'

    $oldZip = Join-Path $testRoot 'old-pure.zip'
    $zipEntries['Pure 3.59/extension/weather/Pure LCS/manifest.ini'] = $pureText.Replace('3.59', '3.58')
    New-TestZip $oldZip $zipEntries
    $zipEntries['Pure 3.59/extension/weather/Pure LCS/manifest.ini'] = $pureText
    Assert-Refused { & $install -AcRoot $ac -CfgRoot $cfg -PureZip $oldZip } '*manifest with VERSION 3.59 or newer*'

    $linkZip = Join-Path $testRoot 'link-pure.zip'
    New-TestZip $linkZip $zipEntries
    $editZip = [IO.Compression.ZipFile]::Open($linkZip, 'Update')
    try { $editZip.CreateEntry('Pure 3.59/apps/pure-fixture/link').ExternalAttributes = -1610612736 }
    finally { $editZip.Dispose() }
    Assert-Refused { & $install -AcRoot $ac -CfgRoot $cfg -PureZip $linkZip } '*link or special entry*'
    Assert-TreeHashes $ac $beforePure

    $fileLock = [IO.File]::Open($restore, 'Open', 'Read', 'Read')
    try { Assert-Refused { & $install -AcRoot $ac -CfgRoot $cfg -FilesOnly -PureZip $zipPath } '*Could not install Pure*restore.txt*' }
    finally { $fileLock.Dispose() }
    Assert-TreeHashes $ac $beforePure
    Assert-TreeHashes $backupPath $beforePureBackups
    Assert-Test (!(Test-Path -LiteralPath (Join-Path $pureApp 'new'))) 'Pure rollback left created directories.'
    Assert-Test (!(Test-Path -LiteralPath $pureStatePath)) 'Pure rollback left state.'

    & $install -AcRoot $ac -CfgRoot $cfg -FilesOnly -PureZip $zipPath | Out-Null
    $pureState = Get-Content -LiteralPath $pureStatePath -Raw | ConvertFrom-Json
    Assert-Test ($pureState.Files.Count -eq 4 -and !(($pureState.Files.Path) -contains 'apps\pure-fixture\same.txt')) 'Pure ownership includes skipped files or misses installed files.'
    Assert-Test ($pureState.Backups.Count -eq 2) 'Pure did not record both replacements.'
    Assert-Test ([IO.File]::ReadAllText($replace) -ceq 'pure') 'Pure did not replace a same-size file with a different CRC.'
    $replaceBackup = ($pureState.Backups | Where-Object Path -like '*\replace.txt').Backup
    Assert-Test ([IO.File]::ReadAllText((Join-Path $project $replaceBackup)) -ceq 'orig') 'Pure lost the overwritten original.'
    Assert-Test ((Get-ChildItem -LiteralPath $pureApp -Filter 'skip.*').Count -eq 0) 'Pure extracted blocked file types.'
    Assert-Test (!(Test-Path -LiteralPath (Join-Path $ac 'manual.txt')) -and
        !(Test-Path -LiteralPath (Join-Path $ac 'Archive guide.txt'))) 'Pure extracted a manual.'
    Assert-Test (Test-Path -LiteralPath (Join-Path $pureApp 'empty') -PathType Container) 'Pure did not create a recorded directory.'
    $installedPureState = (Get-FileHash -LiteralPath $pureStatePath).Hash
    & $install -AcRoot $ac -CfgRoot $cfg -FilesOnly -PureZip $zipPath | Out-Null
    Assert-Test ((Get-FileHash -LiteralPath $pureStatePath).Hash -eq $installedPureState) 'An identical Pure reinstall changed ownership.'

    $uninstallOutput = & $uninstall
    Assert-Test (@($uninstallOutput -like 'Pure was left in place*').Count -eq 1) 'Uninstall did not report leaving Pure in place.'
    Assert-Test (!(Test-Path -LiteralPath $statePath) -and (Test-Path -LiteralPath $pureManifest)) 'Default uninstall removed Pure or kept mod state.'
    [IO.File]::WriteAllText($replace, 'edit', $utf8)
    $pureBeforeRemoval = Get-TreeHashes $ac
    & $uninstall -RemovePure -WhatIf
    Assert-TreeHashes $ac $pureBeforeRemoval
    & $uninstall -RemovePure -WarningVariable pureWarnings | Out-Null
    Assert-Test ($pureWarnings -like '*Kept changed Pure file*replace.txt*') 'RemovePure did not warn about the changed file.'
    Assert-Test ([IO.File]::ReadAllText($replace) -ceq 'edit') 'RemovePure replaced the changed Pure file.'
    Assert-Test ([IO.File]::ReadAllText($restore) -ceq 'original contents') 'RemovePure did not restore an original file.'
    Assert-Test ((Test-Path -LiteralPath $pureStatePath) -and !(Test-Path -LiteralPath $pureManifest)) 'Partial Pure removal did not retain the correct state.'
    Assert-Test (!(Test-Path -LiteralPath (Join-Path $pureApp 'new')) -and
        !(Test-Path -LiteralPath (Join-Path $pureApp 'empty'))) 'RemovePure left empty directories.'
    [IO.File]::Delete($replace)
    & $uninstall -RemovePure | Out-Null
    Assert-Test (!(Test-Path -LiteralPath $pureStatePath)) 'Completed Pure removal left state.'
    Assert-TreeHashes $ac $beforePure

    [IO.File]::WriteAllText($pureManifest, $pureText, $utf8)
    & $install -AcRoot $ac -CfgRoot $cfg -FilesOnly | Out-Null
    $oldState = Get-Content -LiteralPath $statePath -Raw | ConvertFrom-Json
    $oldState.PSObject.Properties.Remove('Seed')
    [IO.File]::WriteAllText($statePath, ($oldState | ConvertTo-Json -Depth 10), $utf8)
    $seedRoot = Join-Path $project 'config\pure'
    $seedRelative = 'system\cfg\ppfilters\purelcs_scripts\Noctis_Realism_PPconfig.ini'
    $seed = Join-Path $ac $seedRelative
    [void][IO.Directory]::CreateDirectory($seedRoot)
    [void][IO.Directory]::CreateDirectory((Split-Path -Parent $seed))
    [IO.File]::WriteAllText((Join-Path $seedRoot 'balanced.ini'), 'balanced seed', $utf8)
    [IO.File]::WriteAllText((Join-Path $seedRoot 'dlaa.ini'), 'dlaa seed', $utf8)
    [IO.File]::WriteAllText($seed, 'untracked settings', $utf8)
    $seedBackups = Join-Path $backupPath "*\Ac\$seedRelative"
    & $install -AcRoot $ac -CfgRoot $cfg -FilesOnly | Out-Null
    Assert-Test ([IO.File]::ReadAllText($seed) -ceq 'balanced seed') 'FilesOnly did not seed from an old state.'
    Assert-Test ('untracked settings' -cin @(Get-Content -Path $seedBackups)) 'Install did not back up the untracked seed.'
    [IO.File]::WriteAllText($seed, 'user settings', $utf8)
    & $install -AcRoot $ac -CfgRoot $cfg -FilesOnly | Out-Null
    Assert-Test ([IO.File]::ReadAllText($seed) -ceq 'user settings') 'An unchanged source overwrote the user settings.'
    & $install -AcRoot $ac -CfgRoot $cfg -FilesOnly -Profile performance | Out-Null
    Assert-Test ([IO.File]::ReadAllText($seed) -ceq 'user settings') 'An absent seed source changed the user settings.'
    $beforeSeedUpgrade = (Get-FileHash -LiteralPath $statePath).Hash
    $fileLock = [IO.File]::Open($videoPath, 'Open', 'Read', 'Read')
    try { Assert-Refused { & $install -AcRoot $ac -CfgRoot $cfg -Profile dlaa } '*video.ini*permissions*' }
    finally { $fileLock.Dispose() }
    Assert-Test ([IO.File]::ReadAllText($seed) -ceq 'user settings') 'Seed rollback lost the user settings.'
    Assert-Test ((Get-FileHash -LiteralPath $statePath).Hash -eq $beforeSeedUpgrade) 'Seed rollback changed the recorded source.'
    & $install -AcRoot $ac -CfgRoot $cfg -Profile dlaa | Out-Null
    Assert-Test ([IO.File]::ReadAllText($seed) -ceq 'dlaa seed') 'The DLAA profile did not replace the seed.'
    Assert-Test ([IO.File]::ReadAllText($videoPath) -match '(?m)^FIXTURE_DLAA=1\r?$') 'The DLAA profile did not apply its INI edits.'
    Assert-Test ('user settings' -cin @(Get-Content -Path $seedBackups)) 'Changing the profile did not back up the edited seed.'
    [IO.File]::Delete($seed)
    & $install -AcRoot $ac -CfgRoot $cfg -FilesOnly -Profile dlaa | Out-Null
    Assert-Test ([IO.File]::ReadAllText($seed) -ceq 'dlaa seed') 'Reinstall did not restore a deleted seed.'
    [IO.File]::WriteAllText($seed, 'game settings', $utf8)
    & $uninstall | Out-Null
    Assert-Test (!(Test-Path -LiteralPath $seed)) 'Uninstall did not remove the seed.'
    Assert-Test ('game settings' -cin @(Get-Content -Path $seedBackups)) 'Uninstall did not back up the edited seed.'
    Assert-TreeHashes $cfg $baseline
    Write-Output 'PASS: game guard, collision refusal, WhatIf, files-only install, compatibility checks, upgrades, rollback, profile changes, config restore, Pure install and removal, and seed handling.'
} finally {
    $resolved = [IO.Path]::GetFullPath($testRoot)
    if ([IO.Path]::GetDirectoryName($resolved) -eq $temp -and
        [IO.Path]::GetFileName($resolved) -match '^NoctisRealism-Test-[a-f0-9]{32}$' -and
        [IO.Directory]::Exists($resolved)) {
        [IO.Directory]::Delete($resolved, $true)
    }
}
