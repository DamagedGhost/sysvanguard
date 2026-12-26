<#
    SmokeTest.ps1
    Suite de validacion determinista y no destructiva para SysVanguard.
    Puede ejecutarse sin permisos de Administrador antes de cualquier commit:
      powershell -NoProfile -ExecutionPolicy Bypass -File .\tests\SmokeTest.ps1
#>

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot

Write-Host "=== SYSVANGUARD SMOKE TEST SUITE ===" -ForegroundColor Cyan

# 1. Validacion AST de todos los scripts y manifiestos PowerShell
$psFiles = @(Get-ChildItem -Path $root -Include *.ps1,*.psm1,*.psd1 -File -Recurse | Where-Object { $_.FullName -notmatch '\\\.git\\' })
foreach ($f in $psFiles) {
    $tokens = $null; $errors = $null
    [void][System.Management.Automation.Language.Parser]::ParseFile($f.FullName, [ref]$tokens, [ref]$errors)
    if ($errors.Count -gt 0) {
        throw "Error de sintaxis AST en $($f.FullName): $($errors[0].Message)"
    }
}
Write-Host "[PASS] 1. Sintaxis AST validada en $($psFiles.Count) archivos (.ps1/.psm1/.psd1)." -ForegroundColor Green

# 2. Validacion estricta de TODOS los JSON en config/ + bloques InvokeScript/UndoScript + PSD1
$jsonFiles = @(Get-ChildItem -Path (Join-Path $root "config") -Filter *.json -File)
foreach ($jf in $jsonFiles) {
    [void](Get-Content -LiteralPath $jf.FullName -Raw -Encoding UTF8 | ConvertFrom-Json)
}
$essential = Get-Content -LiteralPath (Join-Path $root "config\essential.json") -Raw -Encoding UTF8 | ConvertFrom-Json
$software  = Get-Content -LiteralPath (Join-Path $root "config\software.json")  -Raw -Encoding UTF8 | ConvertFrom-Json
[void](Import-PowerShellDataFile -LiteralPath (Join-Path $root "config\branding.psd1"))
[void](Import-PowerShellDataFile -LiteralPath (Join-Path $root "config\version.psd1"))

Import-Module (Join-Path $root "modules\Core\Storage.psm1") -Force
Get-ChildItem -LiteralPath (Join-Path $root "modules") -Filter *.psm1 -Recurse |
    Where-Object { $_.Name -ne 'Storage.psm1' } |
    ForEach-Object { Import-Module $_.FullName -Force -WarningAction SilentlyContinue }

$appVersion = Get-SysVanguardVersion
if (-not $appVersion -or $appVersion -eq '0.0.0') { throw "No se pudo leer config\version.psd1" }

$installPath = Join-Path $root "install.ps1"
if (-not (Test-Path -LiteralPath $installPath)) { throw "Falta bootstrapper install.ps1 en la raiz del repositorio." }
$installBytes = [System.IO.File]::ReadAllBytes($installPath)
$nonAscii = @($installBytes | Where-Object { $_ -gt 127 })
if ($nonAscii.Count -gt 0) {
    throw "install.ps1 contiene $($nonAscii.Count) byte(s) no ASCII (incluyendo BOM, tildes o enes)."
}
$instTokens = $null; $instErrors = $null
$instAst = [System.Management.Automation.Language.Parser]::ParseFile($installPath, [ref]$instTokens, [ref]$instErrors)
$instVerParam = $instAst.ParamBlock.Parameters | Where-Object { $_.Name.VariablePath.UserPath -eq 'Version' } | Select-Object -First 1
if (-not $instVerParam -or [string]$instVerParam.DefaultValue.SafeGetValue() -ne "v$appVersion") {
    throw "install.ps1 `$Version por defecto debe ser 'v$appVersion'."
}

