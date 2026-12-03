<#
    Report.psm1
    Historial local por equipo + comparativa estadistica (Antes vs. Despues) + reporte HTML.
    Soporta etiquetado por etapa de trabajo, codificacion anti-XSS en todas las interpolaciones
    HTML y acotado automatico del historial para evitar crecimiento ilimitado.
#>

if (-not (Get-Command Get-SysVanguardDataDir -ErrorAction SilentlyContinue)) {
    $coreStorage = Join-Path (Split-Path -Parent $PSScriptRoot) "Core\Storage.psm1"
    if (Test-Path -LiteralPath $coreStorage) {
        Import-Module $coreStorage -Force -WarningAction SilentlyContinue
    }
}

function Encode-HtmlText {
    param([AllowNull()]$Text)
    if ($null -eq $Text) { return '' }
    if (Get-Command ConvertTo-SafeHtml -ErrorAction SilentlyContinue) {
        return (ConvertTo-SafeHtml -Value $Text)
    }
    return [System.Net.WebUtility]::HtmlEncode([string]$Text)
}

function Get-Semaforo($ok, $textoOk, $textoWarn, $textoFail, $isWarn) {
    if ($ok) { return @{ Clase = 'ok'; Texto = $textoOk } }
    elseif ($isWarn) { return @{ Clase = 'warn'; Texto = $textoWarn } }
    else { return @{ Clase = 'fail'; Texto = $textoFail } }
}

function Get-DefaultHistoryPath {
    $dir = if (Get-Command Get-SysVanguardDataDir -ErrorAction SilentlyContinue) {
        Get-SysVanguardDataDir
    } else {
        Join-Path $env:ProgramData "SondeoPC"
    }
    $primary = Join-Path $dir "historial.json"
    if (Test-Path -LiteralPath $primary) { return $primary }
    $fallback = Join-Path $env:TEMP "SondeoPC\historial.json"
    if (Test-Path -LiteralPath $fallback) { return $fallback }
    return $primary
}

