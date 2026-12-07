<#
.SYNOPSIS
    Installe, si VOUS le décidez, le moteur de langage local de Lumi : llama-server (llama.cpp, build CPU)
    et un petit modèle de langage au format GGUF. Lumi ne lance jamais ce script et ne télécharge rien seul.

.DESCRIPTION
    Télécharge :
      1. llama-server, build CPU officiel de llama.cpp (github.com/ggml-org/llama.cpp, « Releases »)
         -> <Lumi>\runtime\llama\
      2. un modèle « instruct » quantifié au format GGUF (Hugging Face)
         -> <Lumi>\models\
    Vérifie la taille et l'empreinte SHA-256 publiées par GitHub / Hugging Face (quand elles existent),
    l'en-tête « GGUF » du modèle et le lancement de « llama-server --version ».
    Ne modifie ni le registre, ni le PATH, ni les réglages de Lumi.

.PARAMETER Model
    small  (défaut) : Qwen2.5-1.5B-Instruct Q4_K_M, environ 1,1 Go, licence Apache 2.0.
    medium          : Qwen2.5-3B-Instruct Q4_K_M, environ 2 Go, licence « Qwen Research » (usage non
                      commercial) ; réponses plus riches, environ deux fois plus lentes.

.PARAMETER Destination
    Dossier de Lumi (celui qui contient Lumi.exe ou project.godot). Défaut : dossier parent de ce script.

.PARAMETER LlamaTag
    Version de llama.cpp (par exemple b6550). Défaut : la dernière version publiée.

.PARAMETER LlamaZip
    Chemin d'une archive llama.cpp Windows CPU déjà téléchargée à la main (llama-bNNNN-bin-win-cpu-x64.zip) :
    évite toute requête à l'API GitHub (utile si elle répond 403, limite de requêtes).
.PARAMETER SkipServer
    N'installe pas llama-server.

.PARAMETER SkipModel
    Ne télécharge pas de modèle.

.PARAMETER Force
    Réinstalle même si les fichiers sont déjà présents.

.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File tools\setup_llm.ps1

.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File tools\setup_llm.ps1 -Model medium -Destination "D:\Jeux\Lumi"
#>
[CmdletBinding()]
param(
    [ValidateSet('small', 'medium')][string]$Model = 'small',
    [string]$Destination = '',
    [string]$LlamaTag = 'latest',
    [string]$LlamaZip = '',
    [switch]$SkipServer,
    [switch]$SkipModel,
    [switch]$Force
)

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'   # Invoke-WebRequest est très lent avec sa barre de progression.
try {
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
} catch { }

$LlamaRepo = 'ggml-org/llama.cpp'
$UserAgent = 'lumi-setup-llm'
$Catalog = @{
    small  = @{ Repo = 'Qwen/Qwen2.5-1.5B-Instruct-GGUF'; File = 'qwen2.5-1.5b-instruct-q4_k_m.gguf'; MinSize = 700MB
                Label = 'Qwen2.5-1.5B-Instruct (Q4_K_M, environ 1,1 Go, licence Apache 2.0)' }
    medium = @{ Repo = 'Qwen/Qwen2.5-3B-Instruct-GGUF'; File = 'qwen2.5-3b-instruct-q4_k_m.gguf'; MinSize = 1500MB
                Label = 'Qwen2.5-3B-Instruct (Q4_K_M, environ 2 Go, licence Qwen Research : usage non commercial)' }
}

# --- Affichage -----------------------------------------------------------------------------------

function Write-Step([string]$Text) { Write-Host ''; Write-Host "==> $Text" -ForegroundColor Cyan }
function Write-Info([string]$Text) { Write-Host "    $Text" }
function Write-Good([string]$Text) { Write-Host "    OK : $Text" -ForegroundColor Green }
function Write-Caution([string]$Text) { Write-Host "    Attention : $Text" -ForegroundColor Yellow }

