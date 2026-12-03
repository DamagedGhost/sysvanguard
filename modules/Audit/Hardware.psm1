<#
    Hardware.psm1
    Salud de disco + contadores SMART profundos (Get-StorageReliabilityCounter),
    espacio libre en unidades logicas, auditoria de Drivers / Dispositivos PnP con error,
    temperatura de CPU y bateria (si aplica).
#>

function ConvertFrom-ConfigManagerError {
    param([int]$Code)
    switch ($Code) {
        1  { return "Mal configurado (Cod. 1)" }
        3  { return "Driver corrupto o poca memoria (Cod. 3)" }
        10 { return "El dispositivo no puede iniciar (Cod. 10)" }
        12 { return "Conflicto de recursos libres (Cod. 12)" }
        14 { return "Requiere reinicio para funcionar (Cod. 14)" }
        18 { return "Reinstalar drivers (Cod. 18)" }
        19 { return "Registro de configuracion danado (Cod. 19)" }
        22 { return "Deshabilitado manualmente (Cod. 22)" }
        24 { return "No presente o desconectado (Cod. 24)" }
        28 { return "Falta instalar el driver (Cod. 28)" }
        31 { return "Windows no pudo cargar el driver (Cod. 31)" }
        32 { return "Servicio del driver deshabilitado (Cod. 32)" }
        37 { return "Fallo al inicializar el driver (Cod. 37)" }
        39 { return "Driver danado o ausente (Cod. 39)" }
        43 { return "Dispositivo detenido por fallo (Cod. 43)" }
        45 { return "Desconectado actualmente (Cod. 45)" }
        48 { return "Bloqueado por problemas conocidos (Cod. 48)" }
        52 { return "Firma digital del driver invalida (Cod. 52)" }
        default { return "Error de administrador de dispositivos (Cod. $Code)" }
    }
}

