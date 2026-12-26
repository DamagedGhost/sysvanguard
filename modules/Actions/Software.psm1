<#
    Software.psm1
    Gestor de software esencial mediante Microsoft WinGet (Instalar, Actualizar, Desinstalar y Kits).
    - Valida estrictamente cada ID contra la lista blanca de 'config/software.json'.
    - Lee Kits configurables desde 'config/software.json' (sin IDs quemados en la GUI).
    - Interpreta codigos HRESULT reales de WinGet (incluyendo 0x8A15007D de ambito de usuario en Admin).
    - Reintenta automaticamente en contexto de usuario estandar (runas /trustlevel:0x20000) o desinstalador HKCU
      cuando WinGet bloquea la operacion por ejecutarse como Administrador (0x8A15007D).
    - Verifica en el Registro tras desinstalar que el programa realmente haya desaparecido antes de reportar exito.
#>

# Codigos de salida HRESULT firmados (Int32) documentados por winget-cli
$script:WINGET_OK                         = 0
$script:WINGET_INSTALLER_FAILED           = -1978335217  # 0x8A15000F
$script:WINGET_NO_APPLICATIONS_FOUND      = -1978335212  # 0x8A150014
$script:WINGET_UNINSTALL_FAILED           = -1978335205  # 0x8A15001B
$script:WINGET_INSTALL_ALREADY_INSTALLED  = -1978335190  # 0x8A15002A
$script:WINGET_UPDATE_NOT_APPLICABLE      = -1978335189  # 0x8A15002B
$script:WINGET_STORE_CERT_PINNING         = -1978335138  # 0x8A15005E
$script:WINGET_PACKAGE_ALREADY_INSTALLED  = -1978335135  # 0x8A150061
$script:WINGET_ADMIN_CONTEXT_PROHIBITED   = -1978335107  # 0x8A15007D (Paquete en ambito de usuario bloqueado desde Admin)

function Get-WingetExecutable {
    $cmd = Get-Command "winget.exe" -ErrorAction SilentlyContinue | Select-Object -First 1 -ExpandProperty Source
    if ($cmd -and (Test-Path -LiteralPath $cmd)) { return $cmd }

    $localCandidate = Join-Path $env:LOCALAPPDATA "Microsoft\WindowsApps\winget.exe"
    if (Test-Path -LiteralPath $localCandidate) { return $localCandidate }

    $pkgCandidate = Get-ChildItem "$env:ProgramFiles\WindowsApps\Microsoft.DesktopAppInstaller_*_x64__8wekyb3d8bbwe\winget.exe" -ErrorAction SilentlyContinue |
        Sort-Object FullName -Descending | Select-Object -First 1 -ExpandProperty FullName
    if ($pkgCandidate -and (Test-Path -LiteralPath $pkgCandidate)) { return $pkgCandidate }

    return $null
}

function Test-WingetAvailable {
    return ($null -ne (Get-WingetExecutable))
}

function Get-SoftwareCatalog {
    param([string]$Path = "")
    if ($Path -and (Test-Path -LiteralPath $Path)) {
        return (Get-Content -LiteralPath $Path -Raw -Encoding UTF8 | ConvertFrom-Json)
    }
    $candidatos = @(
        (Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) "config\software.json"),
        (Join-Path $PSScriptRoot "..\..\config\software.json")
    )
    foreach ($c in $candidatos) {
        if ($c -and (Test-Path -LiteralPath $c)) {
            return (Get-Content -LiteralPath $c -Raw -Encoding UTF8 | ConvertFrom-Json)
        }
    }
    return $null
}

function Get-SoftwareKits {
    param([string]$CatalogPath = "")
    $cat = Get-SoftwareCatalog -Path $CatalogPath
    if (-not $cat -or -not $cat.PSObject.Properties['Kits'] -or -not $cat.Kits) { return @() }

    $kits = foreach ($prop in $cat.Kits.PSObject.Properties) {
        $v = $prop.Value
        [PSCustomObject]@{
            Key         = $prop.Name
            Nombre      = if ($v.nombre) { [string]$v.nombre } else { $prop.Name }
            Descripcion = if ($v.descripcion) { [string]$v.descripcion } else { "" }
            Paquetes    = @($v.paquetes)
        }
    }
    return @($kits)
}