$sectionNames = Get-TweakSectionNames -Catalog $essential
if ($sectionNames.Count -eq 0 -or ($sectionNames -notcontains 'Navegadores')) {
    throw "Secciones invalidas en essential.json: $($sectionNames -join ', ')"
}

$expectedTweakCount = 0
$scriptBlocksChecked = 0
foreach ($sec in $sectionNames) {
    foreach ($p in $essential.$sec.PSObject.Properties) {
        $expectedTweakCount++
        foreach ($reqProp in @('descripcion', 'advertencia_riesgo', 'como_se_revierte', 'reversible', 'requiere_reinicio')) {
            if ($null -eq $p.Value.PSObject.Properties[$reqProp]) {
                throw "Falta propiedad '$reqProp' en tweak $($p.Name)"
            }
        }
        if ($p.Name -in @('WPFTweaksDeleteTempFiles', 'WPFTweaksDiskCleanup') -and $p.Value.reversible -ne $false) {
            throw "La accion puntual $($p.Name) debe declarar reversible = false."
        }
        if ($p.Name -eq 'WPFTweaksDiskCleanup' -and (($p.Value.InvokeScript -join "`n") -match '/ResetBase')) {
            throw "WPFTweaksDiskCleanup no debe contener /ResetBase."
        }
        foreach ($field in @('InvokeScript', 'UndoScript', 'CheckScript')) {
            if ($p.Value.PSObject.Properties[$field] -and $p.Value.$field) {
                $code = ($p.Value.$field -join "`n")
                $t = $null; $e = $null
                [void][System.Management.Automation.Language.Parser]::ParseInput($code, [ref]$t, [ref]$e)
                if ($e.Count -gt 0) { throw "Error AST en $($p.Name).$field : $($e[0].Message)" }
                $scriptBlocksChecked++
            }
        }
    }
}
if (-not ($essential.Navegadores.PSObject.Properties['WPFTweaksEdgeDebloat']) -or -not ($essential.Navegadores.PSObject.Properties['WPFTweaksBraveDebloat'])) {
    throw "Edge y Brave deben residir en la seccion Navegadores de essential.json"
}
if (@($software.Paquetes).Count -eq 0 -or -not ($software.Paquetes.id -contains 'Zen-Team.Zen-Browser')) {
    throw "Catalogo software.json incompleto o falta Zen-Team.Zen-Browser"
}
$iconsDir = Join-Path $root "assets\icons"
$missingIcons = @($software.Paquetes | Where-Object { -not (Test-Path -LiteralPath (Join-Path $iconsDir "$($_.id).png")) } | ForEach-Object { $_.id })
if ($missingIcons.Count -gt 0) {
    throw "Faltan $($missingIcons.Count) icono(s) PNG en assets\icons\: $($missingIcons -join ', ')"
}
Write-Host "[PASS] 2. Configuracion validada (v$appVersion | $($jsonFiles.Count) JSON | $($sectionNames.Count) secciones / $expectedTweakCount tweaks | $scriptBlocksChecked scriptblocks | $(@($software.Paquetes).Count) paquetes WinGet + iconos PNG)." -ForegroundColor Green

# 3. Controles de seguridad y resolucion dinamica de catalogos + codigos WinGet
$lol = Resolve-PersistenceTarget -RawCommand "powershell.exe" -RawArguments "-w hidden -enc ZQBjAGgAbwAgAGgAaQA="
if (-not $lol.Sospechoso) { throw "Fallo en deteccion de argumentos fileless en LOLBin." }

$blockedPkg = Install-CuratedSoftware -PackageId "Paquete.NoAutorizado;calc.exe"
if ($blockedPkg.Exito -ne $false) { throw "Fallo en validacion de lista blanca de WinGet." }

$blockedPin = Add-WingetPackagePin -PackageId "Paquete.NoAutorizado;calc.exe"
if ($blockedPin.Exito -ne $false) { throw "Fallo en validacion de lista blanca de Add-WingetPackagePin." }

