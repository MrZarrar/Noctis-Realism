function Assert-GameClosed {
    if (Get-Process -Name acs, acs_x86 -ErrorAction SilentlyContinue) {
        throw 'Close Assetto Corsa (acs or acs_x86) before continuing.'
    }
    if (Get-Process -Name 'Content Manager*', 'ContentManager*' -ErrorAction SilentlyContinue) {
        Write-Warning 'Content Manager is running. Close it before changing settings so it cannot rewrite them.'
    }
}

function Get-InstallRoot($Path) {
    $resolved = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path)
    $directory = [IO.DirectoryInfo]::new($resolved)
    if (!$directory.Exists) { throw "Directory does not exist: $resolved" }
    if ($directory.FullName -eq $directory.Root.FullName) { return $directory.FullName }
    return $directory.FullName.TrimEnd('\')
}

function Join-InstallPath($Root, $Relative) {
    $path = $Root
    foreach ($part in ($Relative -split '[\\/]')) {
        if (!$part -or $part.TrimEnd(' ', '.') -cne $part -or
            $part.IndexOfAny([IO.Path]::GetInvalidFileNameChars()) -ge 0 -or
            $part -match '^(CON|PRN|AUX|NUL|CONIN\$|CONOUT\$|(?:COM|LPT)[1-9\u00b9\u00b2\u00b3]) *(?:\.|$)') {
            throw "Invalid relative install path: $Relative"
        }
        if ([IO.File]::Exists($path)) { throw "Expected a directory, found a file: $path" }
        $path = [IO.Path]::Combine($path, $part)
        try { $attributes = [IO.File]::GetAttributes($path) }
        catch [IO.FileNotFoundException], [IO.DirectoryNotFoundException] { continue }
        if ($attributes -band [IO.FileAttributes]::ReparsePoint) {
            throw "Install paths cannot traverse a link: $path"
        }
    }
    return $path
}

$installSeedPath = 'system\cfg\ppfilters\purelcs_scripts\Noctis_Realism_PPconfig.ini'
$cspManifestPath = 'extension\config\data_manifest.ini'

function Get-IniValue($Ini, $Section, $Key) {
    Find-IniKey $Ini $Section $Key | Select-Object -Last 1 -ExpandProperty Value
}

function Assert-CspVersion($AcRoot, [bool]$AllowOtherCsp) {
    $manifest = [IO.Path]::Combine($AcRoot, $cspManifestPath)
    $version = $null
    $build = 0
    try {
        $ini = Read-Ini (Read-InstallBytes (Join-InstallPath $AcRoot $cspManifestPath))
        $version = Get-IniValue $ini 'VERSION' 'SHADERS_PATCH'
        $buildText = Get-IniValue $ini 'VERSION' 'SHADERS_PATCH_BUILD'
        $readable = $version -match '^\d+\.\d+\.\d+(?:-[\w.-]+)?$' -and [int]::TryParse($buildText, [ref]$build)
    } catch { $readable = $false }
    if ($readable -and $build -ge 4372) { return }
    $found = if ($readable) { "Found CSP $version (build $build)." } else { 'Could not read the CSP version and build.' }
    $message = "$found Noctis Realism requires CSP 0.3.2-preview67 (build 4372) or newer. Check '$manifest' or pass -AllowOtherCsp."
    if (!$AllowOtherCsp) { throw $message }
    Write-Warning $message
}

function Enter-InstallLock($Path) {
    $name = Get-ByteHash ([Text.Encoding]::UTF8.GetBytes($Path.ToUpperInvariant()))
    $mutex = [Threading.Mutex]::new($false, "NoctisRealism-$name")
    try {
        if (!$mutex.WaitOne(0)) { throw 'Another Noctis Realism install or uninstall is in progress.' }
    } catch [Threading.AbandonedMutexException] {
        return $mutex
    } catch {
        $mutex.Dispose()
        throw
    }
    return $mutex
}

