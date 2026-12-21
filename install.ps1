<#
    SysVanguard - instalador / lanzador verificador (bootstrapper)

    Uso recomendado (PowerShell abierto como Administrador):
        & ([scriptblock]::Create((irm https://raw.githubusercontent.com/DamagedGhost/sysvanguard/main/install.ps1))) -Gui

    Otros parametros opcionales:
        -Force          Fuerza reinstalacion completa aunque esa version ya este instalada.
        -ResetConfig    Restaura config\branding.psd1 a sus valores de fabrica al instalar.
        -NoRun          Solo instala o verifica sin abrir la interfaz al terminar.
        -Uninstall      Elimina SysVanguard (%ProgramFiles%\SysVanguard y %ProgramData%\SondeoPC) sin dejar rastro.
        -PurgeReports   Junto con -Uninstall, borra tambien reportes sysvanguard-*.html del Escritorio.
        -Cli            [DEPRECADO] Fuerza abrir el menu antiguo en consola.
        -Preset <Name>  [DEPRECADO] Ejecuta un flujo CLI desatendido.

    NOTA: este archivo debe mantenerse en ASCII puro (sin tildes, sin enes y sin BOM)
    para evitar problemas de codificacion al ejecutarse con "irm | iex" en Windows PowerShell 5.1.
#>
param(
    [switch]$Gui,
    [switch]$Cli,
    [ValidatePattern('^[A-Za-z]*$')]
    [string]$Preset = '',
    [ValidatePattern('^(v[0-9]+\.[0-9]+\.[0-9]+([\-A-Za-z0-9\.]+)?|latest)$')]
    [string]$Version = 'v0.9.2',
    [switch]$Force,
    [switch]$ResetConfig,
    [switch]$NoRun,
    [switch]$Uninstall,
    [switch]$PurgeReports
)

$ErrorActionPreference = 'Stop'
$ProgressPreference    = 'SilentlyContinue'
[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12

$repo    = 'DamagedGhost/sysvanguard'
$dest    = Join-Path $env:ProgramFiles 'SysVanguard'
$dataDir = Join-Path $env:ProgramData 'SondeoPC'
$tempDir = Join-Path $env:TEMP 'SondeoPC'
$tmp     = Join-Path $env:TEMP ('sysvanguard_' + [guid]::NewGuid().ToString('N'))

# --- Requiere Administrador ---
$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$isAdmin  = ([Security.Principal.WindowsPrincipal]$identity).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) {
    Write-Host '[ERROR] Abre PowerShell como Administrador y vuelve a ejecutar el comando.' -ForegroundColor Red
    return
}

# --- Desinstalacion limpia sin dejar rastro (-Uninstall) ---
if ($Uninstall) {
    foreach ($targetDir in @($dest, $dataDir, $tempDir)) {
        if (Test-Path -LiteralPath $targetDir) {
            Remove-Item -LiteralPath $targetDir -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
    if ($PurgeReports) {
        $desktopDir = [Environment]::GetFolderPath('Desktop')
        if (-not $desktopDir -or -not (Test-Path -LiteralPath $desktopDir)) {
            $desktopDir = Join-Path $env:USERPROFILE 'Desktop'
        }
        if (Test-Path -LiteralPath $desktopDir) {
            Get-ChildItem -LiteralPath $desktopDir -Filter 'sysvanguard-*.html' -File -ErrorAction SilentlyContinue |
                Remove-Item -Force -ErrorAction SilentlyContinue
        }
    }
    Write-Host '[OK] SysVanguard y sus archivos locales fueron eliminados sin dejar rastro.' -ForegroundColor Green
    return
}

function Start-InstalledSysVanguard {
    param([string]$RootPath)
    $entryScript = Join-Path $RootPath 'sysvanguard.ps1'
    $psExe = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    if (-not (Test-Path -LiteralPath $psExe)) {
        $psExe = 'powershell.exe'
    }

    $useCli = ($Cli -or (-not [string]::IsNullOrWhiteSpace($Preset)))
    if ($useCli) {
        Write-Host '[AVISO] El despliegue por consola (CLI) esta deprecado. Se recomienda usar la interfaz grafica (-Gui).' -ForegroundColor Yellow
    }

    $launchArgs = @('-NoProfile', '-ExecutionPolicy', 'Bypass')
    if (-not $useCli) {
        $launchArgs += '-STA'
    }
    $launchArgs += @('-File', $entryScript)

    if (-not $useCli) {
        $launchArgs += '-Gui'
    } elseif ($Preset) {
        $launchArgs += @('-Preset', $Preset)
    }

    & $psExe @launchArgs
}

# --- Detectar si ya esta instalado para no reescribir innecesariamente ---
$existingEntry   = Join-Path $dest 'sysvanguard.ps1'
$existingVerFile = Join-Path $dest 'config\version.psd1'
$installedTag    = ''
if ((Test-Path -LiteralPath $existingEntry) -and (Test-Path -LiteralPath $existingVerFile)) {
    try {
        $verData = Import-PowerShellDataFile -LiteralPath $existingVerFile -ErrorAction Stop
        if ($verData -and $verData.ContainsKey('Version') -and $verData['Version']) {
            $installedTag = 'v' + ([string]$verData['Version']).Trim()
        }
    } catch {}
}

$targetTag = $Version
if ($Version -eq 'latest') {
    try {
        $req = [System.Net.HttpWebRequest]::Create("https://github.com/$repo/releases/latest")
        $req.Method = 'HEAD'
        $req.AllowAutoRedirect = $true
        $resp = $req.GetResponse()
        $finalUri = [string]$resp.ResponseUri.AbsoluteUri
        $resp.Close()
        if ($finalUri -match '/tag/(v[0-9]+\.[0-9]+\.[0-9]+[^/\?]*)$') {
            $targetTag = $matches[1]
        }
    } catch {}
}

if ($installedTag -and (-not $Force) -and (-not $ResetConfig) -and ($installedTag -eq $targetTag)) {
    if ($NoRun) {
        Write-Host "[OK] SysVanguard ($installedTag) ya esta instalado en $dest (usa -Force para reinstalar)." -ForegroundColor Green
        return
    }
    Write-Host "[OK] SysVanguard ($installedTag) ya esta instalado. Iniciando programa..." -ForegroundColor Green
    Start-InstalledSysVanguard -RootPath $dest
    return
}

$base = if ($Version -eq 'latest') {
    "https://github.com/$repo/releases/latest/download"
} else {
    "https://github.com/$repo/releases/download/$Version"
}

try {
    New-Item -Path $tmp -ItemType Directory -Force | Out-Null
    $zip   = Join-Path $tmp 'sysvanguard.zip'
    $sha   = "$zip.sha256"
    $stage = Join-Path $tmp 'stage'

    Invoke-WebRequest -Uri "$base/sysvanguard.zip" -OutFile $zip -UseBasicParsing
    Invoke-WebRequest -Uri "$base/sysvanguard.zip.sha256" -OutFile $sha -UseBasicParsing

    $rawSha = [System.IO.File]::ReadAllText($sha, [System.Text.Encoding]::ASCII).Trim()
    if ($rawSha -match '^([0-9a-fA-F]{64})(?:\s+\*?sysvanguard\.zip)?$') {
        $expectedHash = $matches[1].ToLowerInvariant()
    } else {
        $expectedHash = $rawSha
    }
    if ($expectedHash -notmatch '^[0-9a-fA-F]{64}$') {
        Write-Host '[ERROR] Verificacion de integridad fallida (formato invalido). No se modifico el equipo.' -ForegroundColor Red
        return
    }

    $actualHash = (Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash.ToLowerInvariant()
    if ($actualHash -ne $expectedHash) {
        Write-Host '[ERROR] Verificacion de integridad fallida. No se modifico el equipo.' -ForegroundColor Red
        return
    }

    New-Item -Path $stage -ItemType Directory -Force | Out-Null
    Expand-Archive -LiteralPath $zip -DestinationPath $stage -Force

    $stagedEntry = Join-Path $stage 'sysvanguard.ps1'
    if (-not (Test-Path -LiteralPath $stagedEntry)) {
        Write-Host '[ERROR] Paquete incompleto en el servidor. No se modifico el equipo.' -ForegroundColor Red
        return
    }

    $existingBranding = Join-Path $dest 'config\branding.psd1'
    $backupBranding   = Join-Path $tmp 'branding.backup.psd1'
    $hadBranding      = $false
    if ((-not $ResetConfig) -and (Test-Path -LiteralPath $existingBranding)) {
        Copy-Item -LiteralPath $existingBranding -Destination $backupBranding -Force
        $hadBranding = $true
    }

    if (Test-Path -LiteralPath $dest) {
        Get-ChildItem -LiteralPath $dest -Force | Remove-Item -Recurse -Force
    } else {
        New-Item -Path $dest -ItemType Directory -Force | Out-Null
    }

    Get-ChildItem -LiteralPath $stage -Force | ForEach-Object {
        Copy-Item -LiteralPath $_.FullName -Destination $dest -Recurse -Force
    }

    if ($hadBranding -and (Test-Path -LiteralPath $backupBranding)) {
        $destConfigDir = Join-Path $dest 'config'
        if (-not (Test-Path -LiteralPath $destConfigDir)) {
            New-Item -Path $destConfigDir -ItemType Directory -Force | Out-Null
        }
        Copy-Item -LiteralPath $backupBranding -Destination $existingBranding -Force
    }

    Write-Host "[OK] Integridad OK ($targetTag) - Instalacion verificada en $dest." -ForegroundColor Green

    if ($NoRun) {
        return
    }

    Start-InstalledSysVanguard -RootPath $dest
} finally {
    if (Test-Path -LiteralPath $tmp) {
        Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
    }
}
