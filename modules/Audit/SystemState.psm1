<#
    SystemState.psm1
    Estado general (uptime, tiempo real de arranque de Windows, activacion, BitLocker,
    reinicio pendiente, pantallazos azules BSOD/Minidumps recientes y salud rapida CBS),
    auditoria de red/DNS/Proxy/hosts, inventario de programas y errores criticos agrupados.
#>

function Get-LastBootDuration {
    param([datetime]$LastBootUpTime)

    # 1. Fuente primaria: Microsoft-Windows-Diagnostics-Performance/Operational (Event ID 100)
    try {
        $ev100 = Get-WinEvent -FilterHashtable @{ LogName = 'Microsoft-Windows-Diagnostics-Performance/Operational'; Id = 100 } -MaxEvents 1 -ErrorAction Stop
        if ($ev100) {
            $xml = [xml]$ev100.ToXml()
            $bootMsNode = $xml.Event.EventData.Data | Where-Object { $_.Name -eq 'BootTime' } | Select-Object -First 1
            if ($bootMsNode -and $bootMsNode.'#text') {
                $sec = [math]::Round(([double]$bootMsNode.'#text') / 1000.0, 1)
                if ($sec -gt 0 -and $sec -lt 1800) {
                    return [ordered]@{
                        Seconds = $sec
                        Detalle = "$sec s (Diagnostics-Performance)"
                    }
                }
            }
        }
    } catch {}

    # 2. Fallback universal (compatible incluso si DiagTrack/DPS fue deshabilitado o hubo Inicio Rapido):
    # Delta entre LastBootUpTime y el arranque del subsistema de servicios (EventLog ID 6005)
    try {
        $ev6005 = Get-WinEvent -FilterHashtable @{ LogName = 'System'; Id = 6005; StartTime = $LastBootUpTime.AddSeconds(-5) } -ErrorAction Stop |
            Sort-Object TimeCreated | Select-Object -First 1
        if ($ev6005) {
            $sec = [math]::Round(($ev6005.TimeCreated - $LastBootUpTime).TotalSeconds, 1)
            if ($sec -gt 0 -and $sec -lt 1800) {
                return [ordered]@{
                    Seconds = $sec
                    Detalle = "$sec s (Inicio de Kernel y Servicios)"
                }
            }
        }
    } catch {}

    return [ordered]@{
        Seconds = $null
        Detalle = "No disponible"
    }
}

function Test-SystemRebootPending {
    $motivos = @()
    if (Test-Path -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending' -ErrorAction SilentlyContinue) {
        $motivos += "CBS/Update"
    }
    if (Test-Path -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired' -ErrorAction SilentlyContinue) {
        $motivos += "Windows Update"
    }
    try {
        $sm = Get-ItemProperty -LiteralPath 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager' -Name 'PendingFileRenameOperations' -ErrorAction SilentlyContinue
        if ($sm -and $sm.PendingFileRenameOperations) {
            # Filtrar entradas vacias o fantasma que Windows/GamingServices deja atascadas tras reiniciar (ej. *1\??\...\gamingservicesproxy_*.dll.0)
            $realRenames = @($sm.PendingFileRenameOperations | Where-Object {
                $_ -and ($_.Trim() -ne '') -and ($_ -notmatch '^\*\d+\\\?\?\\') -and ($_ -notmatch '(?i)gamingservicesproxy')
            })
            if ($realRenames.Count -gt 0) {
                $motivos += "Renombrado de archivos"
            }
        }
    } catch {}

    return [ordered]@{
        Pendiente = ($motivos.Count -gt 0)
        Detalle   = if ($motivos.Count -gt 0) { "SI ($($motivos -join ', '))" } else { "No" }
    }
}

