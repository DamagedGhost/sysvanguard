#Requires -RunAsAdministrator
<#
    sysvanguard.ps1 - Orquestador Unificado de SysVanguard
    Suite modular de diagnostico, benchmark pasivo, comparativa Antes/Despues y mantenimiento para Windows.
    Compatible con Windows PowerShell 5.1 y superior.

    Parametros opcionales (modo CLI / desatendido):
        -Preset <nombre>          Ejecuta directamente un preset de config/presets.psd1
                                  (Entrada, Salida, Rapido, Completo, BenchmarkSolo, etc.)
        -BenchmarkSeconds <int>   Duracion en segundos para el muestreo pasivo (por defecto 60).
#>
param(
    [Alias("Preset")]
    [string]$PresetName = "",
    [ValidateRange(1, 3600)]
    [int]$BenchmarkSeconds = 60,
    [switch]$Gui
)

$ScriptVersion = "0.9.0"
$ErrorActionPreference = 'Continue'
$root = Split-Path -Parent $MyInvocation.MyCommand.Path

# Carga prioritaria del modulo Core de seguridad y almacenamiento, seguido del resto de modulos
$coreModule = Join-Path $root "modules\Core\Storage.psm1"
if (Test-Path -LiteralPath $coreModule) {
    Import-Module $coreModule -Force -WarningAction SilentlyContinue
}
Get-ChildItem "$root\modules\*.psm1" -Recurse | Where-Object { $_.FullName -ne $coreModule } | ForEach-Object {
    Import-Module $_.FullName -Force -WarningAction SilentlyContinue
}
$presets = Import-PowerShellDataFile "$root\config\presets.psd1"

function Show-SysVanguardBanner {
    Clear-Host
    $histPath = Get-DefaultHistoryPath
    $histEntries = @(Get-HistoryEntries $histPath)
    $tieneEntrada = @($histEntries | Where-Object { $_.PSObject.Properties['Etiqueta'] -and $_.Etiqueta -like 'Entrada*' }).Count -gt 0
    $estadoBase = if ($tieneEntrada) { "Base 'Entrada' registrada" } elseif ($histEntries.Count -gt 0) { "$($histEntries.Count) corrida(s) previa(s)" } else { "Sin mediciones previas" }

    Write-Host "=======================================================================" -ForegroundColor Cyan
    Write-Host "  SYSVANGUARD v$ScriptVersion - Suite de Auditoria y Mantenimiento Tecnico" -ForegroundColor Yellow
    Write-Host "  Equipo: $env:COMPUTERNAME | Usuario: $env:USERNAME | Historial: $estadoBase" -ForegroundColor DarkGray
    Write-Host "=======================================================================" -ForegroundColor Cyan
    Write-Host ""
}