$vssOff = Get-SystemRestoreHealth -MockInput @{ Enabled = $false }
$vssLow = Get-SystemRestoreHealth -MockInput @{ Enabled = $true; MaxSpaceGB = 2.0; MaxPercent = 2.5 }
$vssOk  = Get-SystemRestoreHealth -MockInput @{ Enabled = $true; MaxSpaceGB = 25.0; MaxPercent = 10.0 }
if (-not ($vssOff.NeedsAttention -and $vssLow.NeedsAttention -and -not $vssOk.NeedsAttention)) {
    throw "Fallo la evaluacion de cuota Shadow Storage en Get-SystemRestoreHealth."
}

$sugTest = @(Get-ActionableSuggestions -Context @{
    HasBaseline         = $false
    RunsCount           = 0
    RebootPending       = $true
    RebootDetail        = 'Windows Update'
    VssNeedsAttention   = $true
    VssDetail           = 'Limite bajo'
    DefenderActive      = $true
    DefenderAgeDays     = 10
    DefenderSummary     = '10 dias'
    UpdatesPaused       = $true
    UpdatesPauseSummary = 'Pausadas hasta 15/01/2027'
    DaysSincePatch      = 55
    PatchSummary        = 'Hace 55 dias'
    SysDiskFreePct      = 45.0
    SysDiskFreeGB       = 120.0
    BitLockerActive     = $false
})
if ($sugTest.Count -lt 5 -or $sugTest[0].Id -ne 'DefenderSignaturesStale' -or $sugTest[0].Severidad -ne 'fail') {
    throw "Get-ActionableSuggestions no priorizo DefenderSignaturesStale (fail) al inicio."
}

$twSt = Get-AllTweaksStatus
if ($twSt.Tweaks.Count -ne $expectedTweakCount) {
    throw "Get-AllTweaksStatus devolvio $($twSt.Tweaks.Count) tweaks pero el catalogo define $expectedTweakCount."
}

$kits = Get-SoftwareKits
if ($kits.Count -lt 2) { throw "Get-SoftwareKits no cargo los kits de software.json" }

$exit0  = Resolve-WingetExitCode -ExitCode 0           -Action 'install'
$exit2B = Resolve-WingetExitCode -ExitCode -1978335189 -Action 'install'
$exit61 = Resolve-WingetExitCode -ExitCode -1978335135 -Action 'install'
$exitUp = Resolve-WingetExitCode -ExitCode -1978335189 -Action 'upgrade'
$exitUn = Resolve-WingetExitCode -ExitCode -1978335212 -Action 'uninstall'
$exit7D = Resolve-WingetExitCode -ExitCode -1978335107 -Action 'uninstall'
if (-not ($exit0.Exito -and $exit2B.Exito -and $exit61.Exito -and $exitUp.Exito -and -not $exitUn.Exito -and -not $exit7D.Exito -and $exit7D.Mensaje -match 'ambito de usuario')) {
    throw "Fallo la interpretacion de codigos de salida de WinGet."
}

$rbCheck = Test-SystemRebootPending
if ($null -eq $rbCheck -or -not $rbCheck.Contains('Pendiente')) {
    throw "Test-SystemRebootPending no devolvio estructura esperada."
}
Write-Host "[PASS] 3. Seguridad LOLBin, lista blanca WinGet, Kits ($($kits.Count)), codigos WinGet (0/0x8A15002B/0x8A150061) y $expectedTweakCount tweaks dinamicos OK." -ForegroundColor Green

