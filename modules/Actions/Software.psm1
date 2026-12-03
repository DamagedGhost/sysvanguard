<#
    Software.psm1
    Instalador seguro y desatendido de software esencial mediante Microsoft WinGet.
    - Valida estrictamente cada ID contra la lista blanca de 'config/software.json'.
    - Detecta en milisegundos que programas ya estan instalados leyendo las claves Uninstall del Registro.
    - Ejecuta winget.exe con parametros silenciosos y timeout de seguridad por paquete.
#>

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
    $cat = Get-SoftwareCatalog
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

function Install-CuratedSoftware {
    param(
        [Parameter(Mandatory = $true)]
        [string]$PackageId,
        [int]$TimeoutSeconds = 600
    )

    # 1. Validacion estricta de formato y pertenencia a la lista blanca de config/software.json
    if ($PackageId -notmatch '^[a-zA-Z0-9\.\+\-_]+$') {
        Write-Host "  [SEGURIDAD] ID de paquete con formato invalido rechazado: $PackageId" -ForegroundColor Red
        return [ordered]@{ Id = $PackageId; Exito = $false; Mensaje = "ID invalido" }
    }

    $cat = Get-SoftwareCatalog
    $allowedPkg = if ($cat -and $cat.Paquetes) { $cat.Paquetes | Where-Object { $_.id -eq $PackageId } | Select-Object -First 1 } else { $null }
    if (-not $allowedPkg) {
        Write-Host "  [SEGURIDAD] Paquete '$PackageId' no pertenece al catalogo verificado de SysVanguard." -ForegroundColor Red
        return [ordered]@{ Id = $PackageId; Exito = $false; Mensaje = "Fuera de lista blanca" }
    }

    $wingetExe = Get-WingetExecutable
    if (-not $wingetExe) {
        Write-Host "  [ERROR] Microsoft WinGet no esta instalado o disponible en este equipo." -ForegroundColor Red
        return [ordered]@{ Id = $PackageId; Exito = $false; Mensaje = "WinGet no encontrado" }
    }

    Write-Host "  -> Instalando $($allowedPkg.nombre) [$PackageId] via WinGet..." -ForegroundColor Cyan
    $argList = @(
        "install",
        "--id", $PackageId,
        "--exact",
        "--source", "winget",
        "--silent",
        "--accept-package-agreements",
        "--accept-source-agreements",
        "--disable-interactivity"
    )

    try {
        $proc = Start-Process -FilePath $wingetExe -ArgumentList ($argList -join ' ') -WindowStyle Hidden -PassThru -ErrorAction Stop
        if (-not $proc.WaitForExit($TimeoutSeconds * 1000)) {
            try { Stop-Process -Id $proc.Id -Force -ErrorAction SilentlyContinue } catch {}
            Write-Host "     [WARN] Timeout excedido ($TimeoutSeconds s) instalando $($allowedPkg.nombre)." -ForegroundColor Yellow
            return [ordered]@{ Id = $PackageId; Exito = $false; Mensaje = "Timeout ($TimeoutSeconds s)" }
        }

        # En WinGet, 0 = instalado OK, -1978335189 (0x8A15002B) = ya instalado y actualizado
        if ($proc.ExitCode -eq 0 -or $proc.ExitCode -eq -1978335189) {
            Write-Host "     [OK] $($allowedPkg.nombre) instalado/verificado correctamente." -ForegroundColor Green
            return [ordered]@{ Id = $PackageId; Exito = $true; Mensaje = "Instalado OK" }
        } else {
            Write-Host "     [WARN] WinGet finalizo con codigo $($proc.ExitCode) para $($allowedPkg.nombre)." -ForegroundColor Yellow
            return [ordered]@{ Id = $PackageId; Exito = $false; Mensaje = "Codigo $($proc.ExitCode)" }
        }
    } catch {
        Write-Host "     [ERROR] Fallo ejecutando WinGet: $($_.Exception.Message)" -ForegroundColor Red
        return [ordered]@{ Id = $PackageId; Exito = $false; Mensaje = $_.Exception.Message }
    }
}

function Show-SoftwareMenu {
    $seleccionados = @{}
    do {
        Clear-Host
        $wingetOk = Test-WingetAvailable
        $lista = Get-SoftwareCatalogWithStatus

        Write-Host "=======================================================================" -ForegroundColor Cyan
        Write-Host "  INSTALADOR DE SOFTWARE ESENCIAL Y HERRAMIENTAS (MICROSOFT WINGET)" -ForegroundColor Yellow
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
        Write-Host "`n  Escribe un NUMERO (1-$($lista.Count)) para marcar/desmarcar, [I] Instalar marcados ($countSel), [L] Limpiar o [V] Volver." -ForegroundColor Cyan
        $op = (Read-Host "Opcion").Trim().ToUpper()
        if ($op -eq 'V' -or $op -eq '0') { break }
        if ($op -eq 'L') { $seleccionados.Clear(); continue }

        if ($op -eq 'I') {
            if (-not $wingetOk) {
                Write-Host "WinGet no esta disponible en este sistema." -ForegroundColor Red
                Read-Host "Presiona Enter para continuar" | Out-Null
                continue
            }
            $idsInstalar = @($lista | Where-Object { $seleccionados[$_.Id] })
            if ($idsInstalar.Count -eq 0) {
                Write-Host "Marca al menos un paquete antes de iniciar la instalacion." -ForegroundColor Yellow
                Start-Sleep -Seconds 1
                continue
            }
            $conf = Read-Host "Confirmas instalar $($idsInstalar.Count) paquete(s) de forma silenciosa? (s/n)"
            if ($conf -eq 's') {
                Write-Host ""
                foreach ($it in $idsInstalar) {
                    Install-CuratedSoftware -PackageId $it.Id | Out-Null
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

Export-ModuleMember -Function Get-WingetExecutable, Test-WingetAvailable, Get-SoftwareCatalog, Get-SoftwareCatalogWithStatus, Install-CuratedSoftware, Show-SoftwareMenu