function Read-InstallState($Path) {
    if (![IO.File]::Exists($Path)) { return $null }
    $state = [IO.File]::ReadAllText($Path) | ConvertFrom-Json
    if ($state.Version -ne 1 -or !$state.AcRoot -or !$state.CfgRoot) {
        throw "Unrecognised install state: $Path"
    }
    if (!$state.PSObject.Properties['Seed']) {
        $state | Add-Member -NotePropertyName Seed -NotePropertyValue $null
    }
    return $state
}

function Get-ByteHash([byte[]]$Bytes) {
    $sha = [Security.Cryptography.SHA256]::Create()
    try { return [BitConverter]::ToString($sha.ComputeHash($Bytes)).Replace('-', '').ToLowerInvariant() }
    finally { $sha.Dispose() }
}

function Read-InstallBytes($Path) {
    if ([IO.Directory]::Exists($Path)) { throw "Expected a file, found a directory: $Path" }
    if ([IO.File]::Exists($Path)) { return ,([IO.File]::ReadAllBytes($Path)) }
    return $null
}

function Read-Ini([byte[]]$Bytes) {
    $preamble = [byte[]]@()
    $encoding = [Text.UTF8Encoding]::new($false, $true)
    $content = ''
    if ($Bytes.Length) {
        $bomEncodings = @(
            [Text.UTF32Encoding]::new($false, $true, $true),
            [Text.UTF32Encoding]::new($true, $true, $true),
            [Text.UTF8Encoding]::new($true, $true),
            [Text.UnicodeEncoding]::new($false, $true, $true),
            [Text.UnicodeEncoding]::new($true, $true, $true)
        )
        foreach ($candidate in $bomEncodings) {
            $marker = $candidate.GetPreamble()
            if ($Bytes.Length -ge $marker.Length -and
                [BitConverter]::ToString($Bytes, 0, $marker.Length) -eq [BitConverter]::ToString($marker)) {
                $encoding = $candidate
                $preamble = $marker
                break
            }
        }
        if (!$preamble.Length -and $Bytes.Length -ge 4) {
            # BOM-less Unicode INIs normally start with an ASCII header or comment.
            if ($Bytes[0] -ne 0 -and $Bytes[1] -eq 0 -and $Bytes[2] -eq 0 -and $Bytes[3] -eq 0) {
                $encoding = [Text.UTF32Encoding]::new($false, $false, $true)
            } elseif ($Bytes[0] -eq 0 -and $Bytes[1] -eq 0 -and $Bytes[2] -eq 0 -and $Bytes[3] -ne 0) {
                $encoding = [Text.UTF32Encoding]::new($true, $false, $true)
            } elseif ($Bytes[0] -ne 0 -and $Bytes[1] -eq 0 -and $Bytes[2] -ne 0 -and $Bytes[3] -eq 0) {
                $encoding = [Text.UnicodeEncoding]::new($false, $false, $true)
            } elseif ($Bytes[0] -eq 0 -and $Bytes[1] -ne 0 -and $Bytes[2] -eq 0 -and $Bytes[3] -ne 0) {
                $encoding = [Text.UnicodeEncoding]::new($true, $false, $true)
            }
        }
        try {
            $content = $encoding.GetString($Bytes, $preamble.Length, $Bytes.Length - $preamble.Length)
        } catch {
            if ($preamble.Length -or $encoding.CodePage -ne 65001) { throw }
            # Map legacy bytes one-to-one. Profile keys and values are ASCII.
            $encoding = [Text.Encoding]::GetEncoding(28591)
            $content = $encoding.GetString($Bytes)
        }
    }
    $rows = [Collections.Generic.List[object]]::new()
    $parts = [regex]::Split($content, '(\r\n|\n|\r)')
    $newline = if ($parts.Length -gt 1) { $parts[1] } else { [Environment]::NewLine }
    for ($i = 0; $i -lt $parts.Length; $i += 2) {
        if ($i -eq $parts.Length - 1 -and !$parts[$i]) { break }
        $before = if ($i) { $parts[$i - 1] } else { '' }
        $rows.Add([pscustomobject]@{ Text = $parts[$i]; Before = $before })
    }
    $tail = if ($parts.Length -gt 1 -and !$parts[-1]) { $parts[-2] } else { '' }
    return [pscustomobject]@{
        Rows = $rows; Newline = $newline; Tail = $tail; OriginalText = $content
        Encoding = $encoding; Preamble = $preamble
    }
}