function Invoke-AuditWorkflow {
    param(
        [string[]]$Pasos,
        [string]$Etiqueta = "General",
        [int]$DuracionBenchmark = 60,
        [string]$ModoRestauracion = "Preguntar" # "Preguntar", "Forzar", "Omitir"
    )

    Write-Host "`n=======================================================================" -ForegroundColor Yellow
    Write-Host "  INICIANDO FLUJO: [$Etiqueta]" -ForegroundColor Yellow
    Write-Host "  Modulos activos: $($Pasos -join ', ')" -ForegroundColor DarkGray
    Write-Host "=======================================================================" -ForegroundColor Yellow

    $report = [ordered]@{
        Etiqueta = $Etiqueta
    }

    # ---------- Punto de restauracion ----------
    if ($ModoRestauracion -eq "Omitir") {
        $report.RestorePoint = [ordered]@{ Status = "No requerido en este flujo ($Etiqueta)" }
    } elseif ($ModoRestauracion -eq "Forzar") {
        $report.RestorePoint = Ensure-RestorePoint -Forzar
    } else {
        if (Test-RestorePointToday) {
            Write-Host "Ya existe un punto de restauracion creado hoy; se omite la pregunta." -ForegroundColor DarkGray
            $report.RestorePoint = [ordered]@{ Status = "Omitido (Ya existia uno de hoy)" }
        } else {
            $resp = Read-Host "Crear punto de restauracion antes de continuar? (s/n, por defecto n)"
            if ($resp -eq 's') {
                $report.RestorePoint = Ensure-RestorePoint -Forzar
            } else {
                $report.RestorePoint = [ordered]@{ Status = "Omitido por el usuario" }
            }
        }
    }

    # ---------- Ejecucion de pasos seleccionados ----------
    foreach ($paso in $Pasos) {
        switch ($paso) {
            'Hardware'     { $report.Hardware     = Get-HardwareStatus }
            'NetworkAudit' { $report.NetworkAudit = Get-NetworkAndHostsAudit }
            'Persistence'  { $report.Persistence  = Get-StartupAudit }
            'Antivirus'    { $report.Antivirus    = Get-InstalledAntivirus }
            'SystemState'  {
                $report.SystemState    = Get-SystemState
                $report.CriticalEvents = Get-CriticalEvents
                $report.Programs       = Get-ProgramInventory
            }
            'Defender'     { $report.Defender     = Invoke-DefenderScan }
            'Benchmark'    {
                $durSegura = if ($DuracionBenchmark -ge 1) { $DuracionBenchmark } else { 60 }
                $report.Benchmark = Measure-SystemBaseline -DurationSeconds $durSegura -IntervalSeconds 3
            }
            default        { Write-Host "Paso desconocido: $paso" -ForegroundColor Red }
        }
    }

    # ---------- Guardar en historial ----------
    $historyPath = Save-History $report $ScriptVersion $Etiqueta

    # ---------- Resumen Ejecutivo en Consola ----------
    Write-Host "`n=======================================================================" -ForegroundColor Yellow
    Write-Host "  RESUMEN DEL DIAGNOSTICO [$Etiqueta] - $env:COMPUTERNAME" -ForegroundColor Yellow
    Write-Host "=======================================================================" -ForegroundColor Yellow

    if ($report.Contains('Defender') -and $null -ne $report.Defender) {
        $c = @($report.Defender.Threats).Count
        if ($c -eq 0) { Write-Host "  [OK]     Defender: sin amenazas activas" -ForegroundColor Green }
        else           { Write-Host "  [ALERTA] Defender: $c amenaza(s) detectada(s)" -ForegroundColor Red }
    }
    if ($report.Contains('Antivirus') -and $null -ne $report.Antivirus) {
        $activos = @($report.Antivirus | Where-Object { $_.EstadoProteccion -eq 'Activo' })
        if ($activos.Count -gt 0) { Write-Host "  [OK]     Antivirus: $($activos[0].Producto) (Activo / Firmas: $($activos[0].Firmas))" -ForegroundColor Green }
        else                       { Write-Host "  [WARN]   Antivirus: ningun producto reporta estado Activo en SecurityCenter2" -ForegroundColor Yellow }
    }
    if ($report.Contains('Persistence') -and $null -ne $report.Persistence) {
        $s = @($report.Persistence | Where-Object Sospechoso).Count
        if ($s -eq 0)       { Write-Host "  [OK]     Arranque: todos los items firmados y en rutas seguras" -ForegroundColor Green }
        elseif ($s -le 3)   { Write-Host "  [WARN]   Arranque: $s item(s) con alerta o sin firma digital" -ForegroundColor Yellow }
        else                { Write-Host "  [ALERTA] Arranque: $s items con alerta o sin firma digital" -ForegroundColor Red }
    }
    if ($report.Contains('NetworkAudit') -and $null -ne $report.NetworkAudit) {
        $net = $report.NetworkAudit
        if (-not $net.AlertaRed) { Write-Host "  [OK]     Red y hosts: sin proxy forzado ni redirecciones en hosts" -ForegroundColor Green }
        else                     { Write-Host "  [WARN]   Red y hosts: Proxy=$($net.ProxyDetalle) | Redirecciones hosts=$($net.HostsCustomCount)" -ForegroundColor Yellow }
    }
    if ($report.Contains('Hardware') -and $null -ne $report.Hardware) {
        $discosAlerta = @($report.Hardware.Disks | Where-Object { $_.HealthStatus -ne 'Healthy' -or $_.AlertaSMART }).Count
        if ($discosAlerta -eq 0) { Write-Host "  [OK]     Discos y SMART: saludables" -ForegroundColor Green }
        else                     { Write-Host "  [ALERTA] Discos y SMART: $discosAlerta disco(s) con alertas de salud o errores SMART" -ForegroundColor Red }

        if ($null -ne $report.Hardware.DriverErrorCount) {
            $drvE = [int]$report.Hardware.DriverErrorCount
            if ($drvE -eq 0) { Write-Host "  [OK]     Drivers PnP: 0 errores en Administrador de Dispositivos" -ForegroundColor Green }
            else             { Write-Host "  [WARN]   Drivers PnP: $drvE dispositivo(s) con error de controlador" -ForegroundColor Yellow }
        }

        if ($null -ne $report.Hardware.WearPct) {
            $w = $report.Hardware.WearPct
            if ($w -lt 20)     { Write-Host "  [OK]     Bateria: desgaste $w%" -ForegroundColor Green }
            elseif ($w -lt 40) { Write-Host "  [WARN]   Bateria: desgaste $w%" -ForegroundColor Yellow }
            else               { Write-Host "  [ALERTA] Bateria: desgaste alto ($w%)" -ForegroundColor Red }
        }
        if ($null -ne $report.Hardware.TempCPU) {
            $t = $report.Hardware.TempCPU
            if ($t -lt 75)     { Write-Host "  [OK]     CPU Temp: $t C" -ForegroundColor Green }
            elseif ($t -lt 90) { Write-Host "  [WARN]   CPU Temp elevada: $t C" -ForegroundColor Yellow }
            else               { Write-Host "  [ALERTA] CPU Temp critica: $t C" -ForegroundColor Red }
        }
    }
    if ($report.Contains('SystemState') -and $null -ne $report.SystemState) {
        $st = $report.SystemState
        if ($null -ne $st.TiempoArranqueSeg) {
            $bClr = if ($st.TiempoArranqueSeg -le 30) { 'Green' } elseif ($st.TiempoArranqueSeg -le 60) { 'Yellow' } else { 'Red' }
            Write-Host "  [INFO]   Ultimo arranque de Windows: $($st.TiempoArranque)" -ForegroundColor $bClr
        }
        if ($st.BsodCount30d -gt 0) {
            Write-Host "  [ALERTA] Estabilidad: $($st.PantallazosBSOD)" -ForegroundColor Red
        }
        if ($st.RebootPendingBool) {
            Write-Host "  [WARN]   Reinicio pendiente: $($st.ReinicioPendiente)" -ForegroundColor Yellow
        }
        if ($st.BitLockerSistema -like 'ACTIVO*') {
            Write-Host "  [WARN]   BitLocker: $($st.BitLockerSistema)" -ForegroundColor Yellow
        }
    }
    if ($report.Contains('CriticalEvents') -and $null -ne $report.CriticalEvents) {
        $e = @($report.CriticalEvents).Count
        if ($e -eq 0)     { Write-Host "  [OK]     Eventos criticos (7d): ninguno" -ForegroundColor Green }
        elseif ($e -le 5) { Write-Host "  [WARN]   Eventos criticos (7d): $e causas distintas" -ForegroundColor Yellow }
        else              { Write-Host "  [ALERTA] Eventos criticos (7d): $e causas distintas" -ForegroundColor Red }
    }
    if ($report.Contains('Benchmark') -and $null -ne $report.Benchmark) {
        $bm = $report.Benchmark
        $cpuColor = if ($bm.CpuPromedio -lt 10) { 'Green' } elseif ($bm.CpuPromedio -lt 25) { 'Yellow' } else { 'Red' }
        $ramColor = if ($bm.RamPctUsoPromedio -lt 75) { 'Green' } elseif ($bm.RamPctUsoPromedio -lt 90) { 'Yellow' } else { 'Red' }
        Write-Host "  [INFO]   Reposo CPU: $($bm.CpuPromedio)% promedio (Pico: $($bm.CpuMaximo)%)" -ForegroundColor $cpuColor
        Write-Host "  [INFO]   Reposo RAM: $($bm.RamUsoPromedioGB) GB / $($bm.RamTotalGB) GB ($($bm.RamPctUsoPromedio)%)" -ForegroundColor $ramColor
        Write-Host "  [INFO]   Procesos activos promedio: $($bm.ProcesosPromedio)" -ForegroundColor Cyan
    }

    Write-Host ""
    Show-ConsoleComparison $historyPath
    Write-Host "=======================================================================`n" -ForegroundColor Yellow

    # Generar y abrir reporte HTML
    New-HtmlReport $report $historyPath $ScriptVersion | Out-Null
}