# 4. Prueba determinista de reporte HTML (con mocks reproducibles, sin depender del hardware local)
$tmpDir = Join-Path $env:TEMP ("sv_smoketest_" + [guid]::NewGuid().ToString('N'))
New-Item -Path $tmpDir -ItemType Directory -Force | Out-Null
$tmpHist = Join-Path $tmpDir "historial.json"
try {
    if (-not (Get-Command New-ReportSection -ErrorAction SilentlyContinue)) {
        throw "New-ReportSection no esta exportada por Report.psm1."
    }
    $histMock = @(
        [PSCustomObject]@{ Fecha = (Get-Date).AddDays(-1).ToString('s'); Equipo = 'TEST-PC'; VersionScript = $appVersion; Etiqueta = 'Entrada (Antes)'; TiempoArranqueSeg = 42.0; CpuReposoPromedio = 18.0; RamUsoGB = 8.4; RamUsoPctPromedio = 52.5; ProcesosPromedio = 140; EspacioLibreC_GB = 200; ItemsSospechosos = 2; AmenazasDefender = 0 },
        [PSCustomObject]@{ Fecha = (Get-Date).ToString('s'); Equipo = 'TEST-PC'; VersionScript = $appVersion; Etiqueta = 'Salida (Despues)'; TiempoArranqueSeg = 21.5; CpuReposoPromedio = 4.2; RamUsoGB = 5.1; RamUsoPctPromedio = 31.9; ProcesosPromedio = 95; EspacioLibreC_GB = 250; ItemsSospechosos = 0; AmenazasDefender = 0 }
    )
    ($histMock | ConvertTo-Json -Depth 4) | Out-File -FilePath $tmpHist -Encoding UTF8

    $mockData = [ordered]@{
        Etiqueta    = 'Smoke<script>alert(1)</script>'
        SystemState = [PSCustomObject]@{
            SO = 'Windows 11 Test'; Build = '10.0.26100'; UltimoArranque = (Get-Date).AddHours(-1)
            TiempoArranqueSeg = 45.0; TiempoArranque = '45.0 s (Test)'
            UptimeDias = 0.1; ReinicioPendiente = 'SI (Windows Update)'; RebootPendingBool = $true
            PantallazosBSOD = '0 en ultimos 30 dias'; BsodCount30d = 0
            IntegridadImagen = 'Corrupcion reparable detectada (DISM)'; BitLockerSistema = 'ACTIVO (Unidad protegida)'
            UltimoUpdate = 'Hace 52 días (Test)'; DiasDesdeUltimoParche = 52
            EstadoUpdates = 'Pausadas hasta 15/01/2027'; UpdatesPausadasBool = $true
            FirmasDefender = 'Al día'; DefenderSigAgeDays = 1; Activacion = 'Activado'
        }
        Hardware = [ordered]@{
            Disks = @([PSCustomObject]@{ FriendlyName = 'NVMe Test'; MediaType = 'SSD'; SizeGB = 500; HealthStatus = 'Healthy'; TempSMART = '35 C'; DesgasteSSD = '2%'; HorasUso = 100; ErroresLectura = 0; AlertaSMART = $false })
            LogicalDisks = @([PSCustomObject]@{ Unidad = 'C'; TotalGB = 500; LibreGB = 250; PctLibre = 50 })
            ProblemDevices = @(); DriverErrorCount = 0; TempCPU = 48; WearPct = $null; BatteryStatus = 'No aplica'
        }
        Defender = [ordered]@{
            Status    = [PSCustomObject]@{ AntivirusSignatureLastUpdated = '2026-12-04' }
            Resultado = 'Completado (codigo 0)'
            Threats   = @(
                [PSCustomObject]@{ Proceso = 'setup.exe'; Nombre = 'PUA:Win32/Bundler<img src=x onerror=alert(1)>'; Severidad = 1; EstadoID = 1; Detectado = '2026-12-04'; Usuario = 'PC\User' },
                [PSCustomObject]@{ Proceso = 'bad.exe'; Nombre = 'Trojan:Win32/CritTest'; Severidad = 5; EstadoID = 1; Detectado = '2026-12-04'; Usuario = 'PC\User' }
            )
        }
        NetworkAudit = [ordered]@{
            ProxyActivo = $true; ProxyDetalle = 'ACTIVO -> 127.0.0.1:8080</span><script>evil()</script>'
            HostsCustomCount = 2
            HostsEntries = @('0.0.0.0 telemetry.example.com', '203.0.113.50 login.example.com')
            Adaptadores = @(); AlertaRed = $true
        }
        Persistence = @(
            [PSCustomObject]@{ Origen = 'Startup'; Name = 'AppTest'; Location = 'HKCU\Run'; Ruta = 'C:\Program Files\App\app.exe'; Firma = 'Valid'; Sospechoso = $false; MotivoAlerta = 'OK (Firmado)' },
            [PSCustomObject]@{ Origen = 'ScheduledTask'; Name = 'TaskSospechosa'; Location = '\Custom'; Ruta = 'C:\Users\Public\upd.vbs'; Firma = 'NotSigned'; Sospechoso = $true; MotivoAlerta = 'Firma: NotSigned' }
        )
        Programs = @(
            [PSCustomObject]@{ DisplayName = 'Programa Test'; DisplayVersion = '1.0.0'; Publisher = 'TestCorp'; InstallDate = '20261201' }
        )
    }
    $repPath = New-HtmlReport $mockData $tmpHist $appVersion -NoOpen
    $repHtml = Get-Content -LiteralPath $repPath -Raw -Encoding UTF8
    Remove-Item -LiteralPath $repPath -Force -ErrorAction SilentlyContinue
    if ($repHtml -match '<script>evil\(\)</script>' -or $repHtml -match '<script>alert\(1\)</script>' -or $repHtml -match '<img src=x') {
        throw "Fallo sanitizacion anti-XSS en New-HtmlReport."
    }
    if ($repHtml -notmatch '@media print') {
        throw "Falta hoja de estilos @media print en New-HtmlReport."
    }
    if ($repHtml -match 'Georgia|Bahnschrift|TELEMETRIA Y DIAGNOSTICO DE SISTEMA|repeating-linear-gradient|nav-rail') {
        throw "El reporte HTML aun contiene fuentes o elementos legacy (Georgia/Bahnschrift/scanlines/nav-rail)."
    }
    if ($repHtml -match '<th>\*</th>') {
        throw "La tabla de hosts aun genera encabezado '*'."
    }
    $idxVerdict = $repHtml.IndexOf("verdict-table")
    if ($idxVerdict -lt 0) {
        throw "Falta tabla de veredicto 'verdict-table' en el reporte HTML."
    }
    $verdictSlice = $repHtml.Substring($idxVerdict, [math]::Min(4000, $repHtml.Length - $idxVerdict))
    $idxFail = $verdictSlice.IndexOf('class="row-fail"')
    $idxWarn = $verdictSlice.IndexOf('class="row-warn"')
    $idxOk   = $verdictSlice.IndexOf('class="row-ok"')
    if ($idxFail -lt 0 -or $idxWarn -lt 0 -or $idxOk -lt 0 -or -not ($idxFail -lt $idxWarn -and $idxWarn -lt $idxOk)) {
        throw "Resumen de estado no ordeno las filas por severidad (row-fail -> row-warn -> row-ok)."
    }
    $reqTokens = @(
        'id="sec-veredicto"', 'INTEGRIDAD DISM', 'verdict-table', '<table class="dt">', 'class="sys-meta"',
        '<details class="long-table">', 'beforeprint', 'meter-track',
        '--bg: #121212', '#13B9C4', 'data-theme="BatteryReport"', '--bg: #FFFFFF',
        'Baja (1)', 'Severa (5)', 'Activa / Detectada (1)', 'class="row-warn"', 'class="row-fail"',
        'Items con alerta o sin firma (1)', '<th>Entrada</th>', 'Redirecciones a IPs externas: 1',
        '<tr><th>Indicador</th><th>Valor</th><th>Estado</th></tr>',
        'DISM /Online /Cleanup-Image /RestoreHealth', 'sfc /scannow',
        'PARCHES WINDOWS', 'PAUSA UPDATES', 'Dias desde el ultimo parche', 'Estado de Windows Update'
    )
    foreach ($reqToken in $reqTokens) {
        if ($repHtml -notmatch [regex]::Escape($reqToken)) {
            throw "Falta elemento estructural '$reqToken' en el reporte HTML."
        }
    }
    Write-Host "[PASS] 4. Reporte HTML estilo Battery report validado (dark #121212 + cyan #13B9C4 + sys-meta + verdict-table ordenado + @media print + anti-XSS)." -ForegroundColor Green
} finally {
    Remove-Item -LiteralPath $tmpDir -Recurse -Force -ErrorAction SilentlyContinue
}