function Format-Ini($Ini) {
    $builder = [Text.StringBuilder]::new()
    for ($i = 0; $i -lt $Ini.Rows.Count; $i++) {
        if ($i) { [void]$builder.Append($Ini.Rows[$i].Before) }
        [void]$builder.Append($Ini.Rows[$i].Text)
    }
    [void]$builder.Append($Ini.Tail)
    return $builder.ToString()
}

function Find-IniKey($Ini, $Section, $Key) {
    $inside = $false
    foreach ($row in $Ini.Rows) {
        if ($row.Text -match '^\s*\[([^\]]+)\]\s*(?:[;#].*)?$') {
            $inside = $Matches[1].Trim() -eq $Section
            continue
        }
        if (!$inside -or $row.Text -match '^\s*[;#]') { continue }
        $equals = $row.Text.IndexOf('=')
        if ($equals -lt 0 -or $row.Text.Substring(0, $equals).Trim() -ne $Key) { continue }
        $raw = $row.Text.Substring($equals + 1)
        $end = $raw.Length
        foreach ($token in [regex]::Matches($raw, '"(?:\\.|[^"\\])*"|''(?:\\.|[^''\\])*''|;')) {
            if ($token.Value -eq ';') {
                $end = $token.Index
                break
            }
        }
        $body = $raw.Substring(0, $end).TrimEnd(' ', [char]9)
        $value = $body.TrimStart(' ', [char]9)
        $start = $body.Length - $value.Length
        [pscustomobject]@{
            Row = $row; Value = $value
            Prefix = $row.Text.Substring(0, $equals + 1 + $start)
            Suffix = $raw.Substring($start + $value.Length)
        }
    }
}

function Add-IniKey($Ini, $Config, $Section, $Key, [string]$Value) {
    $lastSection = -1
    $insert = $Ini.Rows.Count
    for ($i = 0; $i -lt $Ini.Rows.Count; $i++) {
        if ($Ini.Rows[$i].Text -notmatch '^\s*\[([^\]]+)\]\s*(?:[;#].*)?$') { continue }
        if ($Matches[1].Trim() -eq $Section) {
            $lastSection = $i
            $insert = $Ini.Rows.Count
        } elseif ($lastSection -ge 0 -and $insert -eq $Ini.Rows.Count) {
            $insert = $i
        }
    }
    if ($lastSection -lt 0) {
        $Ini.Rows.Add([pscustomobject]@{ Text = "[$Section]"; Before = $Ini.Newline })
        $insert = $Ini.Rows.Count
        if ($Config.CreatedSections -notcontains $Section) { $Config.CreatedSections += $Section }
    }
    $Ini.Rows.Insert($insert, [pscustomobject]@{ Text = "$Key=$Value"; Before = $Ini.Newline })
}

function Set-IniKey($Ini, $Config, $Edit) {
    $slots = @(Find-IniKey $Ini $Edit.section $Edit.key)
    if (!$slots.Count) {
        Add-IniKey $Ini $Config $Edit.section $Edit.key $Edit.value
    } else {
        foreach ($slot in $slots) { $slot.Row.Text = $slot.Prefix + $Edit.value + $slot.Suffix }
    }
}

function Restore-IniKey($Ini, $Config, $Record, [bool]$Force) {
    $slots = @(Find-IniKey $Ini $Record.Section $Record.Key)
    $original = $Record.Original
    if (!$Force -and $original.Count -and $slots.Count -ne $original.Count) { return $false }
    $clean = $true
    for ($i = 0; $i -lt $slots.Count; $i++) {
        $slot = $slots[$i]
        if ($i -lt $original.Count -and $slot.Value -ceq $original[$i]) { continue }
        if (!$Force -and $slot.Value -cne $Record.SetValue) {
            $clean = $false
        } elseif ($i -lt $original.Count) {
            $slot.Row.Text = $slot.Prefix + $original[$i] + $slot.Suffix
        } else {
            [void]$Ini.Rows.Remove($slot.Row)
        }
    }
    for ($i = $slots.Count; $i -lt $original.Count; $i++) {
        Add-IniKey $Ini $Config $Record.Section $Record.Key $original[$i]
    }
    return $clean
}

