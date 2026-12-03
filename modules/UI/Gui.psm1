<#
    Gui.psm1
    Controlador de la Interfaz Grafica Nativa (WPF) de SysVanguard.
    Carga la definicion declarativa desde 'modules/UI/MainWindow.xaml' y orquesta de forma
    asincrona (Runspace + DispatcherTimer) las 4 vistas:
      1. Sondeo y Benchmark
      2. Tweaks y Perfiles Reversibles (con aviso de reinicio requerido)
      3. Instalador de Software Esencial (WinGet)
      4. Comparativa Antes/Ahora e Historial (con DataGrid en modo oscuro nativo)
#>

if (-not (Get-Command ConvertTo-XmlSafe -ErrorAction SilentlyContinue)) {
    $coreStorage = Join-Path (Split-Path -Parent $PSScriptRoot) "Core\Storage.psm1"
    if (Test-Path -LiteralPath $coreStorage) {
        Import-Module $coreStorage -Force -WarningAction SilentlyContinue
    }
}

function Show-SysVanguardGui {
    param(
        [string]$ScriptVersion = "0.9.0"
    )

    $rootDir = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
    $xamlPath = Join-Path $PSScriptRoot "MainWindow.xaml"

    if (-not (Test-Path -LiteralPath $xamlPath)) {
        Write-Host "No se encontro el archivo de interfaz: $xamlPath" -ForegroundColor Red
        return
    }

    # WPF requiere hilo STA. Si se invoco desde un host MTA, relanzar de forma segura con -File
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

    $window.Title = "SysVanguard v$ScriptVersion - Suite Tecnica Windows (GUI)"
    $TxtVersionBadge = $window.FindName("TxtVersionBadge")
    $TxtMachineInfo  = $window.FindName("TxtMachineInfo")
    if ($TxtVersionBadge) { $TxtVersionBadge.Text = "v$ScriptVersion GUI" }
    if ($TxtMachineInfo)  { $TxtMachineInfo.Text  = "Equipo: $env:COMPUTERNAME" }

    # Pestanas y Vistas
    $BtnTabSondeo      = $window.FindName("BtnTabSondeo")
    $BtnTabTweaks      = $window.FindName("BtnTabTweaks")
    $BtnTabSoftware    = $window.FindName("BtnTabSoftware")
    $BtnTabComparativa = $window.FindName("BtnTabComparativa")

    $ViewSondeo        = $window.FindName("ViewSondeo")
    $ViewTweaks        = $window.FindName("ViewTweaks")
    $ViewSoftware      = $window.FindName("ViewSoftware")
    $ViewComparativa   = $window.FindName("ViewComparativa")

    $TxtProfileSummary = $window.FindName("TxtProfileSummary")
    $TxtStatusBar      = $window.FindName("TxtStatusBar")
    $PrgBusy           = $window.FindName("PrgBusy")
    $BtnCancelarTarea  = $window.FindName("BtnCancelarTarea")

    # Vista 1: Sondeo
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

    # Vista 2: Tweaks
    $PanelTweaksSeguros = $window.FindName("PanelTweaksSeguros")
    $PanelTweaksMedio   = $window.FindName("PanelTweaksMedio")
    $PanelTweaksCritico = $window.FindName("PanelTweaksCritico")
    $HdrNivel1          = $window.FindName("HdrNivel1")
    $HdrNivel2          = $window.FindName("HdrNivel2")
    $HdrNivel3          = $window.FindName("HdrNivel3")
    $BtnSelSeguros      = $window.FindName("BtnSelSeguros")
    $BtnSelMedio        = $window.FindName("BtnSelMedio")
    $BtnSelActivos      = $window.FindName("BtnSelActivos")
    $BtnSelNinguno      = $window.FindName("BtnSelNinguno")
    $BtnRefrescarTweaks = $window.FindName("BtnRefrescarTweaks")
    $BtnAplicarTweaks   = $window.FindName("BtnAplicarTweaks")
    $BtnRevertirTweaks  = $window.FindName("BtnRevertirTweaks")
    $BtnRevertirTodo    = $window.FindName("BtnRevertirTodo")
    $TxtTweaksHint      = $window.FindName("TxtTweaksHint")

    # Vista 3: Software (WinGet)
    $PanelSoftwareCol1    = $window.FindName("PanelSoftwareCol1")
    $PanelSoftwareCol2    = $window.FindName("PanelSoftwareCol2")
    $BtnSwSelBasico       = $window.FindName("BtnSwSelBasico")
    $BtnSwSelDiag         = $window.FindName("BtnSwSelDiag")
    $BtnSwSelNinguno      = $window.FindName("BtnSwSelNinguno")
    $BtnRefrescarSoftware = $window.FindName("BtnRefrescarSoftware")
    $BtnInstalarSoftware  = $window.FindName("BtnInstalarSoftware")
    $TxtSoftwareHint      = $window.FindName("TxtSoftwareHint")

    # Vista 4: Comparativa e Historial
    $BtnRefrescarHist   = $window.FindName("BtnRefrescarHist")
    $GridComparativa    = $window.FindName("GridComparativa")
    $GridHistorial      = $window.FindName("GridHistorial")

    $script:TweakCheckboxes    = @{}
    $script:SoftwareCheckboxes = @{}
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
        $BtnEjecutarSondeo.IsEnabled    = (-not $IsBusy)
        $BtnAplicarTweaks.IsEnabled     = (-not $IsBusy)
        $BtnRevertirTweaks.IsEnabled    = (-not $IsBusy)
        $BtnRevertirTodo.IsEnabled      = (-not $IsBusy)
        $BtnRefrescarTweaks.IsEnabled   = (-not $IsBusy)
        $BtnInstalarSoftware.IsEnabled  = (-not $IsBusy)
        $BtnRefrescarSoftware.IsEnabled = (-not $IsBusy)
        $PrgBusy.Visibility             = if ($IsBusy) { 'Visible' } else { 'Collapsed' }
        $BtnCancelarTarea.Visibility    = if ($IsBusy) { 'Visible' } else { 'Collapsed' }
        if ($StatusMessage) { $TxtStatusBar.Text = $StatusMessage }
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

        Write-Host "`n[GUI] $BusyStatus" -ForegroundColor Cyan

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

        # IMPORTANTE: NO usar .GetNewClosure() aqui, porque crea un modulo dinamico anonimo
        # donde $script:BgTask seria $null y el timer nunca detectaria IsCompleted!
        $timer.Add_Tick({
            $task = $script:BgTask
            if (-not $task -or -not $task.Busy) { return }

            # 1. Volcar mensajes de progreso hacia la GUI y la terminal en tiempo real
            $msg = $null
            while ($task.LogQueue -and $task.LogQueue.TryDequeue([ref]$msg)) {
                Write-Host "  $msg" -ForegroundColor Cyan
                if ($task.LogToSondeoBox) {
                    $TxtLogSondeo.AppendText("$msg`r`n")
                    $TxtLogSondeo.ScrollToEnd()
                }
                $TxtStatusBar.Text = $msg
            }

            # 2. Replicar Write-Host (Information), Warning y Error del Runspace a la terminal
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

            # 3. Detectar finalizacion del Runspace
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
                    # Drenar cualquier mensaje pendiente tras EndInvoke antes de liberar el Runspace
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
                    Write-Host "[GUI] Operacion detenida por el usuario." -ForegroundColor Yellow
                    & $SetUiBusy $false "Operacion detenida por el usuario."
                    if ($logToBox) { $TxtLogSondeo.AppendText("`r`n[CANCELADO] Tarea detenida por el usuario.`r`n") }
                } else {
                    $doneText = if ($hadError) { "Completado con aviso: $hadError" } else { "Operacion completada correctamente." }
                    Write-Host "[GUI] $doneText" -ForegroundColor $(if ($hadError) { 'Yellow' } else { 'Green' })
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
            $TxtStatusBar.Text = "Deteniendo tarea en segundo plano..."
            try { [void]$script:BgTask.PowerShell.BeginStop($null, $null) } catch {}
        }
    })

    $window.Add_Closing({
        if ($script:BgTask.Busy) {
            $res = [System.Windows.MessageBox]::Show(
                "Hay una operacion en curso en segundo plano. ¿Deseas detenerla y cerrar la ventana?",
                "Tarea en ejecucion - SysVanguard",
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
    })

    $UpdateSelectionCounter = {
        $marcados = @($script:TweakCheckboxes.Values | Where-Object { $_.IsChecked -eq $true }).Count
        $BtnAplicarTweaks.Content  = "Aplicar Marcados ($marcados)"
        $BtnRevertirTweaks.Content = "Revertir Marcados ($marcados)"
    }

    $UpdateSoftwareCounter = {
        $marcadosSw = @($script:SoftwareCheckboxes.Values | Where-Object { $_.IsChecked -eq $true }).Count
        $BtnInstalarSoftware.Content = "Instalar Seleccionados via WinGet ($marcadosSw)"
    }

    $RefreshTweaksUi = {
        $PanelTweaksSeguros.Children.Clear()
        $PanelTweaksMedio.Children.Clear()
        $PanelTweaksCritico.Children.Clear()
        $script:TweakCheckboxes.Clear()

        $st = Get-AllTweaksStatus
        if (-not $st) { return }

        $activosTotal = @($st.Tweaks | Where-Object Activo).Count
        $TxtProfileSummary.Text = "Tweaks activos en el PC: $activosTotal de $($st.Tweaks.Count)"

        foreach ($niv in $st.Niveles) {
            if ($niv.Key -eq 'Seguros')           { $HdrNivel1.Text = "NIVEL 1: SEGUROS [$($niv.EstadoPerfil)]" }
            elseif ($niv.Key -eq 'RiesgoMedio')   { $HdrNivel2.Text = "NIVEL 2: RIESGO MEDIO [$($niv.EstadoPerfil)]" }
            elseif ($niv.Key -eq 'RiesgoCritico') { $HdrNivel3.Text = "NIVEL 3: RIESGO CRITICO [$($niv.EstadoPerfil)]" }

            foreach ($item in $niv.Items) {
                $cb = New-Object System.Windows.Controls.CheckBox
                $badgeTxt = if ($item.Completo) { "[ACTIVO]" } elseif ($item.Parcial) { "[PARCIAL]" } else { "[INACTIVO]" }
                $rebMark  = if ($item.RequiereReinicio) { " (R)" } else { "" }
                $cb.Content = "$badgeTxt $($item.Nombre)$rebMark"
                $cb.IsChecked = $false
                $cb.Tag = $item
                $rebTip = if ($item.RequiereReinicio) { "`n[Requiere reiniciar Windows para efecto completo]" } else { "" }
                $cb.ToolTip = "Estado actual: $($item.EstadoTexto)$rebTip`n`n$($item.Descripcion)`n`nAdvertencia: $($item.Advertencia)"
                $cb.Foreground = if ($item.Completo) {
                    [System.Windows.Media.Brushes]::LightGreen
                } elseif ($item.Parcial) {
                    [System.Windows.Media.Brushes]::Gold
                } else {
                    [System.Windows.Media.Brushes]::LightGray
                }

                $cb.Add_MouseEnter({
                    $info = $this.Tag
                    $TxtTweaksHint.Text = "[$($info.EstadoTexto)] $($info.Descripcion) | Advertencia: $($info.Advertencia)"
                })

                $cb.Add_Checked($UpdateSelectionCounter)
                $cb.Add_Unchecked($UpdateSelectionCounter)

                $script:TweakCheckboxes[$item.Id] = $cb

                if ($niv.Key -eq 'Seguros')         { [void]$PanelTweaksSeguros.Children.Add($cb) }
                elseif ($niv.Key -eq 'RiesgoMedio') { [void]$PanelTweaksMedio.Children.Add($cb) }
                else                                { [void]$PanelTweaksCritico.Children.Add($cb) }
            }
        }
        & $UpdateSelectionCounter
    }

    $RefreshSoftwareUi = {
        $PanelSoftwareCol1.Children.Clear()
        $PanelSoftwareCol2.Children.Clear()
        $script:SoftwareCheckboxes.Clear()

        if (-not (Get-Command Get-SoftwareCatalogWithStatus -ErrorAction SilentlyContinue)) { return }
        $wingetOk = Test-WingetAvailable
        $swList = Get-SoftwareCatalogWithStatus
        $grupos = @($swList | Group-Object Categoria)

        if (-not $wingetOk) {
            $TxtSoftwareHint.Text = "[!] ATENCION: Microsoft WinGet no se detecto en este sistema. Instala 'Instalador de aplicacion' desde Microsoft Store."
        }

        $colIdx = 0
        foreach ($g in $grupos) {
            $targetPanel = if ($colIdx % 2 -eq 0) { $PanelSoftwareCol1 } else { $PanelSoftwareCol2 }
            $hdr = New-Object System.Windows.Controls.TextBlock
            $hdr.Text = $g.Name.ToUpper()
            $hdr.FontSize = 13
            $hdr.FontWeight = 'Bold'
            $hdr.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString("#58A6FF")
            $hdr.Margin = New-Object System.Windows.Thickness(0, $(if ($targetPanel.Children.Count -gt 0) { 12 } else { 0 }), 0, 6)
            [void]$targetPanel.Children.Add($hdr)

            foreach ($pkg in $g.Group) {
                $cb = New-Object System.Windows.Controls.CheckBox
                $stTag = if ($pkg.Instalado) { "[INSTALADO]" } else { "[DISPONIBLE]" }
                $cb.Content = "$stTag $($pkg.Nombre)"
                $cb.IsChecked = $false
                $cb.Tag = $pkg
                $cb.ToolTip = "WinGet ID: $($pkg.Id)`nEstado: $($pkg.EstadoTexto)`n`n$($pkg.Descripcion)"
                $cb.Foreground = if ($pkg.Instalado) { [System.Windows.Media.Brushes]::LightGreen } else { [System.Windows.Media.Brushes]::LightGray }

                $cb.Add_MouseEnter({
                    $p = $this.Tag
                    $TxtSoftwareHint.Text = "[$($p.Id)] $($p.Descripcion)"
                })
                $cb.Add_Checked($UpdateSoftwareCounter)
                $cb.Add_Unchecked($UpdateSoftwareCounter)

                $script:SoftwareCheckboxes[$pkg.Id] = $cb
                [void]$targetPanel.Children.Add($cb)
            }
            $colIdx++
        }
        & $UpdateSoftwareCounter
    }

    $RefreshHistoryUi = {
        $histPath = Get-DefaultHistoryPath
        $history = @(Get-HistoryEntries $histPath)
        $comp = @(Get-ComparisonData $history | Select-Object Metrica, Inicial, Antes, FechaAntes, Ahora, Diferencia)
        $GridComparativa.ItemsSource = $comp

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
    }

    $SetActiveTab = {
        param($ActiveName)
        $ViewSondeo.Visibility      = if ($ActiveName -eq 'Sondeo')      { 'Visible' } else { 'Collapsed' }
        $ViewTweaks.Visibility      = if ($ActiveName -eq 'Tweaks')      { 'Visible' } else { 'Collapsed' }
        $ViewSoftware.Visibility    = if ($ActiveName -eq 'Software')    { 'Visible' } else { 'Collapsed' }
        $ViewComparativa.Visibility = if ($ActiveName -eq 'Comparativa') { 'Visible' } else { 'Collapsed' }

        $brushActive   = [System.Windows.Media.BrushConverter]::new().ConvertFromString("#1F6FEB")
        $brushInactive = [System.Windows.Media.BrushConverter]::new().ConvertFromString("#21262D")
        $BtnTabSondeo.Background      = if ($ActiveName -eq 'Sondeo')      { $brushActive } else { $brushInactive }
        $BtnTabTweaks.Background      = if ($ActiveName -eq 'Tweaks')      { $brushActive } else { $brushInactive }
        $BtnTabSoftware.Background    = if ($ActiveName -eq 'Software')    { $brushActive } else { $brushInactive }
        $BtnTabComparativa.Background = if ($ActiveName -eq 'Comparativa') { $brushActive } else { $brushInactive }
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

    # Presets Vista 1
    $BtnPresetEntrada.Add_Click({
        $ChkHardware.IsChecked = $true; $ChkNetwork.IsChecked = $true; $ChkPersistence.IsChecked = $true
        $ChkAntivirus.IsChecked = $true; $ChkSystemState.IsChecked = $true; $ChkDefender.IsChecked = $true
        $ChkBenchmark.IsChecked = $true; $ChkRestorePoint.IsChecked = $true
        $CmbEtiqueta.SelectedIndex = 1
        $TxtStatusBar.Text = "Flujo seleccionado: Recepcion (Entrada / Antes)"
    })
    $BtnPresetSalida.Add_Click({
        $ChkHardware.IsChecked = $true; $ChkNetwork.IsChecked = $true; $ChkPersistence.IsChecked = $true
        $ChkAntivirus.IsChecked = $true; $ChkSystemState.IsChecked = $true; $ChkDefender.IsChecked = $false
        $ChkBenchmark.IsChecked = $true; $ChkRestorePoint.IsChecked = $false
        $CmbEtiqueta.SelectedIndex = 2
        $TxtStatusBar.Text = "Flujo seleccionado: Entrega (Salida / Despues)"
    })
    $BtnPresetRapido.Add_Click({
        $ChkHardware.IsChecked = $true; $ChkNetwork.IsChecked = $true; $ChkPersistence.IsChecked = $true
        $ChkAntivirus.IsChecked = $true; $ChkSystemState.IsChecked = $true; $ChkDefender.IsChecked = $false
        $ChkBenchmark.IsChecked = $false; $ChkRestorePoint.IsChecked = $false
        $CmbEtiqueta.SelectedIndex = 0
        $TxtStatusBar.Text = "Flujo seleccionado: Chequeo Express (~10 seg)"
    })
    $BtnPresetSoloBm.Add_Click({
        $ChkHardware.IsChecked = $false; $ChkNetwork.IsChecked = $false; $ChkPersistence.IsChecked = $false
        $ChkAntivirus.IsChecked = $false; $ChkSystemState.IsChecked = $false; $ChkDefender.IsChecked = $false
        $ChkBenchmark.IsChecked = $true; $ChkRestorePoint.IsChecked = $false
        $CmbEtiqueta.SelectedIndex = 3
        $TxtStatusBar.Text = "Flujo seleccionado: Solo Benchmark Pasivo en Reposo (60s)"
    })

    $BtnEjecutarSondeo.Add_Click({
        $anyChecked = ($ChkHardware.IsChecked -or $ChkNetwork.IsChecked -or $ChkPersistence.IsChecked -or $ChkAntivirus.IsChecked -or $ChkSystemState.IsChecked -or $ChkDefender.IsChecked -or $ChkBenchmark.IsChecked)
        if (-not $anyChecked) {
            [System.Windows.MessageBox]::Show("Selecciona al menos un modulo de auditoria antes de iniciar.", "SysVanguard", 'OK', 'Information') | Out-Null
            return
        }

        $etq = if ($CmbEtiqueta.SelectedItem) { $CmbEtiqueta.SelectedItem.Content.ToString() } else { "Diagnostico Rapido" }
        $TxtLogSondeo.Text = "=== Iniciando flujo [$etq] en segundo plano ($(Get-Date -Format 'HH:mm:ss')) ===`r`n"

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
            Get-ChildItem "$RootPath\modules\*.psm1" -Recurse | Where-Object { $_.Name -notin @('Storage.psm1', 'Gui.psm1') } | ForEach-Object {
                Import-Module $_.FullName -Force -WarningAction SilentlyContinue
            }

            $rep = [ordered]@{ Etiqueta = $Cfg.Etiqueta }

            if ($Cfg.RestorePoint) {
                $Queue.Enqueue("-> Verificando/creando Punto de Restauracion...")
                $rep.RestorePoint = Ensure-RestorePoint -Forzar
            } else {
                $rep.RestorePoint = [ordered]@{ Status = "Omitido desde GUI" }
            }

            if ($Cfg.Hardware) {
                $Queue.Enqueue("-> Auditando Hardware, Discos SMART, Drivers PnP y Bateria...")
                $rep.Hardware = Get-HardwareStatus
            }
            if ($Cfg.Network) {
                $Queue.Enqueue("-> Auditando Red, DNS, Proxy y archivo hosts...")
                $rep.NetworkAudit = Get-NetworkAndHostsAudit
            }
            if ($Cfg.Persistence) {
                $Queue.Enqueue("-> Auditando Persistencia (Arranque, Tareas, LOLBins y Firmas)...")
                $rep.Persistence = Get-StartupAudit
            }
            if ($Cfg.Antivirus) {
                $Queue.Enqueue("-> Consultando Antivirus (SecurityCenter2 decodificado)...")
                $rep.Antivirus = Get-InstalledAntivirus
            }
            if ($Cfg.SystemState) {
                $Queue.Enqueue("-> Consultando Arranque, BSOD, BitLocker, Salud CBS, Eventos e Inventario...")
                $rep.SystemState    = Get-SystemState
                $rep.CriticalEvents = Get-CriticalEvents
                $rep.Programs       = Get-ProgramInventory
            }
            if ($Cfg.Defender) {
                $Queue.Enqueue("-> Ejecutando Quick Scan con Windows Defender (MpCmdRun)...")
                $rep.Defender = Invoke-DefenderScan
            }
            if ($Cfg.Benchmark) {
                $Queue.Enqueue("-> Muestreando rendimiento pasivo en reposo (60 segundos - la ventana sigue activa)...")
                $rep.Benchmark = Measure-SystemBaseline -DurationSeconds 60 -IntervalSeconds 3
            }

            $Queue.Enqueue("-> Guardando historial y generando reporte HTML...")
            $histPath = Save-History $rep $Cfg.ScriptVersion $Cfg.Etiqueta
            $outHtml  = New-HtmlReport $rep $histPath $Cfg.ScriptVersion
            return $outHtml
        }

        & $StartBackgroundWork "Ejecutando sondeo [$etq]..." $workerSondeo $argsSondeo $true {
            param($OutResult, $ErrMsg)
            $htmlPath = if ($OutResult) { ($OutResult | Select-Object -Last 1) } else { "" }
            $TxtLogSondeo.AppendText("`r`n[COMPLETADO] Historial actualizado y reporte HTML abierto:`r`n$htmlPath`r`n")
            $TxtLogSondeo.ScrollToEnd()
            & $RefreshHistoryUi
        }
    })

    # Vista 2: Tweaks
    $BtnSelSeguros.Add_Click({
        foreach ($kv in $script:TweakCheckboxes.GetEnumerator()) {
            $tag = $kv.Value.Tag
            $kv.Value.IsChecked = ($tag.NivelKey -eq 'Seguros' -and -not $tag.Completo -and $tag.Id -ne 'WPFTweaksDeleteTempFiles')
        }
        & $UpdateSelectionCounter
    })
    $BtnSelMedio.Add_Click({
        foreach ($kv in $script:TweakCheckboxes.GetEnumerator()) {
            $tag = $kv.Value.Tag
            if ($tag.NivelKey -eq 'RiesgoMedio' -and -not $tag.Completo) {
                $kv.Value.IsChecked = $true
            }
        }
        & $UpdateSelectionCounter
    })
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
        $TxtStatusBar.Text = "Estado de Tweaks actualizado desde el Registro de Windows."
    })

    $BtnAplicarTweaks.Add_Click({
        $seleccionados = @($script:TweakCheckboxes.Values | Where-Object { $_.IsChecked -eq $true } | ForEach-Object { $_.Tag })
        if ($seleccionados.Count -eq 0) {
            [System.Windows.MessageBox]::Show("Marca al menos una casilla [X] de los ajustes que deseas aplicar.", "SysVanguard", 'OK', 'Information') | Out-Null
            return
        }

        $incluyeDism    = ($seleccionados.Id -contains 'WPFTweaksDiskCleanup')
        $requiereReboot = (@($seleccionados | Where-Object RequiereReinicio).Count -gt 0)
        $avisoDism      = if ($incluyeDism) { "`n`n[!] ATENCION: Marcaste 'Limpieza DISM /ResetBase'. Tarda de 15 a 45 minutos y es irreversible." } else { "" }

        $listaNombres = ($seleccionados | ForEach-Object { " - [$($_.NivelKey)] $($_.Nombre)" }) -join "`n"
        $msg = "Se aplicaran UNICAMENTE los siguientes $($seleccionados.Count) ajuste(s) marcados:`n`n$listaNombres$avisoDism`n`n(Con respaldo automatico en tweaks_state.json). ¿Continuar?"
        $res = [System.Windows.MessageBox]::Show($msg, "Confirmar Aplicacion ($($seleccionados.Count) ajustes)", 'YesNo', 'Question')
        if ($res -ne 'Yes') { return }

        $crearRp = $false
        if ((Get-Command Test-RestorePointToday -ErrorAction SilentlyContinue) -and -not (Test-RestorePointToday)) {
            $rpChoice = [System.Windows.MessageBox]::Show(
                "No se detecto un Punto de Restauracion creado el dia de hoy.`n`n¿Deseas crear un Punto de Restauracion antes de aplicar los tweaks?`n(Si = Crear punto y aplicar | No = Aplicar sin punto | Cancelar = Abortar)",
                "Punto de Restauracion Preventivo",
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
                $Queue.Enqueue("Creando Punto de Restauracion del Sistema...")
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
            $needRb = ($OutResult | Select-Object -Last 1) -eq $true
            $extraRb = if ($needRb) { "`n`n[i] AVISO: Al menos uno de los ajustes aplicados requiere REINICIAR Windows para surtir efecto completo." } else { "" }
            if ($needRb) { $TxtStatusBar.Text = "Tweaks aplicados OK | Pendiente reiniciar Windows para efecto completo." }
            [System.Windows.MessageBox]::Show("Se aplicaron y respaldaron los ajustes seleccionados correctamente.$extraRb", "SysVanguard", 'OK', 'Information') | Out-Null
        }
    })

    $BtnRevertirTweaks.Add_Click({
        $seleccionados = @($script:TweakCheckboxes.Values | Where-Object { $_.IsChecked -eq $true } | ForEach-Object { $_.Tag })
        if ($seleccionados.Count -eq 0) {
            [System.Windows.MessageBox]::Show("Marca las casillas [X] de los tweaks que deseas revertir a su estado original.", "SysVanguard", 'OK', 'Information') | Out-Null
            return
        }
        $listaNombres = ($seleccionados | ForEach-Object { " - [$($_.NivelKey)] $($_.Nombre)" }) -join "`n"
        $msg = "Se revertiran UNICAMENTE los siguientes $($seleccionados.Count) ajuste(s) a sus valores originales:`n`n$listaNombres`n`n¿Deseas continuar?"
        $res = [System.Windows.MessageBox]::Show($msg, "Confirmar Reversion ($($seleccionados.Count) ajustes)", 'YesNo', 'Warning')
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
            [System.Windows.MessageBox]::Show("Se revirtieron los ajustes seleccionados a su estado original.", "SysVanguard", 'OK', 'Information') | Out-Null
        }
    })

    $BtnRevertirTodo.Add_Click({
        $msg = "Esta accion desactivara TODOS los perfiles y restaurara los valores originales de Registro y Servicios.`n`n¿Confirmas la reversion total?"
        $res = [System.Windows.MessageBox]::Show($msg, "Reversion Total de Emergencia", 'YesNo', 'Warning')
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

        & $StartBackgroundWork "Ejecutando reversion total de perfiles..." $workerUndoAll @{} $false {
            param($OutResult, $ErrMsg)
            & $RefreshTweaksUi
            [System.Windows.MessageBox]::Show("Todos los perfiles fueron revertidos al estado original.", "SysVanguard", 'OK', 'Information') | Out-Null
        }
    })

    # Vista 3: Software (WinGet)
    $BtnSwSelBasico.Add_Click({
        $kitIds = @('7zip.7zip', 'VideoLAN.VLC', 'SumatraPDF.SumatraPDF', 'Microsoft.VCRedist.2015+.x64')
        foreach ($kv in $script:SoftwareCheckboxes.GetEnumerator()) {
            $kv.Value.IsChecked = ($kv.Key -in $kitIds -and -not $kv.Value.Tag.Instalado)
        }
        & $UpdateSoftwareCounter
    })
    $BtnSwSelDiag.Add_Click({
        $diagIds = @('CrystalDewWorld.CrystalDiskInfo', 'CPUID.HWMonitor')
        foreach ($kv in $script:SoftwareCheckboxes.GetEnumerator()) {
            if ($kv.Key -in $diagIds -and -not $kv.Value.Tag.Instalado) {
                $kv.Value.IsChecked = $true
            }
        }
        & $UpdateSoftwareCounter
    })
    $BtnSwSelNinguno.Add_Click({
        foreach ($kv in $script:SoftwareCheckboxes.GetEnumerator()) {
            $kv.Value.IsChecked = $false
        }
        & $UpdateSoftwareCounter
    })
    $BtnRefrescarSoftware.Add_Click({
        & $RefreshSoftwareUi
        $TxtStatusBar.Text = "Listado de software instalado actualizado."
    })

    $BtnInstalarSoftware.Add_Click({
        if (-not (Test-WingetAvailable)) {
            [System.Windows.MessageBox]::Show("Microsoft WinGet no esta disponible en este equipo.", "WinGet no encontrado", 'OK', 'Warning') | Out-Null
            return
        }
        $selSw = @($script:SoftwareCheckboxes.Values | Where-Object { $_.IsChecked -eq $true } | ForEach-Object { $_.Tag })
        if ($selSw.Count -eq 0) {
            [System.Windows.MessageBox]::Show("Marca al menos un programa para instalar.", "SysVanguard", 'OK', 'Information') | Out-Null
            return
        }
        $nombresSw = ($selSw | ForEach-Object { " - $($_.Nombre) ($($_.Id))" }) -join "`n"
        $res = [System.Windows.MessageBox]::Show("Se instalaran de forma silenciosa los siguientes $($selSw.Count) programa(s) via WinGet:`n`n$nombresSw`n`n¿Continuar?", "Confirmar Instalacion WinGet", 'YesNo', 'Question')
        if ($res -ne 'Yes') { return }

        $swPayload = @($selSw | ForEach-Object { @{ Id = $_.Id; Nombre = $_.Nombre } })
        $workerSw = {
            param($RootPath, $Cfg, $Queue)
            Import-Module (Join-Path $RootPath "modules\Actions\Software.psm1") -Force -WarningAction SilentlyContinue
            $idx = 0
            $tot = $Cfg.Packages.Count
            $okCount = 0
            foreach ($pkg in $Cfg.Packages) {
                $idx++
                $Queue.Enqueue("WinGet ($idx/$tot): Instalando $($pkg.Nombre)...")
                $r = Install-CuratedSoftware -PackageId $pkg.Id
                if ($r.Exito) { $okCount++ }
            }
            return "$okCount de $tot"
        }

        & $StartBackgroundWork "Instalando $($selSw.Count) programa(s) con WinGet..." $workerSw @{ Packages = $swPayload } $false {
            param($OutResult, $ErrMsg)
            & $RefreshSoftwareUi
            $resumenSw = if ($OutResult) { ($OutResult | Select-Object -Last 1) } else { "completado" }
            [System.Windows.MessageBox]::Show("Proceso WinGet finalizado ($resumenSw instalados correctamente).", "SysVanguard", 'OK', 'Information') | Out-Null
        }
    })

    $BtnRefrescarHist.Add_Click({ & $RefreshHistoryUi })

    & $RefreshTweaksUi
    & $RefreshSoftwareUi
    & $RefreshHistoryUi

    [void]$window.ShowDialog()
}

Export-ModuleMember -Function Show-SysVanguardGui
