<#
    Report.psm1
    Historial local por equipo + comparativa estadistica (Antes vs. Despues) + reporte HTML imprimible a PDF.
    Soporta:
      - Etiquetado por etapa de trabajo (Entrada/Antes, Salida/Despues, Rapido, Benchmark, Personalizado).
      - Comparativa de Tiempo de Arranque, CPU, RAM, Procesos, Espacio libre, Drivers con error, Persistencia y Red.
      - Branding configurable desde 'config/branding.psd1' y hoja de estilos '@media print' para PDF/impresion.
      - Sanitizacion anti-XSS en todas las interpolaciones HTML.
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

function Get-ReportBranding {
    $defaults = @{
        NombreServicio  = 'SysVanguard report'
        Subtitulo       = 'Informe de diagnostico de hardware, seguridad, inicio y rendimiento'
        Contacto        = ''
        NotaPie         = 'Informe generado por SysVanguard. Para exportar a PDF presione Ctrl + P en su navegador.'
        Tema            = 'Estandar'
        TemaGui         = 'Sistema'
        CarpetaReportes = ''
    }
    $candidatos = @(
        (Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) "config\branding.psd1"),
        (Join-Path $PSScriptRoot "..\..\config\branding.psd1")
    )
    foreach ($c in $candidatos) {
        if ($c -and (Test-Path -LiteralPath $c)) {
            try {
                $loaded = Import-PowerShellDataFile -LiteralPath $c -ErrorAction Stop
                foreach ($k in @('NombreServicio', 'Subtitulo', 'Contacto', 'NotaPie', 'Tema', 'TemaGui', 'CarpetaReportes')) {
                    if ($loaded.ContainsKey($k) -and $null -ne $loaded[$k]) {
                        $defaults[$k] = [string]$loaded[$k]
                    }
                }
                break
            } catch {}
        }
    }
    $defaults.Tema = 'Estandar'
    if ($defaults.TemaGui -match '^(?i)oscuro$') {
        $defaults.TemaGui = 'Oscuro'
    } elseif ($defaults.TemaGui -match '^(?i)claro$') {
        $defaults.TemaGui = 'Claro'
    } elseif ($defaults.TemaGui -match '^(?i)ghost$') {
        $defaults.TemaGui = 'Ghost'
    } else {
        $defaults.TemaGui = 'Sistema'
    }
    return $defaults
}

function Get-Semaforo($ok, $textoOk, $textoWarn, $textoFail, $isWarn, $modulo = "") {
    if ($ok) { return @{ Clase = 'ok'; Texto = $textoOk; Modulo = $modulo } }
    elseif ($isWarn) { return @{ Clase = 'warn'; Texto = $textoWarn; Modulo = $modulo } }
    else { return @{ Clase = 'fail'; Texto = $textoFail; Modulo = $modulo } }
}

function Resolve-DismIntegrityStatus {
    param([AllowNull()]$IntegridadImagen)
    $txt = if ($null -eq $IntegridadImagen) { '' } else { [string]$IntegridadImagen }
    if (-not $txt.Trim()) { return 'ok' }
    if ($txt -match '(?i)(irreparable|no\s+reparable|error\s+cr[ií]tico|fallo\s+cr[ií]tico)') {
        return 'fail'
    }
    if ($txt -match '(?i)(reparable|advertencia\s+dism)') {
        return 'warn'
    }
    if ($txt -match '(?i)^(saludable|sin\s+indicadores|sin\s+corrupci|ok\b)' -or $txt -match '(?i)no\s+component\s+store\s+corruption') {
        return 'ok'
    }
    if ($txt -match '(?i)(corrup|alerta|error|cr[ií]tico|dañad|danad)') {
        return 'fail'
    }
    return 'ok'
}

function Format-DefenderSeverity {
    param([AllowNull()]$SeverityId)
    if ($null -eq $SeverityId -or [string]$SeverityId -eq '') { return 'Desconocida' }
    $sInt = 0
    if ([int]::TryParse([string]$SeverityId, [ref]$sInt)) {
        switch ($sInt) {
            0 { return "Desconocida (0)" }
            1 { return "Baja (1)" }
            2 { return "Moderada (2)" }
            4 { return "Alta (4)" }
            5 { return "Severa (5)" }
            default { return "Nivel ($sInt)" }
        }
    }
    return [string]$SeverityId
}

function Format-DefenderThreatStatus {
    param([AllowNull()]$StatusId)
    if ($null -eq $StatusId -or [string]$StatusId -eq '') { return 'Desconocido' }
    $stInt = 0
    if ([int]::TryParse([string]$StatusId, [ref]$stInt)) {
        switch ($stInt) {
            0   { return "Desconocido (0)" }
            1   { return "Activa / Detectada (1)" }
            2   { return "Limpiada (2)" }
            3   { return "En cuarentena (3)" }
            4   { return "Eliminada (4)" }
            5   { return "Permitida (5)" }
            6   { return "Bloqueada (6)" }
            102 { return "Fallo cuarentena (102)" }
            103 { return "Fallo eliminacion (103)" }
            104 { return "Fallo limpieza (104)" }
            105 { return "Fallo bloqueo (105)" }
            106 { return "Abandonada (106)" }
            107 { return "Bloqueo parcial (107)" }
            default { return "Estado ($stInt)" }
        }
    }
    return [string]$StatusId
}