# 5. Validacion de MainWindow.xaml en Runspace STA (controles dinamicos, temas en vivo y persistencia)
$tmpBrand = Join-Path $env:TEMP ("sv_brand_" + [guid]::NewGuid().ToString('N') + ".psd1")
Copy-Item -LiteralPath (Join-Path $root "config\branding.psd1") -Destination $tmpBrand -Force
try {
    if (-not (Save-GuiThemePreference -ThemeName 'Claro' -BrandingPath $tmpBrand)) {
        throw "Save-GuiThemePreference fallo al guardar TemaGui."
    }
    $savedData = Import-PowerShellDataFile -LiteralPath $tmpBrand
    $savedRaw  = Get-Content -LiteralPath $tmpBrand -Raw -Encoding UTF8
    if ($savedData.TemaGui -ne 'Claro' -or $savedData.Tema -ne 'Estandar' -or -not $savedData.ContainsKey('CarpetaReportes') -or $savedRaw -notmatch '# Personaliza estos datos') {
        throw "Save-GuiThemePreference no preservo Tema='Estandar', CarpetaReportes o los comentarios de branding.psd1."
    }
} finally {
    Remove-Item -LiteralPath $tmpBrand -Force -ErrorAction SilentlyContinue
}

$xamlRawCheck = Get-Content -LiteralPath (Join-Path $root "modules\UI\MainWindow.xaml") -Raw -Encoding UTF8
if ($xamlRawCheck -match 'Georgia|Bahnschrift') {
    throw "MainWindow.xaml aun contiene referencias a fuentes antiguas (Georgia/Bahnschrift)."
}

