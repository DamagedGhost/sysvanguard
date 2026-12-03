<#
    Hardware.psm1
    Salud de disco + contadores SMART profundos (Get-StorageReliabilityCounter),
    espacio libre en unidades logicas, temperatura de CPU y bateria (si aplica).
    La temperatura via WMI (MSAcpi_ThermalZoneTemperature) no esta disponible
    en todos los fabricantes; si el driver no la expone, se omite silenciosamente.
#>

function Get-HardwareStatus {
    Write-Host "`n=== Estado de hardware y SMART ===" -ForegroundColor Cyan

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

        # ReadErrorsUncorrected / WriteErrorsUncorrected son [uint64] en WMI, NO [int]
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

    # ---------- Temperatura de CPU ----------
    $tempCPU = $null
    try {
        $thermalZones = Get-CimInstance -Namespace 'root\wmi' -ClassName MSAcpi_ThermalZoneTemperature -ErrorAction Stop
        if ($thermalZones) {
            # Convertir de decimas de Kelvin a Celsius y descartar lecturas dummy (0 K = -273.15 C)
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
        Disks         = $disks
        LogicalDisks  = $logicalDisks
        TempCPU       = $tempCPU
        BatteryReport = $batteryReportPath
        WearPct       = $wearPct
        BatteryStatus = $batteryStatus
    }
}

Export-ModuleMember -Function Get-HardwareStatus