function Get-BitLockerQuickStatus {
    try {
        $shell = New-Object -ComObject Shell.Application
        $driveItem = $shell.NameSpace(17).ParseName("$env:SystemDrive\")
        if ($driveItem) {
            $code = $driveItem.ExtendedProperty("System.Volume.BitLockerProtection")
            switch ($code) {
                1 { return "ACTIVO (Unidad protegida - Resguardar clave antes de tocar BIOS)" }
                2 { return "Desactivado / Sin cifrado" }
                3 { return "Cifrando en curso" }
                4 { return "Descifrando en curso" }
                5 { return "SUSPENDIDO" }
                6 { return "BLOQUEADO" }
                default { return "Desactivado / Sin cifrado" }
            }
        }
    } catch {}
    return "Desconocido"
}

function Get-RecentBsodSummary {
    $cutoff = (Get-Date).AddDays(-30)
    $dumpFiles = @()
    $minidumpDir = Join-Path $env:SystemRoot "Minidump"
    if (Test-Path -LiteralPath $minidumpDir -ErrorAction SilentlyContinue) {
        $dumpFiles += @(Get-ChildItem -LiteralPath $minidumpDir -Filter "*.dmp" -File -ErrorAction SilentlyContinue | Where-Object { $_.LastWriteTime -ge $cutoff })
    }
    $memDmp = Join-Path $env:SystemRoot "MEMORY.DMP"
    if (Test-Path -LiteralPath $memDmp -ErrorAction SilentlyContinue) {
        $mItem = Get-Item -LiteralPath $memDmp -ErrorAction SilentlyContinue
        if ($mItem -and $mItem.LastWriteTime -ge $cutoff) { $dumpFiles += $mItem }
    }

    $bugCheckEvents = @()
    try {
        $bugCheckEvents = @(Get-WinEvent -FilterHashtable @{ LogName = 'System'; Id = 1001; ProviderName = 'Microsoft-Windows-WER-SystemErrorReporting'; StartTime = $cutoff } -ErrorAction SilentlyContinue)
    } catch {}

    $count = [math]::Max($dumpFiles.Count, $bugCheckEvents.Count)
    $ultimaFecha = $null
    if ($dumpFiles.Count -gt 0) {
        $ultimaFecha = ($dumpFiles | Sort-Object LastWriteTime -Descending | Select-Object -First 1).LastWriteTime.ToString('dd/MM/yyyy HH:mm')
    } elseif ($bugCheckEvents.Count -gt 0) {
        $ultimaFecha = ($bugCheckEvents | Sort-Object TimeCreated -Descending | Select-Object -First 1).TimeCreated.ToString('dd/MM/yyyy HH:mm')
    }

    return [ordered]@{
        Count   = $count
        Detalle = if ($count -gt 0) { "ALERTA: $count pantallazo(s) azul(es) en ultimos 30d (Ultimo: $ultimaFecha)" } else { "0 en ultimos 30 dias" }
    }
}

function Get-CbsImageQuickHealth {
    # Lectura instantanea de banderas de corrupcion CBS en Registro + DISM /CheckHealth si es Admin
    try {
        $cbsKey = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing'
        if (Test-Path -LiteralPath "$cbsKey\ComponentStoreCorrupt" -ErrorAction SilentlyContinue) {
            return "ALERTA: Almacen de componentes marcado como corrupto (ejecutar DISM /RestoreHealth)"
        }
    } catch {}

    $isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    if ($isAdmin) {
        try {
            $psi = New-Object System.Diagnostics.ProcessStartInfo
            $psi.FileName = "Dism.exe"
            $psi.Arguments = "/Online /Cleanup-Image /CheckHealth /English"
            $psi.RedirectStandardOutput = $true
            $psi.UseShellExecute = $false
            $psi.CreateNoWindow = $true
            $p = [System.Diagnostics.Process]::Start($psi)
            if ($p.WaitForExit(10000)) {
                $out = $p.StandardOutput.ReadToEnd()
                if ($out -match 'No component store corruption detected') {
                    return "Saludable (DISM CheckHealth OK)"
                } elseif ($out -match 'repairable') {
                    return "Corrupcion reparable detectada (DISM)"
                } elseif ($p.ExitCode -ne 0) {
                    return "Advertencia DISM (Codigo $($p.ExitCode))"
                }
            } else {
                try { $p.Kill() } catch {}
            }
        } catch {}
    }
    return "Sin indicadores de corrupcion CBS"
}

function Get-SystemState {
    Write-Host "`n=== Estado general, Arranque, Integridad y BitLocker ===" -ForegroundColor Cyan
    $os = Get-CimInstance Win32_OperatingSystem
    $uptime = (Get-Date) - $os.LastBootUpTime
    if (-not (Get-Command Get-WindowsUpdateHistorySummary -ErrorAction SilentlyContinue)) {
        $updMod = Join-Path (Split-Path -Parent $PSScriptRoot) "Actions\Updates.psm1"
        if (Test-Path -LiteralPath $updMod) {
            Import-Module $updMod -Force -WarningAction SilentlyContinue
        }
    }

    $wuaHist = if (Get-Command Get-WindowsUpdateHistorySummary -ErrorAction SilentlyContinue) { Get-WindowsUpdateHistorySummary } else { $null }
    $wuPause = if (Get-Command Get-WindowsUpdatePauseState -ErrorAction SilentlyContinue) { Get-WindowsUpdatePauseState } else { $null }
    $defSig  = if (Get-Command Get-DefenderSignatureHealth -ErrorAction SilentlyContinue) { Get-DefenderSignatureHealth } else { $null }

    $ultimoUpdate = if ($wuaHist -and $wuaHist.LastQualityDate) {
        "$($wuaHist.SummaryText) - $($wuaHist.LastQualityTitle)"
    } else {
        $lastUpdate = Get-HotFix -ErrorAction SilentlyContinue | Sort-Object InstalledOn -Descending | Select-Object -First 1
        if ($lastUpdate -and $lastUpdate.InstalledOn) { $lastUpdate.InstalledOn } else { "No hay hotfixes registrados" }
    }
    $diasParche    = if ($wuaHist) { $wuaHist.DaysSincePatch } else { $null }
    $estadoUpdates = if ($wuPause) { $wuPause.SummaryText } else { "Activas" }
    $pausaActiva   = if ($wuPause) { [bool]$wuPause.IsPaused } else { $false }
    $firmasDefTxt  = if ($defSig)  { $defSig.SummaryText } else { "N/D" }
    $defAgeDays    = if ($defSig -and $defSig.DefenderActive) { $defSig.AgeDays } else { $null }

    $activation = "Desconocido"
    try {
        $lic = Get-CimInstance SoftwareLicensingProduct -Filter "ApplicationID='55c92734-d682-4d71-983e-d6ec3f16059f' AND LicenseStatus=1" -ErrorAction Stop
        $activation = if ($lic) { "Activado" } else { "No activado" }
    } catch { }

    $bootInfo   = Get-LastBootDuration -LastBootUpTime $os.LastBootUpTime
    $rebootInfo = Test-SystemRebootPending
    $bitlocker  = Get-BitLockerQuickStatus
    $bsodInfo   = Get-RecentBsodSummary
    $cbsHealth  = Get-CbsImageQuickHealth

    $state = [PSCustomObject]@{
        SO                    = $os.Caption
        Build                 = $os.Version
        UltimoArranque        = $os.LastBootUpTime
        TiempoArranqueSeg     = $bootInfo.Seconds
        TiempoArranque        = $bootInfo.Detalle
        UptimeDias            = [math]::Round($uptime.TotalDays, 1)
        ReinicioPendiente     = $rebootInfo.Detalle
        RebootPendingBool     = $rebootInfo.Pendiente
        PantallazosBSOD       = $bsodInfo.Detalle
        BsodCount30d          = $bsodInfo.Count
        IntegridadImagen      = $cbsHealth
        BitLockerSistema      = $bitlocker
        UltimoUpdate          = $ultimoUpdate
        DiasDesdeUltimoParche = $diasParche
        EstadoUpdates         = $estadoUpdates
        UpdatesPausadasBool   = $pausaActiva
        FirmasDefender        = $firmasDefTxt
        DefenderSigAgeDays    = $defAgeDays
        Activacion            = $activation
    }

    $state | Select-Object SO, Build, TiempoArranque, UptimeDias, ReinicioPendiente, PantallazosBSOD, IntegridadImagen, BitLockerSistema, Activacion | Format-List | Out-Host
    return $state
}

function Get-NetworkAndHostsAudit {
    Write-Host "`n=== Auditoria de Red, DNS, Proxy y archivo hosts ===" -ForegroundColor Cyan

    $proxyActivo = $false
    $proxyDetalle = "Desactivado (Conexion directa)"
    try {
        $inet = Get-ItemProperty -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings' -ErrorAction SilentlyContinue
        if ($inet) {
            if ($inet.ProxyEnable -eq 1 -and $inet.ProxyServer) {
                $proxyActivo = $true
                $proxyDetalle = "ACTIVO -> $($inet.ProxyServer)"
            } elseif ($inet.AutoConfigURL) {
                $proxyActivo = $true
                $proxyDetalle = "PAC AutoConfig -> $($inet.AutoConfigURL)"
            }
        }
    } catch {}

    $colorProxy = if ($proxyActivo) { 'Yellow' } else { 'Green' }
    Write-Host "Proxy del sistema: $proxyDetalle" -ForegroundColor $colorProxy

    $hostsPath = "$env:SystemRoot\System32\drivers\etc\hosts"
    $hostsEntries = @()
    if (Test-Path -LiteralPath $hostsPath) {
        $rawLines = Get-Content -LiteralPath $hostsPath -ErrorAction SilentlyContinue
        foreach ($line in $rawLines) {
            $trimmed = $line.Trim()
            if (-not $trimmed -or $trimmed.StartsWith('#')) { continue }
            if ($trimmed -match '^(127\.0\.0\.1|::1)\s+(localhost|localhost\.localdomain|kubernetes\.docker\.internal)(\s+#.*)?$') { continue }
            if ($trimmed -match '\b(host|gateway)\.docker\.internal$') { continue }
            $hostsEntries += [PSCustomObject]@{
                Entrada = $trimmed
            }
        }
    }

    $colorHosts = if ($hostsEntries.Count -gt 0) { 'Yellow' } else { 'Green' }
    Write-Host "Archivo hosts: $($hostsEntries.Count) redireccion(es) personalizada(s) activa(s)" -ForegroundColor $colorHosts
    if ($hostsEntries.Count -gt 0) {
        $hostsEntries | Select-Object -First 10 | Format-Table -AutoSize | Out-Host
        if ($hostsEntries.Count -gt 10) {
            Write-Host "  ... y $($hostsEntries.Count - 10) redirecciones adicionales (ver tabla filtrable en el reporte HTML)." -ForegroundColor DarkGray
        }
    }

    $adaptadores = @()
    try {
        $nics = Get-CimInstance Win32_NetworkAdapterConfiguration -Filter "IPEnabled=True" -ErrorAction SilentlyContinue
        foreach ($nic in $nics) {
            $ipv4 = @($nic.IPAddress | Where-Object { $_ -match '^\d+\.\d+\.\d+\.\d+$' }) -join ', '
            $gw   = @($nic.DefaultIPGateway) -join ', '
            $dns  = if ($nic.DNSServerSearchOrder) { ($nic.DNSServerSearchOrder -join ', ') } else { "Automatico / Sin DNS" }
            $adaptadores += [PSCustomObject]@{
                Adaptador     = $nic.Description
                IPv4          = $ipv4
                Gateway       = $gw
                ServidoresDNS = $dns
            }
        }
    } catch {}

    if ($adaptadores.Count -gt 0) {
        $adaptadores | Format-Table -AutoSize | Out-Host
    }

    return [ordered]@{
        ProxyActivo      = $proxyActivo
        ProxyDetalle     = $proxyDetalle
        HostsCustomCount = $hostsEntries.Count
        HostsEntries     = $hostsEntries
        Adaptadores      = $adaptadores
        AlertaRed        = ($proxyActivo -or ($hostsEntries.Count -gt 0))
    }
}

function Get-ProgramInventory {
    Write-Host "`n=== Inventario de programas instalados ===" -ForegroundColor Cyan
    $basePaths = @(
        'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall',
        'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall',
        'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall'
    )

    $omitidas = 0
    $seen = @{}
    $programs = foreach ($base in $basePaths) {
        $subkeys = Get-ChildItem -Path $base -ErrorAction SilentlyContinue
        foreach ($key in $subkeys) {
            try {
                $props = Get-ItemProperty -LiteralPath $key.PSPath -ErrorAction Stop
                if ($props.DisplayName) {
                    $dedupKey = "$($props.DisplayName.Trim())|$($props.DisplayVersion)"
                    if (-not $seen.ContainsKey($dedupKey)) {
                        $seen[$dedupKey] = $true
                        [PSCustomObject]@{
                            DisplayName    = $props.DisplayName.Trim()
                            DisplayVersion = $props.DisplayVersion
                            Publisher      = $props.Publisher
                            InstallDate    = $props.InstallDate
                        }
                    }
                }
            } catch {
                $omitidas++
            }
        }
    }

    $programs = @($programs | Sort-Object DisplayName)
    if ($omitidas -gt 0) {
        Write-Host "Se omitieron $omitidas claves de registro ilegibles (dato corrupto)." -ForegroundColor DarkGray
    }

    Write-Host "Programas encontrados: $($programs.Count)"
    return $programs
}

function Get-CriticalEvents {
    Write-Host "`n=== Errores criticos (ultimos 7 dias) ===" -ForegroundColor Cyan
    $raw = @()
    try {
        $raw = Get-WinEvent -FilterHashtable @{ LogName = 'System'; Level = 1, 2; StartTime = (Get-Date).AddDays(-7) } -ErrorAction Stop
    } catch {
        Write-Host "Sin eventos criticos en los ultimos 7 dias (o el log esta vacio)."
    }

    $grouped = @($raw | Group-Object ProviderName, Id | ForEach-Object {
        $primero = $_.Group | Sort-Object TimeCreated | Select-Object -First 1
        $ultimo  = $_.Group | Sort-Object TimeCreated -Descending | Select-Object -First 1
        $msgTexto = if ($primero.Message) { $primero.Message.Substring(0, [Math]::Min(150, $primero.Message.Length)) } else { "(Sin descripcion en el proveedor de eventos)" }
        [PSCustomObject]@{
            ProviderName = $primero.ProviderName
            Id           = $primero.Id
            Ocurrencias  = $_.Count
            PrimeraVez   = $primero.TimeCreated
            UltimaVez    = $ultimo.TimeCreated
            Mensaje      = $msgTexto
        }
    } | Sort-Object Ocurrencias -Descending)

    Write-Host "Eventos criticos: $($raw.Count) entradas -> $($grouped.Count) causas distintas"
    return $grouped
}

Export-ModuleMember -Function Get-SystemState, Test-SystemRebootPending, Get-NetworkAndHostsAudit, Get-ProgramInventory, Get-CriticalEvents