$rs = [RunspaceFactory]::CreateRunspace()
$rs.ApartmentState = 'STA'
$rs.ThreadOptions = 'ReuseThread'
$rs.Open()
$ps = [PowerShell]::Create()
$ps.Runspace = $rs
[void]$ps.AddScript({
    param($XamlFile, $GuiModuleFile, $IconsModuleFile, $SoftwarePkgs)
    Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
    Import-Module $IconsModuleFile -Force -WarningAction SilentlyContinue
    Import-Module $GuiModuleFile -Force -WarningAction SilentlyContinue
    [xml]$doc = Get-Content -LiteralPath $XamlFile -Raw -Encoding UTF8
    $win = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader $doc))
    $requiredControls = @(
        'BtnConfiguracion', 'OverlayConfiguracion', 'BtnCerrarConfig',
        'CmbTemaGui', 'TxtRutaReportes', 'BtnCambiarRutaReportes', 'BtnResetRutaReportes',
        'TxtBrandNombre', 'TxtBrandContacto', 'BtnGuardarConfig', 'BtnAbrirCarpetaDatos', 'BtnEliminarSinRastro',
        'BtnMasOpciones', 'MenuMasOpciones', 'MenuAbrirUltimoReporte', 'MenuExportarHistorial', 'MenuBuscarActualizaciones', 'MenuAbrirAyuda', 'MenuAcercaDe',
        'BtnTabPanel', 'BtnTabSondeo', 'BtnTabTweaks', 'BtnTabActualizaciones', 'BtnTabSoftware', 'BtnTabComparativa',
        'ViewPanel', 'TxtPanelEquipo', 'TxtPanelEntrada', 'TxtPanelCorridas', 'TxtPanelTweaks', 'TxtPanelUpdates', 'TxtPanelDefender', 'TxtPanelReinicio', 'TxtPanelWinget', 'PanelSugerencias',
        'ViewActualizaciones', 'BtnActualizarFirmasDefender', 'BtnRefrescarUpdates', 'TxtUpdEdicion', 'TxtUpdUltimoParche', 'TxtUpdEstadoPausa', 'TxtUpdFirmasDefender',
        'CmbDiasPausaTotal', 'BtnAplicarPausaTotal', 'BtnReanudarUpdates', 'CardDeferFeature', 'TxtAvisoHomeDefer', 'CmbDiasDeferFeature', 'BtnAplicarDeferFeature', 'BtnQuitarDeferFeature',
        'BtnToggleExcludeDrivers', 'BtnTogglePauseStore', 'BtnTogglePauseOffice', 'PanelPinnedApps', 'TxtEmptyPinnedApps',
        'BtnPresetRapido', 'BtnPresetEntrada', 'BtnPresetSalida', 'BtnPresetSoloBm', 'CmbEtiqueta',
        'BtnSubAjustesTodo', 'BtnSubAjustesSistema', 'BtnSubAjustesNavegadores',
        'TxtBuscarTweaks', 'BtnSelActivos', 'BtnSelNinguno', 'PanelTweaksCol1', 'PanelTweaksCol2',
        'TxtBuscarSoftware', 'PanelSoftwareCategorias', 'PanelSoftwareKits', 'PanelSoftwareCol1', 'PanelSoftwareCol2',
        'BtnInstalarSoftware', 'BtnActualizarSoftware', 'BtnFijarSoftware', 'BtnDesinstalarSoftware',
        'GridComparativa', 'GridHistorial', 'TxtEmptyComparativa', 'TxtEmptyHistorial', 'PrgBusy', 'BtnCancelarTarea', 'TxtStatusMeta', 'OverlayGoodbye'
    )
    foreach ($ctrl in $requiredControls) {
        if (-not $win.FindName($ctrl)) { throw "Control XAML faltante: $ctrl" }
    }
    foreach ($removedCtrl in @('BtnHerramientas', 'MenuHerramientas', 'CmbCategoriaSoftware', 'PanelTweakQuickButtons', 'BtnIrDiagnostico', 'BtnIrAjustes', 'BtnIrSoftware', 'BtnIrArchivo', 'BtnPanelUbicacion')) {
        if ($win.FindName($removedCtrl)) { throw "Control obsoleto aun presente: $removedCtrl" }
    }

    $cmbEtq = $win.FindName('CmbEtiqueta')
    $etqItems = @($cmbEtq.Items | ForEach-Object { [string]$_.Content })
    if ($etqItems.Count -ne 5 -or ($etqItems -notcontains 'Benchmark Reposo') -or ($etqItems -notcontains 'Personalizado')) {
        throw "CmbEtiqueta debe tener 5 opciones incluyendo 'Benchmark Reposo' y 'Personalizado' (actual: $($etqItems -join ', '))."
    }

    foreach ($sp in $SoftwarePkgs) {
        $badge = New-SoftwareIconBadge -PackageId $sp.id -Category $sp.categoria
        if (-not $badge) { throw "No se genero icono para $($sp.id)" }
    }

    $winDefTheme = Get-WindowsDefaultGuiTheme
    if ($winDefTheme -notin @('Claro', 'Oscuro')) {
        throw "Get-WindowsDefaultGuiTheme devolvio un valor inesperado: $winDefTheme"
    }

    $bgRef = $win.Resources['bg']
    $appliedSys = Set-GuiTheme -Window $win -ThemeName 'Sistema'
    if ($appliedSys -ne $winDefTheme) {
        throw "Set-GuiTheme 'Sistema' no aplico el tema predeterminado de Windows ($winDefTheme vs $appliedSys)."
    }
    [void](Set-GuiTheme -Window $win -ThemeName 'Oscuro')
    if (-not [object]::ReferenceEquals($bgRef, $win.Resources['bg']) -or $bgRef.Color.ToString() -ne '#FF121316') {
        throw "Set-GuiTheme 'Oscuro' reemplazo el SolidColorBrush o no aplico #121316 (actual: $($bgRef.Color))."
    }
    $chkTest = $win.FindName('ChkHardware')
    if ($chkTest.Foreground.Color.ToString() -ne '#FFEAE8E3') {
        throw "Contraste en modo Oscuro roto en CheckBox (Foreground actual: $($chkTest.Foreground.Color))."
    }
    $gridComp = $win.FindName('GridComparativa')
    if ($gridComp.Background.Color.ToString() -ne '#FF181A1F') {
        throw "Contraste en modo Oscuro roto en GridComparativa (Background actual: $($gridComp.Background.Color))."
    }
    [void](Set-GuiTheme -Window $win -ThemeName 'Claro')
    if (-not [object]::ReferenceEquals($bgRef, $win.Resources['bg']) -or $bgRef.Color.ToString() -ne '#FFF2F1EC') {
        throw "Set-GuiTheme 'Claro' reemplazo el SolidColorBrush o no aplico #F2F1EC (actual: $($bgRef.Color))."
    }

    return "MainWindow.xaml instanciado OK ($($win.Width)x$($win.Height), $($requiredControls.Count) controles, $(@($SoftwarePkgs).Count) iconos PNG reales y temas Oscuro/Claro con DynamicResource verificados)"
}).AddArgument((Join-Path $root "modules\UI\MainWindow.xaml")).AddArgument((Join-Path $root "modules\UI\Gui.psm1")).AddArgument((Join-Path $root "modules\UI\Icons.psm1")).AddArgument($software.Paquetes)
$xamlMsg = $ps.Invoke()
if ($ps.Streams.Error.Count -gt 0) { throw $ps.Streams.Error[0].Exception }
$rs.Close()
Write-Host "[PASS] 5. $xamlMsg" -ForegroundColor Green

