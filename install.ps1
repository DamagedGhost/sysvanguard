<#
    SysVanguard - instalador / lanzador (bootstrapper)

    Uso por defecto (descarga release fijo verificado):
        irm https://raw.githubusercontent.com/DamagedGhost/sysvanguard/main/install.ps1 | iex

    Con parametros (PowerShell abierto como Administrador):
        & ([scriptblock]::Create((irm https://raw.githubusercontent.com/DamagedGhost/sysvanguard/main/install.ps1))) -Gui
        & ([scriptblock]::Create((irm https://raw.githubusercontent.com/DamagedGhost/sysvanguard/main/install.ps1))) -Preset Rapido
        & ([scriptblock]::Create((irm https://raw.githubusercontent.com/DamagedGhost/sysvanguard/main/install.ps1))) -Version latest -Gui
        & ([scriptblock]::Create((irm https://raw.githubusercontent.com/DamagedGhost/sysvanguard/main/install.ps1))) -NoRun

    Que hace:
        1. Descarga el release indicado (por defecto tag fijo v0.9.1) y su archivo .sha256.
        2. Verifica estrictamente el hash SHA256; si no coincide, aborta sin tocar %ProgramFiles%\SysVanguard.
        3. Instala en %ProgramFiles%\SysVanguard preservando config\branding.psd1 local (salvo -ResetConfig).
        4. Ejecuta sysvanguard.ps1 con Windows PowerShell 5.1 (salvo -NoRun).

    NOTA: este archivo debe mantenerse en ASCII puro (sin tildes ni enes) para evitar
    problemas de codificacion al ejecutarse con "irm | iex" en Windows PowerShell 5.1.
#>
param(
    [switch]$Gui,
    [ValidatePattern('^[A-Za-z]*$')]
    [string]$Preset = '',
    [ValidatePattern('^(v[0-9]+\.[0-9]+\.[0-9]+([\-A-Za-z0-9\.]+)?|latest)$')]
    [string]$Version = 'v0.9.1',
    [switch]$ResetConfig,
    [switch]$NoRun
)

$ErrorActionPreference = 'Stop'
$ProgressPreference    = 'SilentlyContinue'
[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12

$repo = 'DamagedGhost/sysvanguard'
$base = if ($Version -eq 'latest') {
    "https://github.com/$repo/releases/latest/download"
} else {
    "https://github.com/$repo/releases/download/$Version"
}
$dest = Join-Path $env:ProgramFiles 'SysVanguard'
$tmp  = Join-Path $env:TEMP ('sysvanguard_' + [guid]::NewGuid().ToString('N'))

# --- Requiere Administrador ---
$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$isAdmin  = ([Security.Principal.WindowsPrincipal]$identity).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) {
    Write-Host 'Abre PowerShell como Administrador y vuelve a ejecutar el comando.' -ForegroundColor Red
    return
}

try {
    New-Item -Path $tmp -ItemType Directory -Force | Out-Null
    $zip   = Join-Path $tmp 'sysvanguard.zip'
    $sha   = "$zip.sha256"
    $stage = Join-Path $tmp 'stage'

    Write-Host "[1/4] Descargando SysVanguard ($Version) desde GitHub Releases..." -ForegroundColor Cyan
    Invoke-WebRequest -Uri "$base/sysvanguard.zip" -OutFile $zip -UseBasicParsing
    Invoke-WebRequest -Uri "$base/sysvanguard.zip.sha256" -OutFile $sha -UseBasicParsing

    Write-Host '[2/4] Verificando integridad SHA256...' -ForegroundColor Cyan
    $rawSha = [System.IO.File]::ReadAllText($sha, [System.Text.Encoding]::ASCII).Trim()
    if ($rawSha -match '^([0-9a-fA-F]{64})(?:\s+\*?sysvanguard\.zip)?$') {
        $expectedHash = $matches[1].ToLowerInvariant()
    } else {
        $expectedHash = $rawSha
    }
    if ($expectedHash -notmatch '^[0-9a-fA-F]{64}$') {
        throw "Formato de archivo SHA256 invalido. Se aborta la instalacion sin modificar $dest."
    }

    $actualHash = (Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash.ToLowerInvariant()
    if ($actualHash -ne $expectedHash) {
        throw "Verificacion SHA256 fallida (esperado: $expectedHash, actual: $actualHash). Se aborta sin modificar $dest."
    }

    Write-Host "[3/4] Instalando en $dest..." -ForegroundColor Cyan
    New-Item -Path $stage -ItemType Directory -Force | Out-Null
    Expand-Archive -LiteralPath $zip -DestinationPath $stage -Force

    $stagedEntry = Join-Path $stage 'sysvanguard.ps1'
    if (-not (Test-Path -LiteralPath $stagedEntry)) {
        throw "El paquete descargado no contiene sysvanguard.ps1 en la raiz. Se aborta sin modificar $dest."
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
        Write-Host '  [i] Preferencias locales de config\branding.psd1 preservadas.' -ForegroundColor DarkGray
    }

    if ($NoRun) {
        Write-Host "[4/4] Instalacion completada en $dest (-NoRun activo, no se inicia la aplicacion)." -ForegroundColor Green
        return
    }

    $entryScript = Join-Path $dest 'sysvanguard.ps1'
    $psExe = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    if (-not (Test-Path -LiteralPath $psExe)) {
        $psExe = 'powershell.exe'
    }

    $launchArgs = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $entryScript)
    if ($Gui) {
        $launchArgs += '-Gui'
    }
    if ($Preset) {
        $launchArgs += @('-Preset', $Preset)
    }

    Write-Host '[4/4] Iniciando SysVanguard...' -ForegroundColor Green
    & $psExe @launchArgs
} finally {
    if (Test-Path -LiteralPath $tmp) {
        Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
    }
}