function Stop-Setup([string]$Text) {
    Write-Host ''
    Write-Host "ERREUR : $Text" -ForegroundColor Red
    Write-Host 'Corrigez le problème puis relancez le script : un téléchargement interrompu reprend où il en était.' -ForegroundColor Red
    exit 1
}

function Format-Size([double]$Bytes) {
    if ($Bytes -ge 1GB) { return ('{0:N1} Go' -f ($Bytes / 1GB)) }
    return ('{0:N0} Mo' -f ($Bytes / 1MB))
}

# --- Outils --------------------------------------------------------------------------------------

function Get-Prop($Object, [string]$Name) {
    if ($null -eq $Object) { return $null }
    $p = $Object.PSObject.Properties[$Name]
    if ($null -eq $p) { return $null }
    return $p.Value
}

function Get-Json([string]$Url) {
    return Invoke-RestMethod -Uri $Url -UseBasicParsing -UserAgent $UserAgent -TimeoutSec 60
}

function Find-WinAsset($Release, $Patterns) {
    $assets = Get-Prop $Release 'assets'
    if ($null -eq $assets) { return $null }
    foreach ($p in $Patterns) {
        foreach ($a in $assets) {
            if ([string](Get-Prop $a 'name') -match $p) { return $a }
        }
    }
    return $null
}

function Assert-FreeSpace([string]$Path, [double]$Needed) {
    try { $free = [IO.DriveInfo]::new([IO.Path]::GetPathRoot($Path)).AvailableFreeSpace } catch { return }
    if ($free -lt $Needed) {
        Stop-Setup ('espace disque insuffisant : {0} nécessaires, {1} libres.' -f (Format-Size $Needed), (Format-Size $free))
    }
}

$CurlExe = $null
$curlCmd = Get-Command 'curl.exe' -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
if ($null -ne $curlCmd) { $CurlExe = $curlCmd.Path }

# Programme externe sans que sa sortie d'erreur ne devienne une exception (Windows PowerShell 5.1).
function Invoke-Native([string]$Exe, [string[]]$Arguments) {
    $old = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        $lines = & $Exe @Arguments 2>&1 | ForEach-Object { $_.ToString() }
        return [pscustomobject]@{ Code = $LASTEXITCODE; Text = (@($lines) -join "`n") }
    } finally {
        $ErrorActionPreference = $old
    }
}

function Invoke-Curl([string[]]$Arguments) {
    $old = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try { & $CurlExe @Arguments; return $LASTEXITCODE } finally { $ErrorActionPreference = $old }
}

# Télécharge vers un fichier « .part » (reprise possible avec curl.exe, présent dans Windows 10/11).
function Save-Url([string]$Url, [string]$Part) {
    if ($null -ne $CurlExe) {
        $base = @('--location', '--fail', '--retry', '3', '--retry-delay', '2', '--connect-timeout', '30',
                  '--progress-bar', '--user-agent', $UserAgent, '--output', $Part)
        if (Test-Path -LiteralPath $Part) {
            if ((Invoke-Curl ($base + @('--continue-at', '-', $Url))) -eq 0) { return }
            Write-Caution 'reprise impossible : nouveau téléchargement complet.'
            Remove-Item -LiteralPath $Part -Force -ErrorAction SilentlyContinue
        }
        if ((Invoke-Curl ($base + @($Url))) -ne 0) { Stop-Setup "téléchargement impossible : $Url" }
    } else {
        try { Invoke-WebRequest -Uri $Url -OutFile $Part -UseBasicParsing -UserAgent $UserAgent -TimeoutSec 1800 }
        catch { Stop-Setup "téléchargement impossible : $Url ($($_.Exception.Message))" }
    }
}

