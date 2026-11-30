param([string]$Drive = 'C', [double]$MinGB = 0.5)
# Read-only disk audit. Prints sections: DRIVE, TOP FOLDERS, CACHES, PROGRAMS, CLI, WSL/VHDX.
# Nothing is deleted here.
$ErrorActionPreference = 'SilentlyContinue'
$d = $Drive.Substring(0, 1).ToUpper()
$root = "${d}:\"

# Fast sizer: robocopy dry-run (skips junctions, counts hidden/system). Get-ChildItem -Recurse times out on big trees.
function Get-SizeGB([string]$p) {
  if (-not (Test-Path -LiteralPath $p)) { return 0 }
  $out = robocopy $p NULL /L /S /NJH /BYTES /NFL /NDL /NC /XJ /R:0 /W:0 /MT:16 2>$null
  $line = $out | Where-Object { $_ -match '^\s*Bytes\s*:' } | Select-Object -First 1
  if ($line -match 'Bytes\s*:\s*(\d+)') { [math]::Round([double]$Matches[1] / 1GB, 2) } else { 0 }
}
function Show-Children([string]$p, [double]$min) {
  "--- $p"
  Get-ChildItem -LiteralPath $p -Force -Directory |
    Where-Object { -not ($_.Attributes -band [IO.FileAttributes]::ReparsePoint) } |
    ForEach-Object { [pscustomobject]@{ GB = Get-SizeGB $_.FullName; Name = $_.Name } } |
    Where-Object { $_.GB -ge $min } | Sort-Object GB -Descending |
    Format-Table -AutoSize | Out-String -Width 200
}
function OnDrive([string]$p) { $p -and $p.ToUpper().StartsWith("${d}:") }

"=== DRIVES ==="
Get-PSDrive -PSProvider FileSystem | Where-Object { $_.Used -ne $null } | ForEach-Object {
  [pscustomobject]@{ Drive = $_.Name; UsedGB = [math]::Round($_.Used / 1GB, 1); FreeGB = [math]::Round($_.Free / 1GB, 1)
    FreePct = [math]::Round(100 * $_.Free / ($_.Used + $_.Free), 1); Target = $(if ($_.Name -eq $d) { '<==' } else { '' }) }
} | Format-Table -AutoSize | Out-String -Width 200

"=== TOP FOLDERS (incl. hidden, >= $MinGB GB) ==="
Show-Children $root $MinGB
if (OnDrive $env:USERPROFILE) {
  Show-Children $env:USERPROFILE $MinGB
  Show-Children $env:LOCALAPPDATA $MinGB
  Show-Children $env:APPDATA $MinGB
}

"=== CACHES ==="
# Kind: safe = regenerates automatically, Claude may run Cmd after user OK.
#       review = may hold data user wants (models, VMs) - user decides.
#       manual = needs admin/closed app - give user the steps.
$L = $env:LOCALAPPDATA; $U = $env:USERPROFILE
$caches = @(
  @{ N = 'uv cache';            P = "$L\uv\cache";                    K = 'safe';   C = 'uv cache clean' }
  @{ N = 'npm cache';           P = "$L\npm-cache";                   K = 'safe';   C = 'npm cache clean --force' }
  @{ N = 'pnpm store';          P = "$L\pnpm\store";                  K = 'safe';   C = 'pnpm store prune' }
  @{ N = 'yarn cache';          P = "$L\Yarn\Cache";                  K = 'safe';   C = 'yarn cache clean' }
  @{ N = 'pip cache';           P = "$L\pip\cache";                   K = 'safe';   C = 'pip cache purge' }
  @{ N = 'NuGet packages';      P = "$U\.nuget\packages";             K = 'safe';   C = 'dotnet nuget locals all --clear' }
  @{ N = 'bun cache';           P = "$U\.bun\install\cache";          K = 'safe';   C = 'bun pm cache rm' }
  @{ N = 'cargo registry';      P = "$U\.cargo\registry";             K = 'safe';   C = 'rm -rf ~/.cargo/registry/cache' }
  @{ N = 'gradle caches';       P = "$U\.gradle\caches";              K = 'safe';   C = 'rm -rf ~/.gradle/caches' }
  @{ N = 'go build cache';      P = "$L\go-build";                    K = 'safe';   C = 'go clean -cache' }
  @{ N = 'opencode cache';      P = "$U\.cache\opencode";             K = 'safe';   C = 'rm -rf ~/.cache/opencode' }
  @{ N = 'User Temp (>2 days)'; P = $env:TEMP;                        K = 'safe';   C = 'clean-temp.ps1' }
  @{ N = 'Chrome on-device AI model'; P = "$L\Google\Chrome\User Data\OptGuideOnDeviceModel"; K = 'safe'; C = 'rm -rf (close Chrome first; re-downloads if Chrome AI features used)' }
  @{ N = 'Edge cache';          P = "$L\Microsoft\Edge\User Data\Default\Cache"; K = 'safe'; C = 'rm -rf (close Edge first)' }
  @{ N = 'Recycle Bin';         P = "${d}:\`$Recycle.Bin";            K = 'safe';   C = "Clear-RecycleBin -DriveLetter $d -Force" }
  @{ N = 'HuggingFace models';  P = "$U\.cache\huggingface";          K = 'review'; C = 'list models, delete unused under hub\models--*' }
  @{ N = 'Ollama models';       P = "$U\.ollama\models";              K = 'review'; C = 'ollama list; ollama rm <model>' }
  @{ N = 'Claude VM bundles';   P = "$L\Claude-3p\vm_bundles";        K = 'manual'; C = 'close Claude app, delete folder (re-downloads when needed)' }
  @{ N = 'Windows Temp';        P = "$env:WINDIR\Temp";               K = 'manual'; C = 'admin: Disk Cleanup > Temporary files' }
  @{ N = 'WinSxS';              P = "$env:WINDIR\WinSxS";             K = 'manual'; C = 'admin: Dism /Online /Cleanup-Image /StartComponentCleanup' }
  @{ N = 'WinREAgent';          P = "${d}:\`$WinREAgent";             K = 'manual'; C = 'admin: cleanmgr /sageset -> Clean up system files' }
  @{ N = 'Windows.old';         P = "${d}:\Windows.old";              K = 'manual'; C = 'admin: Disk Cleanup > Previous Windows installation(s)' }
  @{ N = 'SoftwareDistribution'; P = "$env:WINDIR\SoftwareDistribution\Download"; K = 'manual'; C = 'admin: Disk Cleanup > Windows Update Cleanup' }
)
$caches | Where-Object { OnDrive $_.P } | ForEach-Object {
  [pscustomobject]@{ GB = Get-SizeGB $_.P; Kind = $_.K; Name = $_.N; Cmd = $_.C; Path = $_.P }
} | Where-Object { $_.GB -ge 0.1 } | Sort-Object GB -Descending |
  Format-Table -AutoSize -Wrap | Out-String -Width 250