function Get-HistoryEntries($historyPath) {
    if (-not $historyPath) { $historyPath = Get-DefaultHistoryPath }
    if (-not (Test-Path -LiteralPath $historyPath)) { return @() }
    try {
        $parsed = Get-Content -LiteralPath $historyPath -Raw -Encoding UTF8 | ConvertFrom-Json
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

function Limit-HistoryEntries {
    param(
        [array]$Entries,
        [int]$MaxEntries = 200
    )
    if (-not $Entries -or $Entries.Count -le $MaxEntries) { return @($Entries) }
    # Conservar siempre la primera corrida etiquetada como 'Entrada*' (o la corrida #0) como Linea Base historica
    $primeraEntrada = $Entries | Where-Object { $_.PSObject.Properties['Etiqueta'] -and $_.Etiqueta -like 'Entrada*' } | Select-Object -First 1
    if (-not $primeraEntrada) { $primeraEntrada = $Entries[0] }

    $recientes = @($Entries | Select-Object -Last ($MaxEntries - 1))
    if ($recientes[0].Fecha -ne $primeraEntrada.Fecha) {
        return (@($primeraEntrada) + $recientes)
    }
    return @($Entries | Select-Object -Last $MaxEntries)
}

function Save-History($data, $scriptVersion, [string]$etiqueta = "General") {
    $dir = if (Get-Command Get-SysVanguardDataDir -ErrorAction SilentlyContinue) {
        Get-SysVanguardDataDir
    } else {
        $d = Join-Path $env:ProgramData "SondeoPC"
        New-Item -Path $d -ItemType Directory -Force -ErrorAction SilentlyContinue | Out-Null
        $d
    }
    $historyPath = Join-Path $dir "historial.json"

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

    $etiquetaFinal = if ($data.Contains('Etiqueta') -and $data.Etiqueta) { [string]$data.Etiqueta } else { $etiqueta }

    $entry = [ordered]@{
        Fecha              = (Get-Date).ToString('s')
        Equipo             = $env:COMPUTERNAME
        VersionScript      = $scriptVersion
        Etiqueta           = $etiquetaFinal
        AmenazasDefender   = if ($data.Contains('Defender') -and $null -ne $data.Defender.Threats) { @($data.Defender.Threats).Count } else { $null }
        UptimeDias         = if ($data.Contains('SystemState') -and $null -ne $data.SystemState) { $data.SystemState.UptimeDias } else { $null }
        DesgasteBateria    = if ($data.Contains('Hardware') -and $null -ne $data.Hardware) { $data.Hardware.WearPct } else { $null }
        ItemsSospechosos   = if ($data.Contains('Persistence') -and $null -ne $data.Persistence) { @($data.Persistence | Where-Object Sospechoso).Count } else { $null }
        EventosCriticos    = if ($data.Contains('CriticalEvents') -and $null -ne $data.CriticalEvents) { @($data.CriticalEvents).Count } else { $null }
        HostsRedirecciones = if ($data.Contains('NetworkAudit') -and $null -ne $data.NetworkAudit) { $data.NetworkAudit.HostsCustomCount } else { $null }
        EspacioLibreC_GB   = $espacioLibreSysGB
        TempCpu            = $tempActual
        CpuReposoPromedio  = if ($data.Contains('Benchmark') -and $null -ne $data.Benchmark) { $data.Benchmark.CpuPromedio } else { $null }
        CpuReposoMaximo    = if ($data.Contains('Benchmark') -and $null -ne $data.Benchmark) { $data.Benchmark.CpuMaximo } else { $null }
        RamUsoGB           = if ($data.Contains('Benchmark') -and $null -ne $data.Benchmark) { $data.Benchmark.RamUsoPromedioGB } else { $null }
        RamUsoPctPromedio  = if ($data.Contains('Benchmark') -and $null -ne $data.Benchmark) { $data.Benchmark.RamPctUsoPromedio } else { $null }
        ProcesosPromedio   = if ($data.Contains('Benchmark') -and $null -ne $data.Benchmark) { $data.Benchmark.ProcesosPromedio } else { $null }
    }

    $history = @(Get-HistoryEntries $historyPath)
    $history += [PSCustomObject]$entry
    $history = @(Limit-HistoryEntries -Entries $history -MaxEntries 200)

    try {
        ($history | ConvertTo-Json -Depth 4) | Out-File -FilePath $historyPath -Encoding UTF8 -ErrorAction Stop
    } catch {
        $fallbackDir = Join-Path $env:TEMP "SondeoPC"
        New-Item -Path $fallbackDir -ItemType Directory -Force -ErrorAction SilentlyContinue | Out-Null
        $historyPath = Join-Path $fallbackDir "historial.json"
        $history = @(Get-HistoryEntries $historyPath)
        $history += [PSCustomObject]$entry
        $history = @(Limit-HistoryEntries -Entries $history -MaxEntries 200)
        ($history | ConvertTo-Json -Depth 4) | Out-File -FilePath $historyPath -Encoding UTF8
    }

    Write-Host "Historial actualizado [$etiquetaFinal]: $historyPath ($($history.Count) corridas registradas)"
    return $historyPath
}

function Get-ComparisonData($history) {
    if (-not $history -or $history.Count -lt 2) { return @() }

    $actual = $history[-1]
    $anteriores = @($history[0..($history.Count - 2)])
    $esSalida = ($actual.PSObject.Properties['Etiqueta'] -and $actual.Etiqueta -like 'Salida*')

    $metricasDef = @(
        @{ Prop = 'CpuReposoPromedio';  Nombre = 'CPU en reposo (promedio)';      Unidad = '%';      MenorEsMejor = $true }
        @{ Prop = 'CpuReposoMaximo';    Nombre = 'CPU en reposo (pico max)';      Unidad = '%';      MenorEsMejor = $true }
        @{ Prop = 'RamUsoGB';           Nombre = 'Memoria RAM en uso';            Unidad = ' GB';    MenorEsMejor = $true }
        @{ Prop = 'RamUsoPctPromedio';  Nombre = 'Ocupacion de RAM';              Unidad = '%';      MenorEsMejor = $true }
        @{ Prop = 'ProcesosPromedio';   Nombre = 'Procesos en 2do plano';         Unidad = '';       MenorEsMejor = $true }
        @{ Prop = 'TempCpu';            Nombre = 'Temperatura CPU';               Unidad = ' C';     MenorEsMejor = $true }
        @{ Prop = 'EspacioLibreC_GB';   Nombre = 'Espacio libre en disco';        Unidad = ' GB';    MenorEsMejor = $false }
        @{ Prop = 'ItemsSospechosos';   Nombre = 'Arranque con alerta/sin firma'; Unidad = ' items'; MenorEsMejor = $true }
        @{ Prop = 'HostsRedirecciones'; Nombre = 'Redirecciones en hosts';        Unidad = '';       MenorEsMejor = $true }
        @{ Prop = 'AmenazasDefender';   Nombre = 'Amenazas en Defender';          Unidad = '';       MenorEsMejor = $true }
        @{ Prop = 'EventosCriticos';    Nombre = 'Causas de error critico';       Unidad = '';       MenorEsMejor = $true }
    )

    $comparaciones = @()
    foreach ($m in $metricasDef) {
        $propName = $m.Prop
        $valActual = if ($actual.PSObject.Properties[$propName]) { $actual.$propName } else { $null }
        if ($null -eq $valActual) { continue }

        $candidatos = @($anteriores | Where-Object { $_.PSObject.Properties[$propName] -and $null -ne $_.$propName })
        if ($candidatos.Count -eq 0) { continue }

        $candidatosEntrada = @($candidatos | Where-Object { $_.PSObject.Properties['Etiqueta'] -and $_.Etiqueta -like 'Entrada*' })
        $inicial = if ($candidatosEntrada.Count -gt 0) { $candidatosEntrada[-1] } else { $candidatos[0] }
        $previo  = if ($esSalida -and $candidatosEntrada.Count -gt 0) { $candidatosEntrada[-1] } else { $candidatos[-1] }

        $valAntes = 0.0
        $valAhora = 0.0
        if (-not [double]::TryParse([string]$previo.$propName, [System.Globalization.NumberStyles]::Any, [System.Globalization.CultureInfo]::InvariantCulture, [ref]$valAntes)) {
            try { $valAntes = [double]$previo.$propName } catch { continue }
        }
        if (-not [double]::TryParse([string]$valActual, [System.Globalization.NumberStyles]::Any, [System.Globalization.CultureInfo]::InvariantCulture, [ref]$valAhora)) {
            try { $valAhora = [double]$valActual } catch { continue }
        }
        $delta = [math]::Round($valAhora - $valAntes, 2)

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
        $etqAntes = if ($previo.PSObject.Properties['Etiqueta'] -and $previo.Etiqueta) { $previo.Etiqueta } else { "Previa" }

        $comparaciones += [PSCustomObject]@{
            Metrica     = $m.Nombre
            Prop        = $propName
            Antes       = "$valAntes$($m.Unidad)"
            FechaAntes  = "$etqAntes - $fechaAntesCorta"
            Ahora       = "$valAhora$($m.Unidad)"
            ValAntesNum = $valAntes
            ValAhoraNum = $valAhora
            DeltaNum    = $delta
            Diferencia  = $deltaTexto
            Estado      = $estado
            Inicial     = "$($inicial.$propName)$($m.Unidad)"
        }
    }

    return $comparaciones
}

function Show-ConsoleComparison($historyPath) {
    $history = @(Get-HistoryEntries $historyPath)
    $comp = @(Get-ComparisonData $history)
    if ($comp.Count -eq 0) {
        if ($history.Count -eq 1) {
            Write-Host "  [i] Primera medicion registrada en historial (servira como base 'Antes' para futuras comparativas)." -ForegroundColor DarkGray
        }
        return
    }

    Write-Host "  --- Comparativa Estadistica (Antes -> Ahora) ---" -ForegroundColor Cyan
    foreach ($c in $comp) {
        $color = switch ($c.Estado) {
            'ok'      { 'Green' }
            'warn'    { 'Yellow' }
            default   { 'DarkGray' }
        }
        Write-Host ("  {0,-30}: {1} -> {2} ({3})" -f $c.Metrica, $c.Antes, $c.Ahora, $c.Diferencia) -ForegroundColor $color
    }
}

function New-HtmlReport($data, $historyPath, $scriptVersion, [switch]$NoOpen) {
    Write-Host "`n=== Generando reporte HTML ===" -ForegroundColor Cyan
    $desktopPath = [Environment]::GetFolderPath('Desktop')
    if (-not $desktopPath -or -not (Test-Path -LiteralPath $desktopPath)) {
        $desktopPath = Join-Path $env:USERPROFILE 'Desktop'
        if (-not (Test-Path -LiteralPath $desktopPath)) {
            New-Item -Path $desktopPath -ItemType Directory -Force | Out-Null
        }
    }
    $etiquetaReporte = if ($data.Contains('Etiqueta') -and $data.Etiqueta) { [string]$data.Etiqueta } else { "General" }
    $slugEtiqueta = ($etiquetaReporte -replace '[^a-zA-Z0-9]', '').ToLower()
    if (-not $slugEtiqueta) { $slugEtiqueta = "sondeo" }
    $safeVerFile = ($scriptVersion -replace '[^0-9a-zA-Z\.\-]', '')
    $outPath = Join-Path $desktopPath "sysvanguard-$slugEtiqueta-v$safeVerFile-$(Get-Date -Format 'yyyyMMdd-HHmmss').html"

    # ---------- Resumen ejecutivo ----------
    $resumen = @()

    if ($data.Contains('Defender') -and $null -ne $data.Defender) {
        $threatsCount = if ($null -ne $data.Defender.Threats) { @($data.Defender.Threats).Count } else { 0 }
        $resumen += Get-Semaforo ($threatsCount -eq 0) "Defender: Sin amenazas activas" "" "Defender: $threatsCount amenaza(s) activa(s)" $false
    }
    if ($data.Contains('Antivirus') -and $null -ne $data.Antivirus) {
        $avActivos = @($data.Antivirus | Where-Object { $_.EstadoProteccion -eq 'Activo' })
        $avDesact  = @($data.Antivirus | Where-Object { $_.Firmas -eq 'Desactualizadas' })
        $resumen += Get-Semaforo ($avActivos.Count -gt 0 -and $avDesact.Count -eq 0) "Antivirus activo y con firmas al dia" "Antivirus con firmas desactualizadas" "Ningun antivirus reporta proteccion activa" ($avActivos.Count -gt 0)
    }
    if ($data.Contains('Persistence') -and $null -ne $data.Persistence) {
        $sospechosos = @($data.Persistence | Where-Object Sospechoso)
        $resumen += Get-Semaforo ($sospechosos.Count -eq 0) "Arranque limpio (todos firmados y sin argumentos sospechosos)" "Arranque: $($sospechosos.Count) item(s) con alerta o sin firma" "Arranque: $($sospechosos.Count) items con alerta o sin firma" ($sospechosos.Count -gt 0 -and $sospechosos.Count -le 3)
    }
    if ($data.Contains('NetworkAudit') -and $null -ne $data.NetworkAudit) {
        $net = $data.NetworkAudit
        $resumen += Get-Semaforo (-not $net.AlertaRed) "Red limpia (sin Proxy forzado ni redirecciones en hosts)" "Atencion en Red: Proxy=$($net.ProxyActivo), Redirecciones hosts=$($net.HostsCustomCount)" "Alerta de Red" $true
    }
    if ($data.Contains('Hardware') -and $null -ne $data.Hardware) {
        $discosMalos = @($data.Hardware.Disks | Where-Object { $_.HealthStatus -ne 'Healthy' -or $_.AlertaSMART })
        $resumen += Get-Semaforo ($discosMalos.Count -eq 0) "Discos y contadores SMART saludables" "$($discosMalos.Count) disco(s) con alerta SMART" "$($discosMalos.Count) disco(s) con problemas de salud/SMART" $false
        if ($null -ne $data.Hardware.WearPct) {
            $resumen += Get-Semaforo ($data.Hardware.WearPct -lt 20) "Bateria OK (desgaste $($data.Hardware.WearPct)%)" "Bateria con desgaste ($($data.Hardware.WearPct)%)" "Bateria muy desgastada ($($data.Hardware.WearPct)%)" ($data.Hardware.WearPct -lt 40)
        }
        if ($null -ne $data.Hardware.TempCPU) {
            $t = $data.Hardware.TempCPU
            $resumen += Get-Semaforo ($t -lt 75) "CPU: $t C (normal)" "CPU: temperatura alta ($t C)" "CPU: temperatura critica ($t C)" ($t -lt 90)
        }
        if ($data.Hardware.LogicalDisks) {
            $discosLlenos = @($data.Hardware.LogicalDisks | Where-Object { $null -ne $_.PctLibre -and $_.PctLibre -lt 10 })
            if ($discosLlenos.Count -gt 0) {
                $resumen += @{ Clase = 'warn'; Texto = "$($discosLlenos.Count) unidad(es) con menos del 10% de espacio libre" }
            } else {
                $resumen += @{ Clase = 'ok'; Texto = "Espacio en unidades logicas: OK" }
            }
        }
    }
    if ($data.Contains('CriticalEvents') -and $null -ne $data.CriticalEvents) {
        $eventosCount = @($data.CriticalEvents).Count
        $resumen += Get-Semaforo ($eventosCount -eq 0) "Sin errores criticos en los ultimos 7 dias" "$eventosCount causas distintas de error critico" "$eventosCount causas distintas de error critico" ($eventosCount -le 5)
    }
    if ($data.Contains('SystemState') -and $null -ne $data.SystemState) {
        $resumen += Get-Semaforo ($data.SystemState.Activacion -eq 'Activado') "Windows activado" "Activacion desconocida" "Windows no activado" ($data.SystemState.Activacion -eq 'Desconocido')
    }
    if ($data.Contains('Benchmark') -and $null -ne $data.Benchmark) {
        $bm = $data.Benchmark
        $resumen += Get-Semaforo ($bm.CpuPromedio -lt 10) "Uso CPU reposo optimo ($($bm.CpuPromedio)%)" "Uso CPU reposo moderado ($($bm.CpuPromedio)%)" "Uso CPU reposo elevado ($($bm.CpuPromedio)%)" ($bm.CpuPromedio -lt 25)
        $resumen += Get-Semaforo ($bm.RamPctUsoPromedio -lt 75) "Memoria RAM saludable ($($bm.RamPctUsoPromedio)% en uso)" "Memoria RAM ajustada ($($bm.RamPctUsoPromedio)% en uso)" "Memoria RAM saturada ($($bm.RamPctUsoPromedio)% en uso)" ($bm.RamPctUsoPromedio -lt 90)
    }

    $resumenHtml = ($resumen | ForEach-Object { "<li class='$(Encode-HtmlText $_.Clase)'>$(Encode-HtmlText $_.Texto)</li>" }) -join "`n"

    # ---------- Secciones dinamicas (con codificacion anti-XSS) ----------
    $secciones = ""
    if ($data.Contains('RestorePoint') -and $null -ne $data.RestorePoint) {
        $secciones += "<h2>Punto de restauracion</h2>`n<p>Estado: <strong>$(Encode-HtmlText $data.RestorePoint.Status)</strong></p>`n"
    }

    $history = @(Get-HistoryEntries $historyPath)
    $comparaciones = @(Get-ComparisonData $history)

    if ($comparaciones.Count -gt 0) {
        $filasComp = foreach ($c in $comparaciones) {
            $badgeClass = switch ($c.Estado) {
                'ok'    { 'badge-ok' }
                'warn'  { 'badge-warn' }
                default { 'badge-neutral' }
            }
            "<tr><td><strong>$(Encode-HtmlText $c.Metrica)</strong></td><td>$(Encode-HtmlText $c.Inicial)</td><td>$(Encode-HtmlText $c.Antes) <span class='muted'>($(Encode-HtmlText $c.FechaAntes))</span></td><td><strong>$(Encode-HtmlText $c.Ahora)</strong></td><td><span class='$badgeClass'>$(Encode-HtmlText $c.Diferencia)</span></td></tr>"
        }

        $barrasHtml = ""
        $compCpu = $comparaciones | Where-Object { $_.Prop -eq 'CpuReposoPromedio' } | Select-Object -First 1
        $compRam = $comparaciones | Where-Object { $_.Prop -eq 'RamUsoPctPromedio' } | Select-Object -First 1

        if ($compCpu -or $compRam) {
            $barrasHtml += "<div class='chart-grid'>`n"
            if ($compCpu) {
                $wAntes = ([math]::Min(100, [math]::Max(2, $compCpu.ValAntesNum))).ToString([System.Globalization.CultureInfo]::InvariantCulture)
                $wAhora = ([math]::Min(100, [math]::Max(2, $compCpu.ValAhoraNum))).ToString([System.Globalization.CultureInfo]::InvariantCulture)
                $barrasHtml += @"
<div class='chart-card'>
  <h4>CPU en Reposo (%) - Antes vs. Ahora</h4>
  <div class='bar-row'><span class='bar-label'>Antes ($(Encode-HtmlText $compCpu.Antes))</span><div class='bar-track'><div class='bar-fill bar-before' style='width:$($wAntes)%'></div></div></div>
  <div class='bar-row'><span class='bar-label'>Ahora ($(Encode-HtmlText $compCpu.Ahora))</span><div class='bar-track'><div class='bar-fill bar-after' style='width:$($wAhora)%'></div></div></div>
</div>
"@
            }
            if ($compRam) {
                $wAntesR = ([math]::Min(100, [math]::Max(2, $compRam.ValAntesNum))).ToString([System.Globalization.CultureInfo]::InvariantCulture)
                $wAhoraR = ([math]::Min(100, [math]::Max(2, $compRam.ValAhoraNum))).ToString([System.Globalization.CultureInfo]::InvariantCulture)
                $barrasHtml += @"
<div class='chart-card'>
  <h4>Ocupacion de RAM (%) - Antes vs. Ahora</h4>
  <div class='bar-row'><span class='bar-label'>Antes ($(Encode-HtmlText $compRam.Antes))</span><div class='bar-track'><div class='bar-fill bar-before' style='width:$($wAntesR)%'></div></div></div>
  <div class='bar-row'><span class='bar-label'>Ahora ($(Encode-HtmlText $compRam.Ahora))</span><div class='bar-track'><div class='bar-fill bar-after' style='width:$($wAhoraR)%'></div></div></div>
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
  <tr><th>Metrica</th><th>Linea Base (Entrada / 1ra)</th><th>Medicion de Referencia (Antes)</th><th>Medicion Actual (Ahora)</th><th>Diferencia / Resultado</th></tr>
  $($filasComp -join "`n  ")
</table>
"@
    }

    if ($data.Contains('Benchmark') -and $null -ne $data.Benchmark) {
        $bm = $data.Benchmark
        $tempBmHtml = if ($null -ne $bm.TemperaturaPromedio) { " | Temp CPU promedio: <strong>$(Encode-HtmlText $bm.TemperaturaPromedio) C</strong> (Max: $(Encode-HtmlText $bm.TemperaturaMaxima) C)" } else { "" }
        $topProcsHtml = if ($bm.TopProcesos -and $bm.TopProcesos.Count -gt 0) {
            "<h3>Procesos con mayor actividad en segundo plano durante el reposo</h3>`n<div id='tabla-benchmark'>`n$($bm.TopProcesos | ConvertTo-Html -Fragment)`n</div>`n"
        } else { "" }

        $secciones += @"
<h2>Medicion de rendimiento en reposo (Stand-by Baseline)</h2>
<p>Duracion del muestreo: <strong>$(Encode-HtmlText $bm.DuracionSegundos) segundos</strong> ($(Encode-HtmlText $bm.MuestrasTomadas) muestras registradas)</p>
<p>CPU en reposo: Promedio <strong>$(Encode-HtmlText $bm.CpuPromedio)%</strong> (Pico maximo: $(Encode-HtmlText $bm.CpuMaximo)%)$tempBmHtml</p>
<p>Memoria RAM: Promedio en uso <strong>$(Encode-HtmlText $bm.RamUsoPromedioGB) GB</strong> de $(Encode-HtmlText $bm.RamTotalGB) GB (<strong>$(Encode-HtmlText $bm.RamPctUsoPromedio)%</strong>) | Libre: $(Encode-HtmlText $bm.RamLibrePromedioGB) GB</p>
<p>Procesos activos promedio: <strong>$(Encode-HtmlText $bm.ProcesosPromedio)</strong></p>
$topProcsHtml
"@
    }

    if ($data.Contains('Hardware') -and $null -ne $data.Hardware) {
        $tempHtml = if ($null -ne $data.Hardware.TempCPU) { "<p>Temperatura CPU (zona termica max): <strong>$(Encode-HtmlText $data.Hardware.TempCPU) C</strong></p>`n" } else { "<p>Temperatura CPU: no disponible via WMI en este equipo (limitacion del driver).</p>`n" }
        $secciones += "<h2>Hardware y Contadores SMART</h2>`n<h3>Discos fisicos y fiabilidad SMART</h3>`n$($data.Hardware.Disks | ConvertTo-Html -Fragment)`n<h3>Espacio en unidades logicas</h3>`n$($data.Hardware.LogicalDisks | ConvertTo-Html -Fragment)`n$tempHtml<p>Estado de bateria: $(Encode-HtmlText $data.Hardware.BatteryStatus)</p>`n"
    }
    if ($data.Contains('NetworkAudit') -and $null -ne $data.NetworkAudit) {
        $net = $data.NetworkAudit
        $hostsHtml = if ($net.HostsCustomCount -gt 0) {
            "<input type='text' class='filtro' placeholder='Filtrar redirecciones en hosts...' onkeyup=`"filtrarTabla(this,'tabla-hosts')`">`n<div id='tabla-hosts' style='max-height:260px; overflow-y:auto; border:1px solid #333; margin-top:4px;'>`n$($net.HostsEntries | ConvertTo-Html -Fragment)`n</div>"
        } else {
            "<p class='badge-ok'>Archivo hosts limpio (sin redirecciones personalizadas).</p>"
        }
        $nicsHtml = if ($net.Adaptadores -and $net.Adaptadores.Count -gt 0) {
            $net.Adaptadores | ConvertTo-Html -Fragment
        } else {
            "<p>No se detectaron adaptadores con IPv4 activa.</p>"
        }
        $safeProxy = Encode-HtmlText $net.ProxyDetalle
        $proxyBadge = if ($net.ProxyActivo) { "<span class='badge-warn'>$safeProxy</span>" } else { "<span class='badge-ok'>$safeProxy</span>" }
        $secciones += "<h2>Red, DNS, Proxy y archivo hosts</h2>`n<p>Proxy del sistema: $proxyBadge</p>`n<h3>Redirecciones en archivo hosts ($(Encode-HtmlText $net.HostsCustomCount))</h3>`n$hostsHtml`n<h3>Adaptadores de red y servidores DNS</h3>`n$nicsHtml`n"
    }
    if ($data.Contains('Persistence') -and $null -ne $data.Persistence) {
        $secciones += "<h2>Arranque / persistencia</h2>`n<input type='text' class='filtro' placeholder='Filtrar arranque...' onkeyup=`"filtrarTabla(this,'tabla-startup')`">`n<div id='tabla-startup'>`n$($data.Persistence | ConvertTo-Html -Fragment)`n</div>`n"
    }
    if ($data.Contains('Antivirus') -and $null -ne $data.Antivirus) {
        $secciones += "<h2>Antivirus instalado (SecurityCenter2 decodificado)</h2>`n$($data.Antivirus | ConvertTo-Html -Fragment)`n"
    }
    if ($data.Contains('Programs') -and $null -ne $data.Programs) {
        $secciones += "<h2>Programas instalados ($(@($data.Programs).Count))</h2>`n<input type='text' class='filtro' placeholder='Filtrar programas...' onkeyup=`"filtrarTabla(this,'tabla-programas')`">`n<div id='tabla-programas'>`n$($data.Programs | ConvertTo-Html -Fragment)`n</div>`n"
    }
    if ($data.Contains('CriticalEvents') -and $null -ne $data.CriticalEvents) {
        $evHtml = if (@($data.CriticalEvents).Count -gt 0) {
            "<input type='text' class='filtro' placeholder='Filtrar errores...' onkeyup=`"filtrarTabla(this,'tabla-eventos')`">`n<div id='tabla-eventos'>`n$($data.CriticalEvents | ConvertTo-Html -Fragment)`n</div>"
        } else {
            "<p class='badge-ok'>No se registraron eventos criticos en los ultimos 7 dias.</p>"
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
            "<p class='badge-ok'>Sin amenazas activas detectadas.</p>"
        }
        $sigUpdated = if ($data.Defender.Status -and $data.Defender.Status.AntivirusSignatureLastUpdated) { Encode-HtmlText $data.Defender.Status.AntivirusSignatureLastUpdated } else { "N/D" }
        $secciones += "<h2>Windows Defender</h2>`n<p>Firmas actualizadas: $sigUpdated</p>`n<p>Resultado del scan: $(Encode-HtmlText $data.Defender.Resultado)</p>`n<p>Amenazas activas: $($threatsList.Count)</p>`n$threatsHtml`n"
    }

    if ($history.Count -gt 0) {
        $ultimasCorridas = @($history | Select-Object -Last 10 | ForEach-Object {
            $fFmt = $_.Fecha
            try { $fFmt = ([datetime]$_.Fecha).ToString('dd/MM/yyyy HH:mm:ss') } catch {}
            $etq = if ($_.PSObject.Properties['Etiqueta'] -and $_.Etiqueta) { $_.Etiqueta } else { "General" }
            [PSCustomObject]@{
                Fecha       = $fFmt
                Etapa       = $etq
                Version     = $_.VersionScript
                CPU_Reposo  = if ($null -ne $_.CpuReposoPromedio) { "$($_.CpuReposoPromedio)%" } else { "-" }
                RAM_Uso     = if ($null -ne $_.RamUsoGB) { "$($_.RamUsoGB) GB ($($_.RamUsoPctPromedio)%)" } elseif ($null -ne $_.RamUsoPctPromedio) { "$($_.RamUsoPctPromedio)%" } else { "-" }
                Procesos    = if ($null -ne $_.ProcesosPromedio) { $_.ProcesosPromedio } else { "-" }
                Disco_Libre = if ($null -ne $_.EspacioLibreC_GB) { "$($_.EspacioLibreC_GB) GB" } else { "-" }
                Sin_Firma   = if ($null -ne $_.ItemsSospechosos) { $_.ItemsSospechosos } else { "-" }
                Amenazas    = if ($null -ne $_.AmenazasDefender) { $_.AmenazasDefender } else { "-" }
            }
        })
        $secciones += "<h2>Historial de corridas en este equipo (ultimas $($ultimasCorridas.Count))</h2>`n$($ultimasCorridas | ConvertTo-Html -Fragment)`n"
    }

    $safeEtiqueta = Encode-HtmlText $etiquetaReporte
    $safeMachine  = Encode-HtmlText $env:COMPUTERNAME
    $safeVersion  = Encode-HtmlText $scriptVersion
    $safeHistPath = Encode-HtmlText $historyPath

    $html = @"
<!DOCTYPE html>
<html lang="es">
<head>
<meta charset="UTF-8">
<title>SysVanguard [$safeEtiqueta] - $(Get-Date -Format 'dd/MM/yyyy HH:mm')</title>
<style>
  body { font-family: 'Segoe UI', sans-serif; background:#1e1e1e; color:#e0e0e0; padding:2rem; }
  h1 { color:#4fc3f7; margin-bottom:0.3rem; }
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
  .badge-stage { background:#0d47a1; color:#e3f2fd; padding:3px 10px; border-radius:4px; font-size:0.9rem; font-weight:600; display:inline-block; margin-left:8px; }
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
<h1>Reporte de Auditoria y Rendimiento - SysVanguard <span class="badge-stage">$safeEtiqueta</span></h1>
<p>Generado: $(Get-Date -Format 'dd/MM/yyyy HH:mm:ss') | Equipo: <strong>$safeMachine</strong> | Version: v$safeVersion</p>

<h2>Resumen ejecutivo</h2>
<ul class="resumen">
$resumenHtml
</ul>

$secciones

<footer>SysVanguard v$safeVersion - Historial: $safeHistPath</footer>

<script>
function filtrarTabla(input, containerId) {
    var filtro = input.value.toLowerCase();
    var cont = document.getElementById(containerId);
    if (!cont) return;
    var filas = cont.getElementsByTagName('tr');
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
    if (-not $NoOpen) {
        Start-Process $outPath
    }
    return $outPath
}

Export-ModuleMember -Function Get-Semaforo, Get-DefaultHistoryPath, Get-HistoryEntries, Get-ComparisonData, Show-ConsoleComparison, Save-History, New-HtmlReport
