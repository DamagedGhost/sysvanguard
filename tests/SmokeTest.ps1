<#
    SmokeTest.ps1
    Suite de validacion rapida y no destructiva para SysVanguard.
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

# 2. Validacion de catalogos JSON (essential.json y software.json) + AST de bloques embebidos
$essential = Get-Content -LiteralPath (Join-Path $root "config\essential.json") -Raw -Encoding UTF8 | ConvertFrom-Json
$software  = Get-Content -LiteralPath (Join-Path $root "config\software.json")  -Raw -Encoding UTF8 | ConvertFrom-Json
$branding  = Import-PowerShellDataFile -LiteralPath (Join-Path $root "config\branding.psd1")

$scriptBlocksChecked = 0
foreach ($sec in @('Seguros', 'RiesgoMedio', 'RiesgoCritico')) {
    foreach ($p in $essential.$sec.PSObject.Properties) {
        if ($null -eq $p.Value.PSObject.Properties['requiere_reinicio']) {
            throw "Falta propiedad 'requiere_reinicio' en tweak $($p.Name)"
        }
        foreach ($field in @('InvokeScript', 'UndoScript')) {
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
if (@($software.Paquetes).Count -lt 5) { throw "Catalogo software.json vacio o incompleto." }
Write-Host "[PASS] 2. Catalogos JSON/PSD1 validados ($scriptBlocksChecked bloques script verificados, $(@($software.Paquetes).Count) paquetes WinGet)." -ForegroundColor Green

# 3. Importacion limpia de todos los modulos
Import-Module (Join-Path $root "modules\Core\Storage.psm1") -Force
Get-ChildItem -LiteralPath (Join-Path $root "modules") -Filter *.psm1 -Recurse |
    Where-Object { $_.Name -ne 'Storage.psm1' } |
    ForEach-Object { Import-Module $_.FullName -Force -WarningAction SilentlyContinue }
Write-Host "[PASS] 3. Todos los modulos .psm1 importados sin errores." -ForegroundColor Green

# 4. Prueba de seguridad: Deteccion de LOLBin fileless y bloqueo de paquetes fuera de lista blanca
$lol = Resolve-PersistenceTarget -RawCommand "powershell.exe" -RawArguments "-w hidden -enc ZQBjAGgAbwAgAGgAaQA="
if (-not $lol.Sospechoso) { throw "Fallo en deteccion de argumentos fileless en LOLBin." }

$blockedPkg = Install-CuratedSoftware -PackageId "Paquete.NoAutorizado;calc.exe"
if ($blockedPkg.Exito -ne $false) { throw "Fallo en validacion de lista blanca de WinGet." }
Write-Host "[PASS] 4. Controles de seguridad (LOLBin fileless + Lista blanca WinGet) verificados." -ForegroundColor Green

# 5. Prueba funcional de nuevos diagnosticos (SystemState, Drivers PnP, Tweaks y Catalogo Software)
$sysSt = Get-SystemState
$hwSt  = Get-HardwareStatus
$twSt  = Get-AllTweaksStatus
$swSt  = Get-SoftwareCatalogWithStatus
if (-not $sysSt -or $null -eq $hwSt.DriverErrorCount -or $twSt.Tweaks.Count -ne 19 -or $swSt.Count -lt 10) {
    throw "Salida inesperada en modulos de diagnostico o catalogos."
}
Write-Host "[PASS] 5. Diagnosticos rapidos OK (Boot=$($sysSt.TiempoArranque), DriversErr=$($hwSt.DriverErrorCount), Tweaks=$($twSt.Tweaks.Count), Sw=$($swSt.Count))." -ForegroundColor Green

# 6. Prueba anti-XSS y estilos @media print en New-HtmlReport
$tmpDir = Join-Path $env:TEMP "sv_smoketest_$(Get-Random)"
New-Item -Path $tmpDir -ItemType Directory -Force | Out-Null
$tmpHist = Join-Path $tmpDir "historial.json"
$mockData = [ordered]@{
    Etiqueta     = 'Smoke<script>alert(1)</script>'
    SystemState  = $sysSt
    Hardware     = $hwSt
    NetworkAudit = [ordered]@{
        ProxyActivo      = $true
        ProxyDetalle     = 'ACTIVO -> 127.0.0.1:8080</span><script>evil()</script>'
        HostsCustomCount = 0
        HostsEntries     = @()
        Adaptadores      = @()
        AlertaRed        = $true
    }
}
$repPath = New-HtmlReport $mockData $tmpHist "0.9.0" -NoOpen
$repHtml = Get-Content -LiteralPath $repPath -Raw -Encoding UTF8
Remove-Item -LiteralPath $repPath -Force -ErrorAction SilentlyContinue
Remove-Item -LiteralPath $tmpDir -Recurse -Force -ErrorAction SilentlyContinue
if ($repHtml -match '<script>evil\(\)</script>' -or $repHtml -match '<script>alert\(1\)</script>') {
    throw "Fallo sanitizacion anti-XSS en New-HtmlReport."
}
if ($repHtml -notmatch '@media print') {
    throw "Falta hoja de estilos @media print en New-HtmlReport."
}
Write-Host "[PASS] 6. Reporte HTML validado (Sanitizacion anti-XSS + @media print PDF)." -ForegroundColor Green

# 7. Validacion de MainWindow.xaml en Runspace STA (WPF XamlReader)
$rs = [RunspaceFactory]::CreateRunspace()
$rs.ApartmentState = 'STA'
$rs.ThreadOptions = 'ReuseThread'
$rs.Open()
$ps = [PowerShell]::Create()
$ps.Runspace = $rs
[void]$ps.AddScript({
    param($XamlFile)
    Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
    [xml]$doc = Get-Content -LiteralPath $XamlFile -Raw -Encoding UTF8
    $win = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader $doc))
    foreach ($ctrl in @('BtnTabSondeo','BtnTabTweaks','BtnTabSoftware','BtnTabComparativa','GridComparativa','PrgBusy','BtnCancelarTarea','BtnInstalarSoftware')) {
        if (-not $win.FindName($ctrl)) { throw "Control XAML faltante: $ctrl" }
    }
    return "MainWindow.xaml instanciado OK ($($win.Width)x$($win.Height))"
}).AddArgument((Join-Path $root "modules\UI\MainWindow.xaml"))
$xamlMsg = $ps.Invoke()
if ($ps.Streams.Error.Count -gt 0) { throw $ps.Streams.Error[0].Exception }
$rs.Close()
Write-Host "[PASS] 7. $xamlMsg" -ForegroundColor Green

Write-Host "`n=== TODOS LOS TESTS PASARON EXITOSAMENTE ===" -ForegroundColor Green