function Get-InstalledDisplayNamesFast {
    $names = [System.Collections.Generic.List[string]]::new()
    $regRoots = @(
        @{ Hive = [Microsoft.Win32.Registry]::LocalMachine; Sub = 'SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall' }
        @{ Hive = [Microsoft.Win32.Registry]::LocalMachine; Sub = 'SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall' }
        @{ Hive = [Microsoft.Win32.Registry]::CurrentUser;  Sub = 'SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall' }
    )
    foreach ($r in $regRoots) {
        try {
            $baseKey = $r.Hive.OpenSubKey($r.Sub, $false)
            if ($null -ne $baseKey) {
                foreach ($subName in $baseKey.GetSubKeyNames()) {
                    try {
                        $sk = $baseKey.OpenSubKey($subName, $false)
                        if ($null -ne $sk) {
                            $dn = $sk.GetValue('DisplayName', $null)
                            if ($dn) { $names.Add([string]$dn) }
                            $sk.Close()
                        }
                    } catch {}
                }
                $baseKey.Close()
            }
        } catch {}
    }
    return $names
}

function Test-CuratedPackageInstalled {
    param([string]$DetectionPattern)
    if (-not $DetectionPattern) { return $false }
    $installedNames = Get-InstalledDisplayNamesFast
    $patterns = @($DetectionPattern -split '\|' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
    foreach ($n in $installedNames) {
        foreach ($pat in $patterns) {
            if ($n -like $pat) {
                return $true
            }
        }
    }
    return $false
}

function Get-WingetPinnedIds {
    param([string]$CatalogPath = "")
    $wingetExe = Get-WingetExecutable
    if (-not $wingetExe) { return @() }
    $cat = Get-SoftwareCatalog -Path $CatalogPath
    if (-not $cat -or -not $cat.Paquetes) { return @() }

    try {
        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName = $wingetExe
        $psi.Arguments = "pin list --disable-interactivity --accept-source-agreements"
        $psi.RedirectStandardOutput = $true
        $psi.RedirectStandardError  = $true
        $psi.UseShellExecute = $false
        $psi.CreateNoWindow  = $true
        $psi.StandardOutputEncoding = [System.Text.Encoding]::UTF8
        $p = [System.Diagnostics.Process]::Start($psi)
        if (-not $p.WaitForExit(5000)) {
            try { $p.Kill() } catch {}
            return @()
        }
        $out = $p.StandardOutput.ReadToEnd()
        if (-not $out) { return @() }

        $pinned = [System.Collections.Generic.List[string]]::new()
        foreach ($pkg in $cat.Paquetes) {
            $escaped = [regex]::Escape([string]$pkg.id)
            if ($out -match "(?m)(^|\s)$escaped(\s|$)") {
                $pinned.Add([string]$pkg.id)
            }
        }
        return @($pinned)
    } catch {
        return @()
    }
}

function Add-WingetPackagePin {
    param(
        [Parameter(Mandatory = $true)]
        [string]$PackageId,
        [string]$CatalogPath = ""
    )
    $val = Test-ValidCuratedPackage -PackageId $PackageId -CatalogPath $CatalogPath
    if (-not $val.Valid) {
        return [ordered]@{ Id = $PackageId; Nombre = $PackageId; Exito = $false; Mensaje = $val.Reason }
    }
    $pkg = $val.Package
    $wingetExe = Get-WingetExecutable
    if (-not $wingetExe) {
        return [ordered]@{ Id = $PackageId; Nombre = $pkg.nombre; Exito = $false; Mensaje = "WinGet no encontrado" }
    }

    try {
        $argStr = "pin add --id $PackageId --exact --disable-interactivity --accept-source-agreements"
        $p = Start-Process -FilePath $wingetExe -ArgumentList $argStr -WindowStyle Hidden -PassThru -ErrorAction Stop
        if (-not $p.WaitForExit(20000)) {
            try { Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue } catch {}
            return [ordered]@{ Id = $PackageId; Nombre = $pkg.nombre; Exito = $false; Mensaje = "Timeout al fijar versión" }
        }
        if ($p.ExitCode -eq 0 -or ($PackageId -in (Get-WingetPinnedIds -CatalogPath $CatalogPath))) {
            return [ordered]@{ Id = $PackageId; Nombre = $pkg.nombre; Exito = $true; Mensaje = "Versión fijada (no se actualizará por lote)" }
        }
        return [ordered]@{ Id = $PackageId; Nombre = $pkg.nombre; Exito = $false; Mensaje = "No se pudo fijar (verifica que el programa esté instalado y reconocido por WinGet)" }
    } catch {
        return [ordered]@{ Id = $PackageId; Nombre = $pkg.nombre; Exito = $false; Mensaje = $_.Exception.Message }
    }
}

function Remove-WingetPackagePin {
    param(
        [Parameter(Mandatory = $true)]
        [string]$PackageId,
        [string]$CatalogPath = ""
    )
    $val = Test-ValidCuratedPackage -PackageId $PackageId -CatalogPath $CatalogPath
    if (-not $val.Valid) {
        return [ordered]@{ Id = $PackageId; Nombre = $PackageId; Exito = $false; Mensaje = $val.Reason }
    }
    $pkg = $val.Package
    $wingetExe = Get-WingetExecutable
    if (-not $wingetExe) {
        return [ordered]@{ Id = $PackageId; Nombre = $pkg.nombre; Exito = $false; Mensaje = "WinGet no encontrado" }
    }

    try {
        $argStr = "pin remove --id $PackageId --exact --disable-interactivity --accept-source-agreements"
        $p = Start-Process -FilePath $wingetExe -ArgumentList $argStr -WindowStyle Hidden -PassThru -ErrorAction Stop
        if (-not $p.WaitForExit(20000)) {
            try { Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue } catch {}
            return [ordered]@{ Id = $PackageId; Nombre = $pkg.nombre; Exito = $false; Mensaje = "Timeout al desfijar versión" }
        }
        if ($p.ExitCode -eq 0 -or ($PackageId -notin (Get-WingetPinnedIds -CatalogPath $CatalogPath))) {
            return [ordered]@{ Id = $PackageId; Nombre = $pkg.nombre; Exito = $true; Mensaje = "Pin eliminado (volverá a recibir actualizaciones)" }
        }
        return [ordered]@{ Id = $PackageId; Nombre = $pkg.nombre; Exito = $false; Mensaje = "No se pudo quitar el pin en WinGet" }
    } catch {
        return [ordered]@{ Id = $PackageId; Nombre = $pkg.nombre; Exito = $false; Mensaje = $_.Exception.Message }
    }
}

function Get-SoftwareCatalogWithStatus {
    param(
        [string]$CatalogPath = "",
        [switch]$IncludePins
    )
    $cat = Get-SoftwareCatalog -Path $CatalogPath
    if (-not $cat -or -not $cat.Paquetes) { return @() }

    $installedNames = Get-InstalledDisplayNamesFast
    $pinnedIds      = if ($IncludePins) { @(Get-WingetPinnedIds -CatalogPath $CatalogPath) } else { @() }
    $idx = 1
    $result = foreach ($pkg in $cat.Paquetes) {
        $pattern = $pkg.patron_deteccion
        $isInstalled = $false
        if ($pattern) {
            $patterns = @($pattern -split '\|' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
            foreach ($n in $installedNames) {
                foreach ($pat in $patterns) {
                    if ($n -like $pat) {
                        $isInstalled = $true
                        break
                    }
                }
                if ($isInstalled) { break }
            }
        }
        $isPinned = ($pinnedIds -contains [string]$pkg.id)
        [PSCustomObject]@{
            Indice      = $idx
            Id          = $pkg.id
            Nombre      = $pkg.nombre
            Categoria   = $pkg.categoria
            Patron      = $pattern
            Descripcion = $pkg.descripcion
            Instalado   = $isInstalled
            Fijado      = $isPinned
            EstadoTexto = if ($isInstalled -and $isPinned) { "INSTALADO (FIJADO)" } elseif ($isInstalled) { "INSTALADO" } else { "NO INSTALADO" }
        }
        $idx++
    }
    return @($result)
}

function Test-ValidCuratedPackage {
    param(
        [string]$PackageId,
        [string]$CatalogPath = ""
    )

    if (-not $PackageId -or ($PackageId -notmatch '^[a-zA-Z0-9\.\+\-_]+$')) {
        Write-Host "  [SEGURIDAD] ID de paquete con formato invalido rechazado: $PackageId" -ForegroundColor Red
        return [ordered]@{ Valid = $false; Package = $null; Reason = "ID invalido" }
    }

    $cat = Get-SoftwareCatalog -Path $CatalogPath
    $allowedPkg = if ($cat -and $cat.Paquetes) { $cat.Paquetes | Where-Object { $_.id -eq $PackageId } | Select-Object -First 1 } else { $null }
    if (-not $allowedPkg) {
        Write-Host "  [SEGURIDAD] Paquete '$PackageId' no pertenece al catalogo verificado de SysVanguard." -ForegroundColor Red
        return [ordered]@{ Valid = $false; Package = $null; Reason = "Fuera de lista blanca" }
    }

    return [ordered]@{ Valid = $true; Package = $allowedPkg; Reason = "" }
}

function Resolve-WingetExitCode {
    param(
        [int]$ExitCode,
        [ValidateSet('install', 'upgrade', 'uninstall')]
        [string]$Action = 'install'
    )

    $hexCode = '0x{0:X8}' -f $ExitCode

    if ($ExitCode -eq $script:WINGET_OK) {
        $msgOk = switch ($Action) {
            'install'   { "Instalado OK" }
            'upgrade'   { "Actualizado OK" }
            'uninstall' { "Desinstalado OK" }
        }
        return [ordered]@{ Exito = $true; Mensaje = $msgOk; Hex = $hexCode }
    }

    if ($Action -eq 'install' -and $ExitCode -in @(
        $script:WINGET_UPDATE_NOT_APPLICABLE,
        $script:WINGET_PACKAGE_ALREADY_INSTALLED,
        $script:WINGET_INSTALL_ALREADY_INSTALLED
    )) {
        return [ordered]@{ Exito = $true; Mensaje = "Ya estaba instalado ($hexCode)"; Hex = $hexCode }
    }

    if ($Action -eq 'upgrade' -and $ExitCode -eq $script:WINGET_UPDATE_NOT_APPLICABLE) {
        return [ordered]@{ Exito = $true; Mensaje = "Ya esta en su ultima version ($hexCode)"; Hex = $hexCode }
    }

    if ($ExitCode -eq $script:WINGET_NO_APPLICATIONS_FOUND) {
        $msgNotFound = if ($Action -eq 'uninstall') { "No estaba instalado ($hexCode)" } else { "Paquete no encontrado ($hexCode)" }
        return [ordered]@{ Exito = $false; Mensaje = $msgNotFound; Hex = $hexCode }
    }

    if ($ExitCode -eq $script:WINGET_ADMIN_CONTEXT_PROHIBITED) {
        return [ordered]@{
            Exito   = $false
            Mensaje = "Instalado en ambito de usuario; WinGet bloqueo la accion desde Administrador ($hexCode)"
            Hex     = $hexCode
        }
    }

    if ($ExitCode -in @($script:WINGET_INSTALLER_FAILED, $script:WINGET_UNINSTALL_FAILED)) {
        return [ordered]@{
            Exito   = $false
            Mensaje = "El instalador/desinstalador del programa fallo ($hexCode). Verifica que la app este cerrada."
            Hex     = $hexCode
        }
    }

    if ($ExitCode -eq $script:WINGET_STORE_CERT_PINNING) {
        return [ordered]@{
            Exito   = $false
            Mensaje = "Error de fuente Microsoft Store en WinGet ($hexCode)"
            Hex     = $hexCode
        }
    }

    return [ordered]@{ Exito = $false; Mensaje = "Fallo WinGet con codigo $hexCode ($ExitCode)"; Hex = $hexCode }
}

function Invoke-WingetDeElevated {
    param(
        [string]$WingetExe,
        [string[]]$ArgList,
        [int]$TimeoutSeconds = 300
    )

    $codeFile = Join-Path $env:TEMP ("sv_wg_" + [guid]::NewGuid().ToString('N') + ".code")
    try {
        $escapedExe  = $WingetExe -replace "'", "''"
        $escapedArgs = ($ArgList | ForEach-Object { "'" + ($_ -replace "'", "''") + "'" }) -join ', '
        $escapedFile = $codeFile -replace "'", "''"

        $innerCmd = @"
`$ErrorActionPreference = 'Continue'
`$code = 1
try {
    `$a = @($escapedArgs)
    & '$escapedExe' @a | Out-Null
    `$code = [int]`$LASTEXITCODE
} catch {
    `$code = 1
}
[System.IO.File]::WriteAllText('$escapedFile', [string]`$code, [System.Text.Encoding]::ASCII)
"@
        $bytes = [System.Text.Encoding]::Unicode.GetBytes($innerCmd)
        $b64   = [Convert]::ToBase64String($bytes)

        $psPath = Join-Path $env:SystemRoot "System32\WindowsPowerShell\v1.0\powershell.exe"
        if (-not (Test-Path -LiteralPath $psPath)) { $psPath = "powershell.exe" }

        $cmdLine = "`"$psPath`" -NoProfile -NonInteractive -WindowStyle Hidden -EncodedCommand $b64"
        $proc = Start-Process -FilePath "runas.exe" -ArgumentList @("/trustlevel:0x20000", $cmdLine) -WindowStyle Hidden -PassThru -ErrorAction Stop
        [void]$proc.WaitForExit(10000)

        $sw = [System.Diagnostics.Stopwatch]::StartNew()
        while ($sw.Elapsed.TotalSeconds -lt $TimeoutSeconds) {
            if (Test-Path -LiteralPath $codeFile) {
                Start-Sleep -Milliseconds 150
                $raw = [System.IO.File]::ReadAllText($codeFile, [System.Text.Encoding]::ASCII).Trim()
                $parsed = 0
                if ([int]::TryParse($raw, [ref]$parsed)) {
                    return [ordered]@{ Executed = $true; ExitCode = $parsed }
                }
            }
            # Si runas fallo al lanzar el proceso hijo, luego de 4s no habra archivo ni winget corriendo
            if ($sw.Elapsed.TotalSeconds -gt 4 -and -not (Get-Process -Name 'winget' -ErrorAction SilentlyContinue)) {
                if (Test-Path -LiteralPath $codeFile) { continue }
                # Esperar 1s extra por si powershell esta terminando de escribir el archivo
                Start-Sleep -Seconds 1
                if (Test-Path -LiteralPath $codeFile) { continue }
                break
            }
            Start-Sleep -Milliseconds 350
        }
        return [ordered]@{ Executed = $false; ExitCode = -1 }
    } catch {
        return [ordered]@{ Executed = $false; ExitCode = -1 }
    } finally {
        if (Test-Path -LiteralPath $codeFile) {
            Remove-Item -LiteralPath $codeFile -Force -ErrorAction SilentlyContinue
        }
    }
}

function Invoke-HkcuUninstallFallback {
    param(
        [string]$DetectionPattern,
        [int]$TimeoutSeconds = 180
    )

    if (-not $DetectionPattern) { return $false }

    $hkcuRoot = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall"
    if (-not (Test-Path -LiteralPath $hkcuRoot)) { return $false }

    $matches = @(Get-ChildItem -LiteralPath $hkcuRoot -ErrorAction SilentlyContinue | ForEach-Object {
        $p = Get-ItemProperty -LiteralPath $_.PSPath -ErrorAction SilentlyContinue
        if ($p -and $p.DisplayName -and ($p.DisplayName -like $DetectionPattern)) {
            $p
        }
    })

    if ($matches.Count -ne 1) { return $false }
    $entry = $matches[0]
    $rawCmd = if ($entry.PSObject.Properties['QuietUninstallString'] -and $entry.QuietUninstallString) {
        [string]$entry.QuietUninstallString
    } elseif ($entry.PSObject.Properties['UninstallString'] -and $entry.UninstallString) {
        [string]$entry.UninstallString
    } else {
        ""
    }
    if (-not $rawCmd.Trim()) { return $false }

    $exePath = ""
    $exeArgs = ""
    $trimmed = $rawCmd.Trim()
    if ($trimmed -match '^"([^"]+)"\s*(.*)$') {
        $exePath = $matches[1]
        $exeArgs = $matches[2]
    } elseif ($trimmed -match '^(\S+)\s*(.*)$') {
        $exePath = $matches[1]
        $exeArgs = $matches[2]
    }

    if (-not $exePath -or -not (Test-Path -LiteralPath $exePath)) { return $false }

    # Si es Update.exe de Squirrel sin flag silencioso, agregar -s para no bloquear
    if ((Split-Path -Leaf $exePath) -ieq 'Update.exe' -and $exeArgs -match '--uninstall' -and $exeArgs -notmatch '(^|\s)-s(\s|$)') {
        $exeArgs = "$exeArgs -s".Trim()
    }

    try {
        $p = if ($exeArgs) {
            Start-Process -FilePath $exePath -ArgumentList $exeArgs -WindowStyle Hidden -PassThru -ErrorAction Stop
        } else {
            Start-Process -FilePath $exePath -WindowStyle Hidden -PassThru -ErrorAction Stop
        }
        [void]$p.WaitForExit($TimeoutSeconds * 1000)
        return $true
    } catch {
        return $false
    }
}

function Invoke-WingetPackageAction {
    param(
        [string]$PackageId,
        [ValidateSet('install', 'upgrade', 'uninstall')]
        [string]$Action,
        [int]$TimeoutSeconds = 600,
        [string]$CatalogPath = ""
    )

    $val = Test-ValidCuratedPackage -PackageId $PackageId -CatalogPath $CatalogPath
    if (-not $val.Valid) {
        return [ordered]@{ Id = $PackageId; Nombre = $PackageId; Exito = $false; Mensaje = $val.Reason }
    }
    $pkg = $val.Package

    $wingetExe = Get-WingetExecutable
    if (-not $wingetExe) {
        Write-Host "  [ERROR] Microsoft WinGet no esta instalado o disponible en este equipo." -ForegroundColor Red
        return [ordered]@{ Id = $PackageId; Nombre = $pkg.nombre; Exito = $false; Mensaje = "WinGet no encontrado" }
    }

    $verbLog = switch ($Action) {
        'install'   { "Instalando" }
        'upgrade'   { "Actualizando" }
        'uninstall' { "Desinstalando" }
    }
    Write-Host "  -> $verbLog $($pkg.nombre) [$PackageId] via WinGet..." -ForegroundColor Cyan

    $argList = @($Action, "--id", $PackageId, "--exact", "--source", "winget")
    if ($Action -ne 'uninstall') {
        $argList += "--accept-package-agreements"
    }
    $argList += @("--silent", "--accept-source-agreements", "--disable-interactivity")

    try {
        $proc = Start-Process -FilePath $wingetExe -ArgumentList ($argList -join ' ') -WindowStyle Hidden -PassThru -ErrorAction Stop
        if (-not $proc.WaitForExit($TimeoutSeconds * 1000)) {
            try { Stop-Process -Id $proc.Id -Force -ErrorAction SilentlyContinue } catch {}
            Write-Host "     [WARN] Timeout excedido ($TimeoutSeconds s) en $($pkg.nombre)." -ForegroundColor Yellow
            return [ordered]@{ Id = $PackageId; Nombre = $pkg.nombre; Exito = $false; Mensaje = "Timeout ($TimeoutSeconds s)" }
        }

        $exitCode = [int]$proc.ExitCode

        # Si falla en uninstall sin --source (por si fue instalado fuera de la fuente winget), probar sin --source
        if ($Action -eq 'uninstall' -and $exitCode -eq $script:WINGET_NO_APPLICATIONS_FOUND -and (Test-CuratedPackageInstalled -DetectionPattern $pkg.patron_deteccion)) {
            $argListNoSrc = @("uninstall", "--id", $PackageId, "--exact", "--silent", "--accept-source-agreements", "--disable-interactivity")
            $proc2 = Start-Process -FilePath $wingetExe -ArgumentList ($argListNoSrc -join ' ') -WindowStyle Hidden -PassThru -ErrorAction Stop
            if ($proc2.WaitForExit($TimeoutSeconds * 1000)) {
                $exitCode = [int]$proc2.ExitCode
            }
        }

        # WinGet v1.12+ bloquea con 0x8A15007D acciones desde Administrador sobre apps instaladas en ambito de usuario (%LOCALAPPDATA% / HKCU)
        if ($exitCode -eq $script:WINGET_ADMIN_CONTEXT_PROHIBITED) {
            Write-Host "     [i] $($pkg.nombre) esta instalado en ambito de usuario (0x8A15007D). Reintentando en contexto de usuario..." -ForegroundColor Cyan
            $deElevArgs = if ($Action -eq 'uninstall') {
                @("uninstall", "--id", $PackageId, "--exact", "--silent", "--accept-source-agreements", "--disable-interactivity")
            } else {
                $argList
            }
            $deRes = Invoke-WingetDeElevated -WingetExe $wingetExe -ArgList $deElevArgs -TimeoutSeconds $TimeoutSeconds
            if ($deRes.Executed) {
                $exitCode = [int]$deRes.ExitCode
            }

            # Fallback directo a QuietUninstallString de HKCU si WinGet siguio bloqueando la desinstalacion
            if ($Action -eq 'uninstall' -and $exitCode -ne 0 -and (Test-CuratedPackageInstalled -DetectionPattern $pkg.patron_deteccion)) {
                Write-Host "     [i] Ejecutando desinstalador registrado en HKCU para $($pkg.nombre)..." -ForegroundColor Cyan
                if (Invoke-HkcuUninstallFallback -DetectionPattern $pkg.patron_deteccion -TimeoutSeconds 180) {
                    $exitCode = 0
                }
            }
        }

        $res = Resolve-WingetExitCode -ExitCode $exitCode -Action $Action

        # Verificacion real post-desinstalacion: muchos desinstaladores (Squirrel/NSIS) devuelven 0 de inmediato y tardan unos segundos, o fallan si la app esta abierta
        if ($Action -eq 'uninstall' -and $res.Exito -and $pkg.patron_deteccion) {
            $stillInstalled = $true
            for ($attempt = 0; $attempt -lt 10; $attempt++) {
                if (-not (Test-CuratedPackageInstalled -DetectionPattern $pkg.patron_deteccion)) {
                    $stillInstalled = $false
                    break
                }
                Start-Sleep -Seconds 1
            }
            if ($stillInstalled) {
                $res = [ordered]@{
                    Exito   = $false
                    Mensaje = "El desinstalador finalizo pero el programa sigue instalado (cierra la aplicacion si esta abierta e intenta de nuevo)."
                    Hex     = $res.Hex
                }
            }
        }

        if ($res.Exito) {
            Write-Host "     [OK] $($pkg.nombre): $($res.Mensaje)" -ForegroundColor Green
        } else {
            Write-Host "     [ERROR] $($pkg.nombre): $($res.Mensaje)" -ForegroundColor Red
        }
        return [ordered]@{ Id = $PackageId; Nombre = $pkg.nombre; Exito = $res.Exito; Mensaje = $res.Mensaje }
    } catch {
        Write-Host "     [ERROR] Fallo ejecutando WinGet: $($_.Exception.Message)" -ForegroundColor Red
        return [ordered]@{ Id = $PackageId; Nombre = $pkg.nombre; Exito = $false; Mensaje = $_.Exception.Message }
    }
}

function Install-CuratedSoftware {
    param(
        [Parameter(Mandatory = $true)]
        [string]$PackageId,
        [int]$TimeoutSeconds = 600,
        [string]$CatalogPath = ""
    )
    return (Invoke-WingetPackageAction -PackageId $PackageId -Action 'install' -TimeoutSeconds $TimeoutSeconds -CatalogPath $CatalogPath)
}

function Update-CuratedSoftware {
    param(
        [Parameter(Mandatory = $true)]
        [string]$PackageId,
        [int]$TimeoutSeconds = 600,
        [string]$CatalogPath = ""
    )
    $pinnedNow = @(Get-WingetPinnedIds -CatalogPath $CatalogPath)
    if ($pinnedNow -contains $PackageId) {
        $val = Test-ValidCuratedPackage -PackageId $PackageId -CatalogPath $CatalogPath
        $nm = if ($val.Package) { $val.Package.nombre } else { $PackageId }
        Write-Host "  [=] Omitido $nm [$PackageId]: versión fijada con WinGet Pin." -ForegroundColor Yellow
        return [ordered]@{ Id = $PackageId; Nombre = $nm; Exito = $true; Mensaje = "Omitido (versión fijada con Pin)" }
    }
    return (Invoke-WingetPackageAction -PackageId $PackageId -Action 'upgrade' -TimeoutSeconds $TimeoutSeconds -CatalogPath $CatalogPath)
}

function Uninstall-CuratedSoftware {
    param(
        [Parameter(Mandatory = $true)]
        [string]$PackageId,
        [int]$TimeoutSeconds = 600,
        [string]$CatalogPath = ""
    )
    return (Invoke-WingetPackageAction -PackageId $PackageId -Action 'uninstall' -TimeoutSeconds $TimeoutSeconds -CatalogPath $CatalogPath)
}

function Show-SoftwareMenu {
    $seleccionados = @{}
    do {
        Clear-Host
        $wingetOk = Test-WingetAvailable
        $lista = Get-SoftwareCatalogWithStatus
        $kits  = Get-SoftwareKits

        Write-Host "=======================================================================" -ForegroundColor Cyan
        Write-Host "  GESTOR DE SOFTWARE ESENCIAL Y HERRAMIENTAS (MICROSOFT WINGET)" -ForegroundColor Yellow
        $wgTxt = if ($wingetOk) { "Disponible" } else { "NO DISPONIBLE en este equipo" }
        Write-Host "  Motor WinGet: $wgTxt | Paquetes verificados: $($lista.Count)" -ForegroundColor $(if ($wingetOk) { 'Green' } else { 'Red' })
        Write-Host "=======================================================================" -ForegroundColor Cyan

        $catGrupos = $lista | Group-Object Categoria
        foreach ($g in $catGrupos) {
            Write-Host "`n  --- $($g.Name.ToUpper()) ---" -ForegroundColor Cyan
            foreach ($p in $g.Group) {
                $marcado = if ($seleccionados[$p.Id]) { "[X]" } else { "[ ]" }
                $estadoTag = if ($p.Instalado) { "[INSTALADO]   " } else { "[NO INSTALADO]" }
                $clrEstado = if ($p.Instalado) { 'Green' } else { 'DarkGray' }
                Write-Host ("  {0,2}) {1} " -f $p.Indice, $marcado) -NoNewline -ForegroundColor $(if ($seleccionados[$p.Id]) { 'Yellow' } else { 'White' })
                Write-Host "$estadoTag " -NoNewline -ForegroundColor $clrEstado
                Write-Host "$($p.Nombre) " -NoNewline -ForegroundColor White
                Write-Host "($($p.Id))" -ForegroundColor DarkGray
            }
        }

        $countSel = @($seleccionados.Values | Where-Object { $_ }).Count
        Write-Host "`n  Numero (1-$($lista.Count)) marcar/desmarcar | [I] Instalar ($countSel) | [A] Actualizar ($countSel) | [D] Desinstalar ($countSel)" -ForegroundColor Cyan
        Write-Host "  [K] Seleccionar Kit rapido | [L] Limpiar seleccion | [V] Volver" -ForegroundColor Cyan
        $op = (Read-Host "Opcion").Trim().ToUpper()
        if ($op -eq 'V' -or $op -eq '0') { break }
        if ($op -eq 'L') { $seleccionados.Clear(); continue }

        if ($op -eq 'K' -and $kits.Count -gt 0) {
            Write-Host "`n  Kits disponibles en config/software.json:" -ForegroundColor Cyan
            for ($kIdx = 0; $kIdx -lt $kits.Count; $kIdx++) {
                Write-Host "    $($kIdx + 1)) $($kits[$kIdx].Nombre) - $($kits[$kIdx].Descripcion)" -ForegroundColor White
            }
            $kSel = Read-Host "Elige numero de Kit (Enter para cancelar)"
            $kNum = 0
            if ([int]::TryParse($kSel, [ref]$kNum) -and $kNum -ge 1 -and $kNum -le $kits.Count) {
                $kitElegido = $kits[$kNum - 1]
                foreach ($pkgId in $kitElegido.Paquetes) {
                    $seleccionados[$pkgId] = $true
                }
            }
            continue
        }

        if ($op -in @('I', 'A', 'D')) {
            if (-not $wingetOk) {
                Write-Host "WinGet no esta disponible en este sistema." -ForegroundColor Red
                Read-Host "Presiona Enter para continuar" | Out-Null
                continue
            }
            $idsOperar = @($lista | Where-Object { $seleccionados[$_.Id] })
            if ($idsOperar.Count -eq 0) {
                Write-Host "Marca al menos un paquete primero." -ForegroundColor Yellow
                Start-Sleep -Seconds 1
                continue
            }
            $accionNombre = switch ($op) { 'I' { "instalar" } 'A' { "actualizar" } 'D' { "desinstalar" } }
            $conf = Read-Host "Confirmas $accionNombre $($idsOperar.Count) paquete(s) de forma silenciosa? (s/n)"
            if ($conf -eq 's') {
                Write-Host ""
                foreach ($it in $idsOperar) {
                    switch ($op) {
                        'I' { Install-CuratedSoftware -PackageId $it.Id | Out-Null }
                        'A' { Update-CuratedSoftware -PackageId $it.Id | Out-Null }
                        'D' { Uninstall-CuratedSoftware -PackageId $it.Id | Out-Null }
                    }
                }
                $seleccionados.Clear()
                Read-Host "`nProceso finalizado. Presiona Enter para actualizar el listado" | Out-Null
            }
            continue
        }

        $num = 0
        if ([int]::TryParse($op, [ref]$num)) {
            $elegido = $lista | Where-Object { $_.Indice -eq $num } | Select-Object -First 1
            if ($elegido) {
                $seleccionados[$elegido.Id] = (-not [bool]$seleccionados[$elegido.Id])
            }
        }
    } while ($true)
}

Export-ModuleMember -Function Get-WingetExecutable, Test-WingetAvailable, Get-SoftwareCatalog, Get-SoftwareKits, Get-WingetPinnedIds, Add-WingetPackagePin, Remove-WingetPackagePin, Test-CuratedPackageInstalled, Get-SoftwareCatalogWithStatus, Resolve-WingetExitCode, Install-CuratedSoftware, Update-CuratedSoftware, Uninstall-CuratedSoftware, Show-SoftwareMenu
