$pureManifestPath = 'extension\weather\Pure LCS\manifest.ini'
$requiredPureVersion = [version]'3.59'

function Read-PureVersion($Stream) {
    $reader = [IO.StreamReader]::new($Stream)
    try {
        $about = $false
        $value = $null
        while ($null -ne ($line = $reader.ReadLine())) {
            if ($line -match '^\s*\[([^\]]+)\]\s*(?:[;#].*)?$') {
                $about = $Matches[1].Trim() -eq 'ABOUT'
            } elseif ($about -and $line -match '^\s*VERSION\s*=\s*([^;#]*)') {
                $value = $Matches[1].Trim().Trim('"', "'")
            }
        }
        $version = $null
        if ([version]::TryParse($value, [ref]$version)) { return $version }
    } finally { $reader.Dispose() }
}

function Assert-PureVersion($Version, $Source) {
    if ($null -eq $Version -or $Version -lt $requiredPureVersion) {
        if ($Source) { throw "The Pure zip must contain a readable Pure LCS manifest with VERSION 3.59 or newer: $Source" }
        $found = if ($Version) { "Found Pure LCS $Version." } else { 'Could not read an installed Pure LCS version.' }
        throw "$found Pure LCS 3.59 or newer is required. Pass -PureZip ""<path to your own Pure 3.59 zip>""."
    }
    if ($Version -gt $requiredPureVersion) { Write-Warning "Found Pure LCS $Version. This filter targets Pure LCS 3.59." }
}

function Assert-InstalledPure($AcRoot, [bool]$HasZip) {
    $path = Join-InstallPath $AcRoot $pureManifestPath
    $version = $null
    if ([IO.File]::Exists($path)) {
        try { $version = Read-PureVersion ([IO.File]::OpenRead($path)) }
        catch [IO.IOException], [UnauthorizedAccessException] {}
    }
    if (!$HasZip -or ($version -and $version -gt $requiredPureVersion)) { Assert-PureVersion $version $null }
}

function Read-PureState($Path) {
    if ([IO.Directory]::Exists($Path)) { throw "Expected a Pure state file, found a directory: $Path" }
    if (![IO.File]::Exists($Path)) { return $null }
    $state = [IO.File]::ReadAllText($Path) | ConvertFrom-Json
    if ($state.Version -ne 1 -or !$state.AcRoot -or !$state.PSObject.Properties['Files'] -or
        !$state.PSObject.Properties['Dirs'] -or !$state.PSObject.Properties['Backups']) {
        throw "Unrecognised Pure install state: $Path"
    }
    return $state
}

