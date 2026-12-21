<#
    Gui.psm1
    Controlador de la Interfaz Grafica Nativa (WPF) de SysVanguard.
    - Inicia siempre con el tema predeterminado actual de Windows (Claro u Oscuro) y permite cambiar en vivo.
    - Unifica utilidades, carpetas locales y desinstalacion sin rastro en el menu superior 'Opciones'.
    - Muestra iconos vectoriales accesibles por aplicacion y errores detallados reales en operaciones WinGet.
    - Despliega mensaje de despedida 'SysVanguard offline. Goodbye.' al cerrar.
#>

if (-not (Get-Command ConvertTo-XmlSafe -ErrorAction SilentlyContinue)) {
    $coreStorage = Join-Path (Split-Path -Parent $PSScriptRoot) "Core\Storage.psm1"
    if (Test-Path -LiteralPath $coreStorage) {
        Import-Module $coreStorage -Force -WarningAction SilentlyContinue
    }
}

if (-not (Get-Command Get-ReportBranding -ErrorAction SilentlyContinue)) {
    $repModule = Join-Path (Split-Path -Parent $PSScriptRoot) "Report\Report.psm1"
    if (Test-Path -LiteralPath $repModule) {
        Import-Module $repModule -Force -WarningAction SilentlyContinue
    }
}

if (-not (Get-Command New-SoftwareIconBadge -ErrorAction SilentlyContinue)) {
    $iconsModule = Join-Path $PSScriptRoot "Icons.psm1"
    if (Test-Path -LiteralPath $iconsModule) {
        Import-Module $iconsModule -Force -WarningAction SilentlyContinue
    }
}

function Get-WindowsDefaultGuiTheme {
    try {
        $p = Get-ItemProperty -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' -Name 'AppsUseLightTheme' -ErrorAction SilentlyContinue
        if ($null -ne $p -and $null -ne $p.AppsUseLightTheme -and [int]$p.AppsUseLightTheme -eq 0) {
            return 'Oscuro'
        }
        return 'Claro'
    } catch {
        return 'Claro'
    }
}

function Set-GuiTheme {
    param(
        [Parameter(Mandatory = $true)]
        $Window,
        [string]$ThemeName = 'Sistema'
    )

    Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase -ErrorAction SilentlyContinue

    $norm = if ($ThemeName -match '^(?i)(sistema|windows|default|auto)$') {
        Get-WindowsDefaultGuiTheme
    } elseif ($ThemeName -match '^(?i)oscuro$') {
        'Oscuro'
    } elseif ($ThemeName -match '^(?i)claro$') {
        'Claro'
    } elseif ($ThemeName -match '^(?i)ghost$') {
        'Ghost'
    } else {
        Get-WindowsDefaultGuiTheme
    }

    $palettes = @{
        Claro = [ordered]@{
            bg     = '#F4F6F8'
            panel  = '#FFFFFF'
            panel2 = '#EEF2F6'
            line   = '#D8DEE6'
            ink    = '#111827'
            inkDim = '#5B6472'
            gold   = '#0F6CBD'
            ok     = '#107C10'
            warn   = '#9D5D00'
            bad    = '#C42B1C'
            info   = '#005FB8'
        }
        Oscuro = [ordered]@{
            bg     = '#141619'
            panel  = '#1C2026'
            panel2 = '#252A32'
            line   = '#323842'
            ink    = '#F3F4F6'
            inkDim = '#9CA3AF'
            gold   = '#3B82F6'
            ok     = '#34D399'
            warn   = '#F59E0B'
            bad    = '#F87171'
            info   = '#60A5FA'
        }
        Ghost = [ordered]@{
            bg     = '#1B1A17'
            panel  = '#24221E'
            panel2 = '#2C2A25'
            line   = '#3E3B33'
            ink    = '#D8D2BE'
            inkDim = '#948E7B'
            gold   = '#BFA46A'
            ok     = '#8FA06A'
            warn   = '#D1A24A'
            bad    = '#C4553B'
            info   = '#7F9AA0'
        }
    }

    $selected = $palettes[$norm]
    foreach ($key in $selected.Keys) {
        $brush = $Window.Resources[$key]
        if ($brush -is [System.Windows.Media.SolidColorBrush] -and -not $brush.IsFrozen) {
            $brush.Color = [System.Windows.Media.ColorConverter]::ConvertFromString($selected[$key])
        }
    }
    return $norm
}

function Save-GuiThemePreference {
    param(
        [Parameter(Mandatory = $true)]
        [ValidateSet('Sistema', 'Ghost', 'Oscuro', 'Claro')]
        [string]$ThemeName,
        [string]$BrandingPath = ""
    )

    if (-not $BrandingPath) {
        $BrandingPath = Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) "config\branding.psd1"
    }
    if (-not (Test-Path -LiteralPath $BrandingPath)) { return $false }

    try {
        $resolved = (Resolve-Path -LiteralPath $BrandingPath).Path
        $raw = [System.IO.File]::ReadAllText($resolved, [System.Text.Encoding]::UTF8)
        if ($raw -match "(?m)^(\s*TemaGui\s*=\s*)['`"][^'`"]*['`"]") {
            $updated = [regex]::Replace($raw, "(?m)^(\s*TemaGui\s*=\s*)['`"][^'`"]*['`"]", "`${1}'$ThemeName'")
        } else {
            $updated = [regex]::Replace($raw, "(?s)\}\s*\z", "    TemaGui        = '$ThemeName'`r`n}`r`n")
        }
        $crlf = ($updated -replace "`r`n", "`n") -replace "`n", "`r`n"
        [System.IO.File]::WriteAllText($resolved, $crlf, (New-Object System.Text.UTF8Encoding($false)))
        return $true
    } catch {
        return $false
    }
}

