<#
    Software.psm1
    Gestor de software esencial mediante Microsoft WinGet (Instalar, Actualizar, Desinstalar y Kits).
    - Valida estrictamente cada ID contra la lista blanca de 'config/software.json'.
    - Lee Kits configurables desde 'config/software.json' (sin IDs quemados en la GUI).
    - Interpreta codigos HRESULT reales de WinGet (0, 0x8A15002B, 0x8A150061, 0x8A15002A, 0x8A150014).
#>

# Codigos de salida HRESULT firmados (Int32) documentados por winget-cli
$script:WINGET_OK                         = 0
$script:WINGET_UPDATE_NOT_APPLICABLE      = -1978335189  # 0x8A15002B
$script:WINGET_PACKAGE_ALREADY_INSTALLED  = -1978335135  # 0x8A150061
$script:WINGET_INSTALL_ALREADY_INSTALLED  = -1978335190  # 0x8A15002A
$script:WINGET_NO_APPLICATIONS_FOUND      = -1978335212  # 0x8A150014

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

function Get-SoftwareCatalogWithStatus {
    param([string]$CatalogPath = "")
    $cat = Get-SoftwareCatalog -Path $CatalogPath
    if (-not $cat -or -not $cat.Paquetes) { return @() }

    $installedNames = Get-InstalledDisplayNamesFast
    $idx = 1
    $result = foreach ($pkg in $cat.Paquetes) {
        $pattern = $pkg.patron_deteccion
        $isInstalled = $false
        if ($pattern) {
            foreach ($n in $installedNames) {
                if ($n -like $pattern) {
                    $isInstalled = $true
                    break
                }
            }
        }
        [PSCustomObject]@{
            Indice      = $idx
            Id          = $pkg.id
            Nombre      = $pkg.nombre
            Categoria   = $pkg.categoria
            Descripcion = $pkg.descripcion
            Instalado   = $isInstalled
            EstadoTexto = if ($isInstalled) { "INSTALADO" } else { "NO INSTALADO" }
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
        $msgNotFound = if ($Action -eq 'uninstall') { "No estaba instalado ($hexCode)" } else { "No instalado en el equipo ($hexCode)" }
        return [ordered]@{ Exito = $false; Mensaje = $msgNotFound; Hex = $hexCode }
    }

    return [ordered]@{ Exito = $false; Mensaje = "Codigo $hexCode ($ExitCode)"; Hex = $hexCode }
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
        return [ordered]@{ Id = $PackageId; Exito = $false; Mensaje = $val.Reason }
    }
    $pkg = $val.Package

    $wingetExe = Get-WingetExecutable
    if (-not $wingetExe) {
        Write-Host "  [ERROR] Microsoft WinGet no esta instalado o disponible en este equipo." -ForegroundColor Red
        return [ordered]@{ Id = $PackageId; Exito = $false; Mensaje = "WinGet no encontrado" }
    }

    $verbLog = switch ($Action) {
        'install'   { "Instalando" }
        'upgrade'   { "Actualizando" }
        'uninstall' { "Desinstalando" }
    }
    Write-Host "  -> $verbLog $($pkg.nombre) [$PackageId] via WinGet..." -ForegroundColor Cyan

    $argList = @($Action, "--id", $PackageId, "--exact")
    if ($Action -ne 'uninstall') {
        $argList += @("--source", "winget", "--accept-package-agreements")
    }
    $argList += @("--silent", "--accept-source-agreements", "--disable-interactivity")

    try {
        $proc = Start-Process -FilePath $wingetExe -ArgumentList ($argList -join ' ') -WindowStyle Hidden -PassThru -ErrorAction Stop
        if (-not $proc.WaitForExit($TimeoutSeconds * 1000)) {
            try { Stop-Process -Id $proc.Id -Force -ErrorAction SilentlyContinue } catch {}
            Write-Host "     [WARN] Timeout excedido ($TimeoutSeconds s) en $($pkg.nombre)." -ForegroundColor Yellow
            return [ordered]@{ Id = $PackageId; Exito = $false; Mensaje = "Timeout ($TimeoutSeconds s)" }
        }

        $res = Resolve-WingetExitCode -ExitCode ([int]$proc.ExitCode) -Action $Action
        if ($res.Exito) {
            Write-Host "     [OK] $($pkg.nombre): $($res.Mensaje)" -ForegroundColor Green
        } else {
            Write-Host "     [WARN] $($pkg.nombre): $($res.Mensaje)" -ForegroundColor Yellow
        }
        return [ordered]@{ Id = $PackageId; Exito = $res.Exito; Mensaje = $res.Mensaje }
    } catch {
        Write-Host "     [ERROR] Fallo ejecutando WinGet: $($_.Exception.Message)" -ForegroundColor Red
        return [ordered]@{ Id = $PackageId; Exito = $false; Mensaje = $_.Exception.Message }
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

Export-ModuleMember -Function Get-WingetExecutable, Test-WingetAvailable, Get-SoftwareCatalog, Get-SoftwareKits, Get-SoftwareCatalogWithStatus, Resolve-WingetExitCode, Install-CuratedSoftware, Update-CuratedSoftware, Uninstall-CuratedSoftware, Show-SoftwareMenu