function Show-CustomSelector {
    $cfg = [ordered]@{
        Hardware     = $true
        NetworkAudit = $true
        Persistence  = $true
        Antivirus    = $true
        SystemState  = $true
        Defender     = $false
        BenchmarkSeg = 60     # 0 = desactivado, 60, 120, 180
        Restauracion = $false
        EtiquetaIdx  = 0      # 0 = Personalizado, 1 = Entrada (Antes), 2 = Salida (Despues)
    }
    $etiquetasDisponibles = @("Personalizado", "Entrada (Antes)", "Salida (Despues)")

    do {
        Clear-Host
        Write-Host "=======================================================================" -ForegroundColor Cyan
        Write-Host "  CONSTRUCTOR DE SONDEO PERSONALIZADO (A MEDIDA)" -ForegroundColor Yellow
        Write-Host "  Presiona el numero (1-9) para activar/desactivar cada opcion" -ForegroundColor DarkGray
        Write-Host "=======================================================================" -ForegroundColor Cyan
        Write-Host ""

        $m1 = if ($cfg.Hardware)     { "[X]" } else { "[ ]" }
        $m2 = if ($cfg.NetworkAudit) { "[X]" } else { "[ ]" }
        $m3 = if ($cfg.Persistence)  { "[X]" } else { "[ ]" }
        $m4 = if ($cfg.Antivirus)    { "[X]" } else { "[ ]" }
        $m5 = if ($cfg.SystemState)  { "[X]" } else { "[ ]" }
        $m6 = if ($cfg.Defender)     { "[X]" } else { "[ ]" }
        $m7 = if ($cfg.BenchmarkSeg -gt 0) { "[X] ($($cfg.BenchmarkSeg) seg)" } else { "[ ] (Desactivado)" }
        $m8 = if ($cfg.Restauracion) { "[X]" } else { "[ ]" }
        $etqActual = $etiquetasDisponibles[$cfg.EtiquetaIdx]

        Write-Host "  1) $m1 Hardware, Discos, Contadores SMART, Temperatura y Bateria" -ForegroundColor $(if ($cfg.Hardware) { 'Green' } else { 'DarkGray' })
        Write-Host "  2) $m2 Red, Servidores DNS, Proxy del Sistema y Archivo hosts" -ForegroundColor $(if ($cfg.NetworkAudit) { 'Green' } else { 'DarkGray' })
        Write-Host "  3) $m3 Persistencia (Arranque, Tareas Programadas, Scripts y Firmas)" -ForegroundColor $(if ($cfg.Persistence) { 'Green' } else { 'DarkGray' })
        Write-Host "  4) $m4 Antivirus Instalado (Estado y Firmas decodificadas)" -ForegroundColor $(if ($cfg.Antivirus) { 'Green' } else { 'DarkGray' })
        Write-Host "  5) $m5 Estado del Sistema, Eventos Criticos (7d) e Inventario de Apps" -ForegroundColor $(if ($cfg.SystemState) { 'Green' } else { 'DarkGray' })
        Write-Host "  6) $m6 Escaneo Activo con Windows Defender (MpCmdRun Quick Scan)" -ForegroundColor $(if ($cfg.Defender) { 'Yellow' } else { 'DarkGray' })
        Write-Host "  7) $m7 Benchmark Pasivo en Reposo (Alternar: Off / 60s / 120s / 180s)" -ForegroundColor $(if ($cfg.BenchmarkSeg -gt 0) { 'Cyan' } else { 'DarkGray' })
        Write-Host "  8) $m8 Crear Punto de Restauracion del Sistema al iniciar" -ForegroundColor $(if ($cfg.Restauracion) { 'Yellow' } else { 'DarkGray' })
        Write-Host "  9) Etiqueta de la corrida: [$etqActual] (Pulsa 9 para cambiar)" -ForegroundColor White
        Write-Host ""
        Write-Host "  [I] INICIAR SONDEO CON ESTA CONFIGURACION" -ForegroundColor Green
        Write-Host "  [V] Volver al menu principal" -ForegroundColor Red
        Write-Host ""

        $tecla = (Read-Host "Opcion (1-9, I para Iniciar, V para Volver)").Trim().ToUpper()

        switch ($tecla) {
            "1" { $cfg.Hardware     = -not $cfg.Hardware }
            "2" { $cfg.NetworkAudit = -not $cfg.NetworkAudit }
            "3" { $cfg.Persistence  = -not $cfg.Persistence }
            "4" { $cfg.Antivirus    = -not $cfg.Antivirus }
            "5" { $cfg.SystemState  = -not $cfg.SystemState }
            "6" { $cfg.Defender     = -not $cfg.Defender }
            "7" {
                switch ($cfg.BenchmarkSeg) {
                    0   { $cfg.BenchmarkSeg = 60 }
                    60  { $cfg.BenchmarkSeg = 120 }
                    120 { $cfg.BenchmarkSeg = 180 }
                    default { $cfg.BenchmarkSeg = 0 }
                }
            }
            "8" { $cfg.Restauracion = -not $cfg.Restauracion }
            "9" { $cfg.EtiquetaIdx = ($cfg.EtiquetaIdx + 1) % $etiquetasDisponibles.Count }
            "I" {
                $pasosElegidos = @()
                if ($cfg.Hardware)     { $pasosElegidos += 'Hardware' }
                if ($cfg.NetworkAudit) { $pasosElegidos += 'NetworkAudit' }
                if ($cfg.Persistence)  { $pasosElegidos += 'Persistence' }
                if ($cfg.Antivirus)    { $pasosElegidos += 'Antivirus' }
                if ($cfg.SystemState)  { $pasosElegidos += 'SystemState' }
                if ($cfg.Defender)     { $pasosElegidos += 'Defender' }
                if ($cfg.BenchmarkSeg -gt 0) { $pasosElegidos += 'Benchmark' }

                if ($pasosElegidos.Count -eq 0) {
                    Write-Host "Debes seleccionar al menos un modulo antes de iniciar." -ForegroundColor Red
                    Start-Sleep -Seconds 2
                } else {
                    $modoRest = if ($cfg.Restauracion) { "Forzar" } else { "Omitir" }
                    $etqFinal = $etiquetasDisponibles[$cfg.EtiquetaIdx]
                    Invoke-AuditWorkflow -Pasos $pasosElegidos -Etiqueta $etqFinal -DuracionBenchmark $cfg.BenchmarkSeg -ModoRestauracion $modoRest
                    return
                }
            }
        }
    } while ($tecla -ne "V")
}