function Clear-IniSections($Ini, $Config) {
    $hasContent = $false
    for ($i = $Ini.Rows.Count - 1; $i -ge 0; $i--) {
        if ($Ini.Rows[$i].Text -match '^\s*\[([^\]]+)\]\s*(?:[;#].*)?$') {
            $section = $Matches[1].Trim()
            $plainHeader = $Ini.Rows[$i].Text -match '^\s*\[[^\]]+\]\s*$'
            if (!$hasContent -and $plainHeader -and $Config.CreatedSections -contains $section) {
                $Ini.Rows.RemoveAt($i)
                $Config.CreatedSections = @($Config.CreatedSections | Where-Object { $_ -ne $section })
            }
            $hasContent = $false
        } elseif ($Ini.Rows[$i].Text.Trim().Length) {
            $hasContent = $true
        }
    }
}

function Add-IniChange($Changes, $Path, $Before, $Ini, $Config) {
    $content = Format-Ini $Ini
    if (!$content.Length -and !$Config.Existed) {
        if ($null -ne $Before) { $Changes.Add([pscustomobject]@{ Path = $Path; Before = $Before; After = $null }) }
        return
    }
    if ($content -ceq $Ini.OriginalText) { return }
    $after = [byte[]]($Ini.Preamble + $Ini.Encoding.GetBytes($content))
    $Changes.Add([pscustomobject]@{ Path = $Path; Before = $Before; After = $after })
}

function Get-PayloadFiles($Directory) {
    foreach ($item in Get-ChildItem -LiteralPath $Directory -Force) {
        if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) {
            throw "The mod contains a linked path: $($item.FullName)"
        }
        if ($item.PSIsContainer) { Get-PayloadFiles $item.FullName }
        else { $item }
    }
}

