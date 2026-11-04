<#
    SystemState.psm1
    Estado general (uptime/activacion), auditoria de red/DNS/Proxy/hosts,
    inventario de programas y errores criticos agrupados por causa (Proveedor+Id).
#>

function Get-SystemState {
    Write-Host "`n=== Estado general del sistema ===" -ForegroundColor Cyan
    $os = Get-CimInstance Win32_OperatingSystem
    $uptime = (Get-Date) - $os.LastBootUpTime
    $lastUpdate = Get-HotFix -ErrorAction SilentlyContinue | Sort-Object InstalledOn -Descending | Select-Object -First 1
    $ultimoUpdate = if ($lastUpdate -and $lastUpdate.InstalledOn) { $lastUpdate.InstalledOn } else { "No hay hotfixes registrados" }

    $activation = "Desconocido"
    try {
        $lic = Get-CimInstance SoftwareLicensingProduct -Filter "ApplicationID='55c92734-d682-4d71-983e-d6ec3f16059f' AND LicenseStatus=1" -ErrorAction Stop
        $activation = if ($lic) { "Activado" } else { "No activado" }
    } catch { }

    $state = [PSCustomObject]@{
        SO             = $os.Caption
        Build          = $os.Version
        UltimoArranque = $os.LastBootUpTime
        UptimeDias     = [math]::Round($uptime.TotalDays, 1)
        UltimoUpdate   = $ultimoUpdate
        Activacion     = $activation
    }

    $state | Format-List | Out-Host
    return $state
}

function Get-NetworkAndHostsAudit {
    Write-Host "`n=== Auditoria de Red, DNS, Proxy y archivo hosts ===" -ForegroundColor Cyan

    # 1. Proxy del sistema (frecuentemente secuestrado por adware/malware o restos de VPN)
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

    # 2. Archivo hosts (C:\Windows\System32\drivers\etc\hosts)
    $hostsPath = "$env:SystemRoot\System32\drivers\etc\hosts"
    $hostsEntries = @()
    if (Test-Path $hostsPath) {
        $rawLines = Get-Content -Path $hostsPath -ErrorAction SilentlyContinue
        foreach ($line in $rawLines) {
            $trimmed = $line.Trim()
            if (-not $trimmed -or $trimmed.StartsWith('#')) { continue }
            # Ignorar entradas estandar de localhost y Docker Desktop local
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

    # 3. Adaptadores activos y servidores DNS
    $adaptadores = @()
    try {
        $nics = Get-CimInstance Win32_NetworkAdapterConfiguration -Filter "IPEnabled=True" -ErrorAction SilentlyContinue
        foreach ($nic in $nics) {
            $ipv4 = @($nic.IPAddress | Where-Object { $_ -match '^\d+\.\d+\.\d+\.\d+$' }) -join ', '
            $gw   = @($nic.DefaultIPGateway) -join ', '
            $dns  = if ($nic.DNSServerSearchOrder) { ($nic.DNSServerSearchOrder -join ', ') } else { "Automatico / Sin DNS" }
            $adaptadores += [PSCustomObject]@{
                Adaptador = $nic.Description
                IPv4      = $ipv4
                Gateway   = $gw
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

Export-ModuleMember -Function Get-SystemState, Get-NetworkAndHostsAudit, Get-ProgramInventory, Get-CriticalEvents