# 6. Ejecutar suite Pester de ida y vuelta sobre el motor de Tweaks (compatible con Pester 3/4 y Pester 5+)
Import-Module Pester -ErrorAction Stop
$pesterSuitePath = Join-Path $PSScriptRoot 'Tweaks.Tests.ps1'
$pesterMajor = (Get-Module Pester | Sort-Object Version -Descending | Select-Object -First 1).Version.Major
if ($pesterMajor -ge 5) {
    $pesterCfg = New-PesterConfiguration
    $pesterCfg.Run.Path = $pesterSuitePath
    $pesterCfg.Run.PassThru = $true
    $pesterCfg.Output.Verbosity = 'Minimal'
    $pesterRes = Invoke-Pester -Configuration $pesterCfg
} else {
    $pesterRes = Invoke-Pester -Script $pesterSuitePath -PassThru -Quiet
}
if ($pesterRes.FailedCount -gt 0 -or $pesterRes.PassedCount -lt 6) {
    throw "Fallo suite Pester Tweaks.Tests.ps1 (Passed=$($pesterRes.PassedCount), Failed=$($pesterRes.FailedCount))"
}
Write-Host "[PASS] 6. Pester v$pesterMajor Tweaks.Tests.ps1 completado ($($pesterRes.PassedCount)/$($pesterRes.TotalCount) pruebas en verde)." -ForegroundColor Green

Write-Host "`n=== TODOS LOS TESTS PASARON EXITOSAMENTE ===" -ForegroundColor Green
