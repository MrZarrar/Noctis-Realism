#Requires -Version 5.1
[CmdletBinding(SupportsShouldProcess)]
param(
    [ValidateSet('balanced', 'quality', 'performance', 'dlaa')][string]$Profile = 'balanced',
    [string]$AcRoot = 'C:\Program Files (x86)\Steam\steamapps\common\assettocorsa',
    [string]$CfgRoot = (Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'Assetto Corsa\cfg'),
    [switch]$FilesOnly,
    [switch]$AllowOtherCsp,
    [ValidateNotNullOrEmpty()][string]$PureZip
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'config\Install.Common.ps1')
. (Join-Path $PSScriptRoot 'config\Install.Pure.ps1')

Assert-GameClosed
$AcRoot = Get-InstallRoot $AcRoot
$CfgRoot = Get-InstallRoot $CfgRoot
$statePath = Join-InstallPath $PSScriptRoot 'state/install.json'
$pureStatePath = Join-InstallPath $PSScriptRoot 'state/pure.json'
$lock = Enter-InstallLock $statePath
$zip = $null
try {
    $state = Read-InstallState $statePath
    if ($state -and ($state.AcRoot -ne $AcRoot -or $state.CfgRoot -ne $CfgRoot)) {
        throw 'Existing install state is for different roots. Use those roots or uninstall from them first.'
    }
    if (!$state) {
        $state = [pscustomobject]@{
            Version = 1; Installed = $true; Profile = $null; AcRoot = $AcRoot; CfgRoot = $CfgRoot
            Files = @(); Configs = @(); Dirs = @(); CreatedStateDir = $false; Seed = $null
        }
    }

    Assert-CspVersion $AcRoot $AllowOtherCsp.IsPresent
    Assert-InstalledPure $AcRoot ([bool]$PureZip)
    $pureState = Read-PureState $pureStatePath
    if ($pureState -and $pureState.AcRoot -ne $AcRoot) {
        throw 'Existing Pure install state is for a different AC root. Use that root or remove Pure from it first.'
    }
    $protectedPaths = [Collections.Generic.List[string]]::new()
    $protectedPaths.Add([IO.Path]::Combine($AcRoot, $cspManifestPath))
    $protectedPaths.Add([IO.Path]::Combine($AcRoot, $installSeedPath))

    $modRoot = Join-InstallPath $PSScriptRoot 'mod'
    if (![IO.Directory]::Exists($modRoot)) { throw "Mod directory does not exist: $modRoot" }
    $payload = @(Get-PayloadFiles $modRoot)
    $oldFiles = @{}
    foreach ($file in $state.Files) { $oldFiles[$file.Path] = $file }
    $fileChanges = [Collections.Generic.List[object]]::new()
    $newFiles = [Collections.Generic.List[object]]::new()
    foreach ($source in $payload) {
        $relative = $source.FullName.Substring($modRoot.Length).TrimStart('\')
        if ($relative -eq $installSeedPath) { continue }
        $destination = Join-InstallPath $AcRoot $relative
        $protectedPaths.Add($destination)
        $before = Read-InstallBytes $destination
        $old = $oldFiles[$relative]
        if ($null -ne $before -and !$old) { throw "Refusing to overwrite a foreign file: $destination" }
        $after = [IO.File]::ReadAllBytes($source.FullName)
        $hash = Get-ByteHash $after
        $currentHash = if ($null -ne $before) { Get-ByteHash $before }
        if ($currentHash -and $currentHash -cne $old.SHA256 -and $currentHash -cne $hash) {
            throw "Refusing to overwrite a modified installed file: $destination"
        }
        if ($currentHash -cne $hash) {
            $fileChanges.Add([pscustomobject]@{ Path = $destination; Before = $before; After = $after })
        }
        $newFiles.Add([pscustomobject]@{ Path = $relative; SHA256 = $hash })
        $oldFiles.Remove($relative)
    }
    $seedChange = $null
    $seedSource = Join-InstallPath $PSScriptRoot "config/pure/$Profile.ini"
    if ([IO.File]::Exists($seedSource)) {
        $seedPath = Join-InstallPath $AcRoot $installSeedPath
        $after = [IO.File]::ReadAllBytes($seedSource)
        $hash = Get-ByteHash $after
        $before = Read-InstallBytes $seedPath
        if ($null -eq $before -or !$state.Seed -or $state.Seed.SourceSHA256 -cne $hash) {
            $seedChange = [pscustomobject]@{ Path = $seedPath; Before = $before; After = $after }
            $fileChanges.Add($seedChange)
            $state.Seed = [pscustomobject]@{ Path = $installSeedPath; SourceSHA256 = $hash }
        }
        $oldFiles.Remove($installSeedPath)
    } elseif ($state.Seed) {
        $oldFiles.Remove($installSeedPath)
    }
    $obsolete = 0
    foreach ($file in $oldFiles.Values) {
        $destination = Join-InstallPath $AcRoot $file.Path
        $protectedPaths.Add($destination)
        $before = Read-InstallBytes $destination
        if ($null -eq $before) { continue }
        if ((Get-ByteHash $before) -cne $file.SHA256) {
            throw "Refusing to remove a modified obsolete file: $destination"
        }
        $fileChanges.Add([pscustomobject]@{ Path = $destination; Before = $before; After = $null })
        $obsolete++
    }
    $state.Files = @($newFiles.ToArray())

    $configChanges = [Collections.Generic.List[object]]::new()
    $editCount = 0
    $restoredCount = 0
    if (!$FilesOnly) {
        $profiles = [IO.File]::ReadAllText((Join-Path $PSScriptRoot 'config\profiles.json')) | ConvertFrom-Json
        $allEdits = @($profiles.PSObject.Properties | ForEach-Object { $_.Value })
        if (!$profiles.PSObject.Properties[$Profile]) { throw "Profile '$Profile' is missing from config/profiles.json." }
        $selected = @($profiles.$Profile)
        $editCount = $selected.Count
        $configs = [ordered]@{}
        foreach ($config in $state.Configs) { $configs[$config.Path] = $config }
        $configPaths = @($configs.Keys) + @($allEdits.file)
        foreach ($relative in ($configPaths | Select-Object -Unique)) {
            $destination = Join-InstallPath $CfgRoot $relative
            $protectedPaths.Add($destination)
            $before = Read-InstallBytes $destination
            $ini = Read-Ini $before
            $config = $configs[$relative]
            if (!$config) {
                $config = [pscustomobject]@{
                    Path = $relative; Existed = ($null -ne $before); CreatedSections = @(); Keys = @()
                }
                $configs[$relative] = $config
            }
            $records = @{}
            foreach ($record in $config.Keys) { $records["$($record.Section)/$($record.Key)"] = $record }
            foreach ($edit in ($allEdits | Where-Object file -eq $relative)) {
                $id = "$($edit.section)/$($edit.key)"
                if ($records.ContainsKey($id)) { continue }
                $record = [pscustomobject]@{
                    Section = $edit.section; Key = $edit.key; Active = $false; SetValue = $null
                    Original = @(Find-IniKey $ini $edit.section $edit.key | ForEach-Object { $_.Value })
                }
                $records[$id] = $record
                $config.Keys += $record
            }
            $desired = @{}
            foreach ($edit in ($selected | Where-Object file -eq $relative)) {
                $id = "$($edit.section)/$($edit.key)"
                if ($desired.ContainsKey($id)) { throw "Duplicate profile edit: $relative $id" }
                $desired[$id] = $edit
            }
            foreach ($record in $config.Keys) {
                if ($record.Active -and !$desired.ContainsKey("$($record.Section)/$($record.Key)")) {
                    [void](Restore-IniKey $ini $config $record $true)
                    $record.Active = $false
                    $record.SetValue = $null
                    $restoredCount++
                }
            }
            foreach ($edit in ($selected | Where-Object file -eq $relative)) {
                Set-IniKey $ini $config $edit
                $record = $records["$($edit.section)/$($edit.key)"]
                $record.Active = $true
                $record.SetValue = $edit.value
            }
            Clear-IniSections $ini $config
            Add-IniChange $configChanges $destination $before $ini $config
        }
        $state.Configs = @($configs.Values)
        $state.Profile = $Profile
    }

    $mode = if ($FilesOnly) { 'files only' } else { $Profile }
    $summary = "$($newFiles.Count) mod files, $obsolete obsolete files, $editCount profile keys, $restoredCount retired keys"
    if ($seedChange) { $summary += ', 1 Pure filter config seeded' }
    if ($PureZip) {
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        $zipPath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($PureZip)
        $zip = [IO.Compression.ZipFile]::OpenRead($zipPath)
        $purePlan = Get-PurePlan $zip $zipPath $AcRoot $protectedPaths
        $summary += ", Pure zip with $($purePlan.Count) install entries"
    }
    if (!$PSCmdlet.ShouldProcess("$AcRoot and $CfgRoot", "Install Noctis Realism ($mode), $summary")) { return }
    $batches = @(@{ Kind = 'Ac'; Items = $fileChanges })
    if (!$FilesOnly) { $batches += @{ Kind = 'Cfg'; Items = $configChanges } }
    $pureUndo = if ($PureZip) {
        Install-Pure $purePlan $pureStatePath $pureState $PSScriptRoot $AcRoot $state.CreatedStateDir
    }
    try {
        $backup = Save-InstallBackups $PSScriptRoot $CfgRoot $configChanges $seedChange
        if ($PureZip) {
            $pureState = Read-PureState $pureStatePath
            if ($pureState -and $pureState.CreatedStateDir) { $state.CreatedStateDir = $true }
        }
        Invoke-InstallChanges $batches $statePath $state @{ Ac = $AcRoot; Cfg = $CfgRoot }
    } catch {
        if ($pureUndo) { Undo-PureChanges $pureUndo }
        throw
    }
    Write-Output "Installed Noctis Realism ($mode). $summary."
    if ($backup) { Write-Output "Config backups: $backup" }
} finally {
    if ($zip) { $zip.Dispose() }
    $lock.ReleaseMutex()
    $lock.Dispose()
}