function Show-SysVanguardGui {
    param(
        [string]$ScriptVersion = ""
    )

    if (-not $ScriptVersion) {
        $ScriptVersion = if (Get-Command Get-SysVanguardVersion -ErrorAction SilentlyContinue) { Get-SysVanguardVersion } else { "0.0.0" }
    }

    $rootDir = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
    $xamlPath = Join-Path $PSScriptRoot "MainWindow.xaml"

    if (-not (Test-Path -LiteralPath $xamlPath)) {
        Write-Host "No se encontro el archivo de interfaz: $xamlPath" -ForegroundColor Red
        return
    }

    if ([System.Threading.Thread]::CurrentThread.ApartmentState -ne 'STA') {
        Write-Host "Iniciando ventana WPF en hilo STA..." -ForegroundColor Cyan
        $entryScript = Join-Path $rootDir "sysvanguard.ps1"
        & powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -File $entryScript -Gui
        return
    }

    Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase

    [xml]$xaml = Get-Content -LiteralPath $xamlPath -Raw -Encoding UTF8
    $reader = New-Object System.Xml.XmlNodeReader $xaml
    $window = [Windows.Markup.XamlReader]::Load($reader)

    $window.Title = "SysVanguard v$ScriptVersion"
    $TxtVersionBadge = $window.FindName("TxtVersionBadge")
    $TxtMachineInfo  = $window.FindName("TxtMachineInfo")
    $TxtStatusMeta   = $window.FindName("TxtStatusMeta")
    $CmbTemaGui      = $window.FindName("CmbTemaGui")
    $OverlayGoodbye  = $window.FindName("OverlayGoodbye")
    if ($TxtVersionBadge) { $TxtVersionBadge.Text = "v$ScriptVersion" }
    if ($TxtMachineInfo)  { $TxtMachineInfo.Text  = "Equipo: $env:COMPUTERNAME" }
    if ($TxtStatusMeta)   { $TxtStatusMeta.Text   = "$env:COMPUTERNAME · v$ScriptVersion" }

    # Inicia siempre con el tema predeterminado actual de Windows (Claro u Oscuro)
    $script:SuppressThemeEvent = $true
    $initialTheme = Get-WindowsDefaultGuiTheme
    $appliedTheme = Set-GuiTheme -Window $window -ThemeName $initialTheme
    if ($CmbTemaGui) {
        $CmbTemaGui.SelectedIndex = if ($appliedTheme -eq 'Oscuro') { 1 } else { 0 }
    }
    $script:SuppressThemeEvent = $false

    # Menu unificado Opciones / Herramientas
    $BtnHerramientas          = $window.FindName("BtnHerramientas")
    $MenuHerramientas         = $window.FindName("MenuHerramientas")
    $MenuAbrirReportes        = $window.FindName("MenuAbrirReportes")
    $MenuAbrirCarpetaReportes = $window.FindName("MenuAbrirCarpetaReportes")
    $MenuAbrirCarpetaApp      = $window.FindName("MenuAbrirCarpetaApp")
    $MenuAbrirCarpetaDatos    = $window.FindName("MenuAbrirCarpetaDatos")
    $MenuUbicacionArchivos    = $window.FindName("MenuUbicacionArchivos")
    $MenuEliminarSinRastro    = $window.FindName("MenuEliminarSinRastro")

    # Pestanas y Vistas
    $BtnTabPanel       = $window.FindName("BtnTabPanel")
    $BtnTabSondeo      = $window.FindName("BtnTabSondeo")
    $BtnTabTweaks      = $window.FindName("BtnTabTweaks")
    $BtnTabSoftware    = $window.FindName("BtnTabSoftware")
    $BtnTabComparativa = $window.FindName("BtnTabComparativa")

    $ViewPanel         = $window.FindName("ViewPanel")
    $ViewSondeo        = $window.FindName("ViewSondeo")
    $ViewTweaks        = $window.FindName("ViewTweaks")
    $ViewSoftware      = $window.FindName("ViewSoftware")
    $ViewComparativa   = $window.FindName("ViewComparativa")

    # Vista 1: Panel General
    $BtnRefrescarPanel   = $window.FindName("BtnRefrescarPanel")
    $TxtPanelEquipo      = $window.FindName("TxtPanelEquipo")
    $TxtPanelEquipoSub   = $window.FindName("TxtPanelEquipoSub")
    $TxtPanelEntrada     = $window.FindName("TxtPanelEntrada")
    $TxtPanelEntradaSub  = $window.FindName("TxtPanelEntradaSub")
    $TxtPanelCorridas    = $window.FindName("TxtPanelCorridas")
    $TxtPanelCorridasSub = $window.FindName("TxtPanelCorridasSub")
    $TxtPanelTweaks      = $window.FindName("TxtPanelTweaks")
    $TxtPanelTweaksSub   = $window.FindName("TxtPanelTweaksSub")
    $TxtPanelReinicio    = $window.FindName("TxtPanelReinicio")
    $TxtPanelReinicioSub = $window.FindName("TxtPanelReinicioSub")
    $TxtPanelWinget      = $window.FindName("TxtPanelWinget")
    $TxtPanelWingetSub   = $window.FindName("TxtPanelWingetSub")

    $TxtProfileSummary = $window.FindName("TxtStatusProfile")
    if (-not $TxtProfileSummary) { $TxtProfileSummary = $window.FindName("TxtProfileSummary") }
    $TxtStatusBar      = $window.FindName("TxtStatusBar")
    $PrgBusy           = $window.FindName("PrgBusy")
    $BtnCancelarTarea  = $window.FindName("BtnCancelarTarea")

    # Vista 2: Diagnostico
    $BtnPresetEntrada  = $window.FindName("BtnPresetEntrada")
    $BtnPresetSalida   = $window.FindName("BtnPresetSalida")
    $BtnPresetRapido   = $window.FindName("BtnPresetRapido")
    $BtnPresetSoloBm   = $window.FindName("BtnPresetSoloBm")
    $ChkHardware       = $window.FindName("ChkHardware")
    $ChkNetwork        = $window.FindName("ChkNetwork")
    $ChkPersistence    = $window.FindName("ChkPersistence")
    $ChkAntivirus      = $window.FindName("ChkAntivirus")
    $ChkSystemState    = $window.FindName("ChkSystemState")
    $ChkDefender       = $window.FindName("ChkDefender")
    $ChkBenchmark      = $window.FindName("ChkBenchmark")
    $ChkRestorePoint   = $window.FindName("ChkRestorePoint")
    $CmbEtiqueta       = $window.FindName("CmbEtiqueta")
    $BtnEjecutarSondeo = $window.FindName("BtnEjecutarSondeo")
    $TxtLogSondeo      = $window.FindName("TxtLogSondeo")

    # Vista 3: Ajustes
    $BtnSubAjustesTodo        = $window.FindName("BtnSubAjustesTodo")
    $BtnSubAjustesSistema     = $window.FindName("BtnSubAjustesSistema")
    $BtnSubAjustesNavegadores = $window.FindName("BtnSubAjustesNavegadores")
    $PanelTweakQuickButtons   = $window.FindName("PanelTweakQuickButtons")
    $PanelTweaksCol1          = $window.FindName("PanelTweaksCol1")
    $PanelTweaksCol2          = $window.FindName("PanelTweaksCol2")
    $BtnSelActivos            = $window.FindName("BtnSelActivos")
    $BtnSelNinguno            = $window.FindName("BtnSelNinguno")
    $BtnRefrescarTweaks       = $window.FindName("BtnRefrescarTweaks")
    $BtnAplicarTweaks         = $window.FindName("BtnAplicarTweaks")
    $BtnRevertirTweaks        = $window.FindName("BtnRevertirTweaks")
    $BtnRevertirTodo          = $window.FindName("BtnRevertirTodo")
    $TxtTweaksHint            = $window.FindName("TxtTweaksHint")

    # Vista 4: Software (WinGet)
    $TxtBuscarSoftware      = $window.FindName("TxtBuscarSoftware")
    $CmbCategoriaSoftware   = $window.FindName("CmbCategoriaSoftware")
    $PanelSoftwareKits      = $window.FindName("PanelSoftwareKits")
    $PanelSoftwareCol1      = $window.FindName("PanelSoftwareCol1")
    $PanelSoftwareCol2      = $window.FindName("PanelSoftwareCol2")
    $BtnSwSelNinguno        = $window.FindName("BtnSwSelNinguno")
    $BtnRefrescarSoftware   = $window.FindName("BtnRefrescarSoftware")
    $BtnInstalarSoftware    = $window.FindName("BtnInstalarSoftware")
    $BtnActualizarSoftware  = $window.FindName("BtnActualizarSoftware")
    $BtnDesinstalarSoftware = $window.FindName("BtnDesinstalarSoftware")
    $TxtSoftwareHint        = $window.FindName("TxtSoftwareHint")

    # Vista 5: Historial
    $BtnRefrescarHist    = $window.FindName("BtnRefrescarHist")
    $GridComparativa     = $window.FindName("GridComparativa")
    $GridHistorial       = $window.FindName("GridHistorial")
    $TxtEmptyComparativa = $window.FindName("TxtEmptyComparativa")
    $TxtEmptyHistorial   = $window.FindName("TxtEmptyHistorial")

    $script:TweakCheckboxes      = @{}
    $script:SoftwareCheckboxes   = @{}
    $script:SoftwareGroupsUi     = @()
    $script:SuppressSwFilter     = $false
    $script:TweaksSubFilter      = 'Todo'
    $script:AllowImmediateClose  = $false
    $script:FarewellTimerRunning = $false
    $script:BgTask = @{
        Busy           = $false
        PowerShell     = $null
        Runspace       = $null
        AsyncResult    = $null
        Timer          = $null
        LogQueue       = $null
        LogToSondeoBox = $false
        OnComplete     = $null
        InfoReadIndex  = 0
        WarnReadIndex  = 0
        ErrReadIndex   = 0
        Cancelled      = $false
    }

    $SetUiBusy = {
        param([bool]$IsBusy, [string]$StatusMessage = "")
        $script:BgTask.Busy = $IsBusy
        $BtnEjecutarSondeo.IsEnabled      = (-not $IsBusy)
        $BtnAplicarTweaks.IsEnabled       = (-not $IsBusy)
        $BtnRevertirTweaks.IsEnabled      = (-not $IsBusy)
        $BtnRevertirTodo.IsEnabled        = (-not $IsBusy)
        $BtnRefrescarTweaks.IsEnabled     = (-not $IsBusy)
        $BtnInstalarSoftware.IsEnabled    = (-not $IsBusy)
        $BtnActualizarSoftware.IsEnabled  = (-not $IsBusy)
        $BtnDesinstalarSoftware.IsEnabled = (-not $IsBusy)
        $BtnRefrescarSoftware.IsEnabled   = (-not $IsBusy)
        $PrgBusy.Visibility               = if ($IsBusy) { 'Visible' } else { 'Collapsed' }
        $BtnCancelarTarea.Visibility      = if ($IsBusy) { 'Visible' } else { 'Collapsed' }
        if ($StatusMessage) {
            $TxtStatusBar.Text = $StatusMessage
        }
    }

    $StartBackgroundWork = {
        param(
            [string]$BusyStatus,
            [scriptblock]$WorkerScript,
            [hashtable]$WorkerArgs,
            [bool]$LogToSondeoBox = $false,
            [scriptblock]$OnComplete = $null
        )

        if ($script:BgTask.Busy) { return }

        Write-Host "`n[SysVanguard] $BusyStatus" -ForegroundColor Cyan

        $logQueue = New-Object 'System.Collections.Concurrent.ConcurrentQueue[string]'
        $rs = [RunspaceFactory]::CreateRunspace()
        $rs.Open()

        $ps = [PowerShell]::Create()
        $ps.Runspace = $rs
        [void]$ps.AddScript($WorkerScript).AddArgument($rootDir).AddArgument($WorkerArgs).AddArgument($logQueue)

        $script:BgTask.PowerShell     = $ps
        $script:BgTask.Runspace       = $rs
        $script:BgTask.LogQueue       = $logQueue
        $script:BgTask.LogToSondeoBox = $LogToSondeoBox
        $script:BgTask.OnComplete     = $OnComplete
        $script:BgTask.InfoReadIndex  = 0
        $script:BgTask.WarnReadIndex  = 0
        $script:BgTask.ErrReadIndex   = 0
        $script:BgTask.Cancelled      = $false
        $script:BgTask.AsyncResult    = $ps.BeginInvoke()

        & $SetUiBusy $true $BusyStatus

        $timer = New-Object System.Windows.Threading.DispatcherTimer
        $timer.Interval = [TimeSpan]::FromMilliseconds(150)
        $script:BgTask.Timer = $timer

        # IMPORTANTE: NO usar .GetNewClosure() aqui (PowerShell 5.1 aislara $script:BgTask)
        $timer.Add_Tick({
            $task = $script:BgTask
            if (-not $task -or -not $task.Busy) { return }

            $msg = $null
            while ($task.LogQueue -and $task.LogQueue.TryDequeue([ref]$msg)) {
                Write-Host "  $msg" -ForegroundColor Cyan
                if ($task.LogToSondeoBox) {
                    $TxtLogSondeo.AppendText("$msg`r`n")
                    $TxtLogSondeo.ScrollToEnd()
                }
                $TxtStatusBar.Text = $msg
            }

            if ($task.PowerShell) {
                $infoStream = $task.PowerShell.Streams.Information
                while ($task.InfoReadIndex -lt $infoStream.Count) {
                    $line = [string]$infoStream[$task.InfoReadIndex].MessageData
                    $task.InfoReadIndex++
                    if ($line -and $line.Trim()) { Write-Host $line }
                }
                $warnStream = $task.PowerShell.Streams.Warning
                while ($task.WarnReadIndex -lt $warnStream.Count) {
                    Write-Host "[WARN] $($warnStream[$task.WarnReadIndex].Message)" -ForegroundColor Yellow
                    $task.WarnReadIndex++
                }
                $errStream = $task.PowerShell.Streams.Error
                while ($task.ErrReadIndex -lt $errStream.Count) {
                    Write-Host "[ERROR] $($errStream[$task.ErrReadIndex].Exception.Message)" -ForegroundColor Red
                    $task.ErrReadIndex++
                }
            }

            if ($task.AsyncResult -and $task.AsyncResult.IsCompleted) {
                $task.Timer.Stop()
                $resultObj = $null
                $hadError = $null
                $logToBox = $task.LogToSondeoBox
                $cbComplete = $task.OnComplete

                try {
                    if (-not $task.Cancelled) {
                        $resultObj = $task.PowerShell.EndInvoke($task.AsyncResult)
                    }
                    $remMsg = $null
                    while ($task.LogQueue -and $task.LogQueue.TryDequeue([ref]$remMsg)) {
                        Write-Host "  $remMsg" -ForegroundColor Cyan
                        if ($logToBox) { $TxtLogSondeo.AppendText("$remMsg`r`n") }
                    }
                    $infoFinal = $task.PowerShell.Streams.Information
                    while ($task.InfoReadIndex -lt $infoFinal.Count) {
                        $lineF = [string]$infoFinal[$task.InfoReadIndex].MessageData
                        $task.InfoReadIndex++
                        if ($lineF -and $lineF.Trim()) { Write-Host $lineF }
                    }
                    $warnFinal = $task.PowerShell.Streams.Warning
                    while ($task.WarnReadIndex -lt $warnFinal.Count) {
                        Write-Host "[WARN] $($warnFinal[$task.WarnReadIndex].Message)" -ForegroundColor Yellow
                        $task.WarnReadIndex++
                    }
                    if ($task.PowerShell.Streams.Error.Count -gt 0) {
                        while ($task.ErrReadIndex -lt $task.PowerShell.Streams.Error.Count) {
                            Write-Host "[ERROR] $($task.PowerShell.Streams.Error[$task.ErrReadIndex].Exception.Message)" -ForegroundColor Red
                            $task.ErrReadIndex++
                        }
                        $hadError = ($task.PowerShell.Streams.Error | Select-Object -First 1).Exception.Message
                    }
                } catch {
                    $hadError = $_.Exception.Message
                    Write-Host "[ERROR] $hadError" -ForegroundColor Red
                } finally {
                    try { $task.PowerShell.Dispose() } catch {}
                    try { $task.Runspace.Close(); $task.Runspace.Dispose() } catch {}
                    $task.PowerShell  = $null
                    $task.Runspace    = $null
                    $task.AsyncResult = $null
                    $task.OnComplete  = $null
                }

                if ($task.Cancelled) {
                    Write-Host "[SysVanguard] Operación detenida por el usuario." -ForegroundColor Yellow
                    & $SetUiBusy $false "Operación detenida por el usuario."
                    if ($logToBox) { $TxtLogSondeo.AppendText("`r`n[Cancelado] Operación detenida por el usuario.`r`n") }
                } else {
                    $doneText = if ($hadError) { "Aviso: $hadError" } else { "Operación completada." }
                    Write-Host "[SysVanguard] $doneText" -ForegroundColor $(if ($hadError) { 'Yellow' } else { 'Green' })
                    & $SetUiBusy $false $doneText
                    if ($cbComplete) { & $cbComplete $resultObj $hadError }
                }
            }
        })

        $timer.Start()
    }

    $BtnCancelarTarea.Add_Click({
        if ($script:BgTask.Busy -and $script:BgTask.PowerShell) {
            $script:BgTask.Cancelled = $true
            $TxtStatusBar.Text = "Deteniendo tarea..."
            try { [void]$script:BgTask.PowerShell.BeginStop($null, $null) } catch {}
        }
    })

    $window.Add_Closing({
        if ($script:AllowImmediateClose) {
            return
        }
        if ($script:FarewellTimerRunning) {
            $_.Cancel = $true
            return
        }
        if ($script:BgTask.Busy) {
            $res = [System.Windows.MessageBox]::Show(
                "Hay una operación en curso en segundo plano. ¿Deseas detenerla y cerrar SysVanguard?",
                "Tarea en ejecución - SysVanguard",
                'YesNo',
                'Warning'
            )
            if ($res -ne 'Yes') {
                $_.Cancel = $true
                return
            }
            $script:BgTask.Cancelled = $true
            if ($script:BgTask.Timer) { $script:BgTask.Timer.Stop() }
            try { $script:BgTask.PowerShell.Stop(); $script:BgTask.PowerShell.Dispose() } catch {}
            try { $script:BgTask.Runspace.Close(); $script:BgTask.Runspace.Dispose() } catch {}
        }

        Write-Host "`nSysVanguard offline. Goodbye." -ForegroundColor Cyan
        if ($OverlayGoodbye) {
            $_.Cancel = $true
            $script:FarewellTimerRunning = $true
            $OverlayGoodbye.Visibility = 'Visible'
            if ($TxtStatusBar) { $TxtStatusBar.Text = "SysVanguard offline. Goodbye." }

            $byeTimer = New-Object System.Windows.Threading.DispatcherTimer
            $byeTimer.Interval = [TimeSpan]::FromMilliseconds(550)
            $byeTimer.Add_Tick({
                $this.Stop()
                $script:AllowImmediateClose = $true
                $window.Close()
            })
            $byeTimer.Start()
        }
    })

    $UpdateSelectionCounter = {
        $marcados = @($script:TweakCheckboxes.Values | Where-Object { $_.IsChecked -eq $true }).Count
        $BtnAplicarTweaks.Content  = "Aplicar marcados ($marcados)"
        $BtnRevertirTweaks.Content = "Revertir marcados ($marcados)"
    }

    $UpdateSoftwareCounter = {
        $marcadosSw = @($script:SoftwareCheckboxes.Values | Where-Object { $_.IsChecked -eq $true }).Count
        $BtnInstalarSoftware.Content    = "Instalar ($marcadosSw)"
        $BtnActualizarSoftware.Content  = "Actualizar ($marcadosSw)"
        $BtnDesinstalarSoftware.Content = "Desinstalar ($marcadosSw)"
    }

    $RefreshTweaksUi = {
        $PanelTweaksCol1.Children.Clear()
        $PanelTweaksCol2.Children.Clear()
        $PanelTweakQuickButtons.Children.Clear()
        $script:TweakCheckboxes.Clear()

        $st = Get-AllTweaksStatus
        if (-not $st) { return }

        $activosTotal = @($st.Tweaks | Where-Object Activo).Count
        if ($TxtProfileSummary) { $TxtProfileSummary.Text = "Ajustes activos: $activosTotal de $($st.Tweaks.Count)" }

        $secBtnStyle = $window.FindResource("SecondaryButton")
        $brushBg     = $window.FindResource("bg")
        $brushPanel  = $window.FindResource("panel")
        $brushGold   = $window.FindResource("gold")
        $brushLine   = $window.FindResource("line")
        $brushInk    = $window.FindResource("ink")
        $brushInkDim = $window.FindResource("inkDim")
        $brushOk     = $window.FindResource("ok")
        $brushWarn   = $window.FindResource("warn")
        $brushWhite  = [System.Windows.Media.Brushes]::White
        $col1ItemsCount = 0
        $col2ItemsCount = 0

        foreach ($subBtn in @(
            @{ Ctrl = $BtnSubAjustesTodo;        Key = 'Todo' },
            @{ Ctrl = $BtnSubAjustesSistema;     Key = 'Sistema' },
            @{ Ctrl = $BtnSubAjustesNavegadores; Key = 'Navegadores' }
        )) {
            if ($subBtn.Ctrl) {
                $isActSub = ($script:TweaksSubFilter -eq $subBtn.Key)
                $subBtn.Ctrl.Background  = if ($isActSub) { $brushGold }  else { $brushPanel }
                $subBtn.Ctrl.Foreground  = if ($isActSub) { $brushWhite } else { $brushInk }
                $subBtn.Ctrl.BorderBrush = if ($isActSub) { $brushGold }  else { $brushLine }
            }
        }

        $nivelesMostrar = switch ($script:TweaksSubFilter) {
            'Sistema'     { @($st.Niveles | Where-Object { $_.Key -ne 'Navegadores' }) }
            'Navegadores' { @($st.Niveles | Where-Object { $_.Key -eq 'Navegadores' }) }
            default       { @($st.Niveles) }
        }

        foreach ($niv in $nivelesMostrar) {
            $btnQuick = New-Object System.Windows.Controls.Button
            $btnQuick.Content = "+ $($niv.Key)"
            $btnQuick.Style = $secBtnStyle
            $btnQuick.Tag = $niv.Key
            $btnQuick.ToolTip = "Marca los ajustes inactivos de la sección '$($niv.Key)'"
            $btnQuick.Add_Click({
                $targetSec = $this.Tag
                foreach ($kv in $script:TweakCheckboxes.GetEnumerator()) {
                    $tag = $kv.Value.Tag
                    if ($tag.NivelKey -eq $targetSec -and -not $tag.Completo -and $tag.Id -notin @('WPFTweaksDeleteTempFiles', 'WPFTweaksDiskCleanup')) {
                        $kv.Value.IsChecked = $true
                    }
                }
                & $UpdateSelectionCounter
            })
            [void]$PanelTweakQuickButtons.Children.Add($btnQuick)

            $useCol1 = ($col1ItemsCount -le $col2ItemsCount)
            $targetPanel = if ($useCol1) { $PanelTweaksCol1 } else { $PanelTweaksCol2 }
            $hasPrev = ($targetPanel.Children.Count -gt 0)

            $secCard = New-Object System.Windows.Controls.Border
            $secCard.Background = $brushBg
            $secCard.BorderBrush = $brushLine
            $secCard.BorderThickness = New-Object System.Windows.Thickness(1)
            $secCard.CornerRadius = New-Object System.Windows.CornerRadius(6)
            $secCard.Padding = New-Object System.Windows.Thickness(13)
            if ($hasPrev) { $secCard.Margin = New-Object System.Windows.Thickness(0, 12, 0, 0) }

            $secStack = New-Object System.Windows.Controls.StackPanel

            $nivBrushKey = switch ($niv.Key) {
                'Seguros'       { 'ok' }
                'RiesgoMedio'   { 'warn' }
                'RiesgoCritico' { 'bad' }
                default         { 'info' }
            }

            $hdr = New-Object System.Windows.Controls.TextBlock
            $hdr.Text = "$($niv.Titulo) ($($niv.EstadoPerfil))"
            $hdr.FontSize = 13.5
            $hdr.FontWeight = 'SemiBold'
            $hdr.TextWrapping = 'Wrap'
            $hdr.Foreground = $window.FindResource($nivBrushKey)
            [void]$secStack.Children.Add($hdr)

            if ($niv.Subtitulo) {
                $sub = New-Object System.Windows.Controls.TextBlock
                $sub.Text = $niv.Subtitulo
                $sub.FontSize = 11.5
                $sub.Foreground = $brushInkDim
                $sub.TextWrapping = 'Wrap'
                $sub.Margin = New-Object System.Windows.Thickness(0, 2, 0, 8)
                [void]$secStack.Children.Add($sub)
            }

            foreach ($item in $niv.Items) {
                $cb = New-Object System.Windows.Controls.CheckBox
                $badgeTxt = if ($item.Completo) { "[Activo]" } elseif ($item.Parcial) { "[Parcial]" } else { "" }
                $rebMark  = if ($item.RequiereReinicio) { " (R)" } else { "" }
                $cb.Content = if ($badgeTxt) { "$badgeTxt $($item.Nombre)$rebMark" } else { "$($item.Nombre)$rebMark" }
                $cb.IsChecked = $false
                $cb.Tag = $item
                $rebTip = if ($item.RequiereReinicio) { "`n[Requiere reiniciar Windows para efecto completo]" } else { "" }
                $cb.ToolTip = "Estado actual: $($item.EstadoTexto)$rebTip`n`n$($item.Descripcion)`n`nAdvertencia: $($item.Advertencia)"
                $cb.Foreground = if ($item.Completo) {
                    $brushOk
                } elseif ($item.Parcial) {
                    $brushWarn
                } else {
                    $brushInk
                }

                $cb.Add_MouseEnter({
                    $info = $this.Tag
                    $TxtTweaksHint.Text = "[$($info.EstadoTexto)] $($info.Descripcion) · Advertencia: $($info.Advertencia)"
                })

                $cb.Add_Checked($UpdateSelectionCounter)
                $cb.Add_Unchecked($UpdateSelectionCounter)

                $script:TweakCheckboxes[$item.Id] = $cb
                [void]$secStack.Children.Add($cb)
            }

            $secCard.Child = $secStack
            [void]$targetPanel.Children.Add($secCard)
            if ($useCol1) { $col1ItemsCount += $niv.Items.Count } else { $col2ItemsCount += $niv.Items.Count }
        }
        & $UpdateSelectionCounter
    }

    $ApplySoftwareFilter = {
        if ($script:SuppressSwFilter) { return }
        $query = if ($TxtBuscarSoftware -and $TxtBuscarSoftware.Text) { $TxtBuscarSoftware.Text.Trim() } else { '' }
        $selCat = 'Todas las categorías'
        if ($CmbCategoriaSoftware -and $CmbCategoriaSoftware.SelectedItem) {
            $selCat = [string]$CmbCategoriaSoftware.SelectedItem
        }

        $visibleTotal = 0
        foreach ($grp in $script:SoftwareGroupsUi) {
            $catMatch = ($selCat -eq 'Todas las categorías' -or $grp.Category -eq $selCat)
            $grpVisible = 0
            foreach ($entry in $grp.Items) {
                $p = $entry.Pkg
                $textMatch = (-not $query) -or
                    ($p.Nombre -like "*$query*") -or
                    ($p.Id -like "*$query*") -or
                    ($p.Categoria -like "*$query*") -or
                    ($p.Descripcion -like "*$query*")
                $showItem = ($catMatch -and $textMatch)
                $entry.CheckBox.Visibility = if ($showItem) { 'Visible' } else { 'Collapsed' }
                if ($showItem) {
                    $grpVisible++
                    $visibleTotal++
                }
            }
            $grp.Container.Visibility = if ($grpVisible -gt 0) { 'Visible' } else { 'Collapsed' }
        }
        if ($TxtSoftwareHint -and ($query -or $selCat -ne 'Todas las categorías')) {
            $TxtSoftwareHint.Text = "Mostrando $visibleTotal programa(s) coincidentes."
        }
    }

    $RefreshSoftwareUi = {
        $PanelSoftwareKits.Children.Clear()
        $PanelSoftwareCol1.Children.Clear()
        $PanelSoftwareCol2.Children.Clear()
        $script:SoftwareCheckboxes.Clear()
        $script:SoftwareGroupsUi = @()

        if (-not (Get-Command Get-SoftwareCatalogWithStatus -ErrorAction SilentlyContinue)) { return }
        $wingetOk = Test-WingetAvailable
        $swList = Get-SoftwareCatalogWithStatus
        $kits   = if (Get-Command Get-SoftwareKits -ErrorAction SilentlyContinue) { Get-SoftwareKits } else { @() }
        $grupos = @($swList | Group-Object Categoria)

        if ($CmbCategoriaSoftware) {
            $prevCat = if ($CmbCategoriaSoftware.SelectedItem) { [string]$CmbCategoriaSoftware.SelectedItem } else { 'Todas las categorías' }
            $script:SuppressSwFilter = $true
            $CmbCategoriaSoftware.Items.Clear()
            [void]$CmbCategoriaSoftware.Items.Add('Todas las categorías')
            foreach ($g in $grupos) {
                [void]$CmbCategoriaSoftware.Items.Add([string]$g.Name)
            }
            $idxRestore = $CmbCategoriaSoftware.Items.IndexOf($prevCat)
            $CmbCategoriaSoftware.SelectedIndex = if ($idxRestore -ge 0) { $idxRestore } else { 0 }
            $script:SuppressSwFilter = $false
        }

        if (-not $wingetOk) {
            $TxtSoftwareHint.Text = "Microsoft WinGet no está instalado. Instala 'App Installer' desde Microsoft Store."
        }

        $secBtnStyle = $window.FindResource("SecondaryButton")
        foreach ($kit in $kits) {
            $btnKit = New-Object System.Windows.Controls.Button
            $btnKit.Content = $kit.Nombre
            $btnKit.Style = $secBtnStyle
            $btnKit.Tag = @($kit.Paquetes)
            $btnKit.ToolTip = $kit.Descripcion
            $btnKit.Add_Click({
                $kitIds = @($this.Tag)
                foreach ($kv in $script:SoftwareCheckboxes.GetEnumerator()) {
                    if ($kv.Key -in $kitIds -and -not $kv.Value.Tag.Instalado) {
                        $kv.Value.IsChecked = $true
                    }
                }
                & $UpdateSoftwareCounter
            })
            [void]$PanelSoftwareKits.Children.Add($btnKit)
        }

        $brushGold   = $window.FindResource("gold")
        $brushOk     = $window.FindResource("ok")
        $brushInk    = $window.FindResource("ink")
        $brushPanel2 = $window.FindResource("panel2")
        $hasIconFn   = [bool](Get-Command New-SoftwareIconBadge -ErrorAction SilentlyContinue)
        $col1Count   = 0
        $col2Count   = 0

        foreach ($g in $grupos) {
            $useCol1 = ($col1Count -le $col2Count)
            $targetPanel = if ($useCol1) { $PanelSoftwareCol1 } else { $PanelSoftwareCol2 }
            $grpContainer = New-Object System.Windows.Controls.StackPanel
            $grpContainer.Margin = New-Object System.Windows.Thickness(0, 0, 0, 14)

            $hdr = New-Object System.Windows.Controls.TextBlock
            $hdr.Text = "$($g.Name) ($($g.Group.Count))"
            $hdr.FontSize = 13.5
            $hdr.FontWeight = 'SemiBold'
            $hdr.Foreground = $brushGold
            $hdr.Margin = New-Object System.Windows.Thickness(0, 0, 0, 6)
            [void]$grpContainer.Children.Add($hdr)

            $grpItems = @()
            foreach ($pkg in $g.Group) {
                $cb = New-Object System.Windows.Controls.CheckBox
                $cb.IsChecked = $false
                $cb.Tag = $pkg
                $cb.Margin = New-Object System.Windows.Thickness(0, 4, 0, 4)
                $cb.ToolTip = "WinGet ID: $($pkg.Id)`nCategoría: $($pkg.Categoria)`nEstado: $($pkg.EstadoTexto)`n`n$($pkg.Descripcion)"

                $rowPanel = New-Object System.Windows.Controls.StackPanel
                $rowPanel.Orientation = 'Horizontal'
                $rowPanel.VerticalAlignment = 'Center'

                if ($hasIconFn) {
                    $iconEl = New-SoftwareIconBadge -PackageId $pkg.Id -Category $pkg.Categoria
                    [void]$rowPanel.Children.Add($iconEl)
                }

                $lblName = New-Object System.Windows.Controls.TextBlock
                $lblName.Text = $pkg.Nombre
                $lblName.VerticalAlignment = 'Center'
                $lblName.FontSize = 12.5
                $lblName.FontWeight = if ($pkg.Instalado) { 'SemiBold' } else { 'Normal' }
                $lblName.Foreground = if ($pkg.Instalado) { $brushOk } else { $brushInk }
                [void]$rowPanel.Children.Add($lblName)

                if ($pkg.Instalado) {
                    $pill = New-Object System.Windows.Controls.Border
                    $pill.Background = $brushPanel2
                    $pill.BorderBrush = $brushOk
                    $pill.BorderThickness = New-Object System.Windows.Thickness(1)
                    $pill.CornerRadius = New-Object System.Windows.CornerRadius(4)
                    $pill.Padding = New-Object System.Windows.Thickness(6, 1, 6, 1)
                    $pill.Margin = New-Object System.Windows.Thickness(8, 0, 0, 0)
                    $pill.VerticalAlignment = 'Center'

                    $pillTxt = New-Object System.Windows.Controls.TextBlock
                    $pillTxt.Text = "Instalado"
                    $pillTxt.FontSize = 10.5
                    $pillTxt.FontWeight = 'SemiBold'
                    $pillTxt.Foreground = $brushOk
                    $pill.Child = $pillTxt
                    [void]$rowPanel.Children.Add($pill)
                }

                $cb.Content = $rowPanel

                $cb.Add_MouseEnter({
                    $p = $this.Tag
                    $TxtSoftwareHint.Text = "[$($p.Id)] $($p.Descripcion)"
                })
                $cb.Add_Checked($UpdateSoftwareCounter)
                $cb.Add_Unchecked($UpdateSoftwareCounter)

                $script:SoftwareCheckboxes[$pkg.Id] = $cb
                [void]$grpContainer.Children.Add($cb)
                $grpItems += @{ Pkg = $pkg; CheckBox = $cb }
            }
            [void]$targetPanel.Children.Add($grpContainer)
            $script:SoftwareGroupsUi += @{ Category = [string]$g.Name; Container = $grpContainer; Items = $grpItems }
            if ($useCol1) { $col1Count += $g.Group.Count } else { $col2Count += $g.Group.Count }
        }
        & $ApplySoftwareFilter
        & $UpdateSoftwareCounter
    }

    $RefreshHistoryUi = {
        $histPath = Get-DefaultHistoryPath
        $history = @(Get-HistoryEntries $histPath)
        $comp = @(Get-ComparisonData $history | Select-Object Metrica, Inicial, Antes, FechaAntes, Ahora, Diferencia)
        $GridComparativa.ItemsSource = $comp
        if ($TxtEmptyComparativa) {
            $TxtEmptyComparativa.Visibility = if ($comp.Count -eq 0) { 'Visible' } else { 'Collapsed' }
        }

        $ultimas = @($history | Select-Object -Last 10 | ForEach-Object {
            $fFmt = $_.Fecha
            try { $fFmt = ([datetime]$_.Fecha).ToString('dd/MM/yyyy HH:mm') } catch {}
            $bootCol = if ($_.PSObject.Properties['TiempoArranqueSeg'] -and $null -ne $_.TiempoArranqueSeg) { "$($_.TiempoArranqueSeg) s" } else { "-" }
            [PSCustomObject]@{
                Fecha       = $fFmt
                Etapa       = if ($_.PSObject.Properties['Etiqueta'] -and $_.Etiqueta) { $_.Etiqueta } else { "General" }
                Arranque    = $bootCol
                CPU_Reposo  = if ($null -ne $_.CpuReposoPromedio) { "$($_.CpuReposoPromedio)%" } else { "-" }
                RAM_Uso     = if ($null -ne $_.RamUsoGB) { "$($_.RamUsoGB) GB ($($_.RamUsoPctPromedio)%)" } else { "-" }
                Procesos    = if ($null -ne $_.ProcesosPromedio) { $_.ProcesosPromedio } else { "-" }
                Disco_Libre = if ($null -ne $_.EspacioLibreC_GB) { "$($_.EspacioLibreC_GB) GB" } else { "-" }
                Sin_Firma   = if ($null -ne $_.ItemsSospechosos) { $_.ItemsSospechosos } else { "-" }
                Amenazas    = if ($null -ne $_.AmenazasDefender) { $_.AmenazasDefender } else { "-" }
            }
        })
        $GridHistorial.ItemsSource = $ultimas
        if ($TxtEmptyHistorial) {
            $TxtEmptyHistorial.Visibility = if ($ultimas.Count -eq 0) { 'Visible' } else { 'Collapsed' }
        }
    }

    $RefreshPanelUi = {
        $brushInk    = $window.FindResource("ink")
        $brushInkDim = $window.FindResource("inkDim")
        $brushGold   = $window.FindResource("gold")
        $brushOk     = $window.FindResource("ok")
        $brushWarn   = $window.FindResource("warn")
        $brushBad    = $window.FindResource("bad")

        if ($TxtPanelEquipo)    { $TxtPanelEquipo.Text    = $env:COMPUTERNAME; $TxtPanelEquipo.Foreground = $brushInk }
        if ($TxtPanelEquipoSub) { $TxtPanelEquipoSub.Text = "Usuario: $env:USERNAME · v$ScriptVersion" }

        $histPath = Get-DefaultHistoryPath
        $history  = @(Get-HistoryEntries $histPath)
        $entradas = @($history | Where-Object { $_.PSObject.Properties['Etiqueta'] -and $_.Etiqueta -like 'Entrada*' })
        if ($TxtPanelEntrada) {
            if ($entradas.Count -gt 0) {
                $TxtPanelEntrada.Text = "Registrada"
                $TxtPanelEntrada.Foreground = $brushOk
                $fEnt = $entradas[-1].Fecha
                try { $fEnt = ([datetime]$entradas[-1].Fecha).ToString('dd/MM/yyyy HH:mm') } catch {}
                if ($TxtPanelEntradaSub) { $TxtPanelEntradaSub.Text = "Última medición: $fEnt" }
            } else {
                $TxtPanelEntrada.Text = "Pendiente"
                $TxtPanelEntrada.Foreground = $brushWarn
                if ($TxtPanelEntradaSub) { $TxtPanelEntradaSub.Text = "Ejecuta Recepción (Entrada) en Diagnóstico" }
            }
        }

        if ($TxtPanelCorridas) {
            $TxtPanelCorridas.Text = "$($history.Count)"
            $TxtPanelCorridas.Foreground = if ($history.Count -gt 0) { $brushInk } else { $brushInkDim }
            if ($TxtPanelCorridasSub) {
                if ($history.Count -gt 0) {
                    $ult = $history[-1]
                    $fUlt = $ult.Fecha
                    try { $fUlt = ([datetime]$ult.Fecha).ToString('dd/MM/yyyy HH:mm') } catch {}
                    $etqUlt = if ($ult.PSObject.Properties['Etiqueta'] -and $ult.Etiqueta) { $ult.Etiqueta } else { "General" }
                    $TxtPanelCorridasSub.Text = "Última: $etqUlt ($fUlt)"
                } else {
                    $TxtPanelCorridasSub.Text = "Sin diagnósticos previos"
                }
            }
        }

        $twSt = Get-AllTweaksStatus
        if ($TxtPanelTweaks) {
            if ($twSt) {
                $actTot = @($twSt.Tweaks | Where-Object Activo).Count
                $TxtPanelTweaks.Text = "$actTot de $($twSt.Tweaks.Count) activos"
                $TxtPanelTweaks.Foreground = if ($actTot -gt 0) { $brushGold } else { $brushInk }
                if ($TxtPanelTweaksSub) {
                    $resSec = @($twSt.Niveles | ForEach-Object { "$($_.Key): $($_.Activos)/$($_.Total)" }) -join ' · '
                    $TxtPanelTweaksSub.Text = $resSec
                }
            } else {
                $TxtPanelTweaks.Text = "No disponible"
                $TxtPanelTweaks.Foreground = $brushInkDim
            }
        }

        if ($TxtPanelReinicio) {
            $rb = if (Get-Command Test-SystemRebootPending -ErrorAction SilentlyContinue) {
                Test-SystemRebootPending
            } else {
                @{ Pendiente = $false; Detalle = "No consultado" }
            }
            if ($rb.Pendiente) {
                $TxtPanelReinicio.Text = "Reinicio requerido"
                $TxtPanelReinicio.Foreground = $brushWarn
                if ($TxtPanelReinicioSub) { $TxtPanelReinicioSub.Text = $rb.Detalle }
            } else {
                $TxtPanelReinicio.Text = "Al día"
                $TxtPanelReinicio.Foreground = $brushOk
                if ($TxtPanelReinicioSub) { $TxtPanelReinicioSub.Text = "Sin reinicios pendientes del sistema" }
            }
        }

        if ($TxtPanelWinget) {
            $wgOk = (Get-Command Test-WingetAvailable -ErrorAction SilentlyContinue) -and (Test-WingetAvailable)
            if ($wgOk) {
                $TxtPanelWinget.Text = "Disponible"
                $TxtPanelWinget.Foreground = $brushOk
                if ($TxtPanelWingetSub) { $TxtPanelWingetSub.Text = "Listo para instalar, actualizar o desinstalar" }
            } else {
                $TxtPanelWinget.Text = "No detectado"
                $TxtPanelWinget.Foreground = $brushBad
                if ($TxtPanelWingetSub) { $TxtPanelWingetSub.Text = "Instala App Installer desde Microsoft Store" }
            }
        }
    }

    $SetActiveTab = {
        param($ActiveName)
        if ($ViewPanel) { $ViewPanel.Visibility = if ($ActiveName -eq 'Panel') { 'Visible' } else { 'Collapsed' } }
        $ViewSondeo.Visibility      = if ($ActiveName -eq 'Sondeo')      { 'Visible' } else { 'Collapsed' }
        $ViewTweaks.Visibility      = if ($ActiveName -eq 'Tweaks')      { 'Visible' } else { 'Collapsed' }
        $ViewSoftware.Visibility    = if ($ActiveName -eq 'Software')    { 'Visible' } else { 'Collapsed' }
        $ViewComparativa.Visibility = if ($ActiveName -eq 'Comparativa') { 'Visible' } else { 'Collapsed' }

        $brushGold  = $window.FindResource("gold")
        $brushInk   = $window.FindResource("ink")
        $brushLine  = $window.FindResource("line")
        $brushTrans = [System.Windows.Media.Brushes]::Transparent
        $brushWhite = [System.Windows.Media.Brushes]::White
        foreach ($pair in @(
            @{ Btn = $BtnTabPanel;       Name = 'Panel' },
            @{ Btn = $BtnTabSondeo;      Name = 'Sondeo' },
            @{ Btn = $BtnTabTweaks;      Name = 'Tweaks' },
            @{ Btn = $BtnTabSoftware;    Name = 'Software' },
            @{ Btn = $BtnTabComparativa; Name = 'Comparativa' }
        )) {
            if (-not $pair.Btn) { continue }
            $isAct = ($ActiveName -eq $pair.Name)
            $pair.Btn.Background  = if ($isAct) { $brushGold }  else { $brushTrans }
            $pair.Btn.Foreground  = if ($isAct) { $brushWhite } else { $brushInk }
            $pair.Btn.BorderBrush = if ($isAct) { $brushGold }  else { $brushLine }
        }
    }

    if ($BtnTabPanel) {
        $BtnTabPanel.Add_Click({
            if (-not $script:BgTask.Busy) { & $RefreshPanelUi }
            & $SetActiveTab 'Panel'
        })
    }
    if ($BtnRefrescarPanel) {
        $BtnRefrescarPanel.Add_Click({
            & $RefreshPanelUi
            $TxtStatusBar.Text = "Panel actualizado."
        })
    }

    $BtnTabSondeo.Add_Click({ & $SetActiveTab 'Sondeo' })
    $BtnTabTweaks.Add_Click({
        if (-not $script:BgTask.Busy) { & $RefreshTweaksUi }
        & $SetActiveTab 'Tweaks'
    })
    $BtnTabSoftware.Add_Click({
        if (-not $script:BgTask.Busy) { & $RefreshSoftwareUi }
        & $SetActiveTab 'Software'
    })
    $BtnTabComparativa.Add_Click({
        if (-not $script:BgTask.Busy) { & $RefreshHistoryUi }
        & $SetActiveTab 'Comparativa'
    })

    # Presets Vista 2: Diagnostico
    $BtnPresetEntrada.Add_Click({
        $ChkHardware.IsChecked = $true; $ChkNetwork.IsChecked = $true; $ChkPersistence.IsChecked = $true
        $ChkAntivirus.IsChecked = $true; $ChkSystemState.IsChecked = $true; $ChkDefender.IsChecked = $true
        $ChkBenchmark.IsChecked = $true; $ChkRestorePoint.IsChecked = $true
        $CmbEtiqueta.SelectedIndex = 1
        $TxtStatusBar.Text = "Perfil seleccionado: Recepción (Entrada)"
    })
    $BtnPresetSalida.Add_Click({
        $ChkHardware.IsChecked = $true; $ChkNetwork.IsChecked = $true; $ChkPersistence.IsChecked = $true
        $ChkAntivirus.IsChecked = $true; $ChkSystemState.IsChecked = $true; $ChkDefender.IsChecked = $false
        $ChkBenchmark.IsChecked = $true; $ChkRestorePoint.IsChecked = $false
        $CmbEtiqueta.SelectedIndex = 2
        $TxtStatusBar.Text = "Perfil seleccionado: Entrega (Salida)"
    })
    $BtnPresetRapido.Add_Click({
        $ChkHardware.IsChecked = $true; $ChkNetwork.IsChecked = $true; $ChkPersistence.IsChecked = $true
        $ChkAntivirus.IsChecked = $true; $ChkSystemState.IsChecked = $true; $ChkDefender.IsChecked = $false
        $ChkBenchmark.IsChecked = $false; $ChkRestorePoint.IsChecked = $false
        $CmbEtiqueta.SelectedIndex = 0
        $TxtStatusBar.Text = "Perfil seleccionado: Chequeo Express"
    })
    $BtnPresetSoloBm.Add_Click({
        $ChkHardware.IsChecked = $false; $ChkNetwork.IsChecked = $false; $ChkPersistence.IsChecked = $false
        $ChkAntivirus.IsChecked = $false; $ChkSystemState.IsChecked = $false; $ChkDefender.IsChecked = $false
        $ChkBenchmark.IsChecked = $true; $ChkRestorePoint.IsChecked = $false
        $CmbEtiqueta.SelectedIndex = 3
        $TxtStatusBar.Text = "Perfil seleccionado: Solo Reposo (60s)"
    })

    $BtnEjecutarSondeo.Add_Click({
        $anyChecked = ($ChkHardware.IsChecked -or $ChkNetwork.IsChecked -or $ChkPersistence.IsChecked -or $ChkAntivirus.IsChecked -or $ChkSystemState.IsChecked -or $ChkDefender.IsChecked -or $ChkBenchmark.IsChecked)
        if (-not $anyChecked) {
            [System.Windows.MessageBox]::Show("Selecciona al menos un módulo de auditoría antes de iniciar.", "SysVanguard", 'OK', 'Information') | Out-Null
            return
        }

        $etq = if ($CmbEtiqueta.SelectedItem) { $CmbEtiqueta.SelectedItem.Content.ToString() } else { "Diagnostico Rapido" }
        $TxtLogSondeo.Text = "=== Iniciando diagnóstico [$etq] ($(Get-Date -Format 'HH:mm:ss')) ===`r`n"

        $argsSondeo = @{
            Etiqueta      = $etq
            ScriptVersion = $ScriptVersion
            RestorePoint  = [bool]$ChkRestorePoint.IsChecked
            Hardware      = [bool]$ChkHardware.IsChecked
            Network       = [bool]$ChkNetwork.IsChecked
            Persistence   = [bool]$ChkPersistence.IsChecked
            Antivirus     = [bool]$ChkAntivirus.IsChecked
            SystemState   = [bool]$ChkSystemState.IsChecked
            Defender      = [bool]$ChkDefender.IsChecked
            Benchmark     = [bool]$ChkBenchmark.IsChecked
        }

        $workerSondeo = {
            param($RootPath, $Cfg, $Queue)
            $coreMod = Join-Path $RootPath "modules\Core\Storage.psm1"
            if (Test-Path -LiteralPath $coreMod) { Import-Module $coreMod -Force -WarningAction SilentlyContinue }
            Get-ChildItem "$RootPath\modules\*.psm1" -Recurse | Where-Object { $_.Name -notin @('Storage.psm1', 'Gui.psm1', 'Icons.psm1') } | ForEach-Object {
                Import-Module $_.FullName -Force -WarningAction SilentlyContinue
            }

            $rep = [ordered]@{ Etiqueta = $Cfg.Etiqueta }

            if ($Cfg.RestorePoint) {
                $Queue.Enqueue("Verificando punto de restauración...")
                $rep.RestorePoint = Ensure-RestorePoint -Forzar
            } else {
                $rep.RestorePoint = [ordered]@{ Status = "Omitido desde GUI" }
            }

            if ($Cfg.Hardware) {
                $Queue.Enqueue("Analizando hardware, SMART y controladores...")
                $rep.Hardware = Get-HardwareStatus
            }
            if ($Cfg.Network) {
                $Queue.Enqueue("Analizando red, DNS y archivo hosts...")
                $rep.NetworkAudit = Get-NetworkAndHostsAudit
            }
            if ($Cfg.Persistence) {
                $Queue.Enqueue("Analizando inicio automático y firmas digitales...")
                $rep.Persistence = Get-StartupAudit
            }
            if ($Cfg.Antivirus) {
                $Queue.Enqueue("Analizando estado del antivirus...")
                $rep.Antivirus = Get-InstalledAntivirus
            }
            if ($Cfg.SystemState) {
                $Queue.Enqueue("Analizando sistema, arranque, BSOD y programas...")
                $rep.SystemState    = Get-SystemState
                $rep.CriticalEvents = Get-CriticalEvents
                $rep.Programs       = Get-ProgramInventory
            }
            if ($Cfg.Defender) {
                $Queue.Enqueue("Ejecutando escaneo rápido con Windows Defender...")
                $rep.Defender = Invoke-DefenderScan
            }
            if ($Cfg.Benchmark) {
                $Queue.Enqueue("Midiendo consumo en reposo durante 60 segundos...")
                $rep.Benchmark = Measure-SystemBaseline -DurationSeconds 60 -IntervalSeconds 3
            }

            $Queue.Enqueue("Generando reporte HTML estándar...")
            $histPath = Save-History $rep $Cfg.ScriptVersion $Cfg.Etiqueta
            $outHtml  = New-HtmlReport $rep $histPath $Cfg.ScriptVersion
            return $outHtml
        }

        & $StartBackgroundWork "Ejecutando diagnóstico [$etq]..." $workerSondeo $argsSondeo $true {
            param($OutResult, $ErrMsg)
            $htmlPath = if ($OutResult) { ($OutResult | Select-Object -Last 1) } else { "" }
            $TxtLogSondeo.AppendText("`r`nDiagnóstico finalizado. Reporte guardado en: $htmlPath`r`n")
            $TxtLogSondeo.ScrollToEnd()
            & $RefreshHistoryUi
            & $RefreshPanelUi
        }
    })

    # Vista 3: Ajustes
    if ($BtnSubAjustesTodo)        { $BtnSubAjustesTodo.Add_Click({ $script:TweaksSubFilter = 'Todo'; & $RefreshTweaksUi }) }
    if ($BtnSubAjustesSistema)     { $BtnSubAjustesSistema.Add_Click({ $script:TweaksSubFilter = 'Sistema'; & $RefreshTweaksUi }) }
    if ($BtnSubAjustesNavegadores) { $BtnSubAjustesNavegadores.Add_Click({ $script:TweaksSubFilter = 'Navegadores'; & $RefreshTweaksUi }) }
    $BtnSelActivos.Add_Click({
        foreach ($kv in $script:TweakCheckboxes.GetEnumerator()) {
            $kv.Value.IsChecked = [bool]$kv.Value.Tag.Activo
        }
        & $UpdateSelectionCounter
    })
    $BtnSelNinguno.Add_Click({
        foreach ($kv in $script:TweakCheckboxes.GetEnumerator()) {
            $kv.Value.IsChecked = $false
        }
        & $UpdateSelectionCounter
    })
    $BtnRefrescarTweaks.Add_Click({
        & $RefreshTweaksUi
        $TxtStatusBar.Text = "Estado de ajustes actualizado."
    })

    $BtnAplicarTweaks.Add_Click({
        $seleccionados = @($script:TweakCheckboxes.Values | Where-Object { $_.IsChecked -eq $true } | ForEach-Object { $_.Tag })
        if ($seleccionados.Count -eq 0) {
            [System.Windows.MessageBox]::Show("Marca al menos un ajuste para aplicar.", "SysVanguard", 'OK', 'Information') | Out-Null
            return
        }

        $incluyeDism    = ($seleccionados.Id -contains 'WPFTweaksDiskCleanup')
        $requiereReboot = (@($seleccionados | Where-Object RequiereReinicio).Count -gt 0)
        $avisoDism      = if ($incluyeDism) { "`n`nAtención: marcaste 'Limpieza DISM /ResetBase'. Puede tardar de 15 a 45 minutos y es irreversible." } else { "" }

        $listaNombres = ($seleccionados | ForEach-Object { " - [$($_.NivelKey)] $($_.Nombre)" }) -join "`n"
        $msg = "Se aplicarán los siguientes $($seleccionados.Count) ajuste(s) con respaldo automático:`n`n$listaNombres$avisoDism`n`n¿Continuar?"
        $res = [System.Windows.MessageBox]::Show($msg, "Confirmar ajustes ($($seleccionados.Count))", 'YesNo', 'Question')
        if ($res -ne 'Yes') { return }

        $crearRp = $false
        if ((Get-Command Test-RestorePointToday -ErrorAction SilentlyContinue) -and -not (Test-RestorePointToday)) {
            $rpChoice = [System.Windows.MessageBox]::Show(
                "No se detectó un punto de restauración creado hoy.`n`n¿Deseas crear uno antes de aplicar los ajustes?`n(Sí = Crear punto y aplicar | No = Aplicar sin punto | Cancelar = Abortar)",
                "Punto de restauración preventivo",
                'YesNoCancel',
                'Question'
            )
            if ($rpChoice -eq 'Cancel') { return }
            $crearRp = ($rpChoice -eq 'Yes')
        }

        $itemsPayload = @($seleccionados | ForEach-Object { @{ Id = $_.Id; NivelKey = $_.NivelKey; Nombre = $_.Nombre } })
        $workerApply = {
            param($RootPath, $Cfg, $Queue)
            Import-Module (Join-Path $RootPath "modules\Core\Storage.psm1") -Force -WarningAction SilentlyContinue
            Import-Module (Join-Path $RootPath "modules\Actions\RestorePoint.psm1") -Force -WarningAction SilentlyContinue
            Import-Module (Join-Path $RootPath "modules\Actions\Tweaks.psm1") -Force -WarningAction SilentlyContinue

            if ($Cfg.CreateRestorePoint) {
                $Queue.Enqueue("Creando punto de restauración del sistema...")
                Ensure-RestorePoint -Forzar | Out-Null
            }

            $idx = 0
            $total = $Cfg.Items.Count
            foreach ($it in $Cfg.Items) {
                $idx++
                $Queue.Enqueue("Aplicando ($idx/$total): $($it.Nombre)...")
                Invoke-Tweak -TweakId $it.Id -NivelKey $it.NivelKey | Out-Null
            }
            return $Cfg.NeedsReboot
        }

        & $StartBackgroundWork "Aplicando $($seleccionados.Count) ajuste(s)..." $workerApply @{ Items = $itemsPayload; CreateRestorePoint = $crearRp; NeedsReboot = $requiereReboot } $false {
            param($OutResult, $ErrMsg)
            & $RefreshTweaksUi
            & $RefreshPanelUi
            $needRb = ($OutResult | Select-Object -Last 1) -eq $true
            $extraRb = if ($needRb) { "`n`nNota: al menos uno de los ajustes aplicados requiere reiniciar Windows para completar su efecto." } else { "" }
            if ($needRb) { $TxtStatusBar.Text = "Ajustes aplicados (reinicio pendiente)." }
            [System.Windows.MessageBox]::Show("Ajustes aplicados y respaldados correctamente.$extraRb", "SysVanguard", 'OK', 'Information') | Out-Null
        }
    })

    $BtnRevertirTweaks.Add_Click({
        $seleccionados = @($script:TweakCheckboxes.Values | Where-Object { $_.IsChecked -eq $true } | ForEach-Object { $_.Tag })
        if ($seleccionados.Count -eq 0) {
            [System.Windows.MessageBox]::Show("Marca los ajustes que deseas revertir a su estado original.", "SysVanguard", 'OK', 'Information') | Out-Null
            return
        }
        $listaNombres = ($seleccionados | ForEach-Object { " - [$($_.NivelKey)] $($_.Nombre)" }) -join "`n"
        $msg = "Se revertirán los siguientes $($seleccionados.Count) ajuste(s) a sus valores originales:`n`n$listaNombres`n`n¿Deseas continuar?"
        $res = [System.Windows.MessageBox]::Show($msg, "Confirmar reversión ($($seleccionados.Count))", 'YesNo', 'Warning')
        if ($res -ne 'Yes') { return }

        $itemsPayload = @($seleccionados | ForEach-Object { @{ Id = $_.Id; Nombre = $_.Nombre } })
        $workerUndo = {
            param($RootPath, $Cfg, $Queue)
            Import-Module (Join-Path $RootPath "modules\Core\Storage.psm1") -Force -WarningAction SilentlyContinue
            Import-Module (Join-Path $RootPath "modules\Actions\Tweaks.psm1") -Force -WarningAction SilentlyContinue

            $idx = 0
            $total = $Cfg.Items.Count
            foreach ($it in $Cfg.Items) {
                $idx++
                $Queue.Enqueue("Revirtiendo ($idx/$total): $($it.Nombre)...")
                Undo-Tweak -TweakId $it.Id | Out-Null
            }
            return $total
        }

        & $StartBackgroundWork "Revirtiendo $($seleccionados.Count) ajuste(s)..." $workerUndo @{ Items = $itemsPayload } $false {
            param($OutResult, $ErrMsg)
            & $RefreshTweaksUi
            & $RefreshPanelUi
            [System.Windows.MessageBox]::Show("Se revirtieron los ajustes seleccionados a su estado original.", "SysVanguard", 'OK', 'Information') | Out-Null
        }
    })

    $BtnRevertirTodo.Add_Click({
        $msg = "Esta acción restaurará todos los ajustes aplicados por SysVanguard a sus valores originales de Windows.`n`n¿Confirmas la reversión total?"
        $res = [System.Windows.MessageBox]::Show($msg, "Revertir todo a original", 'YesNo', 'Warning')
        if ($res -ne 'Yes') { return }

        $workerUndoAll = {
            param($RootPath, $Cfg, $Queue)
            Import-Module (Join-Path $RootPath "modules\Core\Storage.psm1") -Force -WarningAction SilentlyContinue
            Import-Module (Join-Path $RootPath "modules\Actions\Tweaks.psm1") -Force -WarningAction SilentlyContinue

            $stAll = Get-AllTweaksStatus
            foreach ($t in $stAll.Tweaks) {
                if ($t.Id -in @('WPFTweaksDeleteTempFiles', 'WPFTweaksDiskCleanup')) { continue }
                if ($t.Activo -or $t.TieneBackup) {
                    $Queue.Enqueue("Restaurando: $($t.Nombre)...")
                    Undo-Tweak -TweakId $t.Id | Out-Null
                }
            }
        }

        & $StartBackgroundWork "Restaurando valores originales..." $workerUndoAll @{} $false {
            param($OutResult, $ErrMsg)
            & $RefreshTweaksUi
            & $RefreshPanelUi
            [System.Windows.MessageBox]::Show("Todos los ajustes fueron restaurados a su estado original.", "SysVanguard", 'OK', 'Information') | Out-Null
        }
    })

    # Vista 4: Software (WinGet)
    if ($TxtBuscarSoftware)    { $TxtBuscarSoftware.Add_TextChanged($ApplySoftwareFilter) }
    if ($CmbCategoriaSoftware) { $CmbCategoriaSoftware.Add_SelectionChanged($ApplySoftwareFilter) }
    $BtnSwSelNinguno.Add_Click({
        foreach ($kv in $script:SoftwareCheckboxes.GetEnumerator()) {
            $kv.Value.IsChecked = $false
        }
        & $UpdateSoftwareCounter
    })
    $BtnRefrescarSoftware.Add_Click({
        & $RefreshSoftwareUi
        $TxtStatusBar.Text = "Catálogo de programas actualizado."
    })

    $RunSoftwareBatch = {
        param(
            [ValidateSet('install', 'upgrade', 'uninstall')]
            [string]$ActionMode
        )
        if (-not (Test-WingetAvailable)) {
            [System.Windows.MessageBox]::Show("Microsoft WinGet no está disponible en este equipo.", "WinGet no encontrado", 'OK', 'Warning') | Out-Null
            return
        }
        $selSw = @($script:SoftwareCheckboxes.Values | Where-Object { $_.IsChecked -eq $true } | ForEach-Object { $_.Tag })
        if ($selSw.Count -eq 0) {
            [System.Windows.MessageBox]::Show("Marca al menos un programa primero.", "SysVanguard", 'OK', 'Information') | Out-Null
            return
        }
        $verbUi = switch ($ActionMode) { 'install' { 'instalar' } 'upgrade' { 'actualizar' } 'uninstall' { 'desinstalar' } }
        $iconUi = if ($ActionMode -eq 'uninstall') { 'Warning' } else { 'Question' }
        $nombresSw = ($selSw | ForEach-Object { " - $($_.Nombre) ($($_.Id))" }) -join "`n"
        $res = [System.Windows.MessageBox]::Show("Se van a $verbUi los siguientes $($selSw.Count) programa(s):`n`n$nombresSw`n`n¿Continuar?", "Confirmar operación ($verbUi)", 'YesNo', $iconUi)
        if ($res -ne 'Yes') { return }

        $swPayload = @($selSw | ForEach-Object { @{ Id = $_.Id; Nombre = $_.Nombre } })
        $workerSw = {
            param($RootPath, $Cfg, $Queue)
            Import-Module (Join-Path $RootPath "modules\Core\Storage.psm1") -Force -WarningAction SilentlyContinue
            Import-Module (Join-Path $RootPath "modules\Actions\Software.psm1") -Force -WarningAction SilentlyContinue
            $idx = 0
            $tot = $Cfg.Packages.Count
            $okCount = 0
            $failures = [System.Collections.Generic.List[string]]::new()
            foreach ($pkg in $Cfg.Packages) {
                $idx++
                $Queue.Enqueue("Procesando [$($Cfg.Mode)] ($idx/$tot): $($pkg.Nombre)...")
                $r = switch ($Cfg.Mode) {
                    'install'   { Install-CuratedSoftware   -PackageId $pkg.Id }
                    'upgrade'   { Update-CuratedSoftware    -PackageId $pkg.Id }
                    'uninstall' { Uninstall-CuratedSoftware -PackageId $pkg.Id }
                }
                if ($r -and $r.Exito) {
                    $okCount++
                } else {
                    $motivo = if ($r -and $r.Mensaje) { $r.Mensaje } else { "Operación fallida" }
                    $failures.Add("$($pkg.Nombre): $motivo")
                }
            }
            return [PSCustomObject]@{
                OkCount  = $okCount
                Total    = $tot
                Verb     = $Cfg.Verb
                Failures = @($failures)
            }
        }

        & $StartBackgroundWork "Ejecutando WinGet ($verbUi $($selSw.Count) programa/s)..." $workerSw @{ Packages = $swPayload; Mode = $ActionMode; Verb = $verbUi } $false {
            param($OutResult, $ErrMsg)
            & $RefreshSoftwareUi
            $summaryObj = if ($OutResult) { ($OutResult | Select-Object -Last 1) } else { $null }
            if (-not $summaryObj) {
                $TxtStatusBar.Text = "Error ejecutando operación WinGet."
                [System.Windows.MessageBox]::Show("Ocurrió un error inesperado al ejecutar WinGet. $ErrMsg", "Error WinGet - SysVanguard", 'OK', 'Error') | Out-Null
                return
            }

            $okN   = [int]$summaryObj.OkCount
            $totN  = [int]$summaryObj.Total
            $fails = @($summaryObj.Failures)
            $vrb   = [string]$summaryObj.Verb

            if ($fails.Count -eq 0) {
                $TxtStatusBar.Text = "WinGet finalizado: $okN de $totN completados correctamente."
                [System.Windows.MessageBox]::Show("Operación completada con éxito ($okN de $totN programa(s) procesados).", "SysVanguard", 'OK', 'Information') | Out-Null
            } elseif ($okN -eq 0) {
                $TxtStatusBar.Text = "Error al $vrb ($($fails.Count) fallo/s)."
                $failTxt = ($fails | ForEach-Object { " - $_" }) -join "`n"
                [System.Windows.MessageBox]::Show(
                    "No se pudo $vrb $(if ($totN -eq 1) { 'el programa seleccionado' } else { 'ninguno de los programas seleccionados' }):`n`n$failTxt",
                    "Error al $vrb - SysVanguard",
                    'OK',
                    'Error'
                ) | Out-Null
            } else {
                $TxtStatusBar.Text = "Completado con errores ($okN exitosos, $($fails.Count) fallidos)."
                $failTxt = ($fails | ForEach-Object { " - $_" }) -join "`n"
                [System.Windows.MessageBox]::Show(
                    "Operación completada parcialmente ($okN de $totN exitosos).`n`nNo se pudieron procesar $($fails.Count) programa(s):`n$failTxt",
                    "Advertencia WinGet - SysVanguard",
                    'OK',
                    'Warning'
                ) | Out-Null
            }
        }
    }

    $BtnInstalarSoftware.Add_Click({ & $RunSoftwareBatch 'install' })
    $BtnActualizarSoftware.Add_Click({ & $RunSoftwareBatch 'upgrade' })
    $BtnDesinstalarSoftware.Add_Click({ & $RunSoftwareBatch 'uninstall' })

    $BtnRefrescarHist.Add_Click({ & $RefreshHistoryUi })

    # --- Menu Unificado: Opciones / Herramientas ---
    if ($BtnHerramientas -and $MenuHerramientas) {
        $BtnHerramientas.Add_Click({
            $MenuHerramientas.PlacementTarget = $BtnHerramientas
            $MenuHerramientas.Placement = [System.Windows.Controls.Primitives.PlacementMode]::Bottom
            $MenuHerramientas.IsOpen = $true
        })
    }

    if ($MenuAbrirReportes) {
        $MenuAbrirReportes.Add_Click({
            $desktopDir = [Environment]::GetFolderPath('Desktop')
            if (-not $desktopDir -or -not (Test-Path -LiteralPath $desktopDir)) {
                $desktopDir = Join-Path $env:USERPROFILE 'Desktop'
            }
            $dlg = New-Object Microsoft.Win32.OpenFileDialog
            $dlg.Title = "Abrir reporte HTML generado por SysVanguard"
            if (Test-Path -LiteralPath $desktopDir) { $dlg.InitialDirectory = $desktopDir }
            $dlg.Filter = "Reportes SysVanguard (*.html)|sysvanguard-*.html|Archivos HTML (*.html)|*.html"
            if ($dlg.ShowDialog() -eq $true -and $dlg.FileName) {
                Start-Process -FilePath $dlg.FileName
            }
        })
    }

    if ($MenuAbrirCarpetaReportes) {
        $MenuAbrirCarpetaReportes.Add_Click({
            $desktopDir = [Environment]::GetFolderPath('Desktop')
            if (-not $desktopDir -or -not (Test-Path -LiteralPath $desktopDir)) {
                $desktopDir = Join-Path $env:USERPROFILE 'Desktop'
            }
            if (Test-Path -LiteralPath $desktopDir) {
                Start-Process -FilePath 'explorer.exe' -ArgumentList "`"$desktopDir`""
            }
        })
    }

    if ($MenuAbrirCarpetaApp) {
        $MenuAbrirCarpetaApp.Add_Click({
            if (Test-Path -LiteralPath $rootDir) {
                Start-Process -FilePath 'explorer.exe' -ArgumentList "`"$rootDir`""
            }
        })
    }

    if ($MenuAbrirCarpetaDatos) {
        $MenuAbrirCarpetaDatos.Add_Click({
            $dDir = if (Get-Command Get-SysVanguardDataDir -ErrorAction SilentlyContinue) { Get-SysVanguardDataDir } else { Join-Path $env:ProgramData 'SondeoPC' }
            if (Test-Path -LiteralPath $dDir) {
                Start-Process -FilePath 'explorer.exe' -ArgumentList "`"$dDir`""
            } else {
                [System.Windows.MessageBox]::Show("La carpeta de datos ($dDir) aún no existe en este equipo.", "SysVanguard", 'OK', 'Information') | Out-Null
            }
        })
    }

    if ($MenuUbicacionArchivos) {
        $MenuUbicacionArchivos.Add_Click({
            $locs = if (Get-Command Get-SysVanguardLocations -ErrorAction SilentlyContinue) { Get-SysVanguardLocations } else {
                @{ ProgramaDir = $rootDir; DatosDir = (Join-Path $env:ProgramData 'SondeoPC'); ReportesDir = [Environment]::GetFolderPath('Desktop') }
            }
            $infoUbicacion = @(
                "SysVanguard no instala servicios en segundo plano, no se agrega al inicio de Windows y no crea claves propias en el Registro.",
                "",
                "Rutas utilizadas en este equipo:",
                "1. Programa: $($locs.ProgramaDir)",
                "2. Historial y respaldos de ajustes: $($locs.DatosDir)",
                "3. Reportes HTML generados: $($locs.ReportesDir)\sysvanguard-*.html"
            ) -join "`n"
            [System.Windows.MessageBox]::Show($infoUbicacion, "Ubicación de archivos - SysVanguard", 'OK', 'Information') | Out-Null
        })
    }

    if ($MenuEliminarSinRastro) {
        $MenuEliminarSinRastro.Add_Click({
            if ($script:BgTask.Busy) {
                [System.Windows.MessageBox]::Show("Espera a que termine la tarea actual antes de desinstalar.", "SysVanguard", 'OK', 'Warning') | Out-Null
                return
            }
            $locs = if (Get-Command Get-SysVanguardLocations -ErrorAction SilentlyContinue) { Get-SysVanguardLocations } else {
                @{ ProgramaDir = $rootDir; ProgramFilesDir = (Join-Path $env:ProgramFiles 'SysVanguard'); DatosDir = (Join-Path $env:ProgramData 'SondeoPC'); ReportesDir = [Environment]::GetFolderPath('Desktop') }
            }
            $twCheck = Get-AllTweaksStatus
            $actCount = if ($twCheck) { @($twCheck.Tweaks | Where-Object Activo).Count } else { 0 }
            $repsList = if ($locs.ReportesDir -and (Test-Path -LiteralPath $locs.ReportesDir)) {
                @(Get-ChildItem -LiteralPath $locs.ReportesDir -Filter 'sysvanguard-*.html' -File -ErrorAction SilentlyContinue)
            } else { @() }

            $msgConfirm = @(
                "Esta acción eliminará SysVanguard y sus archivos locales sin dejar rastro:",
                " - Carpeta instalada: $($locs.ProgramFilesDir)",
                " - Datos e historial: $($locs.DatosDir)",
                "",
                "¿Deseas continuar con la desinstalación limpia?"
            ) -join "`n"
            if ([System.Windows.MessageBox]::Show($msgConfirm, "Desinstalar SysVanguard sin rastro", 'YesNo', 'Warning') -ne 'Yes') {
                return
            }

            if ($actCount -gt 0) {
                $revChoice = [System.Windows.MessageBox]::Show(
                    "Hay $actCount ajuste(s) aplicados actualmente en este equipo.`n`n¿Deseas revertirlos a los valores originales de Windows antes de borrar los respaldos?`n(Sí = Revertir primero | No = Mantener ajustes aplicados | Cancelar = Abortar)",
                    "Ajustes activos detectados",
                    'YesNoCancel',
                    'Question'
                )
                if ($revChoice -eq 'Cancel') { return }
                if ($revChoice -eq 'Yes') {
                    foreach ($t in $twCheck.Tweaks) {
                        if ($t.Id -in @('WPFTweaksDeleteTempFiles', 'WPFTweaksDiskCleanup')) { continue }
                        if ($t.Activo -or $t.TieneBackup) {
                            Undo-Tweak -TweakId $t.Id | Out-Null
                        }
                    }
                }
            }

            $borrarReportes = $false
            if ($repsList.Count -gt 0) {
                $repChoice = [System.Windows.MessageBox]::Show(
                    "Se encontraron $($repsList.Count) reporte(s) HTML en el Escritorio.`n`n¿Deseas eliminarlos también? (Elige 'No' si quieres conservarlos).",
                    "Reportes en Escritorio",
                    'YesNo',
                    'Question'
                )
                $borrarReportes = ($repChoice -eq 'Yes')
            }

            [void](Remove-SysVanguardTraces -IncludeReports:$borrarReportes -ScheduleProgramRemoval)
            [System.Windows.MessageBox]::Show("Datos locales eliminados correctamente. La ventana se cerrará para completar la limpieza final.", "SysVanguard", 'OK', 'Information') | Out-Null
            $window.Close()
        })
    }

    if ($CmbTemaGui) {
        $CmbTemaGui.Add_SelectionChanged({
            if ($script:SuppressThemeEvent) { return }
            $selItem = $this.SelectedItem
            if (-not $selItem) { return }
            $chosen = if ($selItem -is [System.Windows.Controls.ComboBoxItem]) { [string]$selItem.Content } else { [string]$selItem }
            $normChosen = Set-GuiTheme -Window $window -ThemeName $chosen
            if ($TxtStatusBar) { $TxtStatusBar.Text = "Tema activo: $normChosen" }
        })
    }

    & $RefreshPanelUi
    & $RefreshTweaksUi
    & $RefreshSoftwareUi
    & $RefreshHistoryUi

    [void]$window.ShowDialog()
}

Export-ModuleMember -Function Show-SysVanguardGui, Get-WindowsDefaultGuiTheme, Set-GuiTheme, Save-GuiThemePreference