function Get-PurePlan($Zip, $ZipPath, $AcRoot, $ProtectedPaths) {
    $manifestEntries = @($Zip.Entries | Where-Object {
        $_.FullName.Replace('/', '\') -like "*\$pureManifestPath" -and
        ($_.FullName -split '[\\/]').Count -eq 5
    })
    if ($manifestEntries.Count -ne 1 -or $manifestEntries[0].Length -gt 64KB) {
        Assert-PureVersion $null $ZipPath
    }
    $top = ($manifestEntries[0].FullName -split '[\\/]')[0]
    $items = [Collections.Generic.List[object]]::new()
    $paths = @{}
    $seen = @{}
    $required = [long]1GB
    foreach ($entry in $Zip.Entries) {
        $required += $entry.Length
        $name = $entry.FullName.Replace('/', '\')
        $mode = ($entry.ExternalAttributes -shr 16) -band 0xF000
        if (($mode -ne 0 -and $mode -ne 0x8000 -and $mode -ne 0x4000) -or
            ($entry.ExternalAttributes -band [int][IO.FileAttributes]::ReparsePoint)) {
            throw "The Pure zip contains a link or special entry: $name"
        }
        $directory = $name.EndsWith('\')
        $parts = ($name -replace '\\$', '') -split '\\'
        # Validate skipped entries as well as installed paths.
        if ([IO.Path]::IsPathRooted($name) -or ($parts | Where-Object {
            !$_ -or $_.TrimEnd(' ', '.') -cne $_ -or $_.IndexOfAny([IO.Path]::GetInvalidFileNameChars()) -ge 0
        })) { throw "Invalid path in the Pure zip: $name" }
        if ($parts.Count -eq 1) { continue }
        if ($parts[0] -ne $top) { throw "Unexpected top folder in the Pure zip: $name" }
        if (!$directory -and [IO.Path]::GetExtension($name) -in '.bat', '.cmd', '.exe', '.dll', '.ps1') { continue }
        if (!$directory -and $parts.Count -eq 2) { continue }

        $relative = $parts[1..($parts.Count - 1)] -join '\'
        $path = Join-InstallPath $AcRoot $relative
        if ($seen.ContainsKey($path)) { throw "Duplicate Pure zip path: $relative" }
        $seen[$path] = $true
        if (($paths.ContainsKey($path) -and !$directory) -or
            ($directory -and [IO.File]::Exists($path)) -or (!$directory -and [IO.Directory]::Exists($path))) {
            throw "Conflicting Pure zip destination: $path"
        }
        $paths[$path] = $directory
        $parent = [IO.Path]::GetDirectoryName($path)
        while ($parent -and $parent.TrimEnd('\') -ne $AcRoot.TrimEnd('\')) {
            if ($paths.ContainsKey($parent) -and !$paths[$parent]) { throw "Conflicting Pure zip path: $parent" }
            $paths[$parent] = $true
            $parent = [IO.Path]::GetDirectoryName($parent)
        }
        $items.Add([pscustomobject]@{ Entry = $entry; Path = $path; Relative = $relative; Directory = $directory })
    }
    foreach ($protected in $ProtectedPaths) {
        if ($paths.ContainsKey($protected)) { throw "The Pure zip overlaps a Noctis Realism or CSP file: $protected" }
        $parent = [IO.Path]::GetDirectoryName($protected)
        while ($parent) {
            if ($paths.ContainsKey($parent) -and !$paths[$parent]) {
                throw "The Pure zip overlaps a Noctis Realism or CSP path: $parent"
            }
            $parent = [IO.Path]::GetDirectoryName($parent)
        }
    }
    Assert-PureVersion (Read-PureVersion ($manifestEntries[0].Open())) $ZipPath
    $drive = [IO.DriveInfo]::new([IO.Path]::GetPathRoot($AcRoot))
    if ($drive.AvailableFreeSpace -lt $required) {
        throw "Pure needs $required bytes free on $($drive.Name), including 1 GB of working space."
    }
    return ,$items
}

function Get-PureFileCrc($Path) {
    # Windows PowerShell runs on .NET Framework, which has a buffered CRC32 implementation.
    $helper = [IO.Compression.ZipArchiveEntry].Assembly.GetType('System.IO.Compression.Crc32Helper')
    $flags = [Reflection.BindingFlags]'Static, Public, NonPublic'
    $types = [type[]]@([uint32], [byte[]], [int], [int])
    $method = if ($helper) { $helper.GetMethod('UpdateCrc32', $flags, $null, $types, $null) }
    if ($method) {
        $stream = [IO.File]::OpenRead($Path)
        try {
            $buffer = [byte[]]::new(131072)
            $crc = [uint32]0
            while (($count = $stream.Read($buffer, 0, $buffer.Length)) -gt 0) {
                $crc = $method.Invoke($null, @($crc, $buffer, 0, $count))
            }
            return $crc
        } finally { $stream.Dispose() }
    }
    # Newer PowerShell versions ship a CRC32 provider.
    Add-Type -AssemblyName System.IO.Hashing
    $stream = [IO.File]::OpenRead($Path)
    try {
        $crc = [System.IO.Hashing.Crc32]::new()
        $crc.Append($stream)
        return $crc.GetCurrentHashAsUInt32()
    } finally { $stream.Dispose() }
}

function Get-PureEntryCrc($Entry) {
    if ($Entry.PSObject.Properties['Crc32']) { return $Entry.Crc32 }
    $field = $Entry.GetType().GetField('_crc32', [Reflection.BindingFlags]'Instance, NonPublic')
    return $field.GetValue($Entry)
}

function Copy-PureEntry($Entry, $Temp) {
    $sha = [Security.Cryptography.SHA256]::Create()
    try {
        $inputStream = $Entry.Open()
        try {
            $outputStream = [IO.File]::Open($Temp, 'CreateNew', 'Write', 'None')
            try {
                $buffer = [byte[]]::new(131072)
                $length = [long]0
                while (($count = $inputStream.Read($buffer, 0, $buffer.Length)) -gt 0) {
                    $length += $count
                    if ($length -gt $Entry.Length) { throw 'The entry is larger than its recorded size.' }
                    $outputStream.Write($buffer, 0, $count)
                    [void]$sha.TransformBlock($buffer, 0, $count, $null, 0)
                }
                if ($length -ne $Entry.Length) { throw 'The entry did not match its recorded size.' }
                [void]$sha.TransformFinalBlock($buffer, 0, 0)
                return [BitConverter]::ToString($sha.Hash).Replace('-', '').ToLowerInvariant()
            } finally { $outputStream.Dispose() }
        } finally { $inputStream.Dispose() }
    } finally { $sha.Dispose() }
}

function Add-PureDirectories($Directory, $Undo) {
    if ([IO.Directory]::Exists($Directory)) { return }
    Add-PureDirectories ([IO.Path]::GetDirectoryName($Directory)) $Undo
    [void][IO.Directory]::CreateDirectory($Directory)
    $Undo.Add(@{ Kind = 'DeleteDir'; Path = $Directory })
    $Directory
}

function Move-PurePath($From, $To) {
    if ([IO.Path]::GetPathRoot($From) -eq [IO.Path]::GetPathRoot($To)) {
        [IO.File]::Move($From, $To)
        return
    }
    # Stage cross-drive copies so a failed copy or source removal leaves the original in place.
    $temp = New-PureTempPath $To
    try {
        [IO.File]::Copy($From, $temp)
        [IO.File]::Move($temp, $To)
        try { [IO.File]::Delete($From) }
        catch {
            [IO.File]::Delete($To)
            throw
        }
    } finally {
        if ([IO.File]::Exists($temp)) { [IO.File]::Delete($temp) }
    }
}

function Move-PureFile($From, $To, $Undo) {
    Move-PurePath $From $To
    $Undo.Add(@{ Kind = 'Move'; Path = $To; Destination = $From })
}

function Undo-PureChanges($Undo) {
    for ($i = $Undo.Count - 1; $i -ge 0; $i--) {
        $step = $Undo[$i]
        try {
            switch ($step.Kind) {
                'Move'      { Move-PurePath $step.Path $step.Destination }
                'Delete'    { [IO.File]::Delete($step.Path) }
                'DeleteDir' { [IO.Directory]::Delete($step.Path) }
                'CreateDir' { [void][IO.Directory]::CreateDirectory($step.Path) }
                'State'     { Set-InstallBytes $step.Path $step.Before $true }
            }
        } catch { Write-Warning "Could not roll back Pure path '$($step.Path)': $($_.Exception.Message)" }
    }
}

function New-PureTempPath($Path) {
    [IO.Path]::Combine([IO.Path]::GetDirectoryName($Path), '.noctis-pure-' + [Guid]::NewGuid().ToString('N') + '.tmp')
}

function Install-Pure($Plan, $StatePath, $State, $Project, $AcRoot, [bool]$OwnsStateDir) {
    $undo = [Collections.Generic.List[object]]::new()
    $stateDir = [IO.Path]::GetDirectoryName($StatePath)
    if (!$State) {
        $State = [pscustomobject]@{
            Version = 1; AcRoot = $AcRoot; Files = @(); Dirs = @(); Backups = @()
            CreatedStateDir = ($OwnsStateDir -or ![IO.Directory]::Exists($stateDir))
        }
    }
    $files = @{}
    foreach ($file in $State.Files) { $files[$file.Path] = $file }
    $stamp = [DateTime]::UtcNow.ToString('yyyyMMddTHHmmss.fffffffZ')
    $index = 0
    $path = $StatePath
    try {
        foreach ($item in $Plan) {
            $path = Join-InstallPath $AcRoot $item.Relative
            $index++
            Write-Progress -Activity 'Installing Pure' -Status $item.Relative -PercentComplete (100 * $index / $Plan.Count)
            $parent = if ($item.Directory) { $path } else { [IO.Path]::GetDirectoryName($path) }
            foreach ($dir in (Add-PureDirectories $parent $undo)) {
                $State.Dirs += $dir.Substring($AcRoot.Length).TrimStart('\')
            }
            if ($item.Directory) { continue }
            $existing = [IO.FileInfo]::new($path)
            if ($existing.Exists -and $existing.Length -eq $item.Entry.Length -and
                (Get-PureFileCrc $path) -eq (Get-PureEntryCrc $item.Entry)) { continue }
            $temp = New-PureTempPath $path
            try {
                $hash = Copy-PureEntry $item.Entry $temp
                if ($existing.Exists) {
                    $relativeBackup = "backups\pure-$stamp\$($item.Relative)"
                    $backup = Join-InstallPath $Project $relativeBackup
                    $null = Add-PureDirectories ([IO.Path]::GetDirectoryName($backup)) $undo
                    Move-PureFile $path $backup $undo
                    $State.Backups += [pscustomobject]@{
                        Path = $item.Relative; Backup = $relativeBackup
                        Restore = !$files.ContainsKey($item.Relative)
                    }
                }
                [IO.File]::Move($temp, $path)
                $undo.Add(@{ Kind = 'Delete'; Path = $path })
                $files[$item.Relative] = [pscustomobject]@{ Path = $item.Relative; Length = $item.Entry.Length; SHA256 = $hash }
            } finally {
                if ([IO.File]::Exists($temp)) { [IO.File]::Delete($temp) }
            }
        }
        if ($undo.Count) {
            $path = $StatePath
            $before = Read-InstallBytes $StatePath
            $State.Files = @($files.Values)
            $null = Add-PureDirectories $stateDir $undo
            $json = ($State | ConvertTo-Json -Depth 10) + [Environment]::NewLine
            Set-InstallBytes $StatePath ([Text.Encoding]::UTF8.GetBytes($json)) ($null -ne $before)
            $undo.Add(@{ Kind = 'State'; Path = $StatePath; Before = $before })
        }
    } catch {
        Undo-PureChanges $undo
        throw "Could not install Pure at '$path'. $($_.Exception.Message)"
    } finally { Write-Progress -Activity 'Installing Pure' -Completed }
    return ,$undo
}

function Remove-Pure($Project, $StatePath, $State) {
    $undo = [Collections.Generic.List[object]]::new()
    $staged = [Collections.Generic.List[string]]::new()
    $kept = @{}
    $stage = Join-InstallPath $State.AcRoot ('.noctis-pure-' + [Guid]::NewGuid().ToString('N') + '.tmp')
    $path = $StatePath
    try {
        foreach ($file in $State.Files) {
            $path = Join-InstallPath $State.AcRoot $file.Path
            $info = [IO.FileInfo]::new($path)
            if ([IO.Directory]::Exists($path) -or ($info.Exists -and
                ($info.Length -ne $file.Length -or (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash -ne $file.SHA256))) {
                $kept[$file.Path] = $file
                Write-Warning "Kept changed Pure file: $($file.Path)"
            } elseif ($info.Exists) {
                $null = Add-PureDirectories $stage $undo
                $temp = Join-InstallPath $stage ([string]$staged.Count)
                Move-PureFile $path $temp $undo
                $staged.Add($temp)
            }
        }
        $pending = @()
        foreach ($record in $State.Backups) {
            if ($kept.ContainsKey($record.Path)) { $pending += $record; continue }
            if (!$record.Restore) { continue }
            $path = Join-InstallPath $State.AcRoot $record.Path
            $backup = Join-InstallPath $Project $record.Backup
            $null = Add-PureDirectories ([IO.Path]::GetDirectoryName($path)) $undo
            Move-PureFile $backup $path $undo
        }
        $dirs = @()
        foreach ($relative in ($State.Dirs | Sort-Object { $_.Length } -Descending)) {
            $path = Join-InstallPath $State.AcRoot $relative
            if (![IO.Directory]::Exists($path)) { continue }
            if ([IO.Directory]::GetFileSystemEntries($path).Length) { $dirs += $relative; continue }
            [IO.Directory]::Delete($path)
            $undo.Add(@{ Kind = 'CreateDir'; Path = $path })
        }
        $State.Files = @($kept.Values)
        $State.Backups = $pending
        $State.Dirs = $dirs
        $path = $StatePath
        if (!$kept.Count -and !$pending.Count -and !$dirs.Count) {
            Set-InstallBytes $StatePath $null $true
        } else {
            $json = ($State | ConvertTo-Json -Depth 10) + [Environment]::NewLine
            Set-InstallBytes $StatePath ([Text.Encoding]::UTF8.GetBytes($json)) $true
        }
    } catch {
        Undo-PureChanges $undo
        throw "Could not remove Pure at '$path'. $($_.Exception.Message)"
    }
    if ($staged.Count) {
        try {
            foreach ($temp in $staged) { [IO.File]::Delete($temp) }
            [IO.Directory]::Delete($stage)
        } catch {
            Write-Warning "Could not clean up Pure uninstall files in '$stage': $($_.Exception.Message)"
        }
    }
    $stateDir = [IO.Path]::GetDirectoryName($StatePath)
    if ($State.CreatedStateDir -and ![IO.Directory]::GetFileSystemEntries($stateDir).Length) {
        [IO.Directory]::Delete($stateDir)
    }
}