function Confirm-File([string]$Path, [int64]$Size, [string]$Sha256) {
    $len = (Get-Item -LiteralPath $Path).Length
    if ($Size -gt 0 -and $len -ne $Size) {
        Remove-Item -LiteralPath $Path -Force
        Stop-Setup "taille inattendue ($len octets au lieu de $Size) : le fichier a été supprimé."
    }
    if ($Sha256) {
        Write-Info 'vérification de l''empreinte SHA-256...'
        $hash = (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
        if ($hash -ne $Sha256.ToLowerInvariant()) {
            Remove-Item -LiteralPath $Path -Force
            Stop-Setup 'empreinte SHA-256 différente de celle publiée : fichier corrompu ou modifié, il a été supprimé.'
        }
        Write-Good 'empreinte SHA-256 conforme'
    } else {
        Write-Caution 'aucune empreinte publiée pour ce fichier : seule la taille est vérifiée.'
    }
}

function Test-Gguf([string]$Path) {
    $fs = $null
    try {
        $fs = [IO.File]::OpenRead($Path)
        $buf = New-Object byte[] 4
        return ($fs.Read($buf, 0, 4) -eq 4 -and [Text.Encoding]::ASCII.GetString($buf) -eq 'GGUF')
    } catch {
        return $false
    } finally {
        if ($null -ne $fs) { $fs.Dispose() }
    }
}

# --- llama-server --------------------------------------------------------------------------------

function Install-Server {
    Write-Step 'llama-server (llama.cpp, version CPU)'
    $target = Join-Path $Destination 'runtime\llama'
    $exe = Join-Path $target 'llama-server.exe'
    if ((Test-Path -LiteralPath $exe) -and -not $Force) {
        Write-Good "déjà installé : $exe (option -Force pour réinstaller)"
        return
    }
    $arch = $env:PROCESSOR_ARCHITECTURE
    if ($env:PROCESSOR_ARCHITEW6432) { $arch = $env:PROCESSOR_ARCHITEW6432 }
    $patterns = @('bin-win-cpu-x64\.zip$', 'bin-win-avx2-x64\.zip$')
    if ($arch -eq 'ARM64') { $patterns = @('bin-win-cpu-arm64\.zip$') }
    elseif ($arch -ne 'AMD64') { Stop-Setup "Windows 64 bits requis (processeur : $arch)." }

    $work = Join-Path $Destination 'runtime\.telechargement'
    New-Item -ItemType Directory -Force -Path $work | Out-Null
    if ($LlamaZip -ne '') {
        if (-not (Test-Path -LiteralPath $LlamaZip -PathType Leaf)) { Stop-Setup "archive introuvable : $LlamaZip" }
        $zip = (Resolve-Path -LiteralPath $LlamaZip).Path
        $name = Split-Path -Leaf $zip
        $tag = 'archive fournie'
        Write-Info "archive locale $name ($(Format-Size (Get-Item -LiteralPath $zip).Length))"
    } else {
        # La « dernière version » de GitHub peut ne pas contenir d'archive Windows (étiquette sans binaire) :
        # on parcourt les versions récentes jusqu'à en trouver une qui en a une.
        $release = $null
        $asset = $null
        if ($LlamaTag -ne 'latest') {
            $api = "https://api.github.com/repos/$LlamaRepo/releases/tags/$LlamaTag"
            try { $release = Get-Json $api } catch { Stop-Setup "impossible de lire la version $LlamaTag de llama.cpp ($api) : $($_.Exception.Message)" }
            $asset = Find-WinAsset $release $patterns
        } else {
            $api = "https://api.github.com/repos/$LlamaRepo/releases?per_page=30"
            try { $listRaw = Get-Json $api } catch { Stop-Setup "impossible de lire les versions de llama.cpp ($api) : $($_.Exception.Message). Si c'est une erreur 403 (limite de requêtes de GitHub), attendez une heure, ou téléchargez à la main l'archive « llama-bNNNN-bin-win-cpu-x64.zip » depuis github.com/$LlamaRepo/releases puis relancez avec -LlamaZip <chemin du zip>." }
            # Windows PowerShell 5.1 renvoie un tableau JSON comme un seul objet : on le dépile à coup sûr.
            $list = @()
            foreach ($x in $listRaw) { $list += $x }
            foreach ($r in $list) {
                if ([bool](Get-Prop $r 'draft')) { continue }
                $found = Find-WinAsset $r $patterns
                if ($null -ne $found) { $release = $r; $asset = $found; break }
            }
        }
        $tag = [string](Get-Prop $release 'tag_name')
        if ($null -eq $asset) { Stop-Setup "aucune archive Windows CPU trouvée dans les versions récentes de llama.cpp : essayez une version précise avec -LlamaTag (étiquette de la forme bNNNN, voir github.com/$LlamaRepo/releases)." }
        $name = [string]$asset.name
        $url = [string]$asset.browser_download_url
        if (-not $url.StartsWith("https://github.com/$LlamaRepo/releases/download/")) { Stop-Setup "adresse de téléchargement inattendue : $url" }
        $size = [int64]$asset.size
        $sha = ''
        if ([string](Get-Prop $asset 'digest') -match '^sha256:([0-9a-fA-F]{64})$') { $sha = $Matches[1] }
        Write-Info "version $tag, archive $name ($(Format-Size $size))"
        Assert-FreeSpace $Destination ($size * 4)

        $zip = Join-Path $work $name
        Save-Url $url "$zip.part"
        Confirm-File "$zip.part" $size $sha
        Move-Item -LiteralPath "$zip.part" -Destination $zip -Force

    }

    $extract = Join-Path $work 'extrait'
    if (Test-Path -LiteralPath $extract) { Remove-Item -LiteralPath $extract -Recurse -Force }
    Expand-Archive -LiteralPath $zip -DestinationPath $extract -Force
    $found = Get-ChildItem -LiteralPath $extract -Recurse -File -Filter 'llama-server.exe' | Select-Object -First 1
    if ($null -eq $found) { Stop-Setup "llama-server.exe absent de l'archive $name." }

    # Seuls llama-server.exe et ses DLL sont copiés ; les DLL d'une version précédente sont retirées.
    New-Item -ItemType Directory -Force -Path $target | Out-Null
    Get-ChildItem -LiteralPath $target -File | Where-Object { $_.Extension -eq '.dll' -or $_.Name -eq 'llama-server.exe' } | Remove-Item -Force
    Copy-Item -LiteralPath $found.FullName -Destination $target -Force
    Get-ChildItem -LiteralPath $found.DirectoryName -File -Filter '*.dll' | ForEach-Object { Copy-Item -LiteralPath $_.FullName -Destination $target -Force }
    Set-Content -LiteralPath (Join-Path $target 'VERSION.txt') -Value "llama.cpp $tag ($name), installé par tools\setup_llm.ps1" -Encoding UTF8
    Remove-Item -LiteralPath $extract -Recurse -Force
    if ($LlamaZip -eq '') { Remove-Item -LiteralPath $zip -Force }

    $r = Invoke-Native $exe @('--version')
    if ($r.Code -eq -1073741515) {
        Stop-Setup 'llama-server ne démarre pas : une bibliothèque système manque (0xC0000135). Installez « Microsoft Visual C++ Redistributable 2015-2022 (x64) » depuis le site de Microsoft, puis relancez.'
    }
    if ($r.Code -ne 0) { Stop-Setup "llama-server ne démarre pas (code $($r.Code)) : $($r.Text)" }
    Write-Good "llama-server installé dans $target"
}

# --- Modèle GGUF ---------------------------------------------------------------------------------

function Install-Model {
    $m = $Catalog[$Model]
    Write-Step "Modèle de langage : $($m.Label)"
    $dir = Join-Path $Destination 'models'
    $file = Join-Path $dir $m.File
    New-Item -ItemType Directory -Force -Path $dir | Out-Null

    # Taille et empreinte officielles, lues sur l'API publique de Hugging Face.
    $size = [int64]0
    $sha = ''
    try {
        $tree = Get-Json "https://huggingface.co/api/models/$($m.Repo)/tree/main"
        foreach ($e in $tree) {
            if ([string](Get-Prop $e 'path') -eq $m.File) {
                $size = [int64](Get-Prop $e 'size')
                $oid = [string](Get-Prop (Get-Prop $e 'lfs') 'oid')
                if ($oid -match '^[0-9a-fA-F]{64}$') { $sha = $oid }
            }
        }
    } catch {
        Write-Caution "taille et empreinte officielles indisponibles ($($_.Exception.Message))."
    }

    if ((Test-Path -LiteralPath $file) -and -not $Force) {
        if ((Test-Gguf $file) -and ($size -le 0 -or (Get-Item -LiteralPath $file).Length -eq $size)) {
            Write-Good "déjà présent : $file (option -Force pour le retélécharger)"
            return
        }
        Write-Caution 'fichier présent mais incomplet ou invalide : nouveau téléchargement.'
        Remove-Item -LiteralPath $file -Force
    }
    Assert-FreeSpace $dir ([Math]::Max([double]$size, [double]$m.MinSize) + 200MB)
    Save-Url "https://huggingface.co/$($m.Repo)/resolve/main/$($m.File)" "$file.part"
    Confirm-File "$file.part" $size $sha
    if (-not (Test-Gguf "$file.part") -or (Get-Item -LiteralPath "$file.part").Length -lt $m.MinSize) {
        Remove-Item -LiteralPath "$file.part" -Force
        Stop-Setup 'le fichier reçu n''est pas un modèle GGUF valide : il a été supprimé.'
    }
    Move-Item -LiteralPath "$file.part" -Destination $file -Force
    Write-Good "modèle installé : $file"

    $names = [string[]]@(Get-ChildItem -LiteralPath $dir -File -Filter '*.gguf' | Where-Object { $_.Name -notmatch 'mmproj' } | ForEach-Object { $_.Name })
    if ($names.Count -gt 1) {
        [Array]::Sort($names, [StringComparer]::Ordinal)
        Write-Caution ("plusieurs modèles dans models\ : en mode auto, Lumi prend le premier par ordre alphabétique ({0}). Pour en imposer un : section [llm], model = ""models/{1}"" dans les réglages." -f $names[0], $m.File)
    }
}

# --- Programme principal -------------------------------------------------------------------------

if ($env:OS -ne 'Windows_NT') { Stop-Setup 'ce script est prévu pour Windows ; sous Linux, utilisez tools/setup_llm.sh.' }
if ($LlamaTag -notmatch '^[A-Za-z0-9._-]+$') { Stop-Setup "version de llama.cpp invalide : $LlamaTag" }
if ([string]::IsNullOrWhiteSpace($Destination)) { $Destination = Split-Path -Parent $PSScriptRoot }
if (-not (Test-Path -LiteralPath $Destination -PathType Container)) { Stop-Setup "dossier introuvable : $Destination" }
$Destination = (Resolve-Path -LiteralPath $Destination).ProviderPath
if (-not (Test-Path -LiteralPath (Join-Path $Destination 'project.godot')) -and
    -not (Get-ChildItem -LiteralPath $Destination -File -Filter 'Lumi*.exe' -ErrorAction SilentlyContinue)) {
    Write-Caution "ce dossier ne contient ni Lumi.exe ni project.godot : $Destination"
}

Write-Host 'Installation du moteur de langage local de Lumi (llama.cpp + modèle GGUF).'
Write-Host "Dossier de Lumi : $Destination"
Write-Host 'Sources : github.com/ggml-org/llama.cpp et huggingface.co. Rien n''est envoyé ; aucun réglage système n''est modifié.'

if (-not $SkipServer) { Install-Server }
if (-not $SkipModel) { Install-Model }

$work = Join-Path $Destination 'runtime\.telechargement'
if ((Test-Path -LiteralPath $work) -and -not (Get-ChildItem -LiteralPath $work -Force)) { Remove-Item -LiteralPath $work -Force }

Write-Step 'Terminé'
Write-Info 'Au prochain démarrage, Lumi lance llama-server tout seul (réglage [llm] backend = "auto", par défaut).'
Write-Info "Réglages : $env:APPDATA\Lumi\lumi\settings.cfg ; documentation : docs\llm.md."
Write-Info 'Pour désinstaller : supprimez les dossiers runtime\llama et models.'
exit 0
