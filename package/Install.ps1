#requires -version 5.1
<#
Exit WoW first. No administrator rights or downloads are needed.
  .\Install.ps1 -AddOns 'C:\Games\World of Warcraft\_forever_\Interface\AddOns' -Check
  .\Install.ps1 -AddOns 'C:\Games\World of Warcraft\_forever_\Interface\AddOns'
  .\Install.ps1 -Rollback 'C:\Games\World of Warcraft\_forever_\Interface\PSMapGPS-Backups\BACKUP'
Omit -AddOns to choose the folder. -Check also works with -Rollback.
#>
[CmdletBinding()]
param([string]$AddOns, [switch]$Check, [string]$Rollback)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$Version = '0.4.3.1'
$Original = '765e6b1581186ce1f15d067952a9ce536a077d36be80a0c03caed7aeef2ad742'
$Patched = '037ba4b34ac7c60a451d4080277fec230a91d0b4f172dd4e36cd3bd9bcd9c10c'
$Addon = 'Polestar_Planner'
$Prefix = 'AddOns/Polestar_Planner/'
$CoreRel = 'Polestar/Nav/Nav.lua'
$PatchRel = 'compatibility/Polestar-0.4.3.1/Nav.lua'
$BackupName = 'PSMapGPS-Backups'

function Assert-That([bool]$Condition, [string]$Message) {
    if (-not $Condition) { throw $Message }
}
function Get-Sha([string]$Path) { return (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant() }
function Assert-Real([string]$Path, [bool]$Directory) {
    $item = Get-Item -LiteralPath $Path -Force
    Assert-That (($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -eq 0) "Links/junctions are not supported: $Path"
    Assert-That ($item.PSIsContainer -eq $Directory) "Unexpected file/directory type: $Path"
}
function Assert-Relative([string]$Value) {
    Assert-That (-not [string]::IsNullOrWhiteSpace($Value) -and $Value -notmatch '[\\:]' -and -not $Value.StartsWith('/')) 'Invalid relative path in manifest or receipt.'
    foreach ($part in $Value.Split('/')) { Assert-That ($part -ne '' -and $part -ne '.' -and $part -ne '..') "Unsafe relative path: $Value" }
}
function Convert-HashMap($Object) {
    Assert-That ($null -ne $Object -and $Object -is [PSCustomObject]) 'Expected a file checksum map.'
    $map = @{}
    foreach ($p in $Object.PSObject.Properties) {
        Assert-Relative $p.Name
        Assert-That ($p.Value -is [string] -and $p.Value -cmatch '^[0-9a-f]{64}$') "Invalid checksum: $($p.Name)"
        Assert-That (-not $map.ContainsKey($p.Name)) "Duplicate/case-colliding file: $($p.Name)"
        $map[$p.Name] = $p.Value
    }
    return ,$map
}
function Get-Inventory([string]$Root) {
    Assert-Real $Root $true
    $base = (Get-Item -LiteralPath $Root).FullName.TrimEnd([IO.Path]::DirectorySeparatorChar) + [IO.Path]::DirectorySeparatorChar
    $map = @{}
    foreach ($item in Get-ChildItem -LiteralPath $Root -Force -Recurse) {
        Assert-That (($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -eq 0) "Links/junctions are not supported: $($item.FullName)"
        if (-not $item.PSIsContainer) {
            $name = $item.FullName.Substring($base.Length).Replace('\','/')
            Assert-That (-not $map.ContainsKey($name)) "Duplicate/case-colliding file: $name"
            $map[$name] = Get-Sha $item.FullName
        }
    }
    return ,$map
}
function Test-SameMap($A, $B) {
    if ($null -eq $A -or $null -eq $B) { return ($null -eq $A -and $null -eq $B) }
    if ($A.Count -ne $B.Count) { return $false }
    foreach ($key in $A.Keys) { if (-not $B.ContainsKey($key) -or $A[$key] -cne $B[$key]) { return $false } }
    return $true
}
function Read-Json([string]$Path) { Assert-Real $Path $false; return Get-Content -LiteralPath $Path -Raw -Encoding UTF8 | ConvertFrom-Json }
function Write-Json([string]$Path, $Data) {
    $temp = $Path + '.tmp'
    $Data | ConvertTo-Json -Depth 12 | Set-Content -LiteralPath $temp -Encoding UTF8
    Move-Item -LiteralPath $temp -Destination $Path -Force
}
function Copy-Atomic([string]$Source, [string]$Target) {
    $temp = $Target + '.psmap-' + [Guid]::NewGuid().ToString('N') + '.tmp'
    try {
        Copy-Item -LiteralPath $Source -Destination $temp
        # Same-directory replacement; File.Replace preserves the target if replacement fails.
        [IO.File]::Replace($temp, $Target, $null)
    } finally { if (Test-Path -LiteralPath $temp) { Remove-Item -LiteralPath $temp -Force } }
}
function Get-Payload {
    $m = Read-Json (Join-Path $PSScriptRoot 'compatibility/manifest.json')
    Assert-That ($m.schema -eq 1 -and $m.polestar_version -eq $Version) 'Unsupported package manifest/version.'
    Assert-That ($m.core_path -eq $CoreRel -and $m.original_core_sha256 -ceq $Original -and $m.patched_core_sha256 -ceq $Patched) 'Unexpected compatibility patch metadata.'
    $files = Convert-HashMap $m.files
    Assert-That ($files.ContainsKey($PatchRel) -and $files[$PatchRel] -ceq $Patched) 'Compatibility patch missing from manifest.'
    $payload = @{}
    foreach ($name in $files.Keys) {
        Assert-That ($name -ceq $PatchRel -or $name.StartsWith($Prefix, [StringComparison]::Ordinal)) "Unexpected install payload: $name"
        $path = Join-Path $PSScriptRoot $name
        Assert-Real $path $false
        Assert-That ((Get-Sha $path) -ceq $files[$name]) "Package checksum failed: $name"
        if ($name.StartsWith($Prefix, [StringComparison]::Ordinal)) { $payload[$name.Substring($Prefix.Length)] = $files[$name] }
    }
    Assert-That ($payload.ContainsKey($Addon + '.toc')) 'Companion TOC missing from payload.'
    foreach ($part in @('AddOns','compatibility','compatibility/Polestar-0.4.3.1')) { Assert-Real (Join-Path $PSScriptRoot $part) $true }
    Assert-That (Test-SameMap (Get-Inventory (Join-Path $PSScriptRoot "AddOns/$Addon")) $payload) 'Package has unlisted, changed or missing addon files.'
    return ,$payload
}
function Get-Game([string]$Selected) {
    Assert-Real $Selected $true
    $root = (Get-Item -LiteralPath $Selected).FullName.TrimEnd([IO.Path]::DirectorySeparatorChar)
    $interface = Split-Path -Parent $root
    Assert-That ((Split-Path -Leaf $root) -ieq 'AddOns' -and (Split-Path -Leaf $interface) -ieq 'Interface') 'Select Interface/AddOns, not the game folder or an individual addon.'
    foreach ($part in @('Polestar','Polestar/Nav')) { Assert-Real (Join-Path $root $part) $true }
    $toc = Join-Path $root 'Polestar/Polestar.toc'
    $core = Join-Path $root $CoreRel
    Assert-Real $toc $false; Assert-Real $core $false
    $matches = [regex]::Matches((Get-Content -LiteralPath $toc -Raw -Encoding UTF8), '(?m)^##\s*Version:\s*(.*?)\s*$')
    Assert-That ($matches.Count -eq 1 -and $matches[0].Groups[1].Value -ceq $Version) "Requires Polestar $Version. No files changed."
    $digest = Get-Sha $core
    Assert-That ($digest -ceq $Original -or $digest -ceq $Patched) 'Polestar Nav.lua has unknown changes. No files changed.'
    $companion = Join-Path $root $Addon
    if (Test-Path -LiteralPath $companion) { Assert-Real $companion $true }
    return @{ Root=$root; Core=$core; Companion=$companion; CoreHash=$digest; BackupBase=(Join-Path $interface $BackupName) }
}
function Install-Package([string]$Selected) {
    $payload = Get-Payload
    $g = Get-Game $Selected
    $previous = $null
    if (Test-Path -LiteralPath $g.Companion) { $previous = Get-Inventory $g.Companion }
    if (Test-Path -LiteralPath $g.BackupBase) { Assert-Real $g.BackupBase $true }
    if ($Check) { Write-Host "Check passed: package verified; Polestar $Version is compatible. No files changed."; return }
    $stamp = (Get-Date).ToString('yyyyMMdd-HHmmsszzz').Replace(':','') + '-' + [Guid]::NewGuid().ToString('N').Substring(0,8)
    $backup = Join-Path $g.BackupBase $stamp
    [void][IO.Directory]::CreateDirectory((Join-Path $backup 'core'))
    $savedCore = Join-Path $backup 'core/Nav.lua'
    Copy-Item -LiteralPath $g.Core -Destination $savedCore
    if ($null -ne $previous) {
        Copy-Item -LiteralPath $g.Companion -Destination (Join-Path $backup $Addon) -Recurse -Force
        Assert-That (Test-SameMap (Get-Inventory (Join-Path $backup $Addon)) $previous) 'Companion changed during backup; installation stopped.'
    }
    Assert-That ((Get-Sha $savedCore) -ceq $g.CoreHash) 'Core changed during backup; installation stopped.'
    $receipt = [ordered]@{ schema=1; status='prepared'; addons=$g.Root; version=$Version; core_before_sha256=$g.CoreHash; core_installed_sha256=$Patched; addon_before=$previous; addon_installed=$payload }
    $receiptPath = Join-Path $backup 'receipt.json'
    Write-Json $receiptPath $receipt
    $stage = Join-Path $g.Root ('.PSMapGPS-stage-' + [Guid]::NewGuid().ToString('N'))
    $moved = Join-Path $backup 'transaction-old-addon'
    $changedAddon = $false; $changedCore = $false
    try {
        Copy-Item -LiteralPath (Join-Path $PSScriptRoot "AddOns/$Addon") -Destination $stage -Recurse -Force
        Assert-That (Test-SameMap (Get-Inventory $stage) $payload) 'Staged addon checksum failed.'
        Assert-That ((Get-Sha $g.Core) -ceq $g.CoreHash) 'Core changed during installation; installation stopped.'
        $now = $null
        if (Test-Path -LiteralPath $g.Companion) { $now = Get-Inventory $g.Companion }
        Assert-That (Test-SameMap $now $previous) 'Companion changed during installation; installation stopped.'
        if ($null -ne $previous) { Move-Item -LiteralPath $g.Companion -Destination $moved }
        try { Move-Item -LiteralPath $stage -Destination $g.Companion } catch {
            if (Test-Path -LiteralPath $moved) { Move-Item -LiteralPath $moved -Destination $g.Companion }
            throw
        }
        $changedAddon = $true
        Copy-Atomic (Join-Path $PSScriptRoot $PatchRel) $g.Core
        $changedCore = $true
        Assert-That ((Test-SameMap (Get-Inventory $g.Companion) $payload) -and (Get-Sha $g.Core) -ceq $Patched) 'Installed files failed verification.'
        $receipt.status = 'installed'
        Write-Json $receiptPath $receipt
        if (Test-Path -LiteralPath $moved) { Remove-Item -LiteralPath $moved -Recurse -Force }
    } catch {
        if ($changedCore -and (Get-Sha $g.Core) -ceq $Patched) { Copy-Atomic $savedCore $g.Core }
        if ($changedAddon -and (Test-Path -LiteralPath $g.Companion) -and (Test-SameMap (Get-Inventory $g.Companion) $payload)) {
            Remove-Item -LiteralPath $g.Companion -Recurse -Force
            if (Test-Path -LiteralPath $moved) { Move-Item -LiteralPath $moved -Destination $g.Companion }
            elseif ($null -ne $previous) { Copy-Item -LiteralPath (Join-Path $backup $Addon) -Destination $g.Companion -Recurse -Force }
        }
        $receipt.status = 'failed'; Write-Json $receiptPath $receipt
        throw
    } finally { if (Test-Path -LiteralPath $stage) { Remove-Item -LiteralPath $stage -Recurse -Force } }
    Write-Host 'Installed and verified. Start the game, then type /psmap.'
    Write-Host "Backup / rollback directory: $backup"
}
function Restore-Package([string]$Selected) {
    if ((Split-Path -Leaf $Selected) -eq 'receipt.json') { $Selected = Split-Path -Parent $Selected }
    Assert-Real $Selected $true
    $backup = (Get-Item -LiteralPath $Selected).FullName.TrimEnd([IO.Path]::DirectorySeparatorChar)
    $receiptPath = Join-Path $backup 'receipt.json'
    $r = Read-Json $receiptPath
    Assert-That ($r.schema -eq 1 -and $r.version -ceq $Version) 'Unsupported backup receipt.'
    Assert-That ($r.status -in @('installed','rolled-back')) 'This transaction did not finish. Use its backup for manual recovery; nothing was changed.'
    if ($r.status -eq 'rolled-back') { Write-Host 'This backup has already been rolled back. No files changed.'; return }
    $g = Get-Game $r.addons
    Assert-That ((Split-Path -Parent $backup) -ieq $g.BackupBase) 'Backup is not beside the recorded Interface/AddOns directory.'
    Assert-Real $g.BackupBase $true
    $installed = Convert-HashMap $r.addon_installed
    $previous = $null
    if ($null -ne $r.addon_before) { $previous = Convert-HashMap $r.addon_before }
    Assert-That ($r.core_installed_sha256 -ceq $Patched -and ($r.core_before_sha256 -ceq $Original -or $r.core_before_sha256 -ceq $Patched)) 'Invalid core checksums in receipt.'
    Assert-That ($g.CoreHash -ceq $Patched) 'Core changed after installation; rollback refused without changing files.'
    Assert-That ((Test-Path -LiteralPath $g.Companion) -and (Test-SameMap (Get-Inventory $g.Companion) $installed)) 'Companion changed after installation; rollback refused without changing files.'
    $savedCore = Join-Path $backup 'core/Nav.lua'
    Assert-Real (Join-Path $backup 'core') $true; Assert-Real $savedCore $false
    Assert-That ((Get-Sha $savedCore) -ceq $r.core_before_sha256) 'Core backup checksum failed.'
    if ($null -ne $previous) { Assert-That (Test-SameMap (Get-Inventory (Join-Path $backup $Addon)) $previous) 'Companion backup checksum failed.' }
    if ($Check) { Write-Host 'Rollback check passed. No files changed.'; return }
    $stage = Join-Path $g.Root ('.PSMapGPS-restore-' + [Guid]::NewGuid().ToString('N'))
    $removed = Join-Path $backup ('removed-installed-addon-' + [Guid]::NewGuid().ToString('N'))
    try {
        if ($null -ne $previous) {
            Copy-Item -LiteralPath (Join-Path $backup $Addon) -Destination $stage -Recurse -Force
            Assert-That (Test-SameMap (Get-Inventory $stage) $previous) 'Restore staging checksum failed.'
        }
        Move-Item -LiteralPath $g.Companion -Destination $removed
        try {
            if ($null -ne $previous) { Move-Item -LiteralPath $stage -Destination $g.Companion }
            Copy-Atomic $savedCore $g.Core
        } catch {
            if ((Test-Path -LiteralPath $g.Companion) -and $null -ne $previous -and (Test-SameMap (Get-Inventory $g.Companion) $previous)) { Remove-Item -LiteralPath $g.Companion -Recurse -Force }
            if (-not (Test-Path -LiteralPath $g.Companion)) { Move-Item -LiteralPath $removed -Destination $g.Companion }
            throw
        }
        Assert-That ((Get-Sha $g.Core) -ceq $r.core_before_sha256) 'Restored core failed verification.'
        $r.status = 'rolled-back'; Write-Json $receiptPath $r
        Remove-Item -LiteralPath $removed -Recurse -Force
    } finally { if (Test-Path -LiteralPath $stage) { Remove-Item -LiteralPath $stage -Recurse -Force } }
    Write-Host 'Rolled back. Previous companion and core state restored; other addons and account files were untouched.'
}

try {
    Assert-That (-not ($AddOns -and $Rollback)) 'Use -AddOns or -Rollback, not both.'
    if ($Rollback) { Restore-Package $Rollback }
    else {
        if (-not $AddOns) {
            Add-Type -AssemblyName System.Windows.Forms
            $dialog = New-Object System.Windows.Forms.FolderBrowserDialog
            $dialog.Description = 'Select World of Warcraft / _forever_ / Interface / AddOns (exit the game first)'
            $dialog.ShowNewFolderButton = $false
            try {
                if ($dialog.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK) { Write-Host 'Cancelled. No files changed.'; exit 0 }
                $AddOns = $dialog.SelectedPath
            } finally { $dialog.Dispose() }
        }
        Install-Package $AddOns
    }
    exit 0
} catch {
    Write-Error -Message $_.Exception.Message -ErrorAction Continue
    exit 1
}
