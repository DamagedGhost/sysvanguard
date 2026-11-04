<#
    Report.psm1
    Historial local por equipo + comparativa estadistica (Antes vs. Despues) + reporte HTML.
    Las secciones se generan dinamicamente segun que llaves existan en
    $data: si un preset no corrio Defender, no aparece un header vacio.
#>

function Get-Semaforo($ok, $textoOk, $textoWarn, $textoFail, $isWarn) {
    if ($ok) { return @{ Clase = 'ok'; Texto = $textoOk } }
    elseif ($isWarn) { return @{ Clase = 'warn'; Texto = $textoWarn } }
    else { return @{ Clase = 'fail'; Texto = $textoFail } }
}

function Get-HistoryEntries($historyPath) {
    if (-not $historyPath -or -not (Test-Path $historyPath)) { return @() }
    try {
        $parsed = Get-Content $historyPath -Raw -Encoding UTF8 | ConvertFrom-Json
        $flatten = {
            param($item)
            if ($null -eq $item) { return }
            if ($item -is [System.Array]) {
                foreach ($sub in $item) { & $flatten $sub }
            } elseif ($item.PSObject.Properties['value']) {
                foreach ($sub in $item.value) { & $flatten $sub }
            } elseif ($item.PSObject.Properties['Fecha']) {
                $item
            }
        }
        return @(& $flatten $parsed)
    } catch {
        return @()
    }
}

function Save-History($data, $scriptVersion) {
    $dir = "$env:ProgramData\SondeoPC"
    New-Item -Path $dir -ItemType Directory -Force -ErrorAction SilentlyContinue | Out-Null
    $historyPath = "$dir\historial.json"

    # Extraer espacio libre de la unidad del sistema (ej. C) si Hardware corrio
    $espacioLibreSysGB = $null
    if ($data.Contains('Hardware') -and $data.Hardware.LogicalDisks) {
        $sysDriveName = ($env:SystemDrive -replace ':','').Trim()
        $sysDisk = $data.Hardware.LogicalDisks | Where-Object { $_.Unidad -eq $sysDriveName } | Select-Object -First 1
        if (-not $sysDisk) { $sysDisk = $data.Hardware.LogicalDisks | Select-Object -First 1 }
        if ($sysDisk) { $espacioLibreSysGB = $sysDisk.LibreGB }
    }

    $tempActual = $null
    if ($data.Contains('Benchmark') -and $null -ne $data.Benchmark -and $null -ne $data.Benchmark.TemperaturaPromedio) {
        $tempActual = $data.Benchmark.TemperaturaPromedio
    } elseif ($data.Contains('Hardware') -and $null -ne $data.Hardware.TempCPU) {
        $tempActual = $data.Hardware.TempCPU
    }

    $entry = [ordered]@{
        Fecha             = (Get-Date).ToString('s')
        Equipo            = $env:COMPUTERNAME
        VersionScript     = $scriptVersion
        AmenazasDefender  = if ($data.Contains('Defender') -and $null -ne $data.Defender.Threats) { @($data.Defender.Threats).Count } else { $null }
        UptimeDias        = if ($data.Contains('SystemState') -and $null -ne $data.SystemState) { $data.SystemState.UptimeDias } else { $null }
        DesgasteBateria   = if ($data.Contains('Hardware') -and $null -ne $data.Hardware) { $data.Hardware.WearPct } else { $null }
        ItemsSospechosos  = if ($data.Contains('Persistence') -and $null -ne $data.Persistence) { @($data.Persistence | Where-Object Sospechoso).Count } else { $null }
        EventosCriticos   = if ($data.Contains('CriticalEvents') -and $null -ne $data.CriticalEvents) { @($data.CriticalEvents).Count } else { $null }
        EspacioLibreC_GB  = $espacioLibreSysGB
        TempCpu           = $tempActual
        CpuReposoPromedio = if ($data.Contains('Benchmark') -and $null -ne $data.Benchmark) { $data.Benchmark.CpuPromedio } else { $null }
        CpuReposoMaximo   = if ($data.Contains('Benchmark') -and $null -ne $data.Benchmark) { $data.Benchmark.CpuMaximo } else { $null }
        RamUsoGB          = if ($data.Contains('Benchmark') -and $null -ne $data.Benchmark) { $data.Benchmark.RamUsoPromedioGB } else { $null }
        RamUsoPctPromedio = if ($data.Contains('Benchmark') -and $null -ne $data.Benchmark) { $data.Benchmark.RamPctUsoPromedio } else { $null }
        ProcesosPromedio  = if ($data.Contains('Benchmark') -and $null -ne $data.Benchmark) { $data.Benchmark.ProcesosPromedio } else { $null }
    }

    $history = @(Get-HistoryEntries $historyPath)
    $history += [PSCustomObject]$entry

    try {
        ($history | ConvertTo-Json -Depth 4) | Out-File -FilePath $historyPath -Encoding UTF8 -ErrorAction Stop
    } catch {
        # Fallback en caso de ejecucion de prueba sin permisos de escritura en ProgramData
        $fallbackDir = Join-Path $env:TEMP "SondeoPC"
        New-Item -Path $fallbackDir -ItemType Directory -Force -ErrorAction SilentlyContinue | Out-Null
        $historyPath = Join-Path $fallbackDir "historial.json"
        $history = @(Get-HistoryEntries $historyPath)
        $history += [PSCustomObject]$entry
        ($history | ConvertTo-Json -Depth 4) | Out-File -FilePath $historyPath -Encoding UTF8
    }

    Write-Host "Historial actualizado: $historyPath ($($history.Count) corridas registradas)"
    return $historyPath
}

