#Requires -Version 5.1
[CmdletBinding(SupportsShouldProcess)]
param(
    [ValidateSet('balanced', 'quality', 'performance')][string]$Profile = 'balanced',
    [string]$AcRoot = 'C:\Program Files (x86)\Steam\steamapps\common\assettocorsa',
    [string]$CfgRoot = (Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'Assetto Corsa\cfg'),
    [switch]$FilesOnly
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'config\Install.Common.ps1')

Assert-GameClosed
$AcRoot = Get-InstallRoot $AcRoot
$CfgRoot = Get-InstallRoot $CfgRoot
$statePath = Join-InstallPath $PSScriptRoot 'state/install.json'
$lock = Enter-InstallLock $statePath
try {
    $state = Read-InstallState $statePath
    if ($state -and ($state.AcRoot -ne $AcRoot -or $state.CfgRoot -ne $CfgRoot)) {
        throw 'Existing install state is for different roots. Use those roots or uninstall from them first.'
    }
    if (!$state) {
        $state = [pscustomobject]@{
            Version = 1; Installed = $true; Profile = $null; AcRoot = $AcRoot; CfgRoot = $CfgRoot
            Files = @(); Configs = @(); Dirs = @(); CreatedStateDir = $false
        }
    }

    $manifest = Join-InstallPath $AcRoot 'extension/config/data_manifest.ini'
    $manifestIni = Read-Ini (Read-InstallBytes $manifest)
    $version = @(Find-IniKey $manifestIni 'VERSION' 'SHADERS_PATCH' | ForEach-Object { $_.Value }) | Select-Object -Last 1
    if (!$version) { Write-Warning 'CSP version could not be read from extension/config/data_manifest.ini. Expected 0.3.1.' }
    elseif ($version -ne '0.3.1') { Write-Warning "Found CSP $version. The profiles target 0.3.1." }

    $modRoot = Join-InstallPath $PSScriptRoot 'mod'
    if (![IO.Directory]::Exists($modRoot)) { throw "Mod directory does not exist: $modRoot" }
    $payload = @(Get-PayloadFiles $modRoot)
    $oldFiles = @{}
    foreach ($file in $state.Files) { $oldFiles[$file.Path] = $file }
    $fileChanges = [Collections.Generic.List[object]]::new()
    $newFiles = [Collections.Generic.List[object]]::new()
    foreach ($source in $payload) {
        $relative = $source.FullName.Substring($modRoot.Length).TrimStart('\')
        $destination = Join-InstallPath $AcRoot $relative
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
    $obsolete = 0
    foreach ($file in $oldFiles.Values) {
        $destination = Join-InstallPath $AcRoot $file.Path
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
        $allEdits = @($profiles.balanced) + @($profiles.quality) + @($profiles.performance)
        $selected = @($profiles.$Profile)
        $editCount = $selected.Count
        $configs = [ordered]@{}
        foreach ($config in $state.Configs) { $configs[$config.Path] = $config }
        $configPaths = @($configs.Keys) + @($allEdits.file)
        foreach ($relative in ($configPaths | Select-Object -Unique)) {
            $destination = Join-InstallPath $CfgRoot $relative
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
    if (!$PSCmdlet.ShouldProcess("$AcRoot and $CfgRoot", "Install Noctis Realism ($mode), $summary")) { return }
    $backup = Save-ConfigBackups $PSScriptRoot $CfgRoot $configChanges
    $batches = @(@{ Kind = 'Ac'; Items = $fileChanges })
    if (!$FilesOnly) { $batches += @{ Kind = 'Cfg'; Items = $configChanges } }
    Invoke-InstallChanges $batches $statePath $state @{ Ac = $AcRoot; Cfg = $CfgRoot }
    Write-Output "Installed Noctis Realism ($mode). $summary."
    if ($backup) { Write-Output "Config backups: $backup" }
} finally {
    $lock.ReleaseMutex()
    $lock.Dispose()
}
