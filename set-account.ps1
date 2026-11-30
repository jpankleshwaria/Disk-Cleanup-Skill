param(
  [Parameter(Mandatory)][string]$User,   # GitHub username, e.g. Rutva1104
  [string]$Email,                        # email on that GitHub account (or <id>+<user>@users.noreply.github.com); skip to keep current
  [string]$Repo = 'Disk-Cleanup-Skill'
)
# Pins THIS repo to one GitHub account. Global git config is untouched.
# - user.name/user.email: commit author for this repo only
# - remote URL with username + credential.username: Git Credential Manager uses that account's token, not the default
Set-Location $PSScriptRoot
$url = "https://$User@github.com/$User/$Repo.git"
git config --local user.name $User
if ($Email) { git config --local user.email $Email }
git config --local credential.username $User
git config --local credential.https://github.com.useHttpPath true
if (git remote) { git remote set-url origin $url } else { git remote add origin $url }
"--- local config"; git config --local --list | Where-Object { $_ -notmatch '^core\.' }
"--- remote"; git remote -v