function Get-ComparisonData($history) {
    <#
        Compara la ultima corrida ($history[-1]) contra la corrida previa mas reciente
        y contra la linea base inicial para cada metrica disponible.
    #>
    if (-not $history -or $history.Count -lt 2) { return @() }

    $actual = $history[-1]
    $anteriores = @($history[0..($history.Count - 2)])

    $metricasDef = @(
        @{ Prop = 'CpuReposoPromedio'; Nombre = 'CPU en reposo (promedio)'; Unidad = '%';       MenorEsMejor = $true }
        @{ Prop = 'CpuReposoMaximo';   Nombre = 'CPU en reposo (pico max)'; Unidad = '%';       MenorEsMejor = $true }
        @{ Prop = 'RamUsoGB';          Nombre = 'Memoria RAM en uso';       Unidad = ' GB';     MenorEsMejor = $true }
        @{ Prop = 'RamUsoPctPromedio'; Nombre = 'Ocupacion de RAM';         Unidad = '%';       MenorEsMejor = $true }
        @{ Prop = 'ProcesosPromedio';  Nombre = 'Procesos en 2do plano';    Unidad = '';        MenorEsMejor = $true }
        @{ Prop = 'TempCpu';           Nombre = 'Temperatura CPU';          Unidad = ' C';      MenorEsMejor = $true }
        @{ Prop = 'EspacioLibreC_GB';  Nombre = 'Espacio libre en disco';   Unidad = ' GB';     MenorEsMejor = $false }
        @{ Prop = 'ItemsSospechosos';  Nombre = 'Arranque sin firma valida';Unidad = ' items';  MenorEsMejor = $true }
        @{ Prop = 'AmenazasDefender';  Nombre = 'Amenazas en Defender';     Unidad = '';        MenorEsMejor = $true }
        @{ Prop = 'EventosCriticos';   Nombre = 'Causas de error critico';  Unidad = '';        MenorEsMejor = $true }
    )

    $comparaciones = @()
    foreach ($m in $metricasDef) {
        $propName = $m.Prop
        $valActual = if ($actual.PSObject.Properties[$propName]) { $actual.$propName } else { $null }
        if ($null -eq $valActual) { continue }

        # Buscar la corrida previa mas reciente que tenga esta metrica no nula
        $candidatos = @($anteriores | Where-Object { $_.PSObject.Properties[$propName] -and $null -ne $_.$propName })
        if ($candidatos.Count -eq 0) { continue }

        $previo  = $candidatos[-1]
        $inicial = $candidatos[0]

        $valAntes = [double]$previo.$propName
        $valAhora = [double]$valActual
        $delta    = [math]::Round($valAhora - $valAntes, 2)

        $pctCambio = $null
        if ($valAntes -ne 0) {
            $pctCambio = [math]::Round((($valAhora - $valAntes) / $valAntes) * 100, 1)
        }

        $estado = 'neutral'
        $simbolo = '='
        if ($delta -ne 0) {
            if ($m.MenorEsMejor) {
                $estado  = if ($delta -lt 0) { 'ok' } else { 'warn' }
                $simbolo = if ($delta -lt 0) { 'Mejora' } else { 'Aumento' }
            } else {
                $estado  = if ($delta -gt 0) { 'ok' } else { 'warn' }
                $simbolo = if ($delta -gt 0) { 'Mejora' } else { 'Reduccion' }
            }
        }

        $signo = if ($delta -gt 0) { "+" } else { "" }
        $pctTexto = if ($null -ne $pctCambio -and $delta -ne 0) { " ($signo$pctCambio%)" } else { "" }
        $deltaTexto = if ($delta -eq 0) { "Sin cambios (0$($m.Unidad))" } else { "$signo$delta$($m.Unidad)$pctTexto [$simbolo]" }

        $fechaAntesCorta = $previo.Fecha
        try { $fechaAntesCorta = ([datetime]$previo.Fecha).ToString('dd/MM HH:mm') } catch {}

        $comparaciones += [PSCustomObject]@{
            Metrica      = $m.Nombre
            Prop         = $propName
            Antes        = "$valAntes$($m.Unidad)"
            FechaAntes   = $fechaAntesCorta
            Ahora        = "$valAhora$($m.Unidad)"
            ValAntesNum  = $valAntes
            ValAhoraNum  = $valAhora
            DeltaNum     = $delta
            Diferencia   = $deltaTexto
            Estado       = $estado
            Inicial      = "$($inicial.$propName)$($m.Unidad)"
        }
    }

    return $comparaciones
}

