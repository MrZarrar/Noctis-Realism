#Requires -Version 5.1
[CmdletBinding(SupportsShouldProcess)]
param(
    [string]$AcRoot,
    [string]$CfgRoot,
    [switch]$Force
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'config\Install.Common.ps1')

Assert-GameClosed
$statePath = Join-InstallPath $PSScriptRoot 'state/install.json'
$lock = Enter-InstallLock $statePath
try {
    $state = Read-InstallState $statePath
    if (!$state) {
        Write-Output 'No Noctis Realism install state was found.'
        return
    }
    if (!$AcRoot) { $AcRoot = $state.AcRoot }
    if (!$CfgRoot) { $CfgRoot = $state.CfgRoot }
    $AcRoot = Get-InstallRoot $AcRoot
    $CfgRoot = Get-InstallRoot $CfgRoot
    if ($state.AcRoot -ne $AcRoot -or $state.CfgRoot -ne $CfgRoot) {
        throw 'The specified roots differ from the recorded installation.'
    }

    $keptFiles = [Collections.Generic.List[object]]::new()
    $keptConfigs = [Collections.Generic.List[object]]::new()
    $fileChanges = [Collections.Generic.List[object]]::new()
    $configChanges = [Collections.Generic.List[object]]::new()
    $restored = 0
    $keptKeys = 0
    foreach ($file in $state.Files) {
        $path = Join-InstallPath $AcRoot $file.Path
        $before = Read-InstallBytes $path
        if ($null -eq $before) { continue }
        if (!$Force -and (Get-ByteHash $before) -cne $file.SHA256) {
            $keptFiles.Add($file)
            Write-Warning "Kept modified mod file: $($file.Path)"
        } else {
            $fileChanges.Add([pscustomobject]@{ Path = $path; Before = $before; After = $null })
        }
    }
    foreach ($config in $state.Configs) {
        if (!($config.Keys | Where-Object Active)) { continue }
        $path = Join-InstallPath $CfgRoot $config.Path
        $before = Read-InstallBytes $path
        $ini = Read-Ini $before
        $pending = [Collections.Generic.List[object]]::new()
        foreach ($record in $config.Keys) {
            if (!$record.Active) { continue }
            if (Restore-IniKey $ini $config $record $Force.IsPresent) {
                $restored++
            } else {
                $pending.Add($record)
                $keptKeys++
                Write-Warning "Kept changed setting: $($config.Path) [$($record.Section)] $($record.Key)"
            }
        }
        Clear-IniSections $ini $config
        Add-IniChange $configChanges $path $before $ini $config
        if ($pending.Count) {
            $config.Keys = @($pending.ToArray())
            $keptConfigs.Add($config)
        }
    }

    $state.Files = @($keptFiles.ToArray())
    $state.Configs = @($keptConfigs.ToArray())
    $state.Installed = ($keptFiles.Count -gt 0 -or $keptKeys -gt 0)
    $summary = "$($fileChanges.Count) mod files removed, $restored config keys restored, $($keptFiles.Count) changed files and $keptKeys changed keys kept"
    if (!$PSCmdlet.ShouldProcess("$AcRoot and $CfgRoot", "Uninstall Noctis Realism ($summary)")) { return }
    $backup = Save-ConfigBackups $PSScriptRoot $CfgRoot $configChanges
    $batches = @(@{ Kind = 'Ac'; Items = $fileChanges }, @{ Kind = 'Cfg'; Items = $configChanges })
    Invoke-InstallChanges $batches $statePath $state @{ Ac = $AcRoot; Cfg = $CfgRoot }
    Write-Output "Uninstalled Noctis Realism. $summary."
    if ($backup) { Write-Output "Config backups: $backup" }
} finally {
    $lock.ReleaseMutex()
    $lock.Dispose()
}
