<#
    Defender.psm1
    Antivirus instalado (SecurityCenter2 con decodificador de bitmask ProductState)
    + escaneo rapido con timeout duro.
    Se utiliza MpCmdRun.exe en proceso independiente con monitoreo via Stopwatch
    y verificacion de .HasExited sin bloquear el hilo ni matar procesos ajenos de Defender.
#>

function ConvertFrom-ProductState {
    param([int]$State)
    $hex = '0x{0:X6}' -f $State
    $protBits = ($State -band 0xF000)
    $estadoProteccion = switch ($protBits) {
        0x1000 { "Activo" }
        0x0000 { "Desactivado / Pasivo" }
        0x2000 { "Pausado (Snoozed)" }
        0x3000 { "Expirado" }
        default { "Desconocido ($hex)" }
    }

    $sigBits = ($State -band 0x00F0)
    $estadoFirmas = switch ($sigBits) {
        0x0000 { "Actualizadas" }
        0x0010 { "Desactualizadas" }
        default { "Desconocido" }
    }

    return [ordered]@{
        Hex              = $hex
        EstadoProteccion = $estadoProteccion
        EstadoFirmas     = $estadoFirmas
    }
}

function Get-InstalledAntivirus {
    Write-Host "`n=== Antivirus instalado ===" -ForegroundColor Cyan
    $rawAv = Get-CimInstance -Namespace root\SecurityCenter2 -ClassName AntiVirusProduct -ErrorAction SilentlyContinue
    $avList = @()

    if ($rawAv) {
        $avList = @($rawAv | ForEach-Object {
            $decoded = ConvertFrom-ProductState -State ([int]$_.productState)
            [PSCustomObject]@{
                Producto         = $_.displayName
                EstadoProteccion = $decoded.EstadoProteccion
                Firmas           = $decoded.EstadoFirmas
                ProductStateHex  = $decoded.Hex
            }
        })
    }

    if ($avList.Count -eq 0) {
        Write-Host "No se pudo leer root\SecurityCenter2 (normal en Windows Server, o revisa permisos)."
    } else {
        $avList | Format-Table -AutoSize | Out-Host
    }
    return $avList
}

function Invoke-DefenderScan {
    Write-Host "`n=== Escaneo con Windows Defender ===" -ForegroundColor Cyan
    $status = Get-MpComputerStatus -ErrorAction SilentlyContinue

    if (-not $status) {
        Write-Host "No se pudo consultar el estado de Windows Defender." -ForegroundColor Yellow
        return [ordered]@{ Status = $null; Threats = @(); HistorialResuelto = 0; Resultado = "Estado de Defender no disponible" }
    }

    Write-Host "Firmas actualizadas: $($status.AntivirusSignatureLastUpdated)"

    if ($status.AntivirusEnabled -eq $false -or $status.AMServiceEnabled -eq $false) {
        Write-Host "Windows Defender esta desactivado o en modo pasivo (antivirus de terceros o servicio inactivo)." -ForegroundColor Yellow
        return [ordered]@{ Status = $status; Threats = @(); HistorialResuelto = 0; Resultado = "Defender desactivado o en modo pasivo" }
    }

    $mpCmdRun = "$env:ProgramFiles\Windows Defender\MpCmdRun.exe"
    if (-not (Test-Path -LiteralPath $mpCmdRun)) {
        $mpCmdRun = Get-ChildItem "$env:ProgramData\Microsoft\Windows Defender\Platform" -Filter MpCmdRun.exe -Recurse -ErrorAction SilentlyContinue |
            Sort-Object FullName -Descending | Select-Object -First 1 -ExpandProperty FullName
    }

    $timeoutSeconds = 300
    $threats = @()
    $resueltasCount = 0
    $resultado = "No ejecutado"

    if ($mpCmdRun -and (Test-Path -LiteralPath $mpCmdRun)) {
        Write-Host "Iniciando quick scan via MpCmdRun.exe (timeout: $($timeoutSeconds/60) min)..." -NoNewline

        $proc = Start-Process -FilePath $mpCmdRun -ArgumentList "-Scan -ScanType 1" -PassThru -WindowStyle Hidden

        $sw = [System.Diagnostics.Stopwatch]::StartNew()
        while (-not $proc.HasExited -and $sw.Elapsed.TotalSeconds -lt $timeoutSeconds) {
            Start-Sleep -Seconds 2
            Write-Host "." -NoNewline
        }
        Write-Host ""

        if ($proc.HasExited) {
            $resultado = "Completado (codigo $($proc.ExitCode))"

            $detecciones = @(Get-MpThreatDetection -ErrorAction SilentlyContinue)
            $catalogo    = @(Get-MpThreat -ErrorAction SilentlyContinue)

            if ($detecciones.Count -gt 0) {
                # ThreatStatusID: 2=Cleaned, 3=Quarantined, 4=Removed, 6=Blocked, 8=NoStatus/CleanedOnReboot -> Ya mitigadas/historicas
                # 1=Detected, 5=Allowed, 102..107=RemediationFailed -> Solo se consideran activas si Get-MpThreat no las marca IsActive=$false
                # y la accion no fue completada con exito (evita falsos positivos con historial antiguo de Defender).
                foreach ($d in $detecciones) {
                    $statusId = if ($null -ne $d.ThreatStatusID) { [int]$d.ThreatStatusID } else { 1 }
                    $info = if ($catalogo.Count -gt 0) { $catalogo | Where-Object { $_.ThreatID -eq $d.ThreatID } | Select-Object -First 1 } else { $null }
                    $isInactiveInCatalog = ($null -ne $info -and $null -ne $info.IsActive -and $info.IsActive -eq $false)
                    $isRemediatedStatus  = ($statusId -in @(2, 3, 4, 6, 8)) -or ($d.ActionSuccess -eq $true -and $statusId -ne 1)

                    if ($isInactiveInCatalog -or $isRemediatedStatus) {
                        $resueltasCount++
                        continue
                    }
                    $threats += [PSCustomObject]@{
                        Proceso   = $d.ProcessName
                        Nombre    = if ($info) { $info.ThreatName } else { "Desconocido (ID $($d.ThreatID))" }
                        Severidad = if ($info) { $info.SeverityID } else { $null }
                        EstadoID  = $statusId
                        Detectado = $d.InitialDetectionTime
                        Usuario   = $d.DomainUser
                    }
                }
            }
        } else {
            Write-Host "El scan no termino en $($timeoutSeconds/60) min, se aborta el proceso lanzado ($($proc.Id))." -ForegroundColor Yellow
            # Matar UNICAMENTE la instancia MpCmdRun lanzada por nosotros, sin interrumpir actualizaciones de firmas de WinDefend
            try { Stop-Process -Id $proc.Id -Force -ErrorAction SilentlyContinue } catch {}
            $resultado = "No completado (timeout $($timeoutSeconds/60) min)"
        }
    } else {
        Write-Host "No se encontro MpCmdRun.exe, se omite el scan activo." -ForegroundColor Yellow
        $resultado = "MpCmdRun.exe no encontrado"
    }

    Write-Host "Resultado del scan: $resultado"
    Write-Host "Amenazas activas sin mitigar: $($threats.Count)"
    if ($resueltasCount -gt 0) {
        Write-Host "Detecciones pasadas ya mitigadas/en cuarentena: $resueltasCount" -ForegroundColor DarkGray
    }
    return [ordered]@{ Status = $status; Threats = $threats; HistorialResuelto = $resueltasCount; Resultado = $resultado }
}

Export-ModuleMember -Function Get-InstalledAntivirus, Invoke-DefenderScan