function Show-ConsoleComparison($historyPath) {
    $history = @(Get-HistoryEntries $historyPath)
    $comp = @(Get-ComparisonData $history)
    if ($comp.Count -eq 0) { return }

    Write-Host "  --- Comparativa vs. corrida anterior ---" -ForegroundColor Cyan
    foreach ($c in $comp) {
        $color = switch ($c.Estado) {
            'ok'      { 'Green' }
            'warn'    { 'Yellow' }
            default   { 'DarkGray' }
        }
        Write-Host ("  {0,-28}: {1} -> {2} ({3})" -f $c.Metrica, $c.Antes, $c.Ahora, $c.Diferencia) -ForegroundColor $color
    }
}

function New-HtmlReport($data, $historyPath, $scriptVersion) {
    Write-Host "`n=== Generando reporte ===" -ForegroundColor Cyan
    # Resuelve el escritorio real: maneja OneDrive, redireccion de carpetas y perfiles corporativos
    $desktopPath = [Environment]::GetFolderPath('Desktop')
    if (-not $desktopPath -or -not (Test-Path $desktopPath)) {
        $desktopPath = Join-Path $env:USERPROFILE 'Desktop'
        if (-not (Test-Path $desktopPath)) {
            New-Item -Path $desktopPath -ItemType Directory -Force | Out-Null
        }
    }
    $outPath = Join-Path $desktopPath "sondeo-v$scriptVersion-$(Get-Date -Format 'yyyyMMdd-HHmmss').html"

    # ---------- Resumen ejecutivo: solo evalua lo que efectivamente corrio ----------
    $resumen = @()

    if ($data.Contains('Defender') -and $null -ne $data.Defender) {
        $threatsCount = if ($null -ne $data.Defender.Threats) { @($data.Defender.Threats).Count } else { 0 }
        $resumen += Get-Semaforo ($threatsCount -eq 0) "Sin amenazas" "" "Amenazas detectadas: $threatsCount" $false
    }
    if ($data.Contains('Persistence') -and $null -ne $data.Persistence) {
        $sospechosos = @($data.Persistence | Where-Object Sospechoso)
        $resumen += Get-Semaforo ($sospechosos.Count -eq 0) "Arranque limpio" "$($sospechosos.Count) items sin firma valida" "$($sospechosos.Count) items sin firma valida" ($sospechosos.Count -gt 0 -and $sospechosos.Count -le 3)
    }
    if ($data.Contains('Hardware') -and $null -ne $data.Hardware) {
        $discosMalos = @($data.Hardware.Disks | Where-Object { $_.HealthStatus -ne 'Healthy' })
        $resumen += Get-Semaforo ($discosMalos.Count -eq 0) "Discos saludables" "" "Disco(s) con problemas de salud" $false
        if ($null -ne $data.Hardware.WearPct) {
            $resumen += Get-Semaforo ($data.Hardware.WearPct -lt 20) "Bateria OK ($($data.Hardware.WearPct)%)" "Bateria con desgaste ($($data.Hardware.WearPct)%)" "Bateria muy desgastada ($($data.Hardware.WearPct)%)" ($data.Hardware.WearPct -lt 40)
        }
        if ($null -ne $data.Hardware.TempCPU) {
            $t = $data.Hardware.TempCPU
            $resumen += Get-Semaforo ($t -lt 75) "CPU: $t C (normal)" "CPU: temperatura alta ($t C)" "CPU: temperatura critica ($t C)" ($t -lt 90)
        }
        if ($data.Hardware.LogicalDisks) {
            $discosLlenos = @($data.Hardware.LogicalDisks | Where-Object { $_.PctLibre -ne $null -and $_.PctLibre -lt 10 })
            if ($discosLlenos.Count -gt 0) {
                $resumen += @{ Clase = 'warn'; Texto = "$($discosLlenos.Count) unidad(es) con menos del 10% de espacio libre" }
            } else {
                $resumen += @{ Clase = 'ok'; Texto = "Espacio en disco: OK" }
            }
        }
    }
    if ($data.Contains('CriticalEvents') -and $null -ne $data.CriticalEvents) {
        $eventosCount = @($data.CriticalEvents).Count
        $resumen += Get-Semaforo ($eventosCount -eq 0) "Sin errores criticos recientes" "$eventosCount causas distintas de error" "$eventosCount causas distintas de error" ($eventosCount -le 5)
    }
    if ($data.Contains('SystemState') -and $null -ne $data.SystemState) {
        $resumen += Get-Semaforo ($data.SystemState.Activacion -eq 'Activado') "Windows activado" "Activacion desconocida" "Windows no activado" ($data.SystemState.Activacion -eq 'Desconocido')
    }
    if ($data.Contains('Benchmark') -and $null -ne $data.Benchmark) {
        $bm = $data.Benchmark
        $resumen += Get-Semaforo ($bm.CpuPromedio -lt 10) "Uso CPU reposo optimo ($($bm.CpuPromedio)%)" "Uso CPU reposo moderado ($($bm.CpuPromedio)%)" "Uso CPU reposo elevado ($($bm.CpuPromedio)%)" ($bm.CpuPromedio -lt 25)
        $resumen += Get-Semaforo ($bm.RamPctUsoPromedio -lt 75) "Memoria RAM disponible ($($bm.RamPctUsoPromedio)% en uso)" "Memoria RAM ajustada ($($bm.RamPctUsoPromedio)% en uso)" "Memoria RAM saturada ($($bm.RamPctUsoPromedio)% en uso)" ($bm.RamPctUsoPromedio -lt 90)
    }

    $resumenHtml = ($resumen | ForEach-Object { "<li class='$($_.Clase)'>$($_.Texto)</li>" }) -join "`n"

    # ---------- Secciones dinamicas ----------
    $secciones = ""
    if ($data.Contains('RestorePoint') -and $null -ne $data.RestorePoint) {
        $secciones += "<h2>Punto de restauracion</h2>`n<p>Estado: $($data.RestorePoint.Status)</p>`n"
    }

    # ---------- Comparativa Antes vs. Despues e Historial ----------
    $history = @(Get-HistoryEntries $historyPath)
    $comparaciones = @(Get-ComparisonData $history)

    if ($comparaciones.Count -gt 0) {
        $filasComp = foreach ($c in $comparaciones) {
            $badgeClass = switch ($c.Estado) {
                'ok'    { 'badge-ok' }
                'warn'  { 'badge-warn' }
                default { 'badge-neutral' }
            }
            "<tr><td><strong>$($c.Metrica)</strong></td><td>$($c.Inicial)</td><td>$($c.Antes) <span class='muted'>($($c.FechaAntes))</span></td><td><strong>$($c.Ahora)</strong></td><td><span class='$badgeClass'>$($c.Diferencia)</span></td></tr>"
        }

        # Barras graficas comparativas para CPU y RAM si existen en la comparativa
        $barrasHtml = ""
        $compCpu = $comparaciones | Where-Object { $_.Prop -eq 'CpuReposoPromedio' } | Select-Object -First 1
        $compRam = $comparaciones | Where-Object { $_.Prop -eq 'RamUsoPctPromedio' } | Select-Object -First 1

        if ($compCpu -or $compRam) {
            $barrasHtml += "<div class='chart-grid'>`n"
            if ($compCpu) {
                $wAntes = [math]::Min(100, [math]::Max(2, $compCpu.ValAntesNum))
                $wAhora = [math]::Min(100, [math]::Max(2, $compCpu.ValAhoraNum))
                $barrasHtml += @"
<div class='chart-card'>
  <h4>CPU en Reposo (%) - Antes vs. Ahora</h4>
  <div class='bar-row'><span class='bar-label'>Antes ($($compCpu.Antes))</span><div class='bar-track'><div class='bar-fill bar-before' style='width:$($wAntes)%'></div></div></div>
  <div class='bar-row'><span class='bar-label'>Ahora ($($compCpu.Ahora))</span><div class='bar-track'><div class='bar-fill bar-after' style='width:$($wAhora)%'></div></div></div>
</div>
"@
            }
            if ($compRam) {
                $wAntesR = [math]::Min(100, [math]::Max(2, $compRam.ValAntesNum))
                $wAhoraR = [math]::Min(100, [math]::Max(2, $compRam.ValAhoraNum))
                $barrasHtml += @"
<div class='chart-card'>
  <h4>Ocupacion de RAM (%) - Antes vs. Ahora</h4>
  <div class='bar-row'><span class='bar-label'>Antes ($($compRam.Antes))</span><div class='bar-track'><div class='bar-fill bar-before' style='width:$($wAntesR)%'></div></div></div>
  <div class='bar-row'><span class='bar-label'>Ahora ($($compRam.Ahora))</span><div class='bar-track'><div class='bar-fill bar-after' style='width:$($wAhoraR)%'></div></div></div>
</div>
"@
            }
            $barrasHtml += "</div>`n"
        }

        $secciones += @"
<h2>Comparativa Estadistica: Antes vs. Ahora</h2>
<p>Comparacion automatica contra las mediciones previas registradas en este equipo (<strong>$($history.Count) corridas en historial</strong>).</p>
$barrasHtml
<table>
  <tr><th>Metrica</th><th>1ra Medicion (Base)</th><th>Medicion Previa (Antes)</th><th>Medicion Actual (Ahora)</th><th>Diferencia / Resultado</th></tr>
  $($filasComp -join "`n  ")
</table>
"@
    }

    if ($data.Contains('Benchmark') -and $null -ne $data.Benchmark) {
        $bm = $data.Benchmark
        $tempBmHtml = if ($null -ne $bm.TemperaturaPromedio) { " | Temp CPU promedio: <strong>$($bm.TemperaturaPromedio) C</strong> (Max: $($bm.TemperaturaMaxima) C)" } else { "" }
        $topProcsHtml = if ($bm.TopProcesos -and $bm.TopProcesos.Count -gt 0) {
            "<h3>Procesos con mayor actividad en segundo plano durante el reposo</h3>`n<div id='tabla-benchmark'>`n$($bm.TopProcesos | ConvertTo-Html -Fragment)`n</div>`n"
        } else { "" }

        $secciones += @"
<h2>Medicion de rendimiento en reposo (Stand-by Baseline)</h2>
<p>Duracion del muestreo: <strong>$($bm.DuracionSegundos) segundos</strong> ($($bm.MuestrasTomadas) muestras registradas)</p>
<p>CPU en reposo: Promedio <strong>$($bm.CpuPromedio)%</strong> (Pico maximo: $($bm.CpuMaximo)%)$tempBmHtml</p>
<p>Memoria RAM: Promedio en uso <strong>$($bm.RamUsoPromedioGB) GB</strong> de $($bm.RamTotalGB) GB (<strong>$($bm.RamPctUsoPromedio)%</strong>) | Libre: $($bm.RamLibrePromedioGB) GB</p>
<p>Procesos activos promedio: <strong>$($bm.ProcesosPromedio)</strong></p>
$topProcsHtml
"@
    }

    if ($data.Contains('Hardware') -and $null -ne $data.Hardware) {
        $tempHtml = if ($null -ne $data.Hardware.TempCPU) { "<p>Temperatura CPU (zona termica max): <strong>$($data.Hardware.TempCPU) C</strong></p>`n" } else { "<p>Temperatura CPU: no disponible en este equipo (limitacion del driver).</p>`n" }
        $secciones += "<h2>Hardware</h2>`n<h3>Discos fisicos</h3>`n$($data.Hardware.Disks | ConvertTo-Html -Fragment)`n<h3>Espacio en unidades logicas</h3>`n$($data.Hardware.LogicalDisks | ConvertTo-Html -Fragment)`n$tempHtml<p>Estado de bateria: $($data.Hardware.BatteryStatus)</p>`n"
    }
    if ($data.Contains('Persistence') -and $null -ne $data.Persistence) {
        $secciones += "<h2>Arranque / persistencia</h2>`n<input type='text' class='filtro' placeholder='Filtrar arranque...' onkeyup=`"filtrarTabla(this,'tabla-startup')`">`n<div id='tabla-startup'>`n$($data.Persistence | ConvertTo-Html -Fragment)`n</div>`n"
    }
    if ($data.Contains('Antivirus') -and $null -ne $data.Antivirus) {
        $secciones += "<h2>Antivirus instalado</h2>`n$($data.Antivirus | ConvertTo-Html -Fragment)`n"
    }
    if ($data.Contains('Programs') -and $null -ne $data.Programs) {
        $secciones += "<h2>Programas instalados</h2>`n<input type='text' class='filtro' placeholder='Filtrar programas...' onkeyup=`"filtrarTabla(this,'tabla-programas')`">`n<div id='tabla-programas'>`n$($data.Programs | ConvertTo-Html -Fragment)`n</div>`n"
    }
    if ($data.Contains('CriticalEvents') -and $null -ne $data.CriticalEvents) {
        $evHtml = if (@($data.CriticalEvents).Count -gt 0) {
            "<input type='text' class='filtro' placeholder='Filtrar errores...' onkeyup=`"filtrarTabla(this,'tabla-eventos')`">`n<div id='tabla-eventos'>`n$($data.CriticalEvents | ConvertTo-Html -Fragment)`n</div>"
        } else {
            "<p class='ok'>No se registraron eventos criticos en los ultimos 7 dias.</p>"
        }
        $secciones += "<h2>Errores criticos (agrupados por causa)</h2>`n$evHtml`n"
    }
    if ($data.Contains('SystemState') -and $null -ne $data.SystemState) {
        $secciones += "<h2>Estado general / activacion</h2>`n$($data.SystemState | ConvertTo-Html -Fragment)`n"
    }
    if ($data.Contains('Defender') -and $null -ne $data.Defender) {
        $threatsList = @($data.Defender.Threats)
        $threatsHtml = if ($threatsList.Count -gt 0) {
            $threatsList | ConvertTo-Html -Fragment
        } else {
            "<p>Sin amenazas activas detectadas.</p>"
        }
        $secciones += "<h2>Windows Defender</h2>`n<p>Firmas actualizadas: $($data.Defender.Status.AntivirusSignatureLastUpdated)</p>`n<p>Resultado del scan: $($data.Defender.Resultado)</p>`n<p>Amenazas detectadas: $($threatsList.Count)</p>`n$threatsHtml`n"
    }

    # ---------- Historial evolutivo de corridas en el equipo ----------
    if ($history.Count -gt 0) {
        $ultimasCorridas = @($history | Select-Object -Last 10 | ForEach-Object {
            $fFmt = $_.Fecha
            try { $fFmt = ([datetime]$_.Fecha).ToString('dd/MM/yyyy HH:mm:ss') } catch {}
            [PSCustomObject]@{
                Fecha            = $fFmt
                Version          = $_.VersionScript
                CPU_Reposo       = if ($null -ne $_.CpuReposoPromedio) { "$($_.CpuReposoPromedio)%" } else { "-" }
                RAM_Uso          = if ($null -ne $_.RamUsoGB) { "$($_.RamUsoGB) GB ($($_.RamUsoPctPromedio)%)" } elseif ($null -ne $_.RamUsoPctPromedio) { "$($_.RamUsoPctPromedio)%" } else { "-" }
                Procesos         = if ($null -ne $_.ProcesosPromedio) { $_.ProcesosPromedio } else { "-" }
                Disco_Libre      = if ($null -ne $_.EspacioLibreC_GB) { "$($_.EspacioLibreC_GB) GB" } else { "-" }
                Sin_Firma        = if ($null -ne $_.ItemsSospechosos) { $_.ItemsSospechosos } else { "-" }
                Amenazas         = if ($null -ne $_.AmenazasDefender) { $_.AmenazasDefender } else { "-" }
            }
        })
        $secciones += "<h2>Historial de corridas en este equipo (ultimas $($ultimasCorridas.Count))</h2>`n$($ultimasCorridas | ConvertTo-Html -Fragment)`n"
    }

    $html = @"
<!DOCTYPE html>
<html lang="es">
<head>
<meta charset="UTF-8">
<title>Reporte de sondeo - $(Get-Date -Format 'dd/MM/yyyy HH:mm')</title>
<style>
  body { font-family: 'Segoe UI', sans-serif; background:#1e1e1e; color:#e0e0e0; padding:2rem; }
  h1 { color:#4fc3f7; }
  h2 { color:#81c784; border-bottom:1px solid #444; padding-bottom:4px; margin-top:2rem; }
  h3, h4 { color:#b0bec5; margin-bottom:0.4rem; }
  table { border-collapse: collapse; width:100%; margin-top:0.5rem; }
  th, td { border:1px solid #444; padding:6px 10px; text-align:left; font-size:0.9rem; }
  th { background:#2d2d2d; }
  ul.resumen { list-style:none; padding:0; }
  ul.resumen li { padding:6px 10px; margin:4px 0; border-radius:4px; }
  .ok { background:#1b3a1f; color:#81c784; }
  .warn { background:#3a331b; color:#ffb74d; }
  .fail { background:#3a1b1b; color:#e57373; }
  .badge-ok { background:#1b3a1f; color:#81c784; padding:2px 8px; border-radius:4px; font-weight:600; display:inline-block; }
  .badge-warn { background:#3a331b; color:#ffb74d; padding:2px 8px; border-radius:4px; font-weight:600; display:inline-block; }
  .badge-neutral { background:#2d2d2d; color:#b0bec5; padding:2px 8px; border-radius:4px; display:inline-block; }
  .muted { color:#888; font-size:0.8rem; }
  .chart-grid { display:grid; grid-template-columns: repeat(auto-fit, minmax(280px, 1fr)); gap:1rem; margin:1rem 0; }
  .chart-card { background:#252525; border:1px solid #3a3a3a; border-radius:6px; padding:0.8rem 1rem; }
  .chart-card h4 { margin:0 0 0.6rem 0; color:#4fc3f7; font-size:0.95rem; }
  .bar-row { display:flex; align-items:center; margin:6px 0; font-size:0.85rem; }
  .bar-label { width:110px; flex-shrink:0; color:#ccc; }
  .bar-track { flex-grow:1; background:#141414; height:14px; border-radius:7px; overflow:hidden; border:1px solid #333; }
  .bar-fill { height:100%; border-radius:7px; }
  .bar-before { background:#ffb74d; }
  .bar-after { background:#4fc3f7; }
  footer { margin-top:2rem; padding-top:1rem; border-top:1px solid #444; font-size:0.8rem; color:#888; }
  input.filtro { width:100%; padding:6px 10px; margin-top:0.5rem; background:#2d2d2d; color:#e0e0e0; border:1px solid #444; border-radius:4px; box-sizing:border-box; }
</style>
</head>
<body>
<h1>Reporte de sondeo y rendimiento - SysVanguard</h1>
<p>Generado: $(Get-Date -Format 'dd/MM/yyyy HH:mm:ss') - Equipo: $env:COMPUTERNAME</p>

<h2>Resumen ejecutivo</h2>
<ul class="resumen">
$resumenHtml
</ul>

$secciones

<footer>SysVanguard v$scriptVersion - Historial: $historyPath</footer>

<script>
function filtrarTabla(input, containerId) {
    var filtro = input.value.toLowerCase();
    var filas = document.getElementById(containerId).getElementsByTagName('tr');
    for (var i = 1; i < filas.length; i++) {
        var texto = filas[i].innerText.toLowerCase();
        filas[i].style.display = texto.indexOf(filtro) > -1 ? '' : 'none';
    }
}
</script>
</body>
</html>
"@

    $html | Out-File -FilePath $outPath -Encoding UTF8
    Write-Host "Reporte guardado en: $outPath" -ForegroundColor Green
    Start-Process $outPath
    return $outPath
}

Export-ModuleMember -Function Get-Semaforo, Get-HistoryEntries, Get-ComparisonData, Show-ConsoleComparison, Save-History, New-HtmlReport