function Save-InstallBackups($Project, $CfgRoot, $Changes, $SeedChange) {
    if (!$Changes.Count -and ($null -eq $SeedChange -or $null -eq $SeedChange.Before)) { return $null }
    $stamp = [DateTime]::UtcNow.ToString('yyyyMMddTHHmmss.fffffffZ')
    $root = Join-InstallPath $Project "backups/$stamp"
    [void][IO.Directory]::CreateDirectory($root)
    foreach ($change in $Changes) {
        if ($null -eq $change.Before) { continue }
        $relative = $change.Path.Substring($CfgRoot.Length).TrimStart('\')
        $backup = Join-InstallPath $root $relative
        [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($backup))
        [IO.File]::WriteAllBytes($backup, $change.Before)
    }
    if ($null -ne $SeedChange -and $null -ne $SeedChange.Before) {
        $backup = Join-InstallPath $root "Ac/$installSeedPath"
        [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($backup))
        [IO.File]::WriteAllBytes($backup, $SeedChange.Before)
    }
    return $root
}

function Set-InstallBytes($Path, [byte[]]$Bytes, [bool]$ReplaceExisting) {
    if ($null -eq $Bytes) {
        [IO.File]::Delete($Path)
        return
    }
    $parent = [IO.Path]::GetDirectoryName($Path)
    $temp = [IO.Path]::Combine($parent, '.noctis-' + [Guid]::NewGuid().ToString('N') + '.tmp')
    try {
        [IO.File]::WriteAllBytes($temp, $Bytes)
        if ($ReplaceExisting) { [IO.File]::Replace($temp, $Path, [NullString]::Value) }
        else { [IO.File]::Move($temp, $Path) }
    } finally {
        if ([IO.File]::Exists($temp)) { [IO.File]::Delete($temp) }
    }
}

function Invoke-InstallChanges($Changes, $StatePath, $State, $Roots) {
    $completed = [Collections.Generic.List[object]]::new()
    $created = [Collections.Generic.List[string]]::new()
    $removed = [Collections.Generic.List[string]]::new()
    $stateBefore = Read-InstallBytes $StatePath
    $stateDir = [IO.Path]::GetDirectoryName($StatePath)
    $kinds = @($Changes | ForEach-Object { $_.Kind })
    $path = $StatePath
    try {
        foreach ($batch in $Changes) {
            foreach ($change in $batch.Items) {
                $path = $change.Path
                if ($null -ne $change.After) {
                    $root = $Roots[$batch.Kind]
                    $parent = [IO.Path]::GetDirectoryName($path)
                    $missing = [Collections.Generic.Stack[string]]::new()
                    while (![IO.Directory]::Exists($parent)) {
                        $missing.Push($parent)
                        $parent = [IO.Path]::GetDirectoryName($parent)
                    }
                    foreach ($dir in $missing) {
                        [void][IO.Directory]::CreateDirectory($dir)
                        $created.Add($dir)
                        $relative = $dir.Substring($root.Length).TrimStart('\')
                        $State.Dirs += [pscustomobject]@{ Kind = $batch.Kind; Path = $relative }
                    }
                }
                $current = Read-InstallBytes $path
                if (($null -eq $current) -ne ($null -eq $change.Before) -or
                    ($null -ne $current -and (Get-ByteHash $current) -cne (Get-ByteHash $change.Before))) {
                    throw 'The file changed after the install plan was prepared.'
                }
                Set-InstallBytes $path $change.After ($null -ne $change.Before)
                $completed.Add($change)
            }
        }
        $remaining = [Collections.Generic.List[object]]::new()
        foreach ($dir in ($State.Dirs | Sort-Object { $_.Path.Length } -Descending)) {
            if ($kinds -notcontains $dir.Kind) { $remaining.Add($dir); continue }
            $path = Join-InstallPath $Roots[$dir.Kind] $dir.Path
            if (![IO.Directory]::Exists($path)) { continue }
            if (@([IO.Directory]::GetFileSystemEntries($path)).Count) { $remaining.Add($dir); continue }
            [IO.Directory]::Delete($path)
            $removed.Add($path)
        }
        $State.Dirs = @($remaining.ToArray())
        $path = $StatePath
        if (!$State.Installed) {
            if ($null -ne $stateBefore) {
                Set-InstallBytes $StatePath $null
                $completed.Add([pscustomobject]@{ Path = $StatePath; Before = $stateBefore; After = $null })
            }
            if ($State.CreatedStateDir -and ![IO.Directory]::GetFileSystemEntries($stateDir).Length) {
                [IO.Directory]::Delete($stateDir)
            }
        } else {
            if (![IO.Directory]::Exists($stateDir)) {
                [void][IO.Directory]::CreateDirectory($stateDir)
                $created.Add($stateDir)
                $State.CreatedStateDir = $true
            }
            $json = $State | ConvertTo-Json -Depth 10
            Set-InstallBytes $StatePath ([Text.Encoding]::UTF8.GetBytes($json + [Environment]::NewLine)) ($null -ne $stateBefore)
        }
    } catch {
        $failure = $_.Exception.Message
        try {
            for ($i = $removed.Count - 1; $i -ge 0; $i--) {
                [void][IO.Directory]::CreateDirectory($removed[$i])
            }
            for ($i = $completed.Count - 1; $i -ge 0; $i--) {
                $change = $completed[$i]
                Set-InstallBytes $change.Path $change.Before ($null -ne $change.After)
            }
            for ($i = $created.Count - 1; $i -ge 0; $i--) {
                if (![IO.Directory]::GetFileSystemEntries($created[$i]).Length) {
                    [IO.Directory]::Delete($created[$i])
                }
            }
        } catch {
            Write-Warning "Rollback was interrupted: $($_.Exception.Message)"
        }
        throw "Could not update '$path'. Check permissions and close programs using this path. $failure"
    }
}
