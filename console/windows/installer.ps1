# Installe la console des licences ALOA PDF sur ce serveur Windows.
# A lancer dans PowerShell ouvert en administrateur, depuis le dossier qui contient aloa-console-licences.exe :
#   powershell -ExecutionPolicy Bypass -File .\installer.ps1            (port 8085)
#   powershell -ExecutionPolicy Bypass -File .\installer.ps1 -Port 80   (si le port 80 est libre)
# Relancer le script met a jour la console ; les reglages deja saisis sont gardes.
param([int]$Port = 8085)
$ErrorActionPreference = 'Stop'

$admin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $admin) { throw "Lancez PowerShell en tant qu'administrateur, puis relancez ce script." }

$source = Join-Path $PSScriptRoot 'aloa-console-licences.exe'
if (-not (Test-Path $source)) { throw "aloa-console-licences.exe introuvable a cote de ce script." }
$programme = Join-Path $env:ProgramFiles 'ALOA\Console licences'
$donnees = Join-Path $env:ProgramData 'ALOA\Console licences'
$config = Join-Path $donnees 'config.json'
$tache = 'ALOA - Console licences'

# Arreter l'ancienne version
if (Get-ScheduledTask -TaskName $tache -ErrorAction SilentlyContinue) { Stop-ScheduledTask -TaskName $tache -ErrorAction SilentlyContinue; Start-Sleep 2 }
Get-Process aloa-console-licences -ErrorAction SilentlyContinue | Stop-Process -Force

New-Item -ItemType Directory -Force -Path $programme, $donnees | Out-Null
# Reglages lisibles par SYSTEM et les administrateurs seulement (noms de groupes par SID : Windows francais ou anglais)
icacls $donnees /inheritance:r /grant:r '*S-1-5-18:(OI)(CI)F' '*S-1-5-32-544:(OI)(CI)F' | Out-Null
if ($LASTEXITCODE -ne 0) { throw "Impossible de proteger le dossier $donnees." }
Copy-Item $source (Join-Path $programme 'aloa-console-licences.exe') -Force
Copy-Item (Join-Path $PSScriptRoot 'desinstaller.ps1') $programme -Force -ErrorAction SilentlyContinue

function Lire-Secret([string]$question) {
  $s = Read-Host -AsSecureString $question
  $b = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($s)
  try { [Runtime.InteropServices.Marshal]::PtrToStringBSTR($b) } finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($b) }
}

$garder = $false
if (Test-Path $config) { $garder = (Read-Host "Reglages deja presents. Les garder ? (O/n)") -notmatch '^[nN]' }
if (-not $garder) {
  Write-Host ""
  Write-Host "Cle secrete Supabase : tableau de bord Supabase du projet ALOA INFORMATIQUE - PDF,"
  Write-Host "Project Settings > API Keys > Secret keys (commence par sb_secret_)."
  $cle = Lire-Secret "Cle secrete Supabase"
  if ($cle -notmatch '^(sb_secret_|eyJ)') { throw "Cette cle ne ressemble pas a une cle secrete Supabase (sb_secret_...)." }
  $utilisateur = Read-Host "Identifiant de la console (Entree = aloa)"
  if (-not $utilisateur) { $utilisateur = 'aloa' }
  do {
    $mdp = Lire-Secret "Mot de passe de la console (10 caracteres minimum)"
    $mdp2 = Lire-Secret "Confirmez le mot de passe"
    if ($mdp -ne $mdp2) { Write-Host "Les deux saisies different." -ForegroundColor Yellow }
    elseif ($mdp.Length -lt 10) { Write-Host "10 caracteres minimum." -ForegroundColor Yellow }
  } until ($mdp -eq $mdp2 -and $mdp.Length -ge 10)
  $json = [ordered]@{ supabase_url = 'https://jueydqsdhcjofoclrjjw.supabase.co'; supabase_secret_key = $cle; utilisateur = $utilisateur; mot_de_passe = $mdp; port = $Port } | ConvertTo-Json
  [IO.File]::WriteAllText($config, $json, (New-Object Text.UTF8Encoding $false))
} else {
  $c = Get-Content $config -Raw | ConvertFrom-Json
  $c.port = $Port
  [IO.File]::WriteAllText($config, ($c | ConvertTo-Json), (New-Object Text.UTF8Encoding $false))
}

# Pare-feu : le port n'est ouvert qu'aux adresses des reseaux locaux
Get-NetFirewallRule -DisplayName $tache -ErrorAction SilentlyContinue | Remove-NetFirewallRule
New-NetFirewallRule -DisplayName $tache -Direction Inbound -Protocol TCP -LocalPort $Port -Action Allow `
  -RemoteAddress @('10.0.0.0/8', '172.16.0.0/12', '192.168.0.0/16') -Profile Any | Out-Null

# Demarrage automatique avec Windows (compte SYSTEM), relance en cas d'arret
$action = New-ScheduledTaskAction -Execute (Join-Path $programme 'aloa-console-licences.exe') -WorkingDirectory $programme
$declencheur = New-ScheduledTaskTrigger -AtStartup
$compte = New-ScheduledTaskPrincipal -UserId 'SYSTEM' -LogonType ServiceAccount -RunLevel Highest
$options = New-ScheduledTaskSettingsSet -ExecutionTimeLimit ([TimeSpan]::Zero) -RestartCount 999 -RestartInterval (New-TimeSpan -Minutes 1) `
  -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable -MultipleInstances IgnoreNew
Register-ScheduledTask -TaskName $tache -Action $action -Trigger $declencheur -Principal $compte -Settings $options -Force `
  -Description 'Console des licences ALOA PDF (reseau local uniquement).' | Out-Null
Start-ScheduledTask -TaskName $tache

$ok = $false
foreach ($i in 1..15) {
  Start-Sleep 1
  try { if ((Invoke-WebRequest "http://127.0.0.1:$Port/sante" -UseBasicParsing -TimeoutSec 2).StatusCode -eq 200) { $ok = $true; break } } catch {}
}
$journal = Join-Path $donnees 'console.log'
if (-not $ok) {
  Write-Host "La console ne repond pas. Dernieres lignes du journal ($journal) :" -ForegroundColor Red
  if (Test-Path $journal) { Get-Content $journal -Tail 15 }
  exit 1
}
$ips = Get-NetIPAddress -AddressFamily IPv4 | Where-Object { $_.IPAddress -match '^(10\.|172\.(1[6-9]|2\d|3[01])\.|192\.168\.)' } | ForEach-Object IPAddress
$suffixe = if ($Port -eq 80) { '' } else { ":$Port" }
Write-Host ""
Write-Host "Console des licences installee." -ForegroundColor Green
Write-Host "Depuis un poste du reseau ALOA : http://$($env:COMPUTERNAME)$suffixe"
foreach ($ip in $ips) { Write-Host "                            ou : http://$ip$suffixe" }
Write-Host "Journal : $journal"
