# Renames the addon folder (pb_npc_bases -> "Total Warfare" on 2026-12-01, then -> total_warfare). Close the GMod client
# and stop the servers that link it first: they hold the folder. Re-points every server instance's junction (only the
# link is removed, never its target) and the server profile. Usage: rename_folder.ps1 [-old NAME] [-new NAME]
param([string]$old = 'Total Warfare', [string]$new = 'total_warfare')
$ErrorActionPreference = 'Stop'
$addons = 'C:\Program Files (x86)\Steam\steamapps\common\GarrysMod\garrysmod\addons'
$instances = 'C:\Users\owner\Dev\gmodds\instances'
$profiles = 'C:\Users\owner\Dev\GMod-LLM-Wiki\tools\gmod_server_profiles.json'
Set-Location $env:USERPROFILE
if (Get-Process gmod -ErrorAction SilentlyContinue) { throw 'The GMod client is running and holds the folder: close it, then run this again.' }
Rename-Item -LiteralPath (Join-Path $addons $old) -NewName $new
Write-Output "renamed $old -> $new"
foreach ($link in Get-ChildItem -Path "$instances\*\garrysmod\addons\$old" -ErrorAction SilentlyContinue) {
    if (-not ($link.Attributes -band [IO.FileAttributes]::ReparsePoint)) { Write-Output "skipped $($link.FullName): a real folder, not a link"; continue }
    cmd /c rmdir "$($link.FullName)" | Out-Null   # removes the junction only
    cmd /c mklink /J "$(Join-Path $link.Parent.FullName $new)" "$(Join-Path $addons $new)" | Out-Null
    Write-Output "re-linked $($link.Parent.FullName)\$new"
}
$text = Get-Content -LiteralPath $profiles -Raw
[IO.File]::WriteAllText($profiles, $text.Replace('"' + $old + '"', '"' + $new + '"'))
Write-Output 'server profile updated; restart or changelevel the server to load from the new folder'