function Get-HardwareStatus {
    Write-Host "`n=== Estado de hardware, SMART y Drivers ===" -ForegroundColor Cyan

    # ---------- Discos fisicos + Contadores SMART ----------
    $rawPhysical = @(Get-PhysicalDisk -ErrorAction SilentlyContinue)
    $disks = @(foreach ($d in $rawPhysical) {
        $smart = $null
        try {
            $smart = Get-StorageReliabilityCounter -PhysicalDisk $d -ErrorAction SilentlyContinue
        } catch {}

        $tempDisco = if ($smart -and $null -ne $smart.Temperature -and $smart.Temperature -gt 0 -and $smart.Temperature -lt 150) { "$($smart.Temperature) C" } else { "N/D" }
        $wearDisco = if ($smart -and $null -ne $smart.Wear -and $smart.Wear -ge 0 -and $smart.Wear -le 100) { "$($smart.Wear)%" } else { "N/D" }
        $horasUso  = if ($smart -and $null -ne $smart.PowerOnHours) { $smart.PowerOnHours } else { "N/D" }

        [uint64]$errLectura = 0
        if ($smart -and $null -ne $smart.ReadErrorsUncorrected) {
            $errLectura = [uint64]$smart.ReadErrorsUncorrected
        } elseif ($smart -and $null -ne $smart.ReadErrorsTotal) {
            $errLectura = [uint64]$smart.ReadErrorsTotal
        }

        [uint64]$errEscritura = 0
        if ($smart -and $null -ne $smart.WriteErrorsUncorrected) {
            $errEscritura = [uint64]$smart.WriteErrorsUncorrected
        } elseif ($smart -and $null -ne $smart.WriteErrorsTotal) {
            $errEscritura = [uint64]$smart.WriteErrorsTotal
        }

        $alertaSmart = (
            ($d.HealthStatus -ne 'Healthy') -or
            ($errLectura -gt 0) -or
            ($errEscritura -gt 0) -or
            ($smart -and $null -ne $smart.Wear -and $smart.Wear -ge 80) -or
            ($smart -and $null -ne $smart.Temperature -and $smart.Temperature -ge 65 -and $smart.Temperature -lt 150)
        )

        [PSCustomObject]@{
            FriendlyName      = $d.FriendlyName
            MediaType         = $d.MediaType
            SizeGB            = if ($d.Size -gt 0) { [math]::Round($d.Size / 1GB, 1) } else { $null }
            HealthStatus      = $d.HealthStatus
            OperationalStatus = ($d.OperationalStatus -join ', ')
            TempSMART         = $tempDisco
            DesgasteSSD       = $wearDisco
            HorasUso          = $horasUso
            ErroresLectura    = $errLectura
            ErroresEscritura  = $errEscritura
            AlertaSMART       = $alertaSmart
        }
    })

    $disks | Select-Object FriendlyName, MediaType, SizeGB, HealthStatus, TempSMART, DesgasteSSD, HorasUso, ErroresLectura, AlertaSMART | Format-Table -AutoSize | Out-Host

    $discosConAlerta = @($disks | Where-Object AlertaSMART)
    if ($discosConAlerta.Count -gt 0) {
        Write-Host "ATENCION: $($discosConAlerta.Count) disco(s) presentan alertas de salud o contadores SMART degradados." -ForegroundColor Yellow
    }

    # ---------- Espacio libre en unidades logicas ----------
    $logicalDisks = @(Get-PSDrive -PSProvider FileSystem -ErrorAction SilentlyContinue | ForEach-Object {
        if ($null -ne $_.Used -and $null -ne $_.Free) {
            $total = $_.Used + $_.Free
            $pctLibre = if ($total -gt 0) { [math]::Round(($_.Free / $total) * 100, 1) } else { $null }
            [PSCustomObject]@{
                Unidad   = $_.Name
                TotalGB  = [math]::Round($total / 1GB, 1)
                LibreGB  = [math]::Round($_.Free / 1GB, 1)
                PctLibre = $pctLibre
            }
        }
    })

    Write-Host "Espacio en unidades logicas:" -ForegroundColor Cyan
    $logicalDisks | Format-Table -AutoSize | Out-Host

    $discosLlenos = @($logicalDisks | Where-Object { $null -ne $_.PctLibre -and $_.PctLibre -lt 10 })
    if ($discosLlenos.Count -gt 0) {
        Write-Host "ATENCION: $($discosLlenos.Count) unidad(es) con menos del 10% de espacio libre." -ForegroundColor Yellow
    }

    # ---------- Drivers y Dispositivos PnP con Problemas ----------
    $problemDevices = @()
    try {
        $rawPnp = @(Get-CimInstance Win32_PnPEntity -Filter "ConfigManagerErrorCode <> 0" -ErrorAction SilentlyContinue)
        foreach ($dev in $rawPnp) {
            $code = [int]$dev.ConfigManagerErrorCode
            if ($code -eq 45) { continue } # Ignorar dispositivos simplemente desconectados (ej. USB viejo)
            $problemDevices += [PSCustomObject]@{
                Dispositivo = if ($dev.Name) { $dev.Name } else { $dev.Caption }
                Clase       = if ($dev.PNPClass) { $dev.PNPClass } else { "Desconocida" }
                CodigoError = $code
                Estado      = ConvertFrom-ConfigManagerError -Code $code
                EsFalloReal = ($code -ne 22) # 22 = Deshabilitado a proposito por el usuario
            }
        }
    } catch {}

    $fallosDriverReales = @($problemDevices | Where-Object EsFalloReal)
    if ($fallosDriverReales.Count -gt 0) {
        Write-Host "Dispositivos/Drivers con error en Administrador de Dispositivos ($($fallosDriverReales.Count)):" -ForegroundColor Yellow
        $problemDevices | Select-Object Dispositivo, Clase, Estado | Format-Table -AutoSize | Out-Host
    } elseif ($problemDevices.Count -gt 0) {
        Write-Host "Drivers OK ($($problemDevices.Count) dispositivo(s) deshabilitado(s) manualmente por el usuario)." -ForegroundColor DarkGray
    } else {
        Write-Host "Drivers y Administrador de Dispositivos: Todos funcionando correctamente (0 errores)." -ForegroundColor Green
    }

    # ---------- Temperatura de CPU ----------
    $tempCPU = $null
    try {
        $thermalZones = Get-CimInstance -Namespace 'root\wmi' -ClassName MSAcpi_ThermalZoneTemperature -ErrorAction Stop
        if ($thermalZones) {
            $temps = @($thermalZones | ForEach-Object { [math]::Round(($_.CurrentTemperature / 10) - 273.15, 1) } | Where-Object { $_ -gt -50 -and $_ -lt 150 })
            if ($temps.Count -gt 0) {
                $tempCPU = ($temps | Measure-Object -Maximum).Maximum
                Write-Host "Temperatura CPU (zona termica max): $tempCPU C"
                if ($tempCPU -ge 90) { Write-Host "ATENCION: temperatura critica." -ForegroundColor Red }
                elseif ($tempCPU -ge 75) { Write-Host "Temperatura elevada, revisar refrigeracion." -ForegroundColor Yellow }
            }
        }
    } catch {
        Write-Host "Temperatura CPU no disponible via WMI en este equipo (limitacion del driver/fabricante)." -ForegroundColor DarkGray
    }

    # ---------- Bateria ----------
    $batteryReportPath = $null
    $wearPct = $null
    $batteryStatus = "No aplica (sin bateria detectada, equipo de escritorio)"

    if (Get-CimInstance -ClassName Win32_Battery -ErrorAction SilentlyContinue) {
        try {
            $designCap = ((Get-CimInstance -Namespace ROOT\WMI -ClassName BatteryStaticData -ErrorAction Stop) | Measure-Object -Property DesignedCapacity -Sum).Sum
            $fullCap   = ((Get-CimInstance -Namespace ROOT\WMI -ClassName BatteryFullChargedCapacity -ErrorAction Stop) | Measure-Object -Property FullChargedCapacity -Sum).Sum
            if ($designCap -gt 0 -and $fullCap -gt 0) {
                $wearPct = [math]::Max(0, [math]::Round((1 - ($fullCap / $designCap)) * 100, 1))
                $batteryStatus = "Desgaste: $wearPct%"
                Write-Host "Desgaste de bateria: $wearPct%"
            } else {
                $batteryStatus = "Bateria detectada, pero el driver no expone datos de capacidad (limitacion de WMI del equipo, no del script)"
            }
        } catch {
            $batteryStatus = "Bateria detectada, pero el driver no expone datos de capacidad (limitacion de WMI del equipo, no del script)"
            Write-Host "No se pudo calcular el desgaste de bateria en este equipo."
        }

        try {
            $candidateReport = Join-Path $env:TEMP "batteryreport.html"
            $pBat = Start-Process -FilePath "powercfg.exe" -ArgumentList "/batteryreport /output `"$candidateReport`"" -WindowStyle Hidden -PassThru -ErrorAction Stop
            if ($pBat.WaitForExit(15000) -and $pBat.ExitCode -eq 0 -and (Test-Path -LiteralPath $candidateReport)) {
                $batteryReportPath = $candidateReport
                Write-Host "Reporte de bateria: $batteryReportPath"
            } elseif (-not $pBat.HasExited) {
                try { Stop-Process -Id $pBat.Id -Force -ErrorAction SilentlyContinue } catch {}
                Write-Host "powercfg /batteryreport excedio 15s (driver ACPI lento); se omite para evitar cuelgue." -ForegroundColor Yellow
            }
        } catch {}
    } else {
        Write-Host "No se detecto bateria (equipo de escritorio)"
    }

    return [ordered]@{
        Disks              = $disks
        LogicalDisks       = $logicalDisks
        ProblemDevices     = $problemDevices
        DriverErrorCount   = $fallosDriverReales.Count
        TempCPU            = $tempCPU
        BatteryReport      = $batteryReportPath
        WearPct            = $wearPct
        BatteryStatus      = $batteryStatus
    }
}

Export-ModuleMember -Function Get-HardwareStatus