# ---------- Modo directo Ventana GUI (-Gui) ----------
if ($Gui) {
    Show-SysVanguardGui -ScriptVersion $ScriptVersion
    exit 0
}

# ---------- Modo no interactivo por parametro CLI (-Preset) ----------
if ($PresetName) {
    if ($presets.Contains($PresetName)) {
        $p = $presets[$PresetName]
        $etq = if ($p.Etiqueta) { $p.Etiqueta } else { $PresetName }
        $modoRest = if ($PresetName -eq 'Entrada') { "Preguntar" } else { "Omitir" }
        Invoke-AuditWorkflow -Pasos $p.Pasos -Etiqueta $etq -DuracionBenchmark $BenchmarkSeconds -ModoRestauracion $modoRest
        exit 0
    } else {
        Write-Host "Preset '$PresetName' no existe en config/presets.psd1. Disponibles: $($presets.Keys -join ', ')" -ForegroundColor Red
        exit 1
    }
}

# ---------- Menu Principal Unificado por Etapa de Trabajo ----------
function Show-MainMenu {
    do {
        Show-SysVanguardBanner
        Write-Host "  --- FLUJOS DE AUDITORIA POR ETAPA DE TRABAJO ---" -ForegroundColor Cyan
        Write-Host "  1) [ENTRADA]   Auditoria Inicial de Recepcion (Antes del Mantenimiento)" -ForegroundColor Green
        Write-Host "                 Punto Restauracion + Hardware/SMART + Red/Hosts + Arranque + AV/Defender + Benchmark (60s)" -ForegroundColor DarkGray
        Write-Host "  2) [SALIDA]    Auditoria Final de Entrega (Despues del Mantenimiento)" -ForegroundColor Green
        Write-Host "                 Hardware/SMART + Red/Hosts + Arranque + AV + Estado + Benchmark (60s) -> Compara vs. Entrada" -ForegroundColor DarkGray
        Write-Host "  3) [RAPIDO]    Chequeo Express de Salud (~10 seg, sin esperas)" -ForegroundColor White
        Write-Host "                 Hardware/SMART + Red/Hosts + Arranque + AV + Estado (Sin scan Defender ni Benchmark)" -ForegroundColor DarkGray
        Write-Host "  4) [REPOSO]    Solo Benchmark Pasivo Stand-by (60s / 120s / 180s)" -ForegroundColor White
        Write-Host "                 Mide CPU, RAM, Temperatura y Procesos en 2do plano y compara con el historial" -ForegroundColor DarkGray
        Write-Host "  5) [A MEDIDA]  Sondeo Personalizado (Selector interactivo con casillas [X])" -ForegroundColor Yellow
        Write-Host "                 Activa o desactiva cada modulo, duracion de benchmark y etiqueta manualmente" -ForegroundColor DarkGray
        Write-Host ""
        $tweakStatus = Get-AllTweaksStatus
        $resumenTweaks = "Sin perfiles activos"
        if ($tweakStatus) {
            $activosTotales = @($tweakStatus.Tweaks | Where-Object Activo).Count
            if ($activosTotales -gt 0) {
                $nivelesActivos = @($tweakStatus.Niveles | Where-Object { $_.Activos -gt 0 } | ForEach-Object { "$($_.Key): $($_.Activos)/$($_.Total)" }) -join ' | '
                $resumenTweaks = "$activosTotales tweaks activos ($nivelesActivos)"
            }
        }

        Write-Host "  --- HISTORIAL, PERFILES, SOFTWARE E INTERFAZ GRAFICA ---" -ForegroundColor Cyan
        Write-Host "  6) [HISTORIAL] Ver Comparativa Estadistica y Corridas Registradas en este Equipo" -ForegroundColor White
        Write-Host "  7) [PERFILES]  Gestor de Tweaks Reversibles (3 Niveles: Activar / Desactivar / Revertir)" -ForegroundColor Yellow
        Write-Host "                 Estado detectado hoy: $resumenTweaks" -ForegroundColor DarkGray
        Write-Host "  8) [WINGET]    Instalador de Software Esencial y Herramientas Verificadas" -ForegroundColor Cyan
        Write-Host "  9) [GUI]       Abrir Ventana Grafica Interactiva (WPF Modo Oscuro + 4 Pestanas)" -ForegroundColor Magenta
        Write-Host "  0) Salir" -ForegroundColor Red
        Write-Host ""

        $opcion = (Read-Host "Selecciona una opcion (1-9, 0 para salir)").Trim()

        switch ($opcion) {
            "1" {
                $p = $presets['Entrada']
                Invoke-AuditWorkflow -Pasos $p.Pasos -Etiqueta $p.Etiqueta -DuracionBenchmark 60 -ModoRestauracion "Preguntar"
                Write-Host "`nPresione Enter para regresar al menu principal..." -ForegroundColor DarkGray
                Read-Host | Out-Null
            }
            "2" {
                $p = $presets['Salida']
                Invoke-AuditWorkflow -Pasos $p.Pasos -Etiqueta $p.Etiqueta -DuracionBenchmark 60 -ModoRestauracion "Omitir"
                Write-Host "`nPresione Enter para regresar al menu principal..." -ForegroundColor DarkGray
                Read-Host | Out-Null
            }
            "3" {
                $p = $presets['Rapido']
                Invoke-AuditWorkflow -Pasos $p.Pasos -Etiqueta $p.Etiqueta -DuracionBenchmark 0 -ModoRestauracion "Omitir"
                Write-Host "`nPresione Enter para regresar al menu principal..." -ForegroundColor DarkGray
                Read-Host | Out-Null
            }
            "4" {
                Write-Host "`n=== Medicion de Rendimiento Pasivo (Stand-by) ===" -ForegroundColor Cyan
                Write-Host "Elige duracion del muestreo:"
                Write-Host "  1) 60 segundos (Rapido - Recomendado)"
                Write-Host "  2) 120 segundos (Estandar)"
                Write-Host "  3) 180 segundos (Exhaustivo)"
                $selDur = Read-Host "Opcion (1-3, por defecto 1)"
                $segundos = 60
                if ($selDur -eq '2') { $segundos = 120 }
                elseif ($selDur -eq '3') { $segundos = 180 }

                Write-Host "`nComo deseas etiquetar esta medicion?"
                Write-Host "  1) Benchmark Reposo (General)"
                Write-Host "  2) Entrada (Antes)"
                Write-Host "  3) Salida (Despues)"
                $selEtq = Read-Host "Opcion (1-3, por defecto 1)"
                $etqBm = "Benchmark Reposo"
                if ($selEtq -eq '2') { $etqBm = "Entrada (Antes)" }
                elseif ($selEtq -eq '3') { $etqBm = "Salida (Despues)" }

                Invoke-AuditWorkflow -Pasos @('Benchmark') -Etiqueta $etqBm -DuracionBenchmark $segundos -ModoRestauracion "Omitir"
                Write-Host "`nPresione Enter para regresar al menu principal..." -ForegroundColor DarkGray
                Read-Host | Out-Null
            }
            "5" {
                Show-CustomSelector
                Write-Host "`nPresione Enter para regresar al menu principal..." -ForegroundColor DarkGray
                Read-Host | Out-Null
            }
            "6" {
                Clear-Host
                $histPath = Get-DefaultHistoryPath
                $history = @(Get-HistoryEntries $histPath)
                Write-Host "=======================================================================" -ForegroundColor Cyan
                Write-Host "  HISTORIAL Y COMPARATIVA ESTADISTICA - $env:COMPUTERNAME" -ForegroundColor Yellow
                Write-Host "  Archivo: $histPath" -ForegroundColor DarkGray
                Write-Host "=======================================================================" -ForegroundColor Cyan

                if ($history.Count -eq 0) {
                    Write-Host "`nAun no hay corridas registradas en este equipo." -ForegroundColor Yellow
                } else {
                    $tablaHist = @($history | Select-Object -Last 10 | ForEach-Object {
                        $fFmt = $_.Fecha
                        try { $fFmt = ([datetime]$_.Fecha).ToString('dd/MM/yyyy HH:mm') } catch {}
                        [PSCustomObject]@{
                            Fecha      = $fFmt
                            Etapa      = if ($_.PSObject.Properties['Etiqueta'] -and $_.Etiqueta) { $_.Etiqueta } else { "General" }
                            CPU_Reposo = if ($null -ne $_.CpuReposoPromedio) { "$($_.CpuReposoPromedio)%" } else { "-" }
                            RAM_Uso    = if ($null -ne $_.RamUsoGB) { "$($_.RamUsoGB) GB ($($_.RamUsoPctPromedio)%)" } else { "-" }
                            Procesos   = if ($null -ne $_.ProcesosPromedio) { $_.ProcesosPromedio } else { "-" }
                            DiscoLibre = if ($null -ne $_.EspacioLibreC_GB) { "$($_.EspacioLibreC_GB) GB" } else { "-" }
                            SinFirma   = if ($null -ne $_.ItemsSospechosos) { $_.ItemsSospechosos } else { "-" }
                            Amenazas   = if ($null -ne $_.AmenazasDefender) { $_.AmenazasDefender } else { "-" }
                        }
                    })
                    $tablaHist | Format-Table -AutoSize | Out-Host
                    Show-ConsoleComparison $histPath
                }
                Write-Host "`nPresione Enter para regresar al menu principal..." -ForegroundColor DarkGray
                Read-Host | Out-Null
            }
            "7" {
                Show-TweaksMenu
            }
            "8" {
                Show-SoftwareMenu
            }
            "9" {
                Write-Host "`nAbriendo ventana grafica de SysVanguard (cierrala para regresar al menu de consola)..." -ForegroundColor Magenta
                Show-SysVanguardGui -ScriptVersion $ScriptVersion
            }
            "0" {
                Write-Host "`nSaliendo de SysVanguard. Que tenga un buen dia." -ForegroundColor Green
                break
            }
            default {
                Write-Host "`nOpcion invalida. Intente de nuevo." -ForegroundColor Red
                Start-Sleep -Seconds 1
            }
        }
    } while ($opcion -ne "0")
}

Show-MainMenu
