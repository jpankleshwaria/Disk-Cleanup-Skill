param([string]$Root = $env:TEMP, [int]$OlderThanDays = 2, [string[]]$Keep = @('claude', 'claude-disk'))
# Deletes Temp items not modified in N days; locked/in-use files are skipped silently.
$cutoff = (Get-Date).AddDays(-$OlderThanDays)
$before = (Get-PSDrive C).Free
Get-ChildItem -LiteralPath $Root -Force -ErrorAction SilentlyContinue |
  Where-Object { $Keep -notcontains $_.Name -and $_.LastWriteTime -lt $cutoff } |
  ForEach-Object { Remove-Item -LiteralPath $_.FullName -Recurse -Force -ErrorAction SilentlyContinue }
"Temp freed: {0:N2} GB" -f (((Get-PSDrive C).Free - $before) / 1GB)
