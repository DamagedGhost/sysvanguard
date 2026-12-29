<#
    Gui.psm1
    Controlador de la Interfaz Grafica Nativa (WPF) de SysVanguard - Diseno Tactical Precision.
    - Inicia siempre con el tema predeterminado actual de Windows (Claro u Oscuro) y repinta 100% en vivo via DynamicResource.
    - Separa claramente Configuracion (engranaje) y Mas opciones (tres puntos) en la barra superior.
    - Renombra las vistas a Panel / Diagnostico / Tweaks / WinUtil / Historial.
    - Carga iconos reales PNG 32x32 offline desde 'assets/icons/' en WinUtil con redistribucion fluida en 2 columnas.
    - Sincroniza bidireccionalmente perfiles, casillas y etiqueta en Diagnostico.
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

foreach ($modSpec in @(
    @{ Cmd = 'Get-SystemRestoreHealth';   Rel = 'Actions\RestorePoint.psm1' },
    @{ Cmd = 'Get-UpdatesOverview';       Rel = 'Actions\Updates.psm1' },
    @{ Cmd = 'Get-ActionableSuggestions'; Rel = 'Audit\Suggestions.psm1' }
)) {
    if (-not (Get-Command $modSpec.Cmd -ErrorAction SilentlyContinue)) {
        $fullMod = Join-Path (Split-Path -Parent $PSScriptRoot) $modSpec.Rel
        if (Test-Path -LiteralPath $fullMod) {
            Import-Module $fullMod -Global -WarningAction SilentlyContinue
        }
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
    } else {
        Get-WindowsDefaultGuiTheme
    }

    $palettes = @{
        Oscuro = [ordered]@{
            bg     = '#121316'
            panel  = '#181A1F'
            panel2 = '#21242C'
            line   = '#2F3440'
            ink    = '#EAE8E3'
            inkDim = '#9499A3'
            gold   = '#C89B53'
            ok     = '#4CAF7D'
            warn   = '#E09F3E'
            bad    = '#E05252'
            info   = '#4DB6AC'
        }
        Claro = [ordered]@{
            bg     = '#F2F1EC'
            panel  = '#FAF9F5'
            panel2 = '#E7E5DD'
            line   = '#CCC9BE'
            ink    = '#181A1D'
            inkDim = '#5C6068'
            gold   = '#8A6121'
            ok     = '#1B7A43'
            warn   = '#9C6000'
            bad    = '#C42B1C'
            info   = '#0F6E78'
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

function Save-BrandingSetting {
    param(
        [hashtable]$Values,
        [string]$BrandingPath = ""
    )

    if (-not $BrandingPath) {
        $BrandingPath = Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) "config\branding.psd1"
    }
    if (-not (Test-Path -LiteralPath $BrandingPath)) { return $false }

    try {
        $resolved = (Resolve-Path -LiteralPath $BrandingPath).Path
        $raw = [System.IO.File]::ReadAllText($resolved, [System.Text.Encoding]::UTF8)
        $updated = $raw
        foreach ($key in $Values.Keys) {
            $valEsc = ([string]$Values[$key]) -replace "'", "''"
            $pattern = "(?m)^(\s*" + [regex]::Escape($key) + "\s*=\s*)['`"][^'`"]*['`"]"
            if ($updated -match $pattern) {
                $updated = [regex]::Replace($updated, $pattern, { param($m) $m.Groups[1].Value + "'" + $valEsc + "'" })
            } else {
                $pad = $key.PadRight(15)
                $updated = [regex]::Replace($updated, "(?s)\}\s*\z", "    $pad = '$valEsc'`r`n}`r`n")
            }
        }
        $crlf = ($updated -replace "`r`n", "`n") -replace "`n", "`r`n"
        [System.IO.File]::WriteAllText($resolved, $crlf, (New-Object System.Text.UTF8Encoding($false)))
        return $true
    } catch {
        return $false
    }
}

function Save-GuiThemePreference {
    param(
        [Parameter(Mandatory = $true)]
        [ValidateSet('Sistema', 'Oscuro', 'Claro')]
        [string]$ThemeName,
        [string]$BrandingPath = ""
    )
    return (Save-BrandingSetting -Values @{ TemaGui = $ThemeName } -BrandingPath $BrandingPath)
}

function Get-EffectiveReportsDir {
    $b = if (Get-Command Get-ReportBranding -ErrorAction SilentlyContinue) { Get-ReportBranding } else { @{ CarpetaReportes = '' } }
    if ($b.CarpetaReportes -and [string]$b.CarpetaReportes.Trim()) {
        return [string]$b.CarpetaReportes.Trim()
    }
    $desk = [Environment]::GetFolderPath('Desktop')
    if (-not $desk -or -not (Test-Path -LiteralPath $desk)) {
        $desk = Join-Path $env:USERPROFILE 'Desktop'
    }
    return $desk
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
    if ($TxtMachineInfo)  { $TxtMachineInfo.Text  = "EQUIPO: $env:COMPUTERNAME" }
    if ($TxtStatusMeta)   { $TxtStatusMeta.Text   = "$env:COMPUTERNAME // v$ScriptVersion" }

    # Inicia siempre con el tema predeterminado actual de Windows (Claro u Oscuro)
    $script:SuppressThemeEvent = $true
    $initialTheme = Get-WindowsDefaultGuiTheme
    $appliedTheme = Set-GuiTheme -Window $window -ThemeName $initialTheme
    if ($CmbTemaGui) {
        $CmbTemaGui.SelectedIndex = if ($appliedTheme -eq 'Oscuro') { 1 } else { 0 }
    }
    $script:SuppressThemeEvent = $false

    # Cabecera: Configuracion (engranaje) y Mas opciones (tres puntos)
    $BtnConfiguracion          = $window.FindName("BtnConfiguracion")
    $OverlayConfiguracion      = $window.FindName("OverlayConfiguracion")
    $BtnCerrarConfig           = $window.FindName("BtnCerrarConfig")
    $TxtRutaReportes           = $window.FindName("TxtRutaReportes")
    $BtnCambiarRutaReportes    = $window.FindName("BtnCambiarRutaReportes")
    $BtnResetRutaReportes      = $window.FindName("BtnResetRutaReportes")
    $TxtBrandNombre            = $window.FindName("TxtBrandNombre")
    $TxtBrandContacto          = $window.FindName("TxtBrandContacto")
    $BtnGuardarConfig          = $window.FindName("BtnGuardarConfig")
    $BtnAbrirCarpetaDatos      = $window.FindName("BtnAbrirCarpetaDatos")
    $BtnEliminarSinRastro      = $window.FindName("BtnEliminarSinRastro")

    $BtnMasOpciones            = $window.FindName("BtnMasOpciones")
    $MenuMasOpciones           = $window.FindName("MenuMasOpciones")
    $MenuAbrirUltimoReporte    = $window.FindName("MenuAbrirUltimoReporte")
    $MenuExportarHistorial     = $window.FindName("MenuExportarHistorial")
    $MenuBuscarActualizaciones = $window.FindName("MenuBuscarActualizaciones")
    $MenuAbrirAyuda            = $window.FindName("MenuAbrirAyuda")
    $MenuAcercaDe              = $window.FindName("MenuAcercaDe")

    # Pestanas y Vistas
    $BtnTabPanel           = $window.FindName("BtnTabPanel")
    $BtnTabSondeo          = $window.FindName("BtnTabSondeo")
    $BtnTabTweaks          = $window.FindName("BtnTabTweaks")
    $BtnTabActualizaciones = $window.FindName("BtnTabActualizaciones")
    $BtnTabSoftware        = $window.FindName("BtnTabSoftware")
    $BtnTabComparativa     = $window.FindName("BtnTabComparativa")

    $ViewPanel             = $window.FindName("ViewPanel")
    $ViewSondeo            = $window.FindName("ViewSondeo")
    $ViewTweaks            = $window.FindName("ViewTweaks")
    $ViewActualizaciones   = $window.FindName("ViewActualizaciones")
    $ViewSoftware          = $window.FindName("ViewSoftware")
    $ViewComparativa       = $window.FindName("ViewComparativa")

    # Vista 1: Panel General + Sugerencias
    $BtnRefrescarPanel   = $window.FindName("BtnRefrescarPanel")
    $TxtPanelEquipo      = $window.FindName("TxtPanelEquipo")
    $TxtPanelEquipoSub   = $window.FindName("TxtPanelEquipoSub")
    $TxtPanelEntrada     = $window.FindName("TxtPanelEntrada")
    $TxtPanelEntradaSub  = $window.FindName("TxtPanelEntradaSub")
    $TxtPanelCorridas    = $window.FindName("TxtPanelCorridas")
    $TxtPanelCorridasSub = $window.FindName("TxtPanelCorridasSub")
    $TxtPanelTweaks      = $window.FindName("TxtPanelTweaks")
    $TxtPanelTweaksSub   = $window.FindName("TxtPanelTweaksSub")
    $TxtPanelUpdates     = $window.FindName("TxtPanelUpdates")
    $TxtPanelUpdatesSub  = $window.FindName("TxtPanelUpdatesSub")
    $TxtPanelDefender    = $window.FindName("TxtPanelDefender")
    $TxtPanelDefenderSub = $window.FindName("TxtPanelDefenderSub")
    $TxtPanelReinicio    = $window.FindName("TxtPanelReinicio")
    $TxtPanelReinicioSub = $window.FindName("TxtPanelReinicioSub")
    $TxtPanelWinget      = $window.FindName("TxtPanelWinget")
    $TxtPanelWingetSub   = $window.FindName("TxtPanelWingetSub")
    $PanelSugerencias    = $window.FindName("PanelSugerencias")

    $TxtProfileSummary = $window.FindName("TxtProfileSummary")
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

    # Vista 3: Tweaks
    $BtnSubAjustesTodo        = $window.FindName("BtnSubAjustesTodo")
    $BtnSubAjustesSistema     = $window.FindName("BtnSubAjustesSistema")
    $BtnSubAjustesNavegadores = $window.FindName("BtnSubAjustesNavegadores")
    $TxtBuscarTweaks          = $window.FindName("TxtBuscarTweaks")
    $PanelTweaksCol1          = $window.FindName("PanelTweaksCol1")
    $PanelTweaksCol2          = $window.FindName("PanelTweaksCol2")
    $BtnSelActivos            = $window.FindName("BtnSelActivos")
    $BtnSelNinguno            = $window.FindName("BtnSelNinguno")
    $BtnRefrescarTweaks       = $window.FindName("BtnRefrescarTweaks")
    $BtnAplicarTweaks         = $window.FindName("BtnAplicarTweaks")
    $BtnRevertirTweaks        = $window.FindName("BtnRevertirTweaks")
    $BtnRevertirTodo          = $window.FindName("BtnRevertirTodo")
    $TxtTweaksHint            = $window.FindName("TxtTweaksHint")

    # Vista 4: Actualizaciones
    $BtnActualizarFirmasDefender = $window.FindName("BtnActualizarFirmasDefender")
    $BtnRefrescarUpdates         = $window.FindName("BtnRefrescarUpdates")
    $TxtUpdEdicion               = $window.FindName("TxtUpdEdicion")
    $TxtUpdUltimoParche          = $window.FindName("TxtUpdUltimoParche")
    $TxtUpdEstadoPausa           = $window.FindName("TxtUpdEstadoPausa")
    $TxtUpdFirmasDefender        = $window.FindName("TxtUpdFirmasDefender")
    $CardModoEstandar            = $window.FindName("CardModoEstandar")
    $TxtBadgeModoEstandar        = $window.FindName("TxtBadgeModoEstandar")
    $CardPausaTotal              = $window.FindName("CardPausaTotal")
    $TxtBadgePausaTotal          = $window.FindName("TxtBadgePausaTotal")
    $CmbDiasPausaTotal           = $window.FindName("CmbDiasPausaTotal")
    $BtnAplicarPausaTotal        = $window.FindName("BtnAplicarPausaTotal")
    $BtnReanudarUpdates          = $window.FindName("BtnReanudarUpdates")
    $CardDeferFeature            = $window.FindName("CardDeferFeature")
    $TxtBadgeDeferFeature        = $window.FindName("TxtBadgeDeferFeature")
    $TxtAvisoHomeDefer           = $window.FindName("TxtAvisoHomeDefer")
    $CmbDiasDeferFeature         = $window.FindName("CmbDiasDeferFeature")
    $BtnAplicarDeferFeature      = $window.FindName("BtnAplicarDeferFeature")
    $BtnQuitarDeferFeature       = $window.FindName("BtnQuitarDeferFeature")
    $RowExcludeDrivers           = $window.FindName("RowExcludeDrivers")
    $TxtEstadoExcludeDrivers     = $window.FindName("TxtEstadoExcludeDrivers")
    $BtnToggleExcludeDrivers     = $window.FindName("BtnToggleExcludeDrivers")
    $RowPauseStore               = $window.FindName("RowPauseStore")
    $TxtEstadoPauseStore         = $window.FindName("TxtEstadoPauseStore")
    $BtnTogglePauseStore         = $window.FindName("BtnTogglePauseStore")
    $RowPauseOffice              = $window.FindName("RowPauseOffice")
    $TxtEstadoPauseOffice        = $window.FindName("TxtEstadoPauseOffice")
    $BtnTogglePauseOffice        = $window.FindName("BtnTogglePauseOffice")
    $RowPinnedApps               = $window.FindName("RowPinnedApps")
    $TxtBadgePinnedApps          = $window.FindName("TxtBadgePinnedApps")
    $PanelPinnedApps             = $window.FindName("PanelPinnedApps")
    $TxtEmptyPinnedApps          = $window.FindName("TxtEmptyPinnedApps")

    # Vista 5: WinUtil
    $PanelSoftwareCategorias = $window.FindName("PanelSoftwareCategorias")
    $PanelSoftwareKits       = $window.FindName("PanelSoftwareKits")
    $TxtBuscarSoftware       = $window.FindName("TxtBuscarSoftware")
    $PanelSoftwareCol1       = $window.FindName("PanelSoftwareCol1")
    $PanelSoftwareCol2       = $window.FindName("PanelSoftwareCol2")
    $BtnSwSelNinguno         = $window.FindName("BtnSwSelNinguno")
    $BtnRefrescarSoftware    = $window.FindName("BtnRefrescarSoftware")
    $BtnInstalarSoftware     = $window.FindName("BtnInstalarSoftware")
    $BtnActualizarSoftware   = $window.FindName("BtnActualizarSoftware")
    $BtnFijarSoftware        = $window.FindName("BtnFijarSoftware")
    $BtnDesinstalarSoftware  = $window.FindName("BtnDesinstalarSoftware")
    $TxtSoftwareHint         = $window.FindName("TxtSoftwareHint")

    # Vista 5: Historial
    $BtnRefrescarHist    = $window.FindName("BtnRefrescarHist")
    $GridComparativa     = $window.FindName("GridComparativa")
    $GridHistorial       = $window.FindName("GridHistorial")
    $TxtEmptyComparativa = $window.FindName("TxtEmptyComparativa")
    $TxtEmptyHistorial   = $window.FindName("TxtEmptyHistorial")

    # Encabezados legibles en tablas DataGrid (Fix 1.3)
    $headerLabelHandler = {
        $map = @{
            'Metrica'     = 'MÉTRICA'
            'Inicial'     = 'LÍNEA BASE'
            'Antes'       = 'ANTES'
            'FechaAntes'  = 'REFERENCIA (ANTES)'
            'Ahora'       = 'AHORA'
            'Diferencia'  = 'VARIACIÓN'
            'Fecha'       = 'FECHA'
            'Etapa'       = 'ETAPA'
            'Arranque'    = 'ARRANQUE'
            'CPU_Reposo'  = 'CPU REPOSO'
            'RAM_Uso'     = 'USO DE RAM'
            'Procesos'    = 'PROCESOS'
            'Disco_Libre' = 'DISCO LIBRE'
            'Sin_Firma'   = 'SIN FIRMA'
            'Amenazas'    = 'AMENAZAS'
        }
        $rawH = [string]$_.Column.Header
        $_.Column.Header = if ($map.ContainsKey($rawH)) { $map[$rawH] } else { $rawH.ToUpper() }
    }
    if ($GridComparativa) { $GridComparativa.Add_AutoGeneratingColumn($headerLabelHandler) }
    if ($GridHistorial)   { $GridHistorial.Add_AutoGeneratingColumn($headerLabelHandler) }

    $script:TweakCheckboxes        = @{}
    $script:TweakCards             = @()
    $script:SoftwareCheckboxes     = @{}
    $script:SoftwareCatalogEntries = @()
    $script:SoftwareCategoryBtns   = @{}
    $script:SelectedSwCategory     = 'Todas'
    $script:TweaksSubFilter        = 'Todo'
    $script:ActiveTabName          = 'Panel'
    $script:SyncingDiagPreset      = $false
    $script:ConfigCustomReportDir  = ''
    $script:AllowImmediateClose    = $false
    $script:FarewellTimerRunning   = $false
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
        if ($BtnFijarSoftware) { $BtnFijarSoftware.IsEnabled = (-not $IsBusy) }
        $BtnDesinstalarSoftware.IsEnabled = (-not $IsBusy)
        $BtnRefrescarSoftware.IsEnabled   = (-not $IsBusy)
        if ($BtnActualizarFirmasDefender) { $BtnActualizarFirmasDefender.IsEnabled = (-not $IsBusy) }
        if ($BtnRefrescarUpdates)         { $BtnRefrescarUpdates.IsEnabled         = (-not $IsBusy) }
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
                    Write-Host "[SysVanguard] Operacion detenida por el usuario." -ForegroundColor Yellow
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

    if ($OverlayGoodbye) {
        $OverlayGoodbye.Add_MouseLeftButtonDown({
            $script:AllowImmediateClose = $true
            $window.Close()
        })
    }

    $window.Add_Closing({
        if ($script:AllowImmediateClose) { return }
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
            $byeTimer.Interval = [TimeSpan]::FromMilliseconds(950)
            $byeTimer.Add_Tick({
                $this.Stop()
                $script:AllowImmediateClose = $true
                $window.Close()
            })
            $byeTimer.Start()
        }
    })

    $UpdateSelectionCounter = {
        $marcados    = @($script:TweakCheckboxes.Values | Where-Object { $_.IsChecked -eq $true }).Count
        $marcadosRev = @($script:TweakCheckboxes.Values | Where-Object { $_.IsChecked -eq $true -and $_.Tag.Reversible }).Count
        $BtnAplicarTweaks.Content  = "Aplicar marcados ($marcados)"
        $BtnRevertirTweaks.Content = "Revertir marcados ($marcadosRev)"
    }

    $UpdateSoftwareCounter = {
        $selBoxes   = @($script:SoftwareCheckboxes.Values | Where-Object { $_.IsChecked -eq $true })
        $marcadosSw = $selBoxes.Count
        $BtnInstalarSoftware.Content    = "Instalar ($marcadosSw)"
        $BtnActualizarSoftware.Content  = "Actualizar ($marcadosSw)"
        $BtnDesinstalarSoftware.Content = "Desinstalar ($marcadosSw)"
        if ($BtnFijarSoftware) {
            $instBoxes = @($selBoxes | Where-Object { $_.Tag.Instalado })
            $allPinned = ($instBoxes.Count -gt 0) -and (@($instBoxes | Where-Object { -not $_.Tag.Fijado }).Count -eq 0)
            $BtnFijarSoftware.Content = if ($allPinned) { "Desfijar versión ($($instBoxes.Count))" } else { "Fijar versión ($marcadosSw)" }
        }
    }

    # --- Helper visual para botones activos/inactivos ---
    $PaintTabButtons = {
        $brushGold  = $window.FindResource("gold")
        $brushBg    = $window.FindResource("bg")
        $brushInk   = $window.FindResource("ink")
        $brushTrans = [System.Windows.Media.Brushes]::Transparent
        foreach ($pair in @(
            @{ Btn = $BtnTabPanel;           Name = 'Panel' },
            @{ Btn = $BtnTabSondeo;          Name = 'Sondeo' },
            @{ Btn = $BtnTabTweaks;          Name = 'Tweaks' },
            @{ Btn = $BtnTabActualizaciones; Name = 'Actualizaciones' },
            @{ Btn = $BtnTabSoftware;        Name = 'Software' },
            @{ Btn = $BtnTabComparativa;     Name = 'Comparativa' }
        )) {
            if (-not $pair.Btn) { continue }
            $isAct = ($script:ActiveTabName -eq $pair.Name)
            $pair.Btn.Background  = if ($isAct) { $brushGold }  else { $brushTrans }
            $pair.Btn.Foreground  = if ($isAct) { $brushBg }    else { $brushInk }
            $pair.Btn.BorderBrush = if ($isAct) { $brushGold }  else { $brushTrans }
        }
    }

    # --- Vistas: Tweaks (busqueda + filtros + marcar seccion + fix Marcar activos visibles) ---
    $ApplyTweaksFilter = {
        $query = if ($TxtBuscarTweaks -and $TxtBuscarTweaks.Text) { $TxtBuscarTweaks.Text.Trim() } else { '' }
        foreach ($cardObj in $script:TweakCards) {
            $visibleInCard = 0
            foreach ($entry in $cardObj.Items) {
                $it = $entry.Item
                $match = (-not $query) -or
                    ($it.Nombre -like "*$query*") -or
                    ($it.Descripcion -like "*$query*") -or
                    ($it.Id -like "*$query*")
                $entry.CheckBox.Visibility = if ($match) { 'Visible' } else { 'Collapsed' }
                if ($match) { $visibleInCard++ }
            }
            $cardObj.Border.Visibility = if ($visibleInCard -gt 0) { 'Visible' } else { 'Collapsed' }
        }
    }

    $RefreshTweaksUi = {
        $PanelTweaksCol1.Children.Clear()
        $PanelTweaksCol2.Children.Clear()
        $script:TweakCheckboxes.Clear()
        $script:TweakCards = @()

        $st = Get-AllTweaksStatus
        if (-not $st) { return }

        $activosTotal = @($st.Tweaks | Where-Object Activo).Count
        if ($TxtProfileSummary) { $TxtProfileSummary.Text = "Tweaks activos: $activosTotal/$($st.Tweaks.Count)" }

        $secBtnStyle = $window.FindResource("SecondaryButton")
        $brushBg     = $window.FindResource("bg")
        $brushPanel2 = $window.FindResource("panel2")
        $brushGold   = $window.FindResource("gold")
        $brushLine   = $window.FindResource("line")
        $brushInk    = $window.FindResource("ink")
        $brushInkDim = $window.FindResource("inkDim")
        $brushOk     = $window.FindResource("ok")
        $brushWarn   = $window.FindResource("warn")
        $col1ItemsCount = 0
        $col2ItemsCount = 0

        foreach ($subBtn in @(
            @{ Ctrl = $BtnSubAjustesTodo;        Key = 'Todo' },
            @{ Ctrl = $BtnSubAjustesSistema;     Key = 'Sistema' },
            @{ Ctrl = $BtnSubAjustesNavegadores; Key = 'Navegadores' }
        )) {
            if ($subBtn.Ctrl) {
                $isActSub = ($script:TweaksSubFilter -eq $subBtn.Key)
                $subBtn.Ctrl.Background  = if ($isActSub) { $brushGold }   else { $brushPanel2 }
                $subBtn.Ctrl.Foreground  = if ($isActSub) { $brushBg }     else { $brushInk }
                $subBtn.Ctrl.BorderBrush = if ($isActSub) { $brushGold }   else { $brushLine }
            }
        }

        $nivelesMostrar = switch ($script:TweaksSubFilter) {
            'Sistema'     { @($st.Niveles | Where-Object { $_.Key -ne 'Navegadores' }) }
            'Navegadores' { @($st.Niveles | Where-Object { $_.Key -eq 'Navegadores' }) }
            default       { @($st.Niveles) }
        }

        foreach ($niv in $nivelesMostrar) {
            $useCol1 = ($col1ItemsCount -le $col2ItemsCount)
            $targetPanel = if ($useCol1) { $PanelTweaksCol1 } else { $PanelTweaksCol2 }
            $hasPrev = ($targetPanel.Children.Count -gt 0)

            $nivBrushKey = switch ($niv.Key) {
                'Seguros'       { 'ok' }
                'RiesgoMedio'   { 'warn' }
                'RiesgoCritico' { 'bad' }
                default         { 'info' }
            }
            $accentBrush = $window.FindResource($nivBrushKey)

            $secCard = New-Object System.Windows.Controls.Border
            $secCard.Background = $brushBg
            $secCard.BorderBrush = $accentBrush
            $secCard.BorderThickness = New-Object System.Windows.Thickness(3, 1, 1, 1)
            $secCard.CornerRadius = New-Object System.Windows.CornerRadius(0)
            $secCard.Padding = New-Object System.Windows.Thickness(14)
            if ($hasPrev) { $secCard.Margin = New-Object System.Windows.Thickness(0, 12, 0, 0) }

            $secStack = New-Object System.Windows.Controls.StackPanel

            # Cabecera de seccion con boton integrado 'Marcar seccion'
            $hdrGrid = New-Object System.Windows.Controls.Grid
            $c0 = New-Object System.Windows.Controls.ColumnDefinition; $c0.Width = New-Object System.Windows.GridLength(1, [System.Windows.GridUnitType]::Star)
            $c1 = New-Object System.Windows.Controls.ColumnDefinition; $c1.Width = [System.Windows.GridLength]::Auto
            [void]$hdrGrid.ColumnDefinitions.Add($c0)
            [void]$hdrGrid.ColumnDefinitions.Add($c1)

            $hdrLeft = New-Object System.Windows.Controls.StackPanel
            $hdr = New-Object System.Windows.Controls.TextBlock
            $hdr.Text = "$($niv.Titulo)"
            $hdr.FontSize = 13.5
            $hdr.FontWeight = 'SemiBold'
            $hdr.TextWrapping = 'Wrap'
            $hdr.Foreground = $accentBrush
            [void]$hdrLeft.Children.Add($hdr)

            $subLine = if ($niv.Subtitulo) { "$($niv.Subtitulo) · $($niv.EstadoPerfil)" } else { "$($niv.EstadoPerfil)" }
            $sub = New-Object System.Windows.Controls.TextBlock
            $sub.Text = $subLine
            $sub.FontSize = 11.5
            $sub.Foreground = $brushInkDim
            $sub.TextWrapping = 'Wrap'
            $sub.Margin = New-Object System.Windows.Thickness(0, 2, 8, 8)
            [void]$hdrLeft.Children.Add($sub)
            [System.Windows.Controls.Grid]::SetColumn($hdrLeft, 0)
            [void]$hdrGrid.Children.Add($hdrLeft)

            $btnSecMark = New-Object System.Windows.Controls.Button
            $btnSecMark.Content = "Marcar sección"
            $btnSecMark.Style = $secBtnStyle
            $btnSecMark.Tag = $niv.Key
            $btnSecMark.Padding = New-Object System.Windows.Thickness(8, 3, 8, 3)
            $btnSecMark.FontSize = 11
            $btnSecMark.VerticalAlignment = 'Top'
            $btnSecMark.ToolTip = "Marca los tweaks inactivos visibles de '$($niv.Key)'"
            $btnSecMark.Add_Click({
                $targetSec = $this.Tag
                foreach ($kv in $script:TweakCheckboxes.GetEnumerator()) {
                    $tag = $kv.Value.Tag
                    if ($tag.NivelKey -eq $targetSec -and $kv.Value.Visibility -eq 'Visible' -and -not $tag.Completo -and $tag.Reversible) {
                        $kv.Value.IsChecked = $true
                    }
                }
                & $UpdateSelectionCounter
            })
            [System.Windows.Controls.Grid]::SetColumn($btnSecMark, 1)
            [void]$hdrGrid.Children.Add($btnSecMark)

            [void]$secStack.Children.Add($hdrGrid)

            $cardItems = @()
            foreach ($item in $niv.Items) {
                $cb = New-Object System.Windows.Controls.CheckBox
                $badgeTxt = if (-not $item.Reversible) {
                    "[ACCIÓN ÚNICA]"
                } elseif ($item.Completo) {
                    "[Activo]"
                } elseif ($item.Parcial) {
                    "[Parcial]"
                } else {
                    ""
                }
                $rebMark  = if ($item.RequiereReinicio) { " (R)" } else { "" }
                $cb.Content = if ($badgeTxt) { "$badgeTxt $($item.Nombre)$rebMark" } else { "$($item.Nombre)$rebMark" }
                $cb.IsChecked = $false
                $cb.Tag = $item
                $rebTip = if ($item.RequiereReinicio) { "`nReinicio: requiere reiniciar Windows para efecto completo (R)." } else { "" }
                $cb.ToolTip = "Estado actual: $($item.EstadoTexto)`n`nQué hace: $($item.Descripcion)`n`nRiesgo: $($item.Advertencia)`n`nCómo se revierte: $($item.ComoSeRevierte)$rebTip"
                $cb.Foreground = if ($item.Completo) {
                    $brushOk
                } elseif ($item.Parcial) {
                    $brushWarn
                } else {
                    $brushInk
                }

                $cb.Add_MouseEnter({
                    $info = $this.Tag
                    $TxtTweaksHint.Text = "Qué hace: $($info.Descripcion) · Riesgo: $($info.Advertencia) · Reversión: $($info.ComoSeRevierte)"
                })

                $cb.Add_Checked($UpdateSelectionCounter)
                $cb.Add_Unchecked($UpdateSelectionCounter)

                $script:TweakCheckboxes[$item.Id] = $cb
                [void]$secStack.Children.Add($cb)
                $cardItems += @{ Item = $item; CheckBox = $cb }
            }

            $secCard.Child = $secStack
            [void]$targetPanel.Children.Add($secCard)
            $script:TweakCards += @{ NivelKey = $niv.Key; Border = $secCard; Items = $cardItems }
            if ($useCol1) { $col1ItemsCount += $niv.Items.Count } else { $col2ItemsCount += $niv.Items.Count }
        }
        & $ApplyTweaksFilter
        & $UpdateSelectionCounter
    }

    # --- Vistas: WinUtil (sidebar vertical + redistribucion dinamica en 2 columnas sin huecos vacios) ---
    $PaintCategoryButtons = {
        $brushGold   = $window.FindResource("gold")
        $brushBg     = $window.FindResource("bg")
        $brushInk    = $window.FindResource("ink")
        $brushTrans  = [System.Windows.Media.Brushes]::Transparent
        foreach ($kv in $script:SoftwareCategoryBtns.GetEnumerator()) {
            $isSel = ($kv.Key -eq $script:SelectedSwCategory)
            $kv.Value.Background  = if ($isSel) { $brushGold }  else { $brushTrans }
            $kv.Value.Foreground  = if ($isSel) { $brushBg }    else { $brushInk }
            $kv.Value.BorderBrush = if ($isSel) { $brushGold }  else { $brushTrans }
        }
    }

    $RenderSoftwareGrid = {
        $PanelSoftwareCol1.Children.Clear()
        $PanelSoftwareCol2.Children.Clear()

        $query = if ($TxtBuscarSoftware -and $TxtBuscarSoftware.Text) { $TxtBuscarSoftware.Text.Trim() } else { '' }
        $selCat = $script:SelectedSwCategory

        $visibleEntries = @($script:SoftwareCatalogEntries | Where-Object {
            $p = $_.Pkg
            $catOk = ($selCat -eq 'Todas' -or $p.Categoria -eq $selCat)
            $txtOk = (-not $query) -or
                ($p.Nombre -like "*$query*") -or
                ($p.Id -like "*$query*") -or
                ($p.Categoria -like "*$query*") -or
                ($p.Descripcion -like "*$query*")
            ($catOk -and $txtOk)
        })

        $brushGold = $window.FindResource("gold")

        if ($selCat -eq 'Todas' -and -not $query) {
            # Agrupado por categoria balanceado entre las 2 columnas
            $grupos = @($visibleEntries | Group-Object { $_.Pkg.Categoria })
            $col1Count = 0; $col2Count = 0
            foreach ($g in $grupos) {
                $useCol1 = ($col1Count -le $col2Count)
                $targetPanel = if ($useCol1) { $PanelSoftwareCol1 } else { $PanelSoftwareCol2 }
                $hdr = New-Object System.Windows.Controls.TextBlock
                $hdr.Text = "$($g.Name.ToUpper()) ($($g.Group.Count))"
                $hdr.FontSize = 11.5
                $hdr.FontWeight = 'SemiBold'
                $hdr.Foreground = $brushGold
                $hdr.Margin = New-Object System.Windows.Thickness(0, $(if ($targetPanel.Children.Count -gt 0) { 14 } else { 0 }), 0, 6)
                [void]$targetPanel.Children.Add($hdr)

                foreach ($e in $g.Group) {
                    [void]$targetPanel.Children.Add($e.CheckBox)
                }
                if ($useCol1) { $col1Count += $g.Group.Count } else { $col2Count += $g.Group.Count }
            }
        } else {
            # Al filtrar una categoria o buscar, repartir equitativamente entre ambas columnas para eliminar huecos vacios
            if ($visibleEntries.Count -gt 0) {
                $hdrTxt = if ($selCat -ne 'Todas') { "$($selCat.ToUpper()) ($($visibleEntries.Count))" } else { "RESULTADOS ($($visibleEntries.Count))" }
                $hdr1 = New-Object System.Windows.Controls.TextBlock
                $hdr1.Text = $hdrTxt
                $hdr1.FontSize = 11.5
                $hdr1.FontWeight = 'SemiBold'
                $hdr1.Foreground = $brushGold
                $hdr1.Margin = New-Object System.Windows.Thickness(0, 0, 0, 6)
                [void]$PanelSoftwareCol1.Children.Add($hdr1)

                $spacer = New-Object System.Windows.Controls.TextBlock
                $spacer.Text = " "
                $spacer.FontSize = 11.5
                $spacer.Margin = New-Object System.Windows.Thickness(0, 0, 0, 6)
                [void]$PanelSoftwareCol2.Children.Add($spacer)

                $half = [int][math]::Ceiling($visibleEntries.Count / 2.0)
                for ($idx = 0; $idx -lt $visibleEntries.Count; $idx++) {
                    $target = if ($idx -lt $half) { $PanelSoftwareCol1 } else { $PanelSoftwareCol2 }
                    [void]$target.Children.Add($visibleEntries[$idx].CheckBox)
                }
            }
        }

        if ($TxtSoftwareHint) {
            if ($query -or $selCat -ne 'Todas') {
                $TxtSoftwareHint.Text = "Mostrando $($visibleEntries.Count) programa(s) en '$selCat'."
            } else {
                $TxtSoftwareHint.Text = "Catálogo oficial verificado en Microsoft WinGet ($($visibleEntries.Count) programas)."
            }
        }
        & $PaintCategoryButtons
    }

    $RefreshSoftwareUi = {
        $PanelSoftwareCategorias.Children.Clear()
        $PanelSoftwareKits.Children.Clear()
        $PanelSoftwareCol1.Children.Clear()
        $PanelSoftwareCol2.Children.Clear()
        $script:SoftwareCheckboxes.Clear()
        $script:SoftwareCategoryBtns.Clear()
        $script:SoftwareCatalogEntries = @()

        if (-not (Get-Command Get-SoftwareCatalogWithStatus -ErrorAction SilentlyContinue)) { return }
        $wingetOk = Test-WingetAvailable
        $swList = Get-SoftwareCatalogWithStatus -IncludePins
        $kits   = if (Get-Command Get-SoftwareKits -ErrorAction SilentlyContinue) { Get-SoftwareKits } else { @() }
        $grupos = @($swList | Group-Object Categoria)

        # Verificar que la categoria seleccionada siga existiendo
        if ($script:SelectedSwCategory -ne 'Todas' -and ($grupos.Name -notcontains $script:SelectedSwCategory)) {
            $script:SelectedSwCategory = 'Todas'
        }

        # Botones verticales de categorias en barra lateral izquierda
        $mkCatBtn = {
            param([string]$CatKey, [string]$Label)
            $b = New-Object System.Windows.Controls.Button
            $b.Content = $Label
            $b.Tag = $CatKey
            $b.HorizontalContentAlignment = 'Left'
            $b.Padding = New-Object System.Windows.Thickness(10, 6, 8, 6)
            $b.Margin = New-Object System.Windows.Thickness(0, 1, 0, 1)
            $b.FontSize = 12
            $b.Cursor = 'Hand'
            $b.BorderThickness = New-Object System.Windows.Thickness(0)
            $b.Add_Click({
                $script:SelectedSwCategory = [string]$this.Tag
                & $RenderSoftwareGrid
            })
            $script:SoftwareCategoryBtns[$CatKey] = $b
            [void]$PanelSoftwareCategorias.Children.Add($b)
        }
        & $mkCatBtn 'Todas' "Todas ($($swList.Count))"
        foreach ($g in $grupos) {
            & $mkCatBtn ([string]$g.Name) "$($g.Name) ($($g.Group.Count))"
        }

        # Kits rapidos verticales en barra lateral izquierda
        $secBtnStyle = $window.FindResource("SecondaryButton")
        foreach ($kit in $kits) {
            $btnKit = New-Object System.Windows.Controls.Button
            $btnKit.Content = $kit.Nombre
            $btnKit.Style = $secBtnStyle
            $btnKit.HorizontalContentAlignment = 'Left'
            $btnKit.Margin = New-Object System.Windows.Thickness(0, 2, 0, 2)
            $btnKit.Padding = New-Object System.Windows.Thickness(10, 5, 8, 5)
            $btnKit.FontSize = 11.5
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

        $brushOk     = $window.FindResource("ok")
        $brushWarn   = $window.FindResource("warn")
        $brushInk    = $window.FindResource("ink")
        $brushPanel2 = $window.FindResource("panel2")
        $hasIconFn   = [bool](Get-Command New-SoftwareIconBadge -ErrorAction SilentlyContinue)

        foreach ($pkg in $swList) {
            $cb = New-Object System.Windows.Controls.CheckBox
            $cb.IsChecked = $false
            $cb.Tag = $pkg
            $cb.Margin = New-Object System.Windows.Thickness(0, 4, 0, 4)
            $cb.ToolTip = "WinGet ID: $($pkg.Id)`nCategoría: $($pkg.Categoria)`nEstado: $($pkg.EstadoTexto)`n`n$($pkg.Descripcion)"

            $rowPanel = New-Object System.Windows.Controls.StackPanel
            $rowPanel.Orientation = 'Horizontal'
            $rowPanel.VerticalAlignment = 'Center'

            if ($hasIconFn) {
                $iconEl = New-SoftwareIconBadge -PackageId $pkg.Id -Category $pkg.Categoria -DetectionPattern $pkg.Patron -DisplayName $pkg.Nombre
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
                $pill.CornerRadius = New-Object System.Windows.CornerRadius(0)
                $pill.Padding = New-Object System.Windows.Thickness(5, 1, 5, 1)
                $pill.Margin = New-Object System.Windows.Thickness(8, 0, 0, 0)
                $pill.VerticalAlignment = 'Center'

                $pillTxt = New-Object System.Windows.Controls.TextBlock
                $pillTxt.Text = "INSTALADO"
                $pillTxt.FontSize = 9.5
                $pillTxt.FontWeight = 'SemiBold'
                $pillTxt.Foreground = $brushOk
                $pill.Child = $pillTxt
                [void]$rowPanel.Children.Add($pill)
            }

            if ($pkg.PSObject.Properties['Fijado'] -and $pkg.Fijado) {
                $pinPill = New-Object System.Windows.Controls.Border
                $pinPill.Background = $brushPanel2
                $pinPill.BorderBrush = $brushWarn
                $pinPill.BorderThickness = New-Object System.Windows.Thickness(1)
                $pinPill.CornerRadius = New-Object System.Windows.CornerRadius(0)
                $pinPill.Padding = New-Object System.Windows.Thickness(5, 1, 5, 1)
                $pinPill.Margin = New-Object System.Windows.Thickness(5, 0, 0, 0)
                $pinPill.VerticalAlignment = 'Center'

                $pinTxt = New-Object System.Windows.Controls.TextBlock
                $pinTxt.Text = "FIJADO"
                $pinTxt.FontSize = 9.5
                $pinTxt.FontWeight = 'SemiBold'
                $pinTxt.Foreground = $brushWarn
                $pinPill.Child = $pinTxt
                [void]$rowPanel.Children.Add($pinPill)
            }

            $cb.Content = $rowPanel
            $cb.Add_MouseEnter({
                $p = $this.Tag
                $TxtSoftwareHint.Text = "[$($p.Id)] $($p.Descripcion)"
            })
            $cb.Add_Checked($UpdateSoftwareCounter)
            $cb.Add_Unchecked($UpdateSoftwareCounter)

            $script:SoftwareCheckboxes[$pkg.Id] = $cb
            $script:SoftwareCatalogEntries += @{ Pkg = $pkg; CheckBox = $cb }
        }

        & $RenderSoftwareGrid
        if (-not $wingetOk -and $TxtSoftwareHint) {
            $TxtSoftwareHint.Text = "Microsoft WinGet no está instalado. Instala 'App Installer' desde Microsoft Store."
        }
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

    $TriggerDefenderSignatureUpdate = {
        $workerDefSig = {
            param($RootPath, $Cfg, $Queue)
            Import-Module (Join-Path $RootPath "modules\Core\Storage.psm1") -Force -WarningAction SilentlyContinue
            Import-Module (Join-Path $RootPath "modules\Actions\Updates.psm1") -Force -WarningAction SilentlyContinue
            $Queue.Enqueue("Actualizando firmas de Windows Defender desde Microsoft Security (MMPC)...")
            return (Update-DefenderSignaturesNow)
        }
        & $StartBackgroundWork "Actualizando firmas de Windows Defender..." $workerDefSig @{} $false {
            param($OutResult, $ErrMsg)
            $resObj = if ($OutResult) { ($OutResult | Select-Object -Last 1) } else { $null }
            & $RefreshUpdatesUi
            & $RefreshPanelUi
            if ($resObj -and $resObj.Exito) {
                [System.Windows.MessageBox]::Show($resObj.Mensaje, "Windows Defender al día", 'OK', 'Information') | Out-Null
            } else {
                $msgErr = if ($resObj -and $resObj.Mensaje) { $resObj.Mensaje } else { "No se pudieron actualizar las firmas. $ErrMsg" }
                [System.Windows.MessageBox]::Show($msgErr, "Windows Defender", 'OK', 'Warning') | Out-Null
            }
        }
    }

    $PromptAndRepairVssQuota = {
        param([bool]$BeforeRestorePoint = $false)
        $srInfo = if (Get-Command Get-SystemRestoreHealth -ErrorAction SilentlyContinue) { Get-SystemRestoreHealth } else { @{ NeedsAttention = $false; Detalle = '' } }
        if ($BeforeRestorePoint -and -not $srInfo.NeedsAttention) { return $true }

        $intro = if ($srInfo.Detalle) { "$($srInfo.Detalle)`n`n" } else { "" }
        $choice = [System.Windows.MessageBox]::Show(
            "${intro}¿Cómo deseas ajustar el espacio para Puntos de Restauración en la unidad principal?`n`n• Sí = Activar Protección del Sistema y fijar límite seguro del 10% automáticamente`n• No = Abrir la ventana clásica de Windows para ajustarlo manualmente`n• Cancelar = $(if ($BeforeRestorePoint) { 'Continuar sin modificar la cuota' } else { 'Salir sin cambios' })",
            "Espacio para Puntos de Restauración (Shadow Storage)",
            'YesNoCancel',
            'Question'
        )
        if ($choice -eq 'Yes') {
            $repRes = Repair-SystemRestoreQuota -MaxPercent 10
            if ($repRes.Exito) {
                [System.Windows.MessageBox]::Show($repRes.Mensaje, "Protección del Sistema", 'OK', 'Information') | Out-Null
            } else {
                [System.Windows.MessageBox]::Show($repRes.Mensaje, "Protección del Sistema", 'OK', 'Warning') | Out-Null
            }
            & $RefreshPanelUi
            return $true
        } elseif ($choice -eq 'No') {
            [void](Open-SystemRestoreProtectionPanel)
            return (-not $BeforeRestorePoint)
        }
        return $true
    }

    $script:InvokeSuggestionAction = {
        param($SugObj)
        if (-not $SugObj) { return }
        switch ($SugObj.ActionId) {
            'MeasureBaselineNow' {
                & $ApplyDiagPreset 'Entrada'
                & $SetActiveTab 'Sondeo'
            }
            'UpdateDefenderSignatures' {
                & $TriggerDefenderSignatureUpdate
            }
            'PromptSystemReboot' {
                $ans = [System.Windows.MessageBox]::Show(
                    "Guarda todos tus archivos abiertos antes de continuar.`n`n¿Deseas reiniciar Windows ahora mismo?",
                    "Reiniciar Windows",
                    'YesNo',
                    'Warning'
                )
                if ($ans -eq 'Yes') {
                    Restart-Computer -Force
                }
            }
            'RepairShadowStorage' {
                [void](& $PromptAndRepairVssQuota $false)
            }
            'OpenWinUtilForense' {
                $script:SelectedSwCategory = 'Forense, Diagnóstico y Limpieza'
                if (-not $script:BgTask.Busy) { & $RefreshSoftwareUi }
                & $SetActiveTab 'Software'
            }
            'JumpTab' {
                $tab = [string]$SugObj.TargetTab
                if (-not $tab) { $tab = 'Sondeo' }
                if (-not $script:BgTask.Busy) {
                    switch ($tab) {
                        'Tweaks'          { & $RefreshTweaksUi }
                        'Actualizaciones' { & $RefreshUpdatesUi }
                        'Software'        { & $RefreshSoftwareUi }
                        'Comparativa'     { & $RefreshHistoryUi }
                    }
                }
                & $SetActiveTab $tab
            }
        }
    }

    $script:InvokeUnpinSingleApp = {
        param($PkgInfo)
        if (-not $PkgInfo -or $script:BgTask.Busy) { return }
        $ans = [System.Windows.MessageBox]::Show(
            "¿Deseas quitar el bloqueo de versión (Pin) a '$($PkgInfo.Nombre)' ($($PkgInfo.Id)) para que vuelva a recibir actualizaciones?",
            "Desfijar versión",
            'YesNo',
            'Question'
        )
        if ($ans -ne 'Yes') { return }
        $workerUnpin = {
            param($RootPath, $Cfg, $Queue)
            Import-Module (Join-Path $RootPath "modules\Core\Storage.psm1") -Force -WarningAction SilentlyContinue
            Import-Module (Join-Path $RootPath "modules\Actions\Software.psm1") -Force -WarningAction SilentlyContinue
            $Queue.Enqueue("Quitando pin de versión a $($Cfg.Nombre)...")
            return (Remove-WingetPackagePin -PackageId $Cfg.Id)
        }
        & $StartBackgroundWork "Desfijando $($PkgInfo.Nombre)..." $workerUnpin @{ Id = $PkgInfo.Id; Nombre = $PkgInfo.Nombre } $false {
            param($OutResult, $ErrMsg)
            & $RefreshSoftwareUi
            & $RefreshUpdatesUi
            $r = if ($OutResult) { ($OutResult | Select-Object -Last 1) } else { $null }
            if ($r -and -not $r.Exito) {
                [System.Windows.MessageBox]::Show($r.Mensaje, "WinGet Pin", 'OK', 'Warning') | Out-Null
            }
        }
    }

    $RefreshUpdatesUi = {
        if (-not (Get-Command Get-UpdatesOverview -ErrorAction SilentlyContinue)) { return }
        $brushInk    = $window.FindResource("ink")
        $brushInkDim = $window.FindResource("inkDim")
        $brushOk     = $window.FindResource("ok")
        $brushWarn   = $window.FindResource("warn")
        $brushBad    = $window.FindResource("bad")
        $brushLine   = $window.FindResource("line")
        $secBtnStyle = $window.FindResource("SecondaryButton")

        $ov = Get-UpdatesOverview
        $script:LastUpdatesOverview = $ov

        if ($TxtUpdEdicion) {
            $TxtUpdEdicion.Text = $ov.Edition.EditionFriendly
            $TxtUpdEdicion.Foreground = $brushInk
        }
        if ($TxtUpdUltimoParche) {
            $TxtUpdUltimoParche.Text = $ov.History.SummaryText
            $TxtUpdUltimoParche.Foreground = switch ($ov.History.HealthState) {
                'ok'   { $brushOk }
                'fail' { $brushBad }
                default { $brushWarn }
            }
        }
        if ($TxtUpdEstadoPausa) {
            $TxtUpdEstadoPausa.Text = if ($ov.PauseState.IsPaused) { "Pausadas ($($ov.PauseState.DaysLeft) d restantes)" } else { "Activas normalmente" }
            $TxtUpdEstadoPausa.Foreground = if ($ov.PauseState.IsPaused) { $brushWarn } else { $brushOk }
        }
        if ($TxtUpdFirmasDefender) {
            $TxtUpdFirmasDefender.Text = $ov.Defender.SummaryText
            $TxtUpdFirmasDefender.Foreground = switch ($ov.Defender.State) {
                'ok'   { $brushOk }
                'warn' { $brushWarn }
                'fail' { $brushBad }
                default { $brushInkDim }
            }
        }

        $brushLine = $window.TryFindResource('line')
        $brushGold = $window.TryFindResource('gold')
        $brushInfo = $window.TryFindResource('info')

        if ($TxtBadgeModoEstandar) {
            $esEstandar = (-not [bool]$ov.PauseState.IsPaused)
            $TxtBadgeModoEstandar.Text = if ($esEstandar) { "Activo" } else { "En pausa" }
            $TxtBadgeModoEstandar.Foreground = if ($esEstandar) { $brushOk } else { $brushInkDim }
        }
        if ($CardModoEstandar) {
            $CardModoEstandar.BorderBrush = if (-not [bool]$ov.PauseState.IsPaused) { $brushOk } else { $brushLine }
        }
        if ($CardPausaTotal) {
            $CardPausaTotal.BorderBrush = if ([bool]$ov.PauseState.IsPaused) { $brushGold } else { $brushLine }
        }
        if ($TxtBadgePausaTotal) {
            $TxtBadgePausaTotal.Text = if ($ov.PauseState.IsPaused) { "Activa ($($ov.PauseState.DaysLeft) d)" } else { "Inactiva" }
            $TxtBadgePausaTotal.Foreground = if ($ov.PauseState.IsPaused) { $brushWarn } else { $brushInkDim }
        }
        if ($BtnReanudarUpdates) {
            $BtnReanudarUpdates.IsEnabled = [bool]$ov.PauseState.IsPaused
        }

        if ($ov.Edition.SupportsDeferPolicies) {
            if ($CardDeferFeature)      { $CardDeferFeature.Opacity = 1.0; $CardDeferFeature.BorderBrush = if ($ov.DeferActive) { $brushInfo } else { $brushLine } }
            if ($TxtAvisoHomeDefer)     { $TxtAvisoHomeDefer.Visibility = 'Collapsed' }
            if ($CmbDiasDeferFeature)   { $CmbDiasDeferFeature.IsEnabled = $true }
            if ($BtnAplicarDeferFeature){ $BtnAplicarDeferFeature.IsEnabled = $true }
            if ($BtnQuitarDeferFeature) { $BtnQuitarDeferFeature.IsEnabled = [bool]$ov.DeferActive }
            if ($TxtBadgeDeferFeature) {
                $TxtBadgeDeferFeature.Text = if ($ov.DeferActive) { "Activo ($($ov.DeferDays) d)" } else { "Inactivo" }
                $TxtBadgeDeferFeature.Foreground = if ($ov.DeferActive) { $brushInfo } else { $brushInkDim }
            }
        } else {
            if ($CardDeferFeature)      { $CardDeferFeature.Opacity = 0.58; $CardDeferFeature.BorderBrush = $brushLine }
            if ($TxtAvisoHomeDefer)     { $TxtAvisoHomeDefer.Visibility = 'Visible' }
            if ($CmbDiasDeferFeature)   { $CmbDiasDeferFeature.IsEnabled = $false }
            if ($BtnAplicarDeferFeature){ $BtnAplicarDeferFeature.IsEnabled = $false }
            if ($BtnQuitarDeferFeature) { $BtnQuitarDeferFeature.IsEnabled = $false }
            if ($TxtBadgeDeferFeature) {
                $TxtBadgeDeferFeature.Text = "Solo Pro / Enterprise"
                $TxtBadgeDeferFeature.Foreground = $brushInkDim
            }
        }

        if ($TxtEstadoExcludeDrivers -and $BtnToggleExcludeDrivers) {
            $TxtEstadoExcludeDrivers.Text = if ($ov.DriversExcluded) { "Protegido (excluidos)" } else { "Automático (Windows)" }
            $TxtEstadoExcludeDrivers.Foreground = if ($ov.DriversExcluded) { $brushOk } else { $brushInkDim }
            if ($RowExcludeDrivers) { $RowExcludeDrivers.BorderBrush = if ($ov.DriversExcluded) { $brushOk } else { $brushLine } }
            $BtnToggleExcludeDrivers.Tag = (-not [bool]$ov.DriversExcluded)
            $BtnToggleExcludeDrivers.Content = if ($ov.DriversExcluded) { "Restaurar drivers" } else { "Excluir drivers" }
        }

        if ($TxtEstadoPauseStore -and $BtnTogglePauseStore) {
            $TxtEstadoPauseStore.Text = if ($ov.StorePaused) { "Pausado (manual)" } else { "Automático" }
            $TxtEstadoPauseStore.Foreground = if ($ov.StorePaused) { $brushWarn } else { $brushOk }
            if ($RowPauseStore) { $RowPauseStore.BorderBrush = if ($ov.StorePaused) { $brushGold } else { $brushLine } }
            $BtnTogglePauseStore.Tag = (-not [bool]$ov.StorePaused)
            $BtnTogglePauseStore.Content = if ($ov.StorePaused) { "Reactivar Store" } else { "Pausar Store" }
        }

        if ($TxtEstadoPauseOffice -and $BtnTogglePauseOffice) {
            if (-not $ov.OfficeInstalled) {
                $TxtEstadoPauseOffice.Text = "No instalado"
                $TxtEstadoPauseOffice.Foreground = $brushInkDim
                if ($RowPauseOffice) { $RowPauseOffice.BorderBrush = $brushLine }
                $BtnTogglePauseOffice.IsEnabled = $false
                $BtnTogglePauseOffice.Content = "No detectado"
            } else {
                $BtnTogglePauseOffice.IsEnabled = $true
                $TxtEstadoPauseOffice.Text = if ($ov.OfficePaused) { "Pausado en fondo" } else { "Automático" }
                $TxtEstadoPauseOffice.Foreground = if ($ov.OfficePaused) { $brushWarn } else { $brushOk }
                if ($RowPauseOffice) { $RowPauseOffice.BorderBrush = if ($ov.OfficePaused) { $brushGold } else { $brushLine } }
                $BtnTogglePauseOffice.Tag = (-not [bool]$ov.OfficePaused)
                $BtnTogglePauseOffice.Content = if ($ov.OfficePaused) { "Reactivar Office" } else { "Pausar Office" }
            }
        }

        if ($PanelPinnedApps -and $TxtEmptyPinnedApps) {
            $PanelPinnedApps.Children.Clear()
            $pinnedEntries = @()
            if ($script:SoftwareCatalogEntries -and $script:SoftwareCatalogEntries.Count -gt 0) {
                $pinnedEntries = @($script:SoftwareCatalogEntries | Where-Object { $_.Pkg.PSObject.Properties['Fijado'] -and $_.Pkg.Fijado } | ForEach-Object { $_.Pkg })
            } elseif (Get-Command Get-SoftwareCatalogWithStatus -ErrorAction SilentlyContinue) {
                $pinnedEntries = @(Get-SoftwareCatalogWithStatus -IncludePins | Where-Object Fijado)
            }

            if ($TxtBadgePinnedApps) {
                $TxtBadgePinnedApps.Text = if ($pinnedEntries.Count -eq 1) { "1 fijado" } else { "$($pinnedEntries.Count) fijados" }
                $TxtBadgePinnedApps.Foreground = if ($pinnedEntries.Count -gt 0) { $brushInfo } else { $brushInkDim }
            }
            if ($RowPinnedApps) {
                $RowPinnedApps.BorderBrush = if ($pinnedEntries.Count -gt 0) { $brushInfo } else { $brushLine }
            }
            $TxtEmptyPinnedApps.Visibility = if ($pinnedEntries.Count -eq 0) { 'Visible' } else { 'Collapsed' }
            foreach ($pp in $pinnedEntries) {
                $rowGrid = New-Object System.Windows.Controls.Grid
                $rowGrid.Margin = New-Object System.Windows.Thickness(0, 2, 0, 4)
                $gc0 = New-Object System.Windows.Controls.ColumnDefinition; $gc0.Width = New-Object System.Windows.GridLength(1, [System.Windows.GridUnitType]::Star)
                $gc1 = New-Object System.Windows.Controls.ColumnDefinition; $gc1.Width = [System.Windows.GridLength]::Auto
                [void]$rowGrid.ColumnDefinitions.Add($gc0)
                [void]$rowGrid.ColumnDefinitions.Add($gc1)

                $lblPin = New-Object System.Windows.Controls.TextBlock
                $lblPin.Text = "$($pp.Nombre) ($($pp.Id))"
                $lblPin.FontSize = 12
                $lblPin.Foreground = $brushInk
                $lblPin.VerticalAlignment = 'Center'
                $lblPin.TextTrimming = 'CharacterEllipsis'
                [System.Windows.Controls.Grid]::SetColumn($lblPin, 0)
                [void]$rowGrid.Children.Add($lblPin)

                $btnUnpin = New-Object System.Windows.Controls.Button
                $btnUnpin.Content = "Desfijar"
                $btnUnpin.Style = $secBtnStyle
                $btnUnpin.Padding = New-Object System.Windows.Thickness(8, 2, 8, 2)
                $btnUnpin.FontSize = 11
                $btnUnpin.Margin = New-Object System.Windows.Thickness(8, 0, 0, 0)
                $btnUnpin.Tag = $pp
                $btnUnpin.Add_Click({ & $script:InvokeUnpinSingleApp $this.Tag })
                [System.Windows.Controls.Grid]::SetColumn($btnUnpin, 1)
                [void]$rowGrid.Children.Add($btnUnpin)

                [void]$PanelPinnedApps.Children.Add($rowGrid)
            }
        }
    }

    $RefreshPanelUi = {
        $brushInk    = $window.FindResource("ink")
        $brushInkDim = $window.FindResource("inkDim")
        $brushGold   = $window.FindResource("gold")
        $brushOk     = $window.FindResource("ok")
        $brushWarn   = $window.FindResource("warn")
        $brushBad    = $window.FindResource("bad")
        $brushPanel  = $window.FindResource("panel")
        $secBtnStyle = $window.FindResource("SecondaryButton")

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
                if ($TxtPanelEntradaSub) { $TxtPanelEntradaSub.Text = "Ejecuta Recepción (Entrada)" }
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
                $revTweaks = @($twSt.Tweaks | Where-Object Reversible)
                $actTot    = @($revTweaks | Where-Object Activo).Count
                $TxtPanelTweaks.Text = "$actTot / $($revTweaks.Count) activos"
                $TxtPanelTweaks.Foreground = if ($actTot -gt 0) { $brushGold } else { $brushInk }
                if ($TxtPanelTweaksSub) {
                    $resSec = @($twSt.Niveles | ForEach-Object { "$($_.Key): $($_.Activos)" }) -join ' · '
                    $TxtPanelTweaksSub.Text = $resSec
                }
            } else {
                $TxtPanelTweaks.Text = "No disponible"
                $TxtPanelTweaks.Foreground = $brushInkDim
            }
        }

        $updOv = if (Get-Command Get-UpdatesOverview -ErrorAction SilentlyContinue) { Get-UpdatesOverview } else { $null }
        $script:LastUpdatesOverview = $updOv
        if ($TxtPanelUpdates) {
            if ($updOv) {
                if ($updOv.PauseState.IsPaused) {
                    $TxtPanelUpdates.Text = "Pausadas hasta $($updOv.PauseState.ExpiryLocal.ToString('dd/MM/yyyy'))"
                    $TxtPanelUpdates.Foreground = $brushWarn
                } else {
                    $TxtPanelUpdates.Text = "Activas"
                    $TxtPanelUpdates.Foreground = switch ($updOv.History.HealthState) {
                        'fail' { $brushBad }
                        'warn' { $brushWarn }
                        default { $brushOk }
                    }
                }
                if ($TxtPanelUpdatesSub) {
                    $TxtPanelUpdatesSub.Text = "Último parche: $($updOv.History.SummaryText)"
                }
            } else {
                $TxtPanelUpdates.Text = "No consultado"
                $TxtPanelUpdates.Foreground = $brushInkDim
            }
        }

        if ($TxtPanelDefender) {
            if ($updOv -and $updOv.Defender) {
                if (-not $updOv.Defender.DefenderActive) {
                    $TxtPanelDefender.Text = "Modo pasivo"
                    $TxtPanelDefender.Foreground = $brushInkDim
                } else {
                    $TxtPanelDefender.Text = switch ($updOv.Defender.State) {
                        'ok'   { "Al día" }
                        'warn' { "Revisar ($($updOv.Defender.AgeDays) d)" }
                        default { "Desactualizadas" }
                    }
                    $TxtPanelDefender.Foreground = switch ($updOv.Defender.State) {
                        'ok'   { $brushOk }
                        'warn' { $brushWarn }
                        default { $brushBad }
                    }
                }
                if ($TxtPanelDefenderSub) { $TxtPanelDefenderSub.Text = $updOv.Defender.SummaryText }
            }
        }

        $rb = if (Get-Command Test-SystemRebootPending -ErrorAction SilentlyContinue) {
            Test-SystemRebootPending
        } else {
            @{ Pendiente = $false; Detalle = "No consultado" }
        }
        if ($TxtPanelReinicio) {
            if ($rb.Pendiente) {
                $TxtPanelReinicio.Text = "Reinicio requerido"
                $TxtPanelReinicio.Foreground = $brushWarn
                if ($TxtPanelReinicioSub) { $TxtPanelReinicioSub.Text = $rb.Detalle }
            } else {
                $TxtPanelReinicio.Text = "Al día"
                $TxtPanelReinicio.Foreground = $brushOk
                if ($TxtPanelReinicioSub) { $TxtPanelReinicioSub.Text = "Sin reinicios pendientes" }
            }
        }

        if ($TxtPanelWinget) {
            $wgOk = (Get-Command Test-WingetAvailable -ErrorAction SilentlyContinue) -and (Test-WingetAvailable)
            if ($wgOk) {
                $TxtPanelWinget.Text = "Disponible"
                $TxtPanelWinget.Foreground = $brushOk
                if ($TxtPanelWingetSub) { $TxtPanelWingetSub.Text = "Listo para gestionar apps" }
            } else {
                $TxtPanelWinget.Text = "No detectado"
                $TxtPanelWinget.Foreground = $brushBad
                if ($TxtPanelWingetSub) { $TxtPanelWingetSub.Text = "Instala App Installer" }
            }
        }

        # Renderizar lista de Sugerencias accionables con borde semaforo (verde / amarillo / rojo)
        if ($PanelSugerencias -and (Get-Command Get-ActionableSuggestions -ErrorAction SilentlyContinue)) {
            $PanelSugerencias.Children.Clear()
            $srQuick = if (Get-Command Get-SystemRestoreHealth -ErrorAction SilentlyContinue) { Get-SystemRestoreHealth } else { @{ NeedsAttention = $false; Detalle = '' } }
            $diskPct = $null; $diskGB = $null
            try {
                $sysD = if ($env:SystemDrive) { $env:SystemDrive.TrimEnd('\') } else { 'C:' }
                $ldQuick = Get-CimInstance -ClassName Win32_LogicalDisk -Filter "DeviceID='$sysD'" -ErrorAction SilentlyContinue
                if ($ldQuick -and $ldQuick.Size -gt 0) {
                    $diskGB  = [math]::Round($ldQuick.FreeSpace / 1GB, 1)
                    $diskPct = [math]::Round(($ldQuick.FreeSpace / $ldQuick.Size) * 100.0, 1)
                }
            } catch {}
            $blQuick = $false
            try {
                $shApp = New-Object -ComObject Shell.Application
                $drvIt = $shApp.NameSpace(17).ParseName("$env:SystemDrive\")
                if ($drvIt -and $drvIt.ExtendedProperty("System.Volume.BitLockerProtection") -eq 1) { $blQuick = $true }
            } catch {}

            $sugCtx = @{
                HasBaseline          = ($entradas.Count -gt 0)
                RunsCount            = $history.Count
                RebootPending        = [bool]$rb.Pendiente
                RebootDetail         = [string]$rb.Detalle
                VssNeedsAttention    = [bool]$srQuick.NeedsAttention
                VssDetail            = [string]$srQuick.Detalle
                DefenderActive       = if ($updOv -and $updOv.Defender) { [bool]$updOv.Defender.DefenderActive } else { $false }
                DefenderAgeDays      = if ($updOv -and $updOv.Defender) { $updOv.Defender.AgeDays } else { 0 }
                DefenderSummary      = if ($updOv -and $updOv.Defender) { [string]$updOv.Defender.SummaryText } else { "" }
                UpdatesPaused        = if ($updOv -and $updOv.PauseState) { [bool]$updOv.PauseState.IsPaused } else { $false }
                UpdatesPauseSummary  = if ($updOv -and $updOv.PauseState) { [string]$updOv.PauseState.SummaryText } else { "" }
                DaysSincePatch       = if ($updOv -and $updOv.History) { $updOv.History.DaysSincePatch } else { $null }
                PatchSummary         = if ($updOv -and $updOv.History) { [string]$updOv.History.SummaryText } else { "" }
                SysDiskFreePct       = $diskPct
                SysDiskFreeGB        = $diskGB
                BitLockerActive      = $blQuick
            }

            $sugerencias = @(Get-ActionableSuggestions -Context $sugCtx)
            foreach ($sg in $sugerencias) {
                $semBrush = switch ($sg.Severidad) {
                    'fail' { $brushBad }
                    'warn' { $brushWarn }
                    default { $brushOk }
                }

                $sgBorder = New-Object System.Windows.Controls.Border
                $sgBorder.Background = $brushPanel
                $sgBorder.BorderBrush = $semBrush
                $sgBorder.BorderThickness = New-Object System.Windows.Thickness(4, 1, 1, 1)
                $sgBorder.CornerRadius = New-Object System.Windows.CornerRadius(0)
                $sgBorder.Padding = New-Object System.Windows.Thickness(12, 9, 12, 9)
                $sgBorder.Margin = New-Object System.Windows.Thickness(0, 0, 0, 6)

                $sgGrid = New-Object System.Windows.Controls.Grid
                $sc0 = New-Object System.Windows.Controls.ColumnDefinition; $sc0.Width = New-Object System.Windows.GridLength(1, [System.Windows.GridUnitType]::Star)
                $sc1 = New-Object System.Windows.Controls.ColumnDefinition; $sc1.Width = [System.Windows.GridLength]::Auto
                [void]$sgGrid.ColumnDefinitions.Add($sc0)
                [void]$sgGrid.ColumnDefinitions.Add($sc1)

                $sgTextStack = New-Object System.Windows.Controls.StackPanel
                $sgTextStack.Margin = New-Object System.Windows.Thickness(0, 0, 14, 0)

                $sgTitle = New-Object System.Windows.Controls.TextBlock
                $sgTitle.Text = "[$($sg.Modulo)] $($sg.Titulo)"
                $sgTitle.FontSize = 12.5
                $sgTitle.FontWeight = 'SemiBold'
                $sgTitle.Foreground = $brushInk
                $sgTitle.TextWrapping = 'Wrap'
                [void]$sgTextStack.Children.Add($sgTitle)

                $sgDet = New-Object System.Windows.Controls.TextBlock
                $sgDet.Text = $sg.Detalle
                $sgDet.FontSize = 11.5
                $sgDet.Foreground = $brushInkDim
                $sgDet.TextWrapping = 'Wrap'
                $sgDet.Margin = New-Object System.Windows.Thickness(0, 2, 0, 0)
                [void]$sgTextStack.Children.Add($sgDet)

                [System.Windows.Controls.Grid]::SetColumn($sgTextStack, 0)
                [void]$sgGrid.Children.Add($sgTextStack)

                if ($sg.TextoBoton) {
                    $btnSg = New-Object System.Windows.Controls.Button
                    $btnSg.Content = $sg.TextoBoton
                    $btnSg.Style = $secBtnStyle
                    $btnSg.VerticalAlignment = 'Center'
                    $btnSg.Padding = New-Object System.Windows.Thickness(10, 5, 10, 5)
                    $btnSg.Tag = $sg
                    $btnSg.Add_Click({ & $script:InvokeSuggestionAction $this.Tag })
                    [System.Windows.Controls.Grid]::SetColumn($btnSg, 1)
                    [void]$sgGrid.Children.Add($btnSg)
                }

                $sgBorder.Child = $sgGrid
                [void]$PanelSugerencias.Children.Add($sgBorder)
            }
        }
    }

    $SetActiveTab = {
        param($ActiveName)
        $script:ActiveTabName = $ActiveName
        if ($ViewPanel)           { $ViewPanel.Visibility           = if ($ActiveName -eq 'Panel')           { 'Visible' } else { 'Collapsed' } }
        $ViewSondeo.Visibility      = if ($ActiveName -eq 'Sondeo')          { 'Visible' } else { 'Collapsed' }
        $ViewTweaks.Visibility      = if ($ActiveName -eq 'Tweaks')          { 'Visible' } else { 'Collapsed' }
        if ($ViewActualizaciones) { $ViewActualizaciones.Visibility = if ($ActiveName -eq 'Actualizaciones') { 'Visible' } else { 'Collapsed' } }
        $ViewSoftware.Visibility    = if ($ActiveName -eq 'Software')        { 'Visible' } else { 'Collapsed' }
        $ViewComparativa.Visibility = if ($ActiveName -eq 'Comparativa')     { 'Visible' } else { 'Collapsed' }
        & $PaintTabButtons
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
    if ($BtnTabActualizaciones) {
        $BtnTabActualizaciones.Add_Click({
            if (-not $script:BgTask.Busy) { & $RefreshUpdatesUi }
            & $SetActiveTab 'Actualizaciones'
        })
    }
    $BtnTabSoftware.Add_Click({
        if (-not $script:BgTask.Busy) { & $RefreshSoftwareUi }
        & $SetActiveTab 'Software'
    })
    $BtnTabComparativa.Add_Click({
        if (-not $script:BgTask.Busy) { & $RefreshHistoryUi }
        & $SetActiveTab 'Comparativa'
    })

    # --- Vista 2: Sincronizacion bidireccional Perfiles <-> Casillas <-> Etiqueta ---
    $presetDefinitions = [ordered]@{
        Rapido = @{
            Label = 'Diagnostico Rapido'; Index = 0; Btn = $BtnPresetRapido
            Modules = @{ Hardware = $true; Network = $true; Persistence = $true; Antivirus = $true; SystemState = $true; Defender = $false; Benchmark = $false; RestorePoint = $false }
        }
        Entrada = @{
            Label = 'Entrada (Antes)'; Index = 1; Btn = $BtnPresetEntrada
            Modules = @{ Hardware = $true; Network = $true; Persistence = $true; Antivirus = $true; SystemState = $true; Defender = $true; Benchmark = $true; RestorePoint = $true }
        }
        Salida = @{
            Label = 'Salida (Despues)'; Index = 2; Btn = $BtnPresetSalida
            Modules = @{ Hardware = $true; Network = $true; Persistence = $true; Antivirus = $true; SystemState = $true; Defender = $false; Benchmark = $true; RestorePoint = $false }
        }
        BenchmarkSolo = @{
            Label = 'Benchmark Reposo'; Index = 3; Btn = $BtnPresetSoloBm
            Modules = @{ Hardware = $false; Network = $false; Persistence = $false; Antivirus = $false; SystemState = $false; Defender = $false; Benchmark = $true; RestorePoint = $false }
        }
    }
    $diagCheckboxes = @{
        Hardware     = $ChkHardware
        Network      = $ChkNetwork
        Persistence  = $ChkPersistence
        Antivirus    = $ChkAntivirus
        SystemState  = $ChkSystemState
        Defender     = $ChkDefender
        Benchmark    = $ChkBenchmark
        RestorePoint = $ChkRestorePoint
    }

    $HighlightPresetButton = {
        param([string]$ActivePresetKey)
        $brushGold   = $window.FindResource("gold")
        $brushBg     = $window.FindResource("bg")
        $brushPanel2 = $window.FindResource("panel2")
        $brushLine   = $window.FindResource("line")
        $brushInk    = $window.FindResource("ink")
        foreach ($pk in $presetDefinitions.Keys) {
            $b = $presetDefinitions[$pk].Btn
            if (-not $b) { continue }
            $isAct = ($pk -eq $ActivePresetKey)
            $b.Background  = if ($isAct) { $brushGold }   else { $brushPanel2 }
            $b.Foreground  = if ($isAct) { $brushBg }     else { $brushInk }
            $b.BorderBrush = if ($isAct) { $brushGold }   else { $brushLine }
        }
    }

    $ApplyDiagPreset = {
        param([string]$PresetKey)
        if (-not $presetDefinitions.Contains($PresetKey)) { return }
        $def = $presetDefinitions[$PresetKey]
        $script:SyncingDiagPreset = $true
        foreach ($mk in $diagCheckboxes.Keys) {
            $diagCheckboxes[$mk].IsChecked = [bool]$def.Modules[$mk]
        }
        $CmbEtiqueta.SelectedIndex = $def.Index
        & $HighlightPresetButton $PresetKey
        $script:SyncingDiagPreset = $false
        $TxtStatusBar.Text = "Perfil seleccionado: $($def.Label)"
    }

    $SyncPresetFromCheckboxes = {
        if ($script:SyncingDiagPreset) { return }
        $matchedKey = ''
        foreach ($pk in $presetDefinitions.Keys) {
            $mods = $presetDefinitions[$pk].Modules
            $allMatch = $true
            foreach ($mk in $diagCheckboxes.Keys) {
                if ([bool]$diagCheckboxes[$mk].IsChecked -ne [bool]$mods[$mk]) {
                    $allMatch = $false
                    break
                }
            }
            if ($allMatch) {
                $matchedKey = $pk
                break
            }
        }
        $script:SyncingDiagPreset = $true
        if ($matchedKey) {
            $CmbEtiqueta.SelectedIndex = $presetDefinitions[$matchedKey].Index
            & $HighlightPresetButton $matchedKey
        } else {
            $CmbEtiqueta.SelectedIndex = 4 # Personalizado
            & $HighlightPresetButton ''
        }
        $script:SyncingDiagPreset = $false
    }

    $BtnPresetEntrada.Add_Click({ & $ApplyDiagPreset 'Entrada' })
    $BtnPresetSalida.Add_Click({  & $ApplyDiagPreset 'Salida' })
    $BtnPresetRapido.Add_Click({  & $ApplyDiagPreset 'Rapido' })
    $BtnPresetSoloBm.Add_Click({  & $ApplyDiagPreset 'BenchmarkSolo' })

    foreach ($cbDiag in $diagCheckboxes.Values) {
        $cbDiag.Add_Checked($SyncPresetFromCheckboxes)
        $cbDiag.Add_Unchecked($SyncPresetFromCheckboxes)
    }

    $CmbEtiqueta.Add_SelectionChanged({
        if ($script:SyncingDiagPreset) { return }
        $idx = $CmbEtiqueta.SelectedIndex
        switch ($idx) {
            0 { & $ApplyDiagPreset 'Rapido' }
            1 { & $ApplyDiagPreset 'Entrada' }
            2 { & $ApplyDiagPreset 'Salida' }
            3 { & $ApplyDiagPreset 'BenchmarkSolo' }
            default { & $HighlightPresetButton '' }
        }
    })

    $BtnEjecutarSondeo.Add_Click({
        $anyChecked = ($ChkHardware.IsChecked -or $ChkNetwork.IsChecked -or $ChkPersistence.IsChecked -or $ChkAntivirus.IsChecked -or $ChkSystemState.IsChecked -or $ChkDefender.IsChecked -or $ChkBenchmark.IsChecked)
        if (-not $anyChecked) {
            [System.Windows.MessageBox]::Show("Selecciona al menos un módulo de auditoría antes de iniciar.", "SysVanguard", 'OK', 'Information') | Out-Null
            return
        }

        if ($ChkRestorePoint.IsChecked) {
            [void](& $PromptAndRepairVssQuota $true)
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

            $Queue.Enqueue("Generando reporte HTML...")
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

    # --- Vista 3: Tweaks ---
    if ($BtnSubAjustesTodo)        { $BtnSubAjustesTodo.Add_Click({ $script:TweaksSubFilter = 'Todo'; & $RefreshTweaksUi }) }
    if ($BtnSubAjustesSistema)     { $BtnSubAjustesSistema.Add_Click({ $script:TweaksSubFilter = 'Sistema'; & $RefreshTweaksUi }) }
    if ($BtnSubAjustesNavegadores) { $BtnSubAjustesNavegadores.Add_Click({ $script:TweaksSubFilter = 'Navegadores'; & $RefreshTweaksUi }) }
    if ($TxtBuscarTweaks)          { $TxtBuscarTweaks.Add_TextChanged($ApplyTweaksFilter) }
    $BtnSelActivos.Add_Click({
        # Fix 3.3: solo marca los tweaks activos actualmente VISIBLES
        foreach ($kv in $script:TweakCheckboxes.GetEnumerator()) {
            if ($kv.Value.Visibility -eq 'Visible') {
                $kv.Value.IsChecked = [bool]$kv.Value.Tag.Activo
            }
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
        $TxtStatusBar.Text = "Estado de tweaks actualizado."
    })

    $BtnAplicarTweaks.Add_Click({
        $seleccionados = @($script:TweakCheckboxes.Values | Where-Object { $_.IsChecked -eq $true } | ForEach-Object { $_.Tag })
        if ($seleccionados.Count -eq 0) {
            [System.Windows.MessageBox]::Show("Marca al menos un tweak para aplicar.", "SysVanguard", 'OK', 'Information') | Out-Null
            return
        }

        $incluyeDism    = ($seleccionados.Id -contains 'WPFTweaksDiskCleanup')
        $requiereReboot = (@($seleccionados | Where-Object RequiereReinicio).Count -gt 0)
        $avisoDism      = if ($incluyeDism) { "`n`nAtención: incluiste la limpieza profunda DISM (acción única). Puede tardar entre 10 y 30 minutos mientras depura componentes antiguos." } else { "" }

        $listaNombres = ($seleccionados | ForEach-Object { " - [$($_.NivelKey)] $($_.Nombre)" }) -join "`n"
        $msg = "Se ejecutarán los siguientes $($seleccionados.Count) ítem(s) seleccionados:`n`n$listaNombres$avisoDism`n`n¿Continuar?"
        $res = [System.Windows.MessageBox]::Show($msg, "Confirmar operación ($($seleccionados.Count))", 'YesNo', 'Question')
        if ($res -ne 'Yes') { return }

        $crearRp = $false
        if ((Get-Command Test-RestorePointToday -ErrorAction SilentlyContinue) -and -not (Test-RestorePointToday)) {
            $rpChoice = [System.Windows.MessageBox]::Show(
                "No se detectó un punto de restauración creado hoy.`n`n¿Deseas crear uno antes de aplicar los cambios?`n(Sí = Crear punto y aplicar | No = Aplicar sin punto | Cancelar = Abortar)",
                "Punto de restauración preventivo",
                'YesNoCancel',
                'Question'
            )
            if ($rpChoice -eq 'Cancel') { return }
            $crearRp = ($rpChoice -eq 'Yes')
            if ($crearRp) {
                [void](& $PromptAndRepairVssQuota $true)
            }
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

        & $StartBackgroundWork "Aplicando $($seleccionados.Count) tweak(s)..." $workerApply @{ Items = $itemsPayload; CreateRestorePoint = $crearRp; NeedsReboot = $requiereReboot } $false {
            param($OutResult, $ErrMsg)
            & $RefreshTweaksUi
            & $RefreshPanelUi
            $needRb = ($OutResult | Select-Object -Last 1) -eq $true
            $extraRb = if ($needRb) { "`n`nNota: al menos uno de los tweaks aplicados requiere reiniciar Windows para completar su efecto." } else { "" }
            if ($needRb) { $TxtStatusBar.Text = "Tweaks aplicados (reinicio pendiente)." }
            [System.Windows.MessageBox]::Show("Tweaks aplicados y respaldados correctamente.$extraRb", "SysVanguard", 'OK', 'Information') | Out-Null
        }
    })

    $BtnRevertirTweaks.Add_Click({
        $todosMarcados = @($script:TweakCheckboxes.Values | Where-Object { $_.IsChecked -eq $true } | ForEach-Object { $_.Tag })
        $seleccionados = @($todosMarcados | Where-Object Reversible)
        if ($seleccionados.Count -eq 0) {
            $msgNoRev = if ($todosMarcados.Count -gt 0) {
                "Los ítems marcados son limpiezas de [ACCIÓN ÚNICA] y no tienen reversión."
            } else {
                "Marca los tweaks reversibles que deseas restaurar a su estado original."
            }
            [System.Windows.MessageBox]::Show($msgNoRev, "SysVanguard", 'OK', 'Information') | Out-Null
            return
        }
        $listaNombres = ($seleccionados | ForEach-Object { " - [$($_.NivelKey)] $($_.Nombre)" }) -join "`n"
        $msg = "Se revertirán los siguientes $($seleccionados.Count) tweak(s) a sus valores originales:`n`n$listaNombres`n`n¿Deseas continuar?"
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

        & $StartBackgroundWork "Revirtiendo $($seleccionados.Count) tweak(s)..." $workerUndo @{ Items = $itemsPayload } $false {
            param($OutResult, $ErrMsg)
            & $RefreshTweaksUi
            & $RefreshPanelUi
            [System.Windows.MessageBox]::Show("Se revirtieron los tweaks seleccionados a su estado original.", "SysVanguard", 'OK', 'Information') | Out-Null
        }
    })

    $BtnRevertirTodo.Add_Click({
        $msg = "Esta acción restaurará todos los tweaks aplicados por SysVanguard a sus valores originales de Windows.`n`n¿Confirmas la reversión total?"
        $res = [System.Windows.MessageBox]::Show($msg, "Revertir todo a original", 'YesNo', 'Warning')
        if ($res -ne 'Yes') { return }

        $workerUndoAll = {
            param($RootPath, $Cfg, $Queue)
            Import-Module (Join-Path $RootPath "modules\Core\Storage.psm1") -Force -WarningAction SilentlyContinue
            Import-Module (Join-Path $RootPath "modules\Actions\Tweaks.psm1") -Force -WarningAction SilentlyContinue

            $stAll = Get-AllTweaksStatus
            foreach ($t in $stAll.Tweaks) {
                if (-not $t.Reversible) { continue }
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
            [System.Windows.MessageBox]::Show("Todos los tweaks fueron restaurados a su estado original.", "SysVanguard", 'OK', 'Information') | Out-Null
        }
    })

    # --- Vista 4: Actualizaciones ---
    if ($BtnRefrescarUpdates) {
        $BtnRefrescarUpdates.Add_Click({
            & $RefreshUpdatesUi
            $TxtStatusBar.Text = "Estado de actualizaciones verificado."
        })
    }
    if ($BtnActualizarFirmasDefender) {
        $BtnActualizarFirmasDefender.Add_Click({
            & $TriggerDefenderSignatureUpdate
        })
    }
    if ($BtnAplicarPausaTotal) {
        $BtnAplicarPausaTotal.Add_Click({
            $daysVal = 14
            if ($CmbDiasPausaTotal -and $CmbDiasPausaTotal.SelectedItem -and $CmbDiasPausaTotal.SelectedItem.Tag) {
                [void][int]::TryParse([string]$CmbDiasPausaTotal.SelectedItem.Tag, [ref]$daysVal)
            }
            $expPreview = (Get-Date).AddDays($daysVal).ToString('dd/MM/yyyy')
            $ans = [System.Windows.MessageBox]::Show(
                "Se pausarán temporalmente las actualizaciones de Windows durante $daysVal días (se reanudarán solas el $expPreview).`n`nLas firmas de protección de Windows Defender seguirán actualizándose al día.`n`n¿Aplicar pausa temporal?",
                "Confirmar pausa con vencimiento ($daysVal días)",
                'YesNo',
                'Question'
            )
            if ($ans -ne 'Yes') { return }
            $res = Set-WindowsUpdateTemporaryPause -Days $daysVal
            & $RefreshUpdatesUi
            & $RefreshPanelUi
            $TxtStatusBar.Text = $res.Mensaje
            [System.Windows.MessageBox]::Show($res.Mensaje, "Actualizaciones", 'OK', 'Information') | Out-Null
        })
    }
    if ($BtnReanudarUpdates) {
        $BtnReanudarUpdates.Add_Click({
            $res = Resume-WindowsUpdatePause
            & $RefreshUpdatesUi
            & $RefreshPanelUi
            $TxtStatusBar.Text = $res.Mensaje
            [System.Windows.MessageBox]::Show($res.Mensaje, "Actualizaciones", 'OK', 'Information') | Out-Null
        })
    }
    if ($BtnAplicarDeferFeature) {
        $BtnAplicarDeferFeature.Add_Click({
            $daysDef = 180
            if ($CmbDiasDeferFeature -and $CmbDiasDeferFeature.SelectedItem -and $CmbDiasDeferFeature.SelectedItem.Tag) {
                [void][int]::TryParse([string]$CmbDiasDeferFeature.SelectedItem.Tag, [ref]$daysDef)
            }
            $res = Set-WindowsUpdateFeatureDeferral -Days $daysDef
            & $RefreshUpdatesUi
            & $RefreshPanelUi
            $icon = if ($res.Exito) { 'Information' } else { 'Warning' }
            $TxtStatusBar.Text = $res.Mensaje
            [System.Windows.MessageBox]::Show($res.Mensaje, "Pausa parcial de versiones", 'OK', $icon) | Out-Null
        })
    }
    if ($BtnQuitarDeferFeature) {
        $BtnQuitarDeferFeature.Add_Click({
            $res = Remove-WindowsUpdateFeatureDeferral
            & $RefreshUpdatesUi
            & $RefreshPanelUi
            $TxtStatusBar.Text = $res.Mensaje
            [System.Windows.MessageBox]::Show($res.Mensaje, "Pausa parcial de versiones", 'OK', 'Information') | Out-Null
        })
    }
    if ($BtnToggleExcludeDrivers) {
        $BtnToggleExcludeDrivers.Add_Click({
            $enableNext = [bool]$this.Tag
            $res = Set-UpdatesSubsystemToggle -Subsystem 'ExcludeDrivers' -Enable $enableNext
            & $RefreshUpdatesUi
            $TxtStatusBar.Text = $res.Mensaje
        })
    }
    if ($BtnTogglePauseStore) {
        $BtnTogglePauseStore.Add_Click({
            $enableNext = [bool]$this.Tag
            $res = Set-UpdatesSubsystemToggle -Subsystem 'PauseStore' -Enable $enableNext
            & $RefreshUpdatesUi
            $TxtStatusBar.Text = $res.Mensaje
        })
    }
    if ($BtnTogglePauseOffice) {
        $BtnTogglePauseOffice.Add_Click({
            $enableNext = [bool]$this.Tag
            $res = Set-UpdatesSubsystemToggle -Subsystem 'PauseOffice' -Enable $enableNext
            & $RefreshUpdatesUi
            if (-not $res.Exito) {
                [System.Windows.MessageBox]::Show($res.Mensaje, "Microsoft Office", 'OK', 'Warning') | Out-Null
            } else {
                $TxtStatusBar.Text = $res.Mensaje
            }
        })
    }

    # --- Vista 5: WinUtil ---
    if ($TxtBuscarSoftware) { $TxtBuscarSoftware.Add_TextChanged($RenderSoftwareGrid) }
    $BtnSwSelNinguno.Add_Click({
        foreach ($kv in $script:SoftwareCheckboxes.GetEnumerator()) {
            $kv.Value.IsChecked = $false
        }
        & $UpdateSoftwareCounter
    })
    $BtnRefrescarSoftware.Add_Click({
        & $RefreshSoftwareUi
        $TxtStatusBar.Text = "Catálogo WinUtil actualizado."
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

    if ($BtnFijarSoftware) {
        $BtnFijarSoftware.Add_Click({
            if (-not (Test-WingetAvailable)) {
                [System.Windows.MessageBox]::Show("Microsoft WinGet no está disponible en este equipo.", "WinGet no encontrado", 'OK', 'Warning') | Out-Null
                return
            }
            $selSw = @($script:SoftwareCheckboxes.Values | Where-Object { $_.IsChecked -eq $true } | ForEach-Object { $_.Tag })
            if ($selSw.Count -eq 0) {
                [System.Windows.MessageBox]::Show("Marca al menos un programa instalado para fijar o desfijar su versión.", "WinGet Pin", 'OK', 'Information') | Out-Null
                return
            }
            $instaladosSel = @($selSw | Where-Object Instalado)
            if ($instaladosSel.Count -eq 0) {
                [System.Windows.MessageBox]::Show("Solo se puede fijar la versión (Pin) de programas que ya estén instalados en el equipo.", "WinGet Pin", 'OK', 'Information') | Out-Null
                return
            }

            $allAlreadyPinned = (@($instaladosSel | Where-Object { -not $_.Fijado }).Count -eq 0)
            $pinMode = if ($allAlreadyPinned) { 'unpin' } else { 'pin' }
            $targetsPin = if ($pinMode -eq 'pin') { @($instaladosSel | Where-Object { -not $_.Fijado }) } else { $instaladosSel }
            $accionTxt = if ($pinMode -eq 'pin') { "fijar la versión (no se actualizarán por lote)" } else { "quitar el bloqueo de versión" }
            $listaTxt = ($targetsPin | ForEach-Object { " - $($_.Nombre) ($($_.Id))" }) -join "`n"

            $ans = [System.Windows.MessageBox]::Show(
                "Se va a $accionTxt en $($targetsPin.Count) programa(s):`n`n$listaTxt`n`n¿Continuar?",
                "Confirmar WinGet Pin",
                'YesNo',
                'Question'
            )
            if ($ans -ne 'Yes') { return }

            $pinPayload = @($targetsPin | ForEach-Object { @{ Id = $_.Id; Nombre = $_.Nombre } })
            $workerPin = {
                param($RootPath, $Cfg, $Queue)
                Import-Module (Join-Path $RootPath "modules\Core\Storage.psm1") -Force -WarningAction SilentlyContinue
                Import-Module (Join-Path $RootPath "modules\Actions\Software.psm1") -Force -WarningAction SilentlyContinue
                $okC = 0
                $errs = [System.Collections.Generic.List[string]]::new()
                foreach ($it in $Cfg.Packages) {
                    $Queue.Enqueue("WinGet Pin [$($Cfg.Mode)]: $($it.Nombre)...")
                    $r = if ($Cfg.Mode -eq 'pin') { Add-WingetPackagePin -PackageId $it.Id } else { Remove-WingetPackagePin -PackageId $it.Id }
                    if ($r -and $r.Exito) { $okC++ } else { $errs.Add("$($it.Nombre): $($r.Mensaje)") }
                }
                return [PSCustomObject]@{ OkCount = $okC; Total = $Cfg.Packages.Count; Errors = @($errs) }
            }
            & $StartBackgroundWork "Actualizando pines de versión en WinGet..." $workerPin @{ Packages = $pinPayload; Mode = $pinMode } $false {
                param($OutResult, $ErrMsg)
                & $RefreshSoftwareUi
                & $RefreshUpdatesUi
                $resP = if ($OutResult) { ($OutResult | Select-Object -Last 1) } else { $null }
                if ($resP -and @($resP.Errors).Count -gt 0) {
                    $eTxt = ($resP.Errors | ForEach-Object { " - $_" }) -join "`n"
                    [System.Windows.MessageBox]::Show("Completado ($($resP.OkCount)/$($resP.Total)). Avisos:`n$eTxt", "WinGet Pin", 'OK', 'Warning') | Out-Null
                } elseif ($resP) {
                    $TxtStatusBar.Text = "WinGet Pin aplicado en $($resP.OkCount) programa(s)."
                }
            }
        })
    }

    $BtnRefrescarHist.Add_Click({ & $RefreshHistoryUi })

    # --- Boton de Configuracion (engranaje) y modal interno ---
    $LoadConfigModal = {
        $br = if (Get-Command Get-ReportBranding -ErrorAction SilentlyContinue) { Get-ReportBranding } else { @{ NombreServicio = 'SysVanguard report'; Contacto = ''; CarpetaReportes = '' } }
        $script:ConfigCustomReportDir = [string]$br.CarpetaReportes
        if ($TxtRutaReportes)  { $TxtRutaReportes.Text  = if ($script:ConfigCustomReportDir) { $script:ConfigCustomReportDir } else { "Escritorio (por defecto)" } }
        if ($TxtBrandNombre)   { $TxtBrandNombre.Text   = [string]$br.NombreServicio }
        if ($TxtBrandContacto) { $TxtBrandContacto.Text = [string]$br.Contacto }
    }

    if ($BtnConfiguracion -and $OverlayConfiguracion) {
        $BtnConfiguracion.Add_Click({
            & $LoadConfigModal
            $OverlayConfiguracion.Visibility = 'Visible'
        })
    }
    if ($BtnCerrarConfig -and $OverlayConfiguracion) {
        $BtnCerrarConfig.Add_Click({ $OverlayConfiguracion.Visibility = 'Collapsed' })
    }
    if ($CmbTemaGui) {
        $CmbTemaGui.Add_SelectionChanged({
            if ($script:SuppressThemeEvent) { return }
            $selItem = $this.SelectedItem
            if (-not $selItem) { return }
            $chosen = if ($selItem -is [System.Windows.Controls.ComboBoxItem]) { [string]$selItem.Content } else { [string]$selItem }
            $normChosen = Set-GuiTheme -Window $window -ThemeName $chosen
            & $PaintTabButtons
            & $PaintCategoryButtons
            & $HighlightPresetButton $(if ($CmbEtiqueta.SelectedIndex -eq 0) { 'Rapido' } elseif ($CmbEtiqueta.SelectedIndex -eq 1) { 'Entrada' } elseif ($CmbEtiqueta.SelectedIndex -eq 2) { 'Salida' } elseif ($CmbEtiqueta.SelectedIndex -eq 3) { 'BenchmarkSolo' } else { '' })
            if ($TxtStatusBar) { $TxtStatusBar.Text = "Tema activo: $normChosen" }
        })
    }
    if ($BtnCambiarRutaReportes) {
        $BtnCambiarRutaReportes.Add_Click({
            Add-Type -AssemblyName System.Windows.Forms
            $dlg = New-Object System.Windows.Forms.FolderBrowserDialog
            $dlg.Description = "Selecciona la carpeta donde se guardarán los reportes HTML de SysVanguard"
            $curDir = Get-EffectiveReportsDir
            if (Test-Path -LiteralPath $curDir) { $dlg.SelectedPath = $curDir }
            if ($dlg.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK -and $dlg.SelectedPath) {
                $script:ConfigCustomReportDir = $dlg.SelectedPath
                $TxtRutaReportes.Text = $script:ConfigCustomReportDir
            }
        })
    }
    if ($BtnResetRutaReportes) {
        $BtnResetRutaReportes.Add_Click({
            $script:ConfigCustomReportDir = ''
            $TxtRutaReportes.Text = "Escritorio (por defecto)"
        })
    }
    if ($BtnGuardarConfig) {
        $BtnGuardarConfig.Add_Click({
            $newNombre = if ($TxtBrandNombre -and $TxtBrandNombre.Text.Trim()) { $TxtBrandNombre.Text.Trim() } else { 'SysVanguard report' }
            $newCont   = if ($TxtBrandContacto) { $TxtBrandContacto.Text.Trim() } else { '' }
            $ok = Save-BrandingSetting -Values @{
                NombreServicio  = $newNombre
                Contacto        = $newCont
                CarpetaReportes = $script:ConfigCustomReportDir
            }
            if ($ok) {
                $TxtStatusBar.Text = "Preferencias guardadas correctamente."
                $OverlayConfiguracion.Visibility = 'Collapsed'
            } else {
                [System.Windows.MessageBox]::Show("No se pudieron guardar las preferencias en config\branding.psd1.", "SysVanguard", 'OK', 'Warning') | Out-Null
            }
        })
    }
    if ($BtnAbrirCarpetaDatos) {
        $BtnAbrirCarpetaDatos.Add_Click({
            $dDir = if (Get-Command Get-SysVanguardDataDir -ErrorAction SilentlyContinue) { Get-SysVanguardDataDir } else { Join-Path $env:ProgramData 'SondeoPC' }
            if (Test-Path -LiteralPath $dDir) {
                Start-Process -FilePath 'explorer.exe' -ArgumentList "`"$dDir`""
            } else {
                [System.Windows.MessageBox]::Show("La carpeta de datos locales ($dDir) aún no existe en este equipo.", "SysVanguard", 'OK', 'Information') | Out-Null
            }
        })
    }
    if ($BtnEliminarSinRastro) {
        $BtnEliminarSinRastro.Add_Click({
            if ($script:BgTask.Busy) {
                [System.Windows.MessageBox]::Show("Espera a que termine la tarea actual antes de desinstalar.", "SysVanguard", 'OK', 'Warning') | Out-Null
                return
            }
            $locs = if (Get-Command Get-SysVanguardLocations -ErrorAction SilentlyContinue) { Get-SysVanguardLocations } else {
                @{ ProgramaDir = $rootDir; ProgramFilesDir = (Join-Path $env:ProgramFiles 'SysVanguard'); DatosDir = (Join-Path $env:ProgramData 'SondeoPC'); ReportesDir = (Get-EffectiveReportsDir) }
            }
            # Fix 6.4: mostrar UNICAMENTE las rutas que existen realmente en este equipo
            $presentLines = @()
            if ($locs.ProgramFilesDir -and (Test-Path -LiteralPath $locs.ProgramFilesDir)) {
                $presentLines += " - Programa instalado: $($locs.ProgramFilesDir)"
            }
            if ($locs.DatosDir -and (Test-Path -LiteralPath $locs.DatosDir)) {
                $presentLines += " - Datos e historial: $($locs.DatosDir)"
            }
            if ($locs.TempFallbackDir -and (Test-Path -LiteralPath $locs.TempFallbackDir)) {
                $presentLines += " - Temporales: $($locs.TempFallbackDir)"
            }
            if ($presentLines.Count -eq 0) {
                [System.Windows.MessageBox]::Show("No hay carpetas locales ni instalación fija en Archivos de programa para eliminar.", "SysVanguard", 'OK', 'Information') | Out-Null
                return
            }

            $msgConfirm = (@("Se eliminarán las siguientes ubicaciones encontradas en este equipo:", "") + $presentLines + @("", "¿Deseas continuar con la desinstalación limpia?")) -join "`n"
            if ([System.Windows.MessageBox]::Show($msgConfirm, "Desinstalar SysVanguard", 'YesNo', 'Warning') -ne 'Yes') {
                return
            }

            $twCheck = Get-AllTweaksStatus
            $actCount = if ($twCheck) { @($twCheck.Tweaks | Where-Object Activo).Count } else { 0 }
            if ($actCount -gt 0) {
                $revChoice = [System.Windows.MessageBox]::Show(
                    "Hay $actCount tweak(s) activos actualmente en este equipo.`n`n¿Deseas revertirlos a los valores originales de Windows antes de borrar los respaldos?`n(Sí = Revertir primero | No = Mantener tweaks aplicados | Cancelar = Abortar)",
                    "Tweaks activos detectados",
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

            $repFolder = Get-EffectiveReportsDir
            $repsList = if ($repFolder -and (Test-Path -LiteralPath $repFolder)) {
                @(Get-ChildItem -LiteralPath $repFolder -Filter 'sysvanguard-*.html' -File -ErrorAction SilentlyContinue)
            } else { @() }
            $borrarReportes = $false
            if ($repsList.Count -gt 0) {
                $repChoice = [System.Windows.MessageBox]::Show(
                    "Se encontraron $($repsList.Count) reporte(s) HTML en $repFolder.`n`n¿Deseas eliminarlos también? (Elige 'No' si quieres conservarlos).",
                    "Reportes guardados",
                    'YesNo',
                    'Question'
                )
                $borrarReportes = ($repChoice -eq 'Yes')
            }

            [void](Remove-SysVanguardTraces -IncludeReports:$borrarReportes -ScheduleProgramRemoval)
            [System.Windows.MessageBox]::Show("Datos locales eliminados correctamente. La ventana se cerrará para completar la limpieza final.", "SysVanguard", 'OK', 'Information') | Out-Null
            $OverlayConfiguracion.Visibility = 'Collapsed'
            $window.Close()
        })
    }

    # --- Menu de Mas opciones (tres puntos) ---
    if ($BtnMasOpciones -and $MenuMasOpciones) {
        $BtnMasOpciones.Add_Click({
            $MenuMasOpciones.PlacementTarget = $BtnMasOpciones
            $MenuMasOpciones.Placement = [System.Windows.Controls.Primitives.PlacementMode]::Bottom
            $MenuMasOpciones.IsOpen = $true
        })
    }
    if ($MenuAbrirUltimoReporte) {
        $MenuAbrirUltimoReporte.Add_Click({
            $repFolder = Get-EffectiveReportsDir
            $latest = if ($repFolder -and (Test-Path -LiteralPath $repFolder)) {
                Get-ChildItem -LiteralPath $repFolder -Filter 'sysvanguard-*.html' -File -ErrorAction SilentlyContinue |
                    Sort-Object LastWriteTime -Descending | Select-Object -First 1
            } else { $null }
            if ($latest) {
                Start-Process -FilePath $latest.FullName
                $TxtStatusBar.Text = "Abriendo reporte: $($latest.Name)"
            } else {
                [System.Windows.MessageBox]::Show("Aún no se ha generado ningún reporte HTML en '$repFolder'.`n`nEjecuta primero un análisis en la pestaña 'Diagnóstico'.", "Sin reportes todavía", 'OK', 'Information') | Out-Null
            }
        })
    }
    if ($MenuExportarHistorial) {
        $MenuExportarHistorial.Add_Click({
            $histPath = Get-DefaultHistoryPath
            if (-not (Test-Path -LiteralPath $histPath)) {
                [System.Windows.MessageBox]::Show("Aún no existe historial registrado en este equipo.", "Exportar historial", 'OK', 'Information') | Out-Null
                return
            }
            $dlg = New-Object Microsoft.Win32.SaveFileDialog
            $dlg.Title = "Exportar historial de SysVanguard"
            $dlg.FileName = "sysvanguard-historial-$env:COMPUTERNAME-$(Get-Date -Format 'yyyyMMdd').json"
            $dlg.Filter = "Archivo JSON (*.json)|*.json"
            if ($dlg.ShowDialog() -eq $true -and $dlg.FileName) {
                Copy-Item -LiteralPath $histPath -Destination $dlg.FileName -Force
                $TxtStatusBar.Text = "Historial exportado en: $($dlg.FileName)"
            }
        })
    }
    if ($MenuBuscarActualizaciones) {
        $MenuBuscarActualizaciones.Add_Click({
            try {
                [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
                $req = [System.Net.HttpWebRequest]::Create("https://github.com/DamagedGhost/sysvanguard/releases/latest")
                $req.Method = 'HEAD'
                $req.AllowAutoRedirect = $true
                $req.Timeout = 8000
                $resp = $req.GetResponse()
                $finalUri = [string]$resp.ResponseUri.AbsoluteUri
                $resp.Close()
                if ($finalUri -match '/tag/(v[0-9]+\.[0-9]+\.[0-9]+[^/\?]*)$') {
                    $latestTag = $matches[1]
                    $curTag = "v$ScriptVersion"
                    if ($latestTag -eq $curTag) {
                        [System.Windows.MessageBox]::Show("Ya estás usando la última versión de SysVanguard ($curTag).", "Actualizaciones", 'OK', 'Information') | Out-Null
                    } else {
                        $ans = [System.Windows.MessageBox]::Show("Hay una nueva versión disponible: $latestTag (actual: $curTag).`n`n¿Deseas abrir la página de lanzamientos en GitHub?", "Actualización disponible", 'YesNo', 'Information')
                        if ($ans -eq 'Yes') { Start-Process "https://github.com/DamagedGhost/sysvanguard/releases/latest" }
                    }
                } else {
                    [System.Windows.MessageBox]::Show("No se pudo determinar la última versión publicada en GitHub.", "Actualizaciones", 'OK', 'Warning') | Out-Null
                }
            } catch {
                [System.Windows.MessageBox]::Show("No se pudo conectar con GitHub para buscar actualizaciones.`n$($_.Exception.Message)", "Actualizaciones", 'OK', 'Warning') | Out-Null
            }
        })
    }
    if ($MenuAbrirAyuda) {
        $MenuAbrirAyuda.Add_Click({
            Start-Process "https://github.com/DamagedGhost/sysvanguard"
        })
    }
    if ($MenuAcercaDe) {
        $MenuAcercaDe.Add_Click({
            [System.Windows.MessageBox]::Show(
                "SysVanguard v$ScriptVersion`nSuite de diagnóstico, tweaks reversibles y gestión de software vía Microsoft WinGet para Windows.`n`nLicencia: MIT`nRepositorio: github.com/DamagedGhost/sysvanguard",
                "Acerca de SysVanguard",
                'OK',
                'Information'
            ) | Out-Null
        })
    }

    & $ApplyDiagPreset 'Rapido'
    & $RefreshPanelUi
    & $RefreshTweaksUi
    & $RefreshSoftwareUi
    & $RefreshUpdatesUi
    & $RefreshHistoryUi
    & $SetActiveTab 'Panel'

    [void]$window.ShowDialog()
}

Export-ModuleMember -Function Show-SysVanguardGui, Get-WindowsDefaultGuiTheme, Set-GuiTheme, Save-BrandingSetting, Save-GuiThemePreference