"=== INSTALLED PROGRAMS (>200 MB on $d`:) ==="
$reg = @('HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*',
         'HKLM:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*',
         'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*')
$apps = Get-ItemProperty $reg | Where-Object { $_.DisplayName -and $_.EstimatedSize -gt 200000 -and -not $_.SystemComponent }
$apps | ForEach-Object {
  [pscustomobject]@{ GB = [math]::Round($_.EstimatedSize / 1MB, 2); Name = $_.DisplayName; Ver = $_.DisplayVersion; Location = $_.InstallLocation }
} | Where-Object { -not $_.Location -or (OnDrive $_.Location) } | Sort-Object GB -Descending |
  Format-Table -AutoSize -Wrap | Out-String -Width 250

"--- Multiple versions installed (keep newest, remove older):"
Get-ItemProperty $reg | Where-Object { $_.DisplayName } |
  Group-Object { ($_.DisplayName -replace '[\d\.]+', '#').Trim() } | Where-Object { @($_.Group.DisplayVersion | Select-Object -Unique).Count -gt 1 -and $_.Name -match 'SDK|Runtime|Kit|Python|Node|Java|JDK|Visual C\+\+ \d' } |
  ForEach-Object { "{0}`n   {1}" -f $_.Name, (($_.Group | ForEach-Object { "$($_.DisplayName) [$($_.DisplayVersion)]" }) -join "`n   ") }

"`n=== GLOBAL CLI PACKAGES ==="
$npmRoot = (npm root -g 2>$null)
if ($npmRoot -and (OnDrive $npmRoot)) {
  "--- npm -g ($npmRoot)  NoBin=True means library installed globally: does nothing, safe to remove"
  Get-ChildItem -LiteralPath $npmRoot -Directory -Force | Where-Object { $_.Name -ne '.bin' } | ForEach-Object {
    $dirs = if ($_.Name.StartsWith('@')) { Get-ChildItem -LiteralPath $_.FullName -Directory } else { $_ }
    foreach ($p in $dirs) {
      $pkg = Get-Content -Raw (Join-Path $p.FullName 'package.json') | ConvertFrom-Json
      [pscustomobject]@{ GB = Get-SizeGB $p.FullName; Package = $(if ($_.Name.StartsWith('@')) { "$($_.Name)/$($p.Name)" } else { $p.Name }); NoBin = -not $pkg.bin }
    }
  } | Sort-Object GB -Descending | Format-Table -AutoSize | Out-String -Width 200
}
if (Get-Command uv) { "--- uv tools"; uv tool list 2>$null | Where-Object { $_ -notmatch '^\s*-' } }
if (Get-Command bun) { "--- bun global"; bun pm ls -g 2>$null }
if (Get-Command pipx) { "--- pipx"; pipx list --short 2>$null }
if (Test-Path "$env:NVM_HOME") { "--- nvm node versions"; Get-ChildItem $env:NVM_HOME -Directory -Filter 'v*' | ForEach-Object { "{0}  {1} GB" -f $_.Name, (Get-SizeGB $_.FullName) } }

"`n=== VIRTUAL DISKS (WSL/Docker, movable to another drive) ==="
if (Get-Command wsl) { wsl -l -v 2>$null | Where-Object { $_ -match '\S' } | ForEach-Object { $_ -replace "`0", '' } }
@("$L\Packages", "$L\Docker", "$L\wsl") | Where-Object { OnDrive $_ } |
  ForEach-Object { Get-ChildItem -LiteralPath $_ -Recurse -Depth 4 -Filter *.vhdx -Force } |
  ForEach-Object { "{0,7:N2} GB  {1}" -f ($_.Length / 1GB), $_.FullName }
"`n=== AUDIT DONE ==="