function ConvertTo-ReportTable {
    param(
        [AllowNull()]$InputObject,
        [scriptblock]$RowClassSelector = $null
    )
    if ($null -eq $InputObject) { return '' }
    $items = @($InputObject)
    if ($items.Count -eq 0) { return '' }

    if ($null -ne $RowClassSelector) {
        $props = @($items[0].PSObject.Properties | ForEach-Object { $_.Name })
        if ($props.Count -gt 0) {
            $sb = New-Object System.Text.StringBuilder
            [void]$sb.AppendLine('<table class="dt">')
            $thCells = ($props | ForEach-Object { "<th>$(Encode-HtmlText $_)</th>" }) -join ''
            [void]$sb.AppendLine("  <tr>$thCells</tr>")
            foreach ($row in $items) {
                $rawCls = [string](& $RowClassSelector $row)
                $safeCls = ($rawCls -replace '[^a-zA-Z0-9_\-\s]', '').Trim()
                $trOpen = if ($safeCls) { "<tr class=`"$safeCls`">" } else { '<tr>' }
                $tdCells = ($props | ForEach-Object {
                    $cellVal = if ($row.PSObject.Properties[$_]) { $row.$_ } else { '' }
                    "<td>$(Encode-HtmlText $cellVal)</td>"
                }) -join ''
                [void]$sb.AppendLine("  $trOpen$tdCells</tr>")
            }
            [void]$sb.Append('</table>')
            return "<div class='table-wrap' tabindex='0' role='region' aria-label='Tabla de datos'>`n$($sb.ToString())`n</div>"
        }
    }

    $frag = ($InputObject | ConvertTo-Html -Fragment) -join "`n"
    $tbl = ($frag -replace '<table(?:\s[^>]*)?>', '<table class="dt">')
    return "<div class='table-wrap' tabindex='0' role='region' aria-label='Tabla de datos'>`n$tbl`n</div>"
}

function Format-SegmentedBar {
    param(
        [double]$Percent,
        [int]$TotalSegments = 14,
        [string]$VariantClass = 'bar-after'
    )
    $clamped = [math]::Round([math]::Min(100.0, [math]::Max(0.0, $Percent)), 1)
    $pctInvariant = $clamped.ToString([System.Globalization.CultureInfo]::InvariantCulture)
    $safeVar = ($VariantClass -replace '[^a-zA-Z0-9_\-]', '')
    return "<span class='meter-track $safeVar' aria-hidden='true'><span class='meter-fill' style='width:$($pctInvariant)%'></span></span>"
}

function New-ReportSection {
    param(
        [Parameter(Mandatory = $true)][string]$Id,
        [Parameter(Mandatory = $true)][string]$Number,
        [Parameter(Mandatory = $true)][string]$Title,
        [Parameter(Mandatory = $true)][string]$Body,
        [string]$Group = "",
        [string]$Subtitle = ""
    )
    $cleanId   = ($Id -replace '[^a-zA-Z0-9_\-]', '')
    if (-not $cleanId) { $cleanId = 'sec-item' }
    $safeTitle = Encode-HtmlText $Title
    $subHtml   = if ($Subtitle) { "`n  <p class=`"sec-sub`">$(Encode-HtmlText $Subtitle)</p>" } else { "" }
    return @"
<section id="$cleanId" class="report-sec" tabindex="-1">
  <h2>$safeTitle</h2>$subHtml
  <div class="sec-body">
$Body
  </div>
</section>
"@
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
        TiempoArranqueSeg  = if ($data.Contains('SystemState') -and $null -ne $data.SystemState -and $data.SystemState.PSObject.Properties['TiempoArranqueSeg']) { $data.SystemState.TiempoArranqueSeg } else { $null }
        AmenazasDefender   = if ($data.Contains('Defender') -and $null -ne $data.Defender.Threats) { @($data.Defender.Threats).Count } else { $null }
        UptimeDias         = if ($data.Contains('SystemState') -and $null -ne $data.SystemState) { $data.SystemState.UptimeDias } else { $null }
        DesgasteBateria    = if ($data.Contains('Hardware') -and $null -ne $data.Hardware) { $data.Hardware.WearPct } else { $null }
        DriversConError    = if ($data.Contains('Hardware') -and $null -ne $data.Hardware -and $null -ne $data.Hardware.DriverErrorCount) { $data.Hardware.DriverErrorCount } else { $null }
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
        @{ Prop = 'TiempoArranqueSeg';  Nombre = 'Tiempo de arranque Windows';   Unidad = ' s';     MenorEsMejor = $true }
        @{ Prop = 'CpuReposoPromedio';  Nombre = 'CPU en reposo (promedio)';      Unidad = '%';      MenorEsMejor = $true }
        @{ Prop = 'CpuReposoMaximo';    Nombre = 'CPU en reposo (pico max)';      Unidad = '%';      MenorEsMejor = $true }
        @{ Prop = 'RamUsoGB';           Nombre = 'Memoria RAM en uso';            Unidad = ' GB';    MenorEsMejor = $true }
        @{ Prop = 'RamUsoPctPromedio';  Nombre = 'Ocupacion de RAM';              Unidad = '%';      MenorEsMejor = $true }
        @{ Prop = 'ProcesosPromedio';   Nombre = 'Procesos en 2do plano';         Unidad = '';       MenorEsMejor = $true }
        @{ Prop = 'TempCpu';            Nombre = 'Temperatura CPU';               Unidad = ' C';     MenorEsMejor = $true }
        @{ Prop = 'EspacioLibreC_GB';   Nombre = 'Espacio libre en disco';        Unidad = ' GB';    MenorEsMejor = $false }
        @{ Prop = 'DriversConError';    Nombre = 'Drivers con error (PnP)';       Unidad = '';       MenorEsMejor = $true }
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

function New-HtmlReport($data, $historyPath, $scriptVersion, [switch]$NoOpen, [string]$Tema = "") {
    Write-Host "`n=== Generando reporte HTML ===" -ForegroundColor Cyan
    $branding = Get-ReportBranding
    $reportDir = ""
    if ($branding.CarpetaReportes -and [string]$branding.CarpetaReportes.Trim()) {
        $candDir = [string]$branding.CarpetaReportes.Trim()
        try {
            if (-not (Test-Path -LiteralPath $candDir)) {
                New-Item -Path $candDir -ItemType Directory -Force -ErrorAction Stop | Out-Null
            }
            $reportDir = $candDir
        } catch {
            $reportDir = ""
        }
    }
    if (-not $reportDir) {
        $reportDir = [Environment]::GetFolderPath('Desktop')
        if (-not $reportDir -or -not (Test-Path -LiteralPath $reportDir)) {
            $reportDir = Join-Path $env:USERPROFILE 'Desktop'
            if (-not (Test-Path -LiteralPath $reportDir)) {
                New-Item -Path $reportDir -ItemType Directory -Force | Out-Null
            }
        }
    }
    $etiquetaReporte = if ($data.Contains('Etiqueta') -and $data.Etiqueta) { [string]$data.Etiqueta } else { "General" }
    $slugEtiqueta = ($etiquetaReporte -replace '[^a-zA-Z0-9]', '').ToLower()
    if (-not $slugEtiqueta) { $slugEtiqueta = "sondeo" }
    $safeVerFile = ($scriptVersion -replace '[^0-9a-zA-Z\.\-]', '')
    $outPath = Join-Path $reportDir "sysvanguard-$slugEtiqueta-v$safeVerFile-$(Get-Date -Format 'yyyyMMdd-HHmmss').html"

    # ---------- Resumen / Veredicto por modulo ----------
    $resumen = @()

    if ($data.Contains('Defender') -and $null -ne $data.Defender) {
        $threatsCount = if ($null -ne $data.Defender.Threats) { @($data.Defender.Threats).Count } else { 0 }
        $resumen += Get-Semaforo ($threatsCount -eq 0) "Defender: Sin amenazas activas" "" "Defender: $threatsCount amenaza(s) activa(s)" $false "DEFENDER"
    }
    if ($data.Contains('Antivirus') -and $null -ne $data.Antivirus) {
        $avActivos = @($data.Antivirus | Where-Object { $_.EstadoProteccion -eq 'Activo' })
        $avDesact  = @($data.Antivirus | Where-Object { $_.Firmas -eq 'Desactualizadas' })
        $resumen += Get-Semaforo ($avActivos.Count -gt 0 -and $avDesact.Count -eq 0) "Antivirus activo y con firmas al dia" "Antivirus con firmas desactualizadas" "Ningun antivirus reporta proteccion activa" ($avActivos.Count -gt 0) "ANTIVIRUS"
    }
    if ($data.Contains('Persistence') -and $null -ne $data.Persistence) {
        $sospechosos = @($data.Persistence | Where-Object Sospechoso)
        $resumen += Get-Semaforo ($sospechosos.Count -eq 0) "Arranque limpio (todos firmados y sin argumentos sospechosos)" "Arranque: $($sospechosos.Count) item(s) con alerta o sin firma" "Arranque: $($sospechosos.Count) items con alerta o sin firma" ($sospechosos.Count -gt 0 -and $sospechosos.Count -le 3) "ARRANQUE"
    }
    if ($data.Contains('NetworkAudit') -and $null -ne $data.NetworkAudit) {
        $net = $data.NetworkAudit
        $resumen += Get-Semaforo (-not $net.AlertaRed) "Red limpia (sin Proxy forzado ni redirecciones en hosts)" "Atencion en Red: Proxy=$($net.ProxyActivo), Redirecciones hosts=$($net.HostsCustomCount)" "Alerta de Red" $true "RED Y HOSTS"
    }
    if ($data.Contains('Hardware') -and $null -ne $data.Hardware) {
        $discosMalos = @($data.Hardware.Disks | Where-Object { $_.HealthStatus -ne 'Healthy' -or $_.AlertaSMART })
        $resumen += Get-Semaforo ($discosMalos.Count -eq 0) "Discos y contadores SMART saludables" "$($discosMalos.Count) disco(s) con alerta SMART" "$($discosMalos.Count) disco(s) con problemas de salud/SMART" $false "DISCOS SMART"
        if ($null -ne $data.Hardware.DriverErrorCount) {
            $drvErr = [int]$data.Hardware.DriverErrorCount
            $resumen += Get-Semaforo ($drvErr -eq 0) "Drivers y Administrador de Dispositivos: OK (0 errores)" "Dispositivos/Drivers con error PnP: $drvErr" "Dispositivos/Drivers con error PnP: $drvErr" ($drvErr -le 2) "DRIVERS PNP"
        }
        if ($null -ne $data.Hardware.WearPct) {
            $resumen += Get-Semaforo ($data.Hardware.WearPct -lt 20) "Bateria OK (desgaste $($data.Hardware.WearPct)%)" "Bateria con desgaste ($($data.Hardware.WearPct)%)" "Bateria muy desgastada ($($data.Hardware.WearPct)%)" ($data.Hardware.WearPct -lt 40) "BATERIA"
        }
        if ($null -ne $data.Hardware.TempCPU) {
            $t = $data.Hardware.TempCPU
            $resumen += Get-Semaforo ($t -lt 75) "CPU: $t C (normal)" "CPU: temperatura alta ($t C)" "CPU: temperatura critica ($t C)" ($t -lt 90) "TEMP CPU"
        }
        if ($data.Hardware.LogicalDisks) {
            $discosLlenos = @($data.Hardware.LogicalDisks | Where-Object { $null -ne $_.PctLibre -and $_.PctLibre -lt 10 })
            if ($discosLlenos.Count -gt 0) {
                $resumen += @{ Clase = 'warn'; Texto = "$($discosLlenos.Count) unidad(es) con menos del 10% de espacio libre"; Modulo = 'ESPACIO LOGICO' }
            } else {
                $resumen += @{ Clase = 'ok'; Texto = "Espacio en unidades logicas: OK"; Modulo = 'ESPACIO LOGICO' }
            }
        }
    }
    if ($data.Contains('CriticalEvents') -and $null -ne $data.CriticalEvents) {
        $eventosCount = @($data.CriticalEvents).Count
        $resumen += Get-Semaforo ($eventosCount -eq 0) "Sin errores criticos en los ultimos 7 dias" "$eventosCount causas distintas de error critico" "$eventosCount causas distintas de error critico" ($eventosCount -le 5) "EVENTOS 7D"
    }
    if ($data.Contains('SystemState') -and $null -ne $data.SystemState) {
        $st = $data.SystemState
        $resumen += Get-Semaforo ($st.Activacion -eq 'Activado') "Windows activado" "Activacion desconocida" "Windows no activado" ($st.Activacion -eq 'Desconocido') "LICENCIA"
        if ($st.PSObject.Properties['TiempoArranqueSeg'] -and $null -ne $st.TiempoArranqueSeg) {
            $bSec = [double]$st.TiempoArranqueSeg
            $resumen += Get-Semaforo ($bSec -le 30) "Arranque de Windows rapido ($($st.TiempoArranque))" "Arranque de Windows moderado ($($st.TiempoArranque))" "Arranque de Windows lento ($($st.TiempoArranque))" ($bSec -le 60) "TIEMPO ARRANQUE"
        }
        if ($st.PSObject.Properties['BsodCount30d'] -and $null -ne $st.BsodCount30d) {
            $bsodN = [int]$st.BsodCount30d
            $resumen += Get-Semaforo ($bsodN -eq 0) "Estabilidad: 0 pantallazos azules (BSOD) en ultimos 30 dias" "" "Estabilidad: $bsodN pantallazo(s) azul(es) en ultimos 30 dias" $false "ESTABILIDAD BSOD"
        }
        if ($st.PSObject.Properties['IntegridadImagen'] -and $null -ne $st.IntegridadImagen) {
            $dismState = Resolve-DismIntegrityStatus -IntegridadImagen $st.IntegridadImagen
            $dismTexto = switch ($dismState) {
                'ok'    { "Integridad DISM: $($st.IntegridadImagen)" }
                'warn'  { "Integridad DISM (reparable): $($st.IntegridadImagen)" }
                default { "Integridad DISM critica: $($st.IntegridadImagen)" }
            }
            $resumen += @{ Clase = $dismState; Texto = $dismTexto; Modulo = 'INTEGRIDAD DISM' }
        }
        if ($st.PSObject.Properties['RebootPendingBool'] -and $st.RebootPendingBool) {
            $resumen += @{ Clase = 'warn'; Texto = "Reinicio pendiente detectado: $($st.ReinicioPendiente)"; Modulo = 'REINICIO' }
        } elseif ([string]$st.ReinicioPendiente -match '^(?i)SI\b') {
            $resumen += @{ Clase = 'warn'; Texto = "Reinicio pendiente detectado: $($st.ReinicioPendiente)"; Modulo = 'REINICIO' }
        }
        if ($st.PSObject.Properties['BitLockerSistema'] -and $st.BitLockerSistema -like 'ACTIVO*') {
            $resumen += @{ Clase = 'warn'; Texto = "BitLocker ACTIVO en unidad del sistema (resguardar clave de recuperacion)"; Modulo = 'BITLOCKER' }
        }
        if ($st.PSObject.Properties['DiasDesdeUltimoParche'] -and $null -ne $st.DiasDesdeUltimoParche) {
            $dParche = [int]$st.DiasDesdeUltimoParche
            $resumen += Get-Semaforo ($dParche -le 40) "Parches de Windows al día (último hace $dParche días)" "Revisar actualizaciones: $dParche días desde el último parche de Windows" "Equipo desactualizado: $dParche días sin parches de seguridad de Windows" ($dParche -le 75) "PARCHES WINDOWS"
        }
        if ($st.PSObject.Properties['UpdatesPausadasBool'] -and $st.UpdatesPausadasBool) {
            $resumen += @{ Clase = 'warn'; Texto = "Windows Update en pausa temporal: $($st.EstadoUpdates)"; Modulo = 'PAUSA UPDATES' }
        }
        if ($st.PSObject.Properties['DefenderSigAgeDays'] -and $null -ne $st.DefenderSigAgeDays) {
            $dDef = [int]$st.DefenderSigAgeDays
            $resumen += Get-Semaforo ($dDef -le 3) "Firmas de Windows Defender al día ($($st.FirmasDefender))" "Revisar firmas de Windows Defender ($dDef días sin actualizar)" "Firmas de Windows Defender desactualizadas ($dDef días)" ($dDef -le 7) "FIRMAS DEFENDER"
        }
    }
    if ($data.Contains('Benchmark') -and $null -ne $data.Benchmark) {
        $bm = $data.Benchmark
        $resumen += Get-Semaforo ($bm.CpuPromedio -lt 10) "Uso CPU reposo optimo ($($bm.CpuPromedio)%)" "Uso CPU reposo moderado ($($bm.CpuPromedio)%)" "Uso CPU reposo elevado ($($bm.CpuPromedio)%)" ($bm.CpuPromedio -lt 25) "REPOSO CPU"
        $resumen += Get-Semaforo ($bm.RamPctUsoPromedio -lt 75) "Memoria RAM saludable ($($bm.RamPctUsoPromedio)% en uso)" "Memoria RAM ajustada ($($bm.RamPctUsoPromedio)% en uso)" "Memoria RAM saturada ($($bm.RamPctUsoPromedio)% en uso)" ($bm.RamPctUsoPromedio -lt 90) "REPOSO RAM"
    }

    # Jerarquia por severidad: primero fail, luego warn, al final ok (preservando orden relativo)
    $resumenOrdenado = @(
        @($resumen | Where-Object { $_.Clase -eq 'fail' })
        @($resumen | Where-Object { $_.Clase -eq 'warn' })
        @($resumen | Where-Object { $_.Clase -eq 'ok' })
        @($resumen | Where-Object { $_.Clase -notin @('fail', 'warn', 'ok') })
    )

    $veredictoRows = ($resumenOrdenado | ForEach-Object {
        $tagEstado = switch ($_.Clase) {
            'ok'    { 'Correcto' }
            'warn'  { 'Aviso' }
            default { 'Alerta' }
        }
        $rowCls = switch ($_.Clase) {
            'fail'  { 'row-fail' }
            'warn'  { 'row-warn' }
            default { 'row-ok' }
        }
        $modName = if ($_.ContainsKey('Modulo') -and $_.Modulo) { $_.Modulo } else { 'GENERAL' }
        "  <tr class=`"$rowCls`"><td class='col-mod'>$(Encode-HtmlText $modName)</td><td class='col-st'>$tagEstado</td><td>$(Encode-HtmlText $_.Texto)</td></tr>"
    }) -join "`n"

    $veredictoBody = if ($resumen.Count -gt 0) {
        "<div class='table-wrap' tabindex='0' role='region' aria-label='Resumen de estado'>`n<table class='dt verdict-table'>`n  <tr><th>Módulo</th><th>Estado</th><th>Detalle</th></tr>`n$veredictoRows`n</table>`n</div>"
    } else {
        "<p class='muted'>Sin módulos de verificación ejecutados en esta corrida.</p>"
    }

    # ---------- Secciones estructuradas con New-ReportSection ----------
    $secState = [ordered]@{
        Num  = 0
        Html = New-Object System.Text.StringBuilder
    }
    $AddSection = {
        param([string]$Id, [string]$Title, [string]$Body, [string]$Group = "", [string]$Subtitle = "")
        $secState.Num++
        $numStr = ('{0:D2}' -f $secState.Num)
        [void]$secState.Html.AppendLine((New-ReportSection -Id $Id -Number $numStr -Title $Title -Body $Body -Group $Group -Subtitle $Subtitle))
    }

    & $AddSection 'sec-veredicto' 'Resumen de estado' $veredictoBody '' 'Veredicto por módulo ordenado de mayor a menor severidad'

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
        $compBoot = $comparaciones | Where-Object { $_.Prop -eq 'TiempoArranqueSeg' } | Select-Object -First 1
        $compCpu  = $comparaciones | Where-Object { $_.Prop -eq 'CpuReposoPromedio' } | Select-Object -First 1
        $compRam  = $comparaciones | Where-Object { $_.Prop -eq 'RamUsoPctPromedio' } | Select-Object -First 1

        if ($compBoot -or $compCpu -or $compRam) {
            $barrasHtml += "<div class='chart-grid'>`n"
            if ($compBoot) {
                $maxBoot = [math]::Max(1.0, [math]::Max($compBoot.ValAntesNum, $compBoot.ValAhoraNum))
                $pAntesB = ($compBoot.ValAntesNum / $maxBoot) * 100.0
                $pAhoraB = ($compBoot.ValAhoraNum / $maxBoot) * 100.0
                $barrasHtml += @"
<div class='chart-card'>
  <h4>Tiempo de Arranque (s) - Antes vs. Ahora</h4>
  <div class='bar-row'><span class='bar-label'>Antes</span>$(Format-SegmentedBar -Percent $pAntesB -VariantClass 'bar-before')<span class='bar-val'>$(Encode-HtmlText $compBoot.Antes)</span></div>
  <div class='bar-row'><span class='bar-label'>Ahora</span>$(Format-SegmentedBar -Percent $pAhoraB -VariantClass 'bar-after')<span class='bar-val'>$(Encode-HtmlText $compBoot.Ahora)</span></div>
</div>
"@
            }
            if ($compCpu) {
                $barrasHtml += @"
<div class='chart-card'>
  <h4>CPU en Reposo (%) - Antes vs. Ahora</h4>
  <div class='bar-row'><span class='bar-label'>Antes</span>$(Format-SegmentedBar -Percent $compCpu.ValAntesNum -VariantClass 'bar-before')<span class='bar-val'>$(Encode-HtmlText $compCpu.Antes)</span></div>
  <div class='bar-row'><span class='bar-label'>Ahora</span>$(Format-SegmentedBar -Percent $compCpu.ValAhoraNum -VariantClass 'bar-after')<span class='bar-val'>$(Encode-HtmlText $compCpu.Ahora)</span></div>
</div>
"@
            }
            if ($compRam) {
                $barrasHtml += @"
<div class='chart-card'>
  <h4>Ocupacion de RAM (%) - Antes vs. Ahora</h4>
  <div class='bar-row'><span class='bar-label'>Antes</span>$(Format-SegmentedBar -Percent $compRam.ValAntesNum -VariantClass 'bar-before')<span class='bar-val'>$(Encode-HtmlText $compRam.Antes)</span></div>
  <div class='bar-row'><span class='bar-label'>Ahora</span>$(Format-SegmentedBar -Percent $compRam.ValAhoraNum -VariantClass 'bar-after')<span class='bar-val'>$(Encode-HtmlText $compRam.Ahora)</span></div>
</div>
"@
            }
            $barrasHtml += "</div>`n"
        }

        $compBody = @"
<p>Comparacion automatica contra las mediciones previas registradas en este equipo (<strong>$($history.Count) corridas en historial</strong>).</p>
$barrasHtml
<table class="dt">
  <tr><th>Metrica</th><th>Linea Base (Entrada / 1ra)</th><th>Medicion de Referencia (Antes)</th><th>Medicion Actual (Ahora)</th><th>Diferencia / Resultado</th></tr>
  $($filasComp -join "`n  ")
</table>
"@
        & $AddSection 'sec-comparativa' 'Comparativa (Antes vs. Ahora)' $compBody ''
    }

    # --- DOMINIO: HARDWARE ---
    if ($data.Contains('Hardware') -and $null -ne $data.Hardware) {
        $tempHtml = if ($null -ne $data.Hardware.TempCPU) { "<p>Temperatura CPU (zona termica max): <strong>$(Encode-HtmlText $data.Hardware.TempCPU) C</strong></p>`n" } else { "<p>Temperatura CPU: no disponible via WMI en este equipo (limitacion del driver).</p>`n" }
        $driversHtml = if ($data.Hardware.ProblemDevices -and @($data.Hardware.ProblemDevices).Count -gt 0) {
            "<h3>Dispositivos y Drivers con aviso en Administrador de Dispositivos</h3>`n$(ConvertTo-ReportTable ($data.Hardware.ProblemDevices | Select-Object Dispositivo, Clase, CodigoError, Estado))`n"
        } else {
            "<h3>Dispositivos y Drivers</h3>`n<p class='badge-ok'>Correcto: todos los dispositivos PnP reportan funcionamiento normal (Código 0).</p>`n"
        }
        $hwBody = "<h3>Discos fisicos y fiabilidad SMART</h3>`n$(ConvertTo-ReportTable $data.Hardware.Disks)`n<h3>Espacio en unidades logicas</h3>`n$(ConvertTo-ReportTable $data.Hardware.LogicalDisks)`n$driversHtml$tempHtml<p>Estado de bateria: $(Encode-HtmlText $data.Hardware.BatteryStatus)</p>"
        & $AddSection 'sec-hardware' 'Hardware, SMART y Drivers' $hwBody 'HARDWARE'
    }
    if ($data.Contains('Benchmark') -and $null -ne $data.Benchmark) {
        $bm = $data.Benchmark
        $tempBmHtml = if ($null -ne $bm.TemperaturaPromedio) { " | Temp CPU promedio: <strong>$(Encode-HtmlText $bm.TemperaturaPromedio) C</strong> (Max: $(Encode-HtmlText $bm.TemperaturaMaxima) C)" } else { "" }
        $topProcsHtml = if ($bm.TopProcesos -and $bm.TopProcesos.Count -gt 0) {
            "<h3>Procesos con mayor actividad en segundo plano durante el reposo</h3>`n<div id='tabla-benchmark'>`n$(ConvertTo-ReportTable $bm.TopProcesos)`n</div>`n"
        } else { "" }

        $bmBody = @"
<p>Duracion del muestreo: <strong>$(Encode-HtmlText $bm.DuracionSegundos) segundos</strong> ($(Encode-HtmlText $bm.MuestrasTomadas) muestras registradas)</p>
<p>CPU en reposo: Promedio <strong>$(Encode-HtmlText $bm.CpuPromedio)%</strong> (Pico maximo: $(Encode-HtmlText $bm.CpuMaximo)%)$tempBmHtml</p>
<p>Memoria RAM: Promedio en uso <strong>$(Encode-HtmlText $bm.RamUsoPromedioGB) GB</strong> de $(Encode-HtmlText $bm.RamTotalGB) GB (<strong>$(Encode-HtmlText $bm.RamPctUsoPromedio)%</strong>) | Libre: $(Encode-HtmlText $bm.RamLibrePromedioGB) GB</p>
<p>Procesos activos promedio: <strong>$(Encode-HtmlText $bm.ProcesosPromedio)</strong></p>
$topProcsHtml
"@
        & $AddSection 'sec-benchmark' 'Medicion de rendimiento en reposo' $bmBody 'HARDWARE'
    }

    # --- DOMINIO: SEGURIDAD ---
    if ($data.Contains('Defender') -and $null -ne $data.Defender) {
        $threatsList = @($data.Defender.Threats)
        $threatsHtml = if ($threatsList.Count -gt 0) {
            $defRows = @(foreach ($th in $threatsList) {
                $rawSev = if ($th.PSObject.Properties['Severidad']) { $th.Severidad } else { $null }
                $rawSt  = if ($th.PSObject.Properties['EstadoID'])  { $th.EstadoID }  else { $null }
                $sevInt = 0
                [void][int]::TryParse([string]$rawSev, [ref]$sevInt)
                $stInt = 1
                if ($null -ne $rawSt -and [string]$rawSt -ne '') { [void][int]::TryParse([string]$rawSt, [ref]$stInt) }
                $thName = if ($th.PSObject.Properties['Nombre'] -and $th.Nombre) { [string]$th.Nombre } else { 'Desconocido' }
                $esPua  = ($thName -match '^(?i)PUA')
                $esAltaActiva = ($sevInt -ge 4 -and $stInt -notin @(2, 3, 4, 5, 6) -and -not $esPua)
                $rowCls = if ($esAltaActiva) { 'row-fail' } else { 'row-warn' }

                [PSCustomObject]@{
                    Proceso   = if ($th.PSObject.Properties['Proceso'])   { $th.Proceso }   else { '' }
                    Nombre    = $thName
                    Severidad = Format-DefenderSeverity -SeverityId $rawSev
                    Estado    = Format-DefenderThreatStatus -StatusId $rawSt
                    Detectado = if ($th.PSObject.Properties['Detectado']) { $th.Detectado } else { '' }
                    Usuario   = if ($th.PSObject.Properties['Usuario'])   { $th.Usuario }   else { '' }
                    _RowClass = $rowCls
                }
            })
            $sbDef = New-Object System.Text.StringBuilder
            [void]$sbDef.AppendLine('<table class="dt">')
            [void]$sbDef.AppendLine('  <tr><th>Proceso</th><th>Nombre</th><th>Severidad</th><th>Estado</th><th>Detectado</th><th>Usuario</th></tr>')
            foreach ($dr in $defRows) {
                [void]$sbDef.AppendLine("  <tr class=`"$($dr._RowClass)`"><td>$(Encode-HtmlText $dr.Proceso)</td><td>$(Encode-HtmlText $dr.Nombre)</td><td>$(Encode-HtmlText $dr.Severidad)</td><td>$(Encode-HtmlText $dr.Estado)</td><td>$(Encode-HtmlText $dr.Detectado)</td><td>$(Encode-HtmlText $dr.Usuario)</td></tr>")
            }
            [void]$sbDef.Append('</table>')
            "<div class='table-wrap' tabindex='0' role='region' aria-label='Tabla de amenazas Defender'>`n$($sbDef.ToString())`n</div>"
        } else {
            "<p class='badge-ok'>Correcto: sin amenazas activas detectadas.</p>"
        }
        $sigUpdated = if ($data.Defender.Status -and $data.Defender.Status.AntivirusSignatureLastUpdated) { Encode-HtmlText $data.Defender.Status.AntivirusSignatureLastUpdated } else { "N/D" }
        $defBody = "<p>Firmas actualizadas: $sigUpdated</p>`n<p>Resultado del scan: $(Encode-HtmlText $data.Defender.Resultado)</p>`n<p>Amenazas activas: $($threatsList.Count)</p>`n$threatsHtml"
        & $AddSection 'sec-defender' 'Windows Defender' $defBody 'SEGURIDAD'
    }
    if ($data.Contains('Antivirus') -and $null -ne $data.Antivirus) {
        & $AddSection 'sec-antivirus' 'Antivirus instalado (SecurityCenter2)' (ConvertTo-ReportTable $data.Antivirus) 'SEGURIDAD'
    }
    if ($data.Contains('Persistence') -and $null -ne $data.Persistence) {
        $persAll = @($data.Persistence)
        $persCount = $persAll.Count
        $TestPersAlert = {
            param($pItem)
            if ($null -eq $pItem) { return $false }
            if ($pItem.PSObject.Properties['Sospechoso'] -and [bool]$pItem.Sospechoso) { return $true }
            $sigVal = if ($pItem.PSObject.Properties['Firma']) { [string]$pItem.Firma }
                      elseif ($pItem.PSObject.Properties['EstadoFirma']) { [string]$pItem.EstadoFirma }
                      else { '' }
            if ($sigVal -and $sigVal -notmatch '^(?i)(Valid|Firmado|OK\b)') { return $true }
            return $false
        }
        $persAlertas = @($persAll | Where-Object { & $TestPersAlert $_ })
        $persAlertHtml = if ($persAlertas.Count -gt 0) {
            $tblAlertas = ConvertTo-ReportTable -InputObject $persAlertas -RowClassSelector { param($r) 'row-warn' }
            "<h3>Items con alerta o sin firma ($($persAlertas.Count))</h3>`n$tblAlertas`n"
        } else {
            ""
        }
        $persBody = @"
$persAlertHtml<details class="long-table">
  <summary>Desplegar tabla de arranque y persistencia ($persCount registros)</summary>
  <search><input type='search' class='filtro' placeholder='Filtrar arranque...' onkeyup="filtrarTabla(this,'tabla-startup')" oninput="filtrarTabla(this,'tabla-startup')"></search>
  <div id='tabla-startup'>
$(ConvertTo-ReportTable $persAll)
  </div>
</details>
"@
        & $AddSection 'sec-persistencia' "Arranque / Persistencia ($persCount)" $persBody 'SEGURIDAD'
    }
    if ($data.Contains('NetworkAudit') -and $null -ne $data.NetworkAudit) {
        $net = $data.NetworkAudit
        $hostsNormalized = @(foreach ($h in @($net.HostsEntries)) {
            if ($null -eq $h) { continue }
            if ($h -is [string]) {
                [PSCustomObject]@{ Entrada = $h }
            } elseif ($h.PSObject.Properties['Entrada']) {
                [PSCustomObject]@{ Entrada = [string]$h.Entrada }
            } else {
                [PSCustomObject]@{ Entrada = [string]$h }
            }
        })
        $totalHosts = if ($hostsNormalized.Count -gt 0) { $hostsNormalized.Count } else { [int]$net.HostsCustomCount }
        $hostsLocalCount = 0
        $hostsExtCount   = 0
        foreach ($hn in $hostsNormalized) {
            $cleanLine = ([string]$hn.Entrada -replace '#.*$', '').Trim()
            $firstTok  = ($cleanLine -split '\s+')[0]
            if ($firstTok -match '^(0\.0\.0\.0|127\.0\.0\.1|::1|::0?)$') {
                $hostsLocalCount++
            } elseif ($firstTok) {
                $hostsExtCount++
            }
        }

        $hostsHtml = if ($totalHosts -gt 0) {
            $extBadgeHtml = if ($hostsExtCount -ge 3) {
                "<span class='badge-fail'>Alerta · Redirecciones a IPs externas: $hostsExtCount</span>"
            } elseif ($hostsExtCount -gt 0) {
                "<span class='badge-warn'>Aviso · Redirecciones a IPs externas: $hostsExtCount</span>"
            } else {
                "<span class='badge-ok'>Correcto · Redirecciones a IPs externas: 0</span>"
            }
            $hostsSummaryHtml = "<p>Bloqueos locales (<code>0.0.0.0</code> / <code>127.0.0.1</code>): <strong>$hostsLocalCount</strong> &middot; $extBadgeHtml</p>"
            $hostsTableHtml = if ($hostsNormalized.Count -gt 0) {
                ConvertTo-ReportTable -InputObject $hostsNormalized -RowClassSelector {
                    param($hr)
                    $tok = (([string]$hr.Entrada -replace '#.*$', '').Trim() -split '\s+')[0]
                    if ($tok -and $tok -notmatch '^(0\.0\.0\.0|127\.0\.0\.1|::1|::0?)$') { 'row-warn' } else { '' }
                }
            } else { '' }
            @"
$hostsSummaryHtml
<details class="long-table">
  <summary>Desplegar redirecciones en archivo hosts ($(Encode-HtmlText $totalHosts) entradas)</summary>
  <search><input type='search' class='filtro' placeholder='Filtrar redirecciones en hosts...' onkeyup="filtrarTabla(this,'tabla-hosts')" oninput="filtrarTabla(this,'tabla-hosts')"></search>
  <div id='tabla-hosts' style='max-height:260px; overflow-y:auto; border:1px solid var(--lineSubtle); margin-top:4px;'>
$hostsTableHtml
  </div>
</details>
"@
        } else {
            "<p class='badge-ok'>Correcto: archivo hosts limpio (sin redirecciones personalizadas).</p>"
        }
        $nicsHtml = if ($net.Adaptadores -and $net.Adaptadores.Count -gt 0) {
            ConvertTo-ReportTable $net.Adaptadores
        } else {
            "<p>No se detectaron adaptadores con IPv4 activa.</p>"
        }
        $safeProxy = Encode-HtmlText $net.ProxyDetalle
        $proxyBadge = if ($net.ProxyActivo) { "<span class='badge-warn'>Aviso · $safeProxy</span>" } else { "<span class='badge-ok'>Correcto · $safeProxy</span>" }
        $netBody = "<p>Proxy del sistema: $proxyBadge</p>`n<h3>Redirecciones en archivo hosts ($(Encode-HtmlText $totalHosts))</h3>`n$hostsHtml`n<h3>Adaptadores de red y servidores DNS</h3>`n$nicsHtml"
        & $AddSection 'sec-red' 'Red, DNS, Proxy y archivo hosts' $netBody 'SEGURIDAD'
    }

    # --- DOMINIO: SISTEMA ---
    if ($data.Contains('RestorePoint') -and $null -ne $data.RestorePoint) {
        & $AddSection 'sec-restauracion' 'Punto de restauracion' "<p>Estado: <strong>$(Encode-HtmlText $data.RestorePoint.Status)</strong></p>" 'SISTEMA'
    }
    if ($data.Contains('SystemState') -and $null -ne $data.SystemState) {
        $st = $data.SystemState
        $bootRowCls  = ''
        $bootBadge   = "<span class='badge-neutral'>N/D</span>"
        if ($st.PSObject.Properties['TiempoArranqueSeg'] -and $null -ne $st.TiempoArranqueSeg) {
            $bSecSt = [double]$st.TiempoArranqueSeg
            if ($bSecSt -le 30) {
                $bootBadge  = "<span class='badge-ok'>Rápido</span>"
            } elseif ($bSecSt -le 60) {
                $bootRowCls = 'row-warn'
                $bootBadge  = "<span class='badge-warn'>Moderado (&gt; 30 s)</span>"
            } else {
                $bootRowCls = 'row-fail'
                $bootBadge  = "<span class='badge-fail'>Lento (&gt; 60 s)</span>"
            }
        }

        $rebPending = ($st.PSObject.Properties['RebootPendingBool'] -and [bool]$st.RebootPendingBool) -or ([string]$st.ReinicioPendiente -match '^(?i)SI\b')
        $rebRowCls  = if ($rebPending) { 'row-warn' } else { '' }
        $rebBadge   = if ($rebPending) { "<span class='badge-warn'>Reinicio requerido</span>" } else { "<span class='badge-ok'>Al día</span>" }

        $bsodCntSt  = if ($st.PSObject.Properties['BsodCount30d'] -and $null -ne $st.BsodCount30d) { [int]$st.BsodCount30d } elseif ([string]$st.PantallazosBSOD -match '^(?i)ALERTA') { 1 } else { 0 }
        $bsodRowCls = if ($bsodCntSt -gt 0) { 'row-fail' } else { '' }
        $bsodBadge  = if ($bsodCntSt -gt 0) { "<span class='badge-fail'>$bsodCntSt BSOD recientes</span>" } else { "<span class='badge-ok'>Estable</span>" }

        $dismSysSt  = Resolve-DismIntegrityStatus -IntegridadImagen $st.IntegridadImagen
        $dismRowCls = switch ($dismSysSt) { 'warn' { 'row-warn' } 'fail' { 'row-fail' } default { '' } }
        $dismBadge  = switch ($dismSysSt) {
            'ok'    { "<span class='badge-ok'>Sana</span>" }
            'warn'  { "<span class='badge-warn'>Corrupción reparable</span>" }
            default { "<span class='badge-fail'>Corrupción / Error DISM</span>" }
        }

        $blActivo   = ([string]$st.BitLockerSistema -match '^(?i)ACTIVO')
        $blAlerta   = ([string]$st.BitLockerSistema -match '^(?i)(BLOQUEADO|SUSPENDIDO)')
        $blRowCls   = if ($blActivo -or $blAlerta) { 'row-warn' } else { '' }
        $blBadge    = if ($blActivo) {
            "<span class='badge-warn'>Resguardar clave de recuperación</span>"
        } elseif ($blAlerta) {
            "<span class='badge-warn'>Revisar estado BitLocker</span>"
        } else {
            "<span class='badge-ok'>Sin cifrado activo</span>"
        }

        $actStr     = [string]$st.Activacion
        $actRowCls  = if ($actStr -eq 'Activado') { '' } elseif ($actStr -eq 'Desconocido') { 'row-warn' } else { 'row-fail' }
        $actBadge   = if ($actStr -eq 'Activado') {
            "<span class='badge-ok'>Activado</span>"
        } elseif ($actStr -eq 'Desconocido') {
            "<span class='badge-warn'>Desconocido</span>"
        } else {
            "<span class='badge-fail'>No activado</span>"
        }

        $uptimeVal  = if ($null -ne $st.UptimeDias) { "$($st.UptimeDias) dias" } else { "N/D" }

        $diasParcheVal    = "N/D"
        $diasParcheBadge  = "<span class='badge-neutral'>Registrado</span>"
        $diasParcheRowCls = ''
        if ($st.PSObject.Properties['DiasDesdeUltimoParche'] -and $null -ne $st.DiasDesdeUltimoParche) {
            $dpInt = [int]$st.DiasDesdeUltimoParche
            $diasParcheVal = "$dpInt días"
            if ($dpInt -le 40) {
                $diasParcheBadge = "<span class='badge-ok'>Al día</span>"
            } elseif ($dpInt -le 75) {
                $diasParcheRowCls = 'row-warn'
                $diasParcheBadge  = "<span class='badge-warn'>Revisar</span>"
            } else {
                $diasParcheRowCls = 'row-fail'
                $diasParcheBadge  = "<span class='badge-fail'>Revisar urgente</span>"
            }
        }

        $updPauseAct = ($st.PSObject.Properties['UpdatesPausadasBool'] -and [bool]$st.UpdatesPausadasBool)
        $updEstVal   = if ($st.PSObject.Properties['EstadoUpdates'] -and $st.EstadoUpdates) { [string]$st.EstadoUpdates } else { "Activas" }
        $updRowCls   = if ($updPauseAct) { 'row-warn' } else { '' }
        $updBadge    = if ($updPauseAct) { "<span class='badge-warn'>Pausa temporal</span>" } else { "<span class='badge-ok'>Activas</span>" }

        $defEstVal   = if ($st.PSObject.Properties['FirmasDefender'] -and $st.FirmasDefender) { [string]$st.FirmasDefender } else { "" }
        $defAgeSt    = if ($st.PSObject.Properties['DefenderSigAgeDays'] -and $null -ne $st.DefenderSigAgeDays) { [int]$st.DefenderSigAgeDays } else { $null }
        $defRowCls   = if ($null -ne $defAgeSt -and $defAgeSt -gt 7) { 'row-fail' } elseif ($null -ne $defAgeSt -and $defAgeSt -gt 3) { 'row-warn' } else { '' }
        $defBadge    = if ($null -eq $defAgeSt) {
            "<span class='badge-neutral'>Registrado</span>"
        } elseif ($defAgeSt -le 3) {
            "<span class='badge-ok'>Al día</span>"
        } elseif ($defAgeSt -le 7) {
            "<span class='badge-warn'>Revisar</span>"
        } else {
            "<span class='badge-fail'>Desactualizadas</span>"
        }

        $sysRows = @(
            @{ Ind = 'Sistema operativo';              Val = $st.SO;                Badge = "<span class='badge-neutral'>Registrado</span>"; Cls = '' }
            @{ Ind = 'Compilacion (Build)';            Val = $st.Build;             Badge = "<span class='badge-neutral'>Registrado</span>"; Cls = '' }
            @{ Ind = 'Tiempo de arranque';             Val = $st.TiempoArranque;    Badge = $bootBadge;                                      Cls = $bootRowCls }
            @{ Ind = 'Tiempo activo (Uptime)';         Val = $uptimeVal;            Badge = "<span class='badge-neutral'>Activo</span>";     Cls = '' }
            @{ Ind = 'Reinicio pendiente';             Val = $st.ReinicioPendiente; Badge = $rebBadge;                                       Cls = $rebRowCls }
            @{ Ind = 'Pantallazos azules BSOD';        Val = $st.PantallazosBSOD;   Badge = $bsodBadge;                                      Cls = $bsodRowCls }
            @{ Ind = 'Integridad imagen DISM';         Val = $st.IntegridadImagen;  Badge = $dismBadge;                                      Cls = $dismRowCls }
            @{ Ind = 'BitLocker unidad sistema';       Val = $st.BitLockerSistema;  Badge = $blBadge;                                        Cls = $blRowCls }
            @{ Ind = 'Estado de Windows Update';       Val = $updEstVal;            Badge = $updBadge;                                       Cls = $updRowCls }
            @{ Ind = 'Dias desde el ultimo parche';    Val = $diasParcheVal;        Badge = $diasParcheBadge;                                Cls = $diasParcheRowCls }
            @{ Ind = 'Ultima actualizacion';           Val = $st.UltimoUpdate;      Badge = "<span class='badge-neutral'>Registrado</span>"; Cls = '' }
        )
        if ($defEstVal) {
            $sysRows += @{ Ind = 'Firmas de Windows Defender'; Val = $defEstVal; Badge = $defBadge; Cls = $defRowCls }
        }
        $sysRows += @{ Ind = 'Licencia / Activacion'; Val = $st.Activacion; Badge = $actBadge; Cls = $actRowCls }

        $sbSys = New-Object System.Text.StringBuilder
        [void]$sbSys.AppendLine('<table class="dt">')
        [void]$sbSys.AppendLine('  <tr><th>Indicador</th><th>Valor</th><th>Estado</th></tr>')
        foreach ($sr in $sysRows) {
            $trSys = if ($sr.Cls) { "<tr class=`"$($sr.Cls)`">" } else { '<tr>' }
            [void]$sbSys.AppendLine("  $trSys<td><strong>$(Encode-HtmlText $sr.Ind)</strong></td><td>$(Encode-HtmlText $sr.Val)</td><td>$($sr.Badge)</td></tr>")
        }
        [void]$sbSys.Append('</table>')
        $dismRemediacionHtml = if ($dismSysSt -ne 'ok') {
            "`n<p class='remediation-note'><strong>Remediacion sugerida (PowerShell / CMD como Administrador):</strong> ejecutar <code>DISM /Online /Cleanup-Image /RestoreHealth</code> y al finalizar <code>sfc /scannow</code>.</p>"
        } else { "" }
        $sysBody = "<div class='table-wrap' tabindex='0' role='region' aria-label='Tabla de estado general del sistema'>`n$($sbSys.ToString())`n</div>$dismRemediacionHtml"
        & $AddSection 'sec-sistema' 'Estado general, Arranque, Integridad y BitLocker' $sysBody 'SISTEMA'
    }
    if ($data.Contains('CriticalEvents') -and $null -ne $data.CriticalEvents) {
        $evCount = @($data.CriticalEvents).Count
        $evHtml = if ($evCount -gt 0) {
            $evInner = "<search><input type='search' class='filtro' placeholder='Filtrar errores...' onkeyup=`"filtrarTabla(this,'tabla-eventos')`" oninput=`"filtrarTabla(this,'tabla-eventos')`"></search>`n<div id='tabla-eventos'>`n$(ConvertTo-ReportTable $data.CriticalEvents)`n</div>"
            if ($evCount -gt 10) {
                "<details class='long-table'>`n  <summary>Desplegar errores criticos ($evCount causas distintas)</summary>`n$evInner`n</details>"
            } else {
                $evInner
            }
        } else {
            "<p class='badge-ok'>Correcto: no se registraron eventos críticos en los últimos 7 días.</p>"
        }
        & $AddSection 'sec-eventos' 'Errores criticos (agrupados por causa)' $evHtml 'SISTEMA'
    }
    if ($data.Contains('Programs') -and $null -ne $data.Programs) {
        $progCount = @($data.Programs).Count
        $progBody = @"
<details class="long-table">
  <summary>Desplegar inventario de programas instalados ($progCount aplicaciones)</summary>
  <search><input type='search' class='filtro' placeholder='Filtrar programas...' onkeyup="filtrarTabla(this,'tabla-programas')" oninput="filtrarTabla(this,'tabla-programas')"></search>
  <div id='tabla-programas'>
$(ConvertTo-ReportTable $data.Programs)
  </div>
</details>
"@
        & $AddSection 'sec-programas' "Programas instalados ($progCount)" $progBody 'SISTEMA'
    }

    # --- DOMINIO: HISTORIAL ---
    if ($history.Count -gt 0) {
        $ultimasCorridas = @($history | Select-Object -Last 10 | ForEach-Object {
            $fFmt = $_.Fecha
            try { $fFmt = ([datetime]$_.Fecha).ToString('dd/MM/yyyy HH:mm:ss') } catch {}
            $etq = if ($_.PSObject.Properties['Etiqueta'] -and $_.Etiqueta) { $_.Etiqueta } else { "General" }
            $bootCol = if ($_.PSObject.Properties['TiempoArranqueSeg'] -and $null -ne $_.TiempoArranqueSeg) { "$($_.TiempoArranqueSeg) s" } else { "-" }
            [PSCustomObject]@{
                Fecha       = $fFmt
                Etapa       = $etq
                Arranque    = $bootCol
                CPU_Reposo  = if ($null -ne $_.CpuReposoPromedio) { "$($_.CpuReposoPromedio)%" } else { "-" }
                RAM_Uso     = if ($null -ne $_.RamUsoGB) { "$($_.RamUsoGB) GB ($($_.RamUsoPctPromedio)%)" } elseif ($null -ne $_.RamUsoPctPromedio) { "$($_.RamUsoPctPromedio)%" } else { "-" }
                Procesos    = if ($null -ne $_.ProcesosPromedio) { $_.ProcesosPromedio } else { "-" }
                Disco_Libre = if ($null -ne $_.EspacioLibreC_GB) { "$($_.EspacioLibreC_GB) GB" } else { "-" }
                Sin_Firma   = if ($null -ne $_.ItemsSospechosos) { $_.ItemsSospechosos } else { "-" }
                Amenazas    = if ($null -ne $_.AmenazasDefender) { $_.AmenazasDefender } else { "-" }
            }
        })
        & $AddSection 'sec-historial' "Historial de corridas en este equipo (ultimas $($ultimasCorridas.Count))" (ConvertTo-ReportTable $ultimasCorridas) 'HISTORIAL'
    }

    $secciones = $secState.Html.ToString()

    $safeBrandTitle = Encode-HtmlText $branding.NombreServicio
    $safeBrandSub   = Encode-HtmlText $branding.Subtitulo
    $safeContactoTr = if ($branding.Contacto) { "`n      <tr><td class='meta-k'>CONTACTO</td><td class='meta-v'>$(Encode-HtmlText $branding.Contacto)</td></tr>" } else { "" }
    $safeSoTr       = if ($data.Contains('SystemState') -and $null -ne $data.SystemState -and $data.SystemState.SO) {
        "`n      <tr><td class='meta-k'>SISTEMA OPERATIVO</td><td class='meta-v'>$(Encode-HtmlText $data.SystemState.SO)</td></tr>" +
        "`n      <tr><td class='meta-k'>COMPILACIÓN</td><td class='meta-v'>$(Encode-HtmlText $data.SystemState.Build)</td></tr>" +
        $(if ($null -ne $data.SystemState.UptimeDias) { "`n      <tr><td class='meta-k'>TIEMPO DE ACTIVIDAD</td><td class='meta-v'>$(Encode-HtmlText "$($data.SystemState.UptimeDias) días")</td></tr>" } else { "" })
    } else { "" }
    $safeNotaPie    = Encode-HtmlText $branding.NotaPie
    $safeEtiqueta   = Encode-HtmlText $etiquetaReporte
    $safeMachine    = Encode-HtmlText $env:COMPUTERNAME
    $safeVersion    = Encode-HtmlText $scriptVersion
    $safeHistPath   = Encode-HtmlText $historyPath
    $safeReportTime = Get-Date -Format 'yyyy-MM-dd  HH:mm:ss'

    $html = @"
<!DOCTYPE html>
<html lang="es" data-theme="BatteryReport">
<head>
<meta charset="UTF-8">
<meta name="viewport" content="width=device-width, initial-scale=1.0">
<meta name="color-scheme" content="dark">
<title>$safeBrandTitle [$safeEtiqueta] - $(Get-Date -Format 'dd/MM/yyyy HH:mm')</title>
<style>
  :root {
    color-scheme: dark;
    --font-ui: "Segoe UI", Tahoma, Arial, sans-serif;
    --font-mono: "Cascadia Mono", Consolas, "Courier New", monospace;
    --bg: #121212;
    --rowA: #222222;
    --rowB: #191B24;
    --ink: #E2E2E2;
    --inkDim: #8C8C8C;
    --headLbl: #A6A6A6;
    --accent: #13B9C4;
    --ok: #5EC978;
    --warn: #E8B14A;
    --warnBg: #332818;
    --bad: #E06B82;
    --badBg: #3B1D2A;
  }
  * { box-sizing: border-box; }
  body {
    font-family: var(--font-ui);
    background: var(--bg);
    color: var(--ink);
    margin: 0;
    padding: 0;
    line-height: 1.48;
    font-size: 13.5px;
    -webkit-font-smoothing: antialiased;
  }
  .page-wrap {
    max-width: 960px;
    margin: 0 auto;
    padding: 40px 32px 64px;
  }
  .report-header {
    margin-bottom: 2.2rem;
  }
  h1 {
    font-family: "Segoe UI Light", "Segoe UI", Tahoma, sans-serif;
    font-weight: 300;
    font-size: 2.55rem;
    color: var(--accent);
    letter-spacing: -0.01em;
    margin: 0 0 1.4rem 0;
    line-height: 1.15;
  }
  table.sys-meta {
    width: auto;
    border-collapse: collapse;
    border: none;
    background: transparent;
    margin: 0;
  }
  table.sys-meta td {
    border: none;
    background: transparent;
    padding: 4px 36px 4px 0;
    font-size: 0.86rem;
    vertical-align: top;
  }
  table.sys-meta td.meta-k {
    color: var(--headLbl);
    font-size: 0.76rem;
    letter-spacing: 0.04em;
    text-transform: uppercase;
    white-space: nowrap;
  }
  table.sys-meta td.meta-v {
    color: #E6E6E6;
  }
  .report-sec {
    margin-top: 2.75rem;
    outline: none;
  }
  h2 {
    font-family: var(--font-ui);
    font-weight: 400;
    font-size: 1.42rem;
    color: var(--accent);
    margin: 0 0 0.2rem 0;
    line-height: 1.25;
  }
  .sec-sub {
    color: #808080;
    font-size: 0.84rem;
    margin: 0 0 1rem 0;
  }
  h3, h4 {
    font-family: var(--font-ui);
    font-weight: 600;
    font-size: 0.86rem;
    text-transform: uppercase;
    letter-spacing: 0.04em;
    color: var(--headLbl);
    margin: 1.4rem 0 0.5rem 0;
  }
  p { margin: 0.45rem 0; color: var(--ink); }
  .table-wrap { max-width: 100%; overflow-x: auto; margin-top: 0.4rem; }
  table.dt {
    border-collapse: collapse;
    width: 100%;
    margin: 0;
    border: none;
    background: transparent;
  }
  table.dt th {
    color: var(--headLbl);
    font-weight: 400;
    font-size: 0.75rem;
    letter-spacing: 0.04em;
    text-transform: uppercase;
    text-align: left;
    background: transparent;
    border: none;
    padding: 6px 12px;
  }
  table.dt td {
    font-size: 0.84rem;
    color: var(--ink);
    background: var(--rowA);
    border: none;
    border-bottom: 2px solid var(--bg);
    padding: 7px 12px;
    vertical-align: top;
  }
  table.dt tr:nth-child(odd) td { background: var(--rowB); }
  table.dt tr:nth-child(even) td { background: var(--rowA); }
  table.dt tr.row-warn td { background: var(--warnBg) !important; color: #F4E6CC; }
  table.dt tr.row-fail td { background: var(--badBg) !important; color: #F7D9DF; }
  table.dt tr.row-ok td.col-st { color: var(--ok); }
  table.dt tr.row-warn td.col-st { color: var(--warn); font-weight: 600; }
  table.dt tr.row-fail td.col-st { color: var(--bad); font-weight: 600; }
  td.col-mod { color: var(--headLbl); font-size: 0.76rem; letter-spacing: 0.03em; white-space: nowrap; }
  td.col-st { white-space: nowrap; width: 96px; }
  .badge-ok { color: var(--ok); font-weight: 600; }
  .badge-warn { color: var(--warn); font-weight: 600; }
  .badge-fail { color: var(--bad); font-weight: 600; }
  .badge-neutral { color: var(--inkDim); }
  .remediation-note {
    background: var(--warnBg);
    color: #F4E6CC;
    padding: 8px 12px;
    margin: 0.85rem 0 0 0;
    font-size: 0.85rem;
  }
  code {
    font-family: var(--font-mono);
    font-size: 0.82rem;
    color: var(--accent);
    background: #1C1C1C;
    padding: 1px 5px;
  }
  .muted { color: var(--inkDim); font-size: 0.8rem; }
  .chart-grid {
    display: grid;
    grid-template-columns: repeat(auto-fit, minmax(260px, 1fr));
    gap: 1.1rem;
    margin: 0.9rem 0 1.2rem 0;
  }
  .chart-card {
    background: var(--rowA);
    padding: 12px 14px;
    border-bottom: 2px solid var(--bg);
    break-inside: avoid;
  }
  .chart-card h4 { margin: 0 0 0.6rem 0; color: var(--ink); text-transform: none; letter-spacing: 0; font-size: 0.86rem; }
  .bar-row { display: flex; align-items: center; gap: 0.6rem; margin: 6px 0; font-size: 0.82rem; }
  .bar-label { width: 44px; flex-shrink: 0; color: var(--inkDim); }
  .meter-track { flex: 1; height: 7px; background: #2F323C; overflow: hidden; display: inline-block; }
  .meter-fill { display: block; height: 100%; background: var(--accent); }
  .meter-track.bar-before .meter-fill { background: #6A6F7C; }
  .meter-track.bar-after .meter-fill { background: var(--accent); }
  .bar-val { font-size: 0.8rem; color: var(--ink); min-width: 52px; text-align: right; white-space: nowrap; }
  details.long-table {
    border: none;
    padding: 0;
    margin-top: 0.5rem;
  }
  details.long-table > summary {
    cursor: pointer;
    font-size: 0.88rem;
    color: var(--accent);
    padding: 4px 0;
    user-select: none;
  }
  details.long-table > summary:hover { text-decoration: underline; }
  input.filtro {
    width: 100%;
    padding: 7px 10px;
    margin: 0.45rem 0 0.55rem 0;
    background: #1C1C1C;
    color: var(--ink);
    border: 1px solid #333333;
    font-family: var(--font-ui);
    font-size: 0.84rem;
  }
  input.filtro::placeholder { color: #7A7A7A; }
  footer {
    margin-top: 3.2rem;
    padding-top: 1rem;
    border-top: 1px solid #2A2A2A;
    font-size: 0.8rem;
    color: var(--inkDim);
  }
  @media print {
    :root {
      color-scheme: light;
      --bg: #FFFFFF;
      --rowA: #F5F6F8;
      --rowB: #FFFFFF;
      --ink: #111111;
      --inkDim: #555555;
      --headLbl: #444444;
      --accent: #006E75;
      --ok: #107C10;
      --warn: #8A5300;
      --warnBg: #FFF6DF;
      --bad: #A4262C;
      --badBg: #FDECEC;
    }
    body { background: #FFFFFF !important; color: #111111 !important; }
    .page-wrap { max-width: none; padding: 0.4rem; }
    input.filtro, search { display: none !important; }
    .table-wrap { overflow: visible !important; }
    table.dt th, table.dt td { font-size: 0.76rem; word-break: break-word; border-bottom: 1px solid #E5E7EB; }
    table.dt tr.row-warn td { color: #111111; }
    table.dt tr.row-fail td { color: #111111; }
    #tabla-hosts { max-height: none !important; overflow: visible !important; }
  }
</style>
</head>
<body>
<div class="page-wrap">
  <header class="report-header">
    <h1>$safeBrandTitle</h1>
    <table class="sys-meta" aria-label="Información del equipo">
      <tr><td class="meta-k">EQUIPO</td><td class="meta-v">$safeMachine</td></tr>$safeSoTr
      <tr><td class="meta-k">ETAPA DEL INFORME</td><td class="meta-v">$safeEtiqueta</td></tr>
      <tr><td class="meta-k">HORA DEL INFORME</td><td class="meta-v">$safeReportTime</td></tr>
      <tr><td class="meta-k">VERSIÓN</td><td class="meta-v">SysVanguard v$safeVersion</td></tr>$safeContactoTr
    </table>
  </header>

  <main>
$secciones
  </main>

  <footer>$safeNotaPie<br>Generado por SysVanguard v$safeVersion &middot; Historial local: $safeHistPath</footer>
</div>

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

(function() {
    var openAllDetailsForPrint = function() {
        var items = document.querySelectorAll('details.long-table');
        for (var i = 0; i < items.length; i++) {
            items[i].setAttribute('data-was-open', items[i].open ? '1' : '0');
            items[i].open = true;
        }
    };
    var restoreDetailsAfterPrint = function() {
        var items = document.querySelectorAll('details.long-table[data-was-open]');
        for (var i = 0; i < items.length; i++) {
            if (items[i].getAttribute('data-was-open') === '0') {
                items[i].open = false;
            }
            items[i].removeAttribute('data-was-open');
        }
    };

    window.addEventListener('beforeprint', openAllDetailsForPrint);
    window.addEventListener('afterprint', restoreDetailsAfterPrint);
    if (window.matchMedia) {
        var mql = window.matchMedia('print');
        if (mql && mql.addEventListener) {
            mql.addEventListener('change', function(e) {
                if (e.matches) openAllDetailsForPrint();
                else restoreDetailsAfterPrint();
            });
        }
    }
})();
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

Export-ModuleMember -Function Get-Semaforo, Get-ReportBranding, Get-DefaultHistoryPath, Get-HistoryEntries, Get-ComparisonData, Show-ConsoleComparison, Save-History, New-ReportSection, New-HtmlReport
