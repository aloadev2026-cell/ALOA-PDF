# Desinstalle la console des licences ALOA PDF (PowerShell en administrateur).
#   -Tout : supprime aussi les reglages (cle Supabase et mot de passe).
param([switch]$Tout)
$ErrorActionPreference = 'Continue'
$tache = 'ALOA - Console licences'
Stop-ScheduledTask -TaskName $tache -ErrorAction SilentlyContinue
Unregister-ScheduledTask -TaskName $tache -Confirm:$false -ErrorAction SilentlyContinue
Get-Process aloa-console-licences -ErrorAction SilentlyContinue | Stop-Process -Force
Get-NetFirewallRule -DisplayName $tache -ErrorAction SilentlyContinue | Remove-NetFirewallRule
Remove-Item (Join-Path $env:ProgramFiles 'ALOA\Console licences') -Recurse -Force -ErrorAction SilentlyContinue
if ($Tout) { Remove-Item (Join-Path $env:ProgramData 'ALOA\Console licences') -Recurse -Force -ErrorAction SilentlyContinue }
Write-Host "Console des licences desinstallee."
