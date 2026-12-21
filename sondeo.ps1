#Requires -RunAsAdministrator
<#
    sondeo.ps1 - [DEPRECADO] Alias legacy hacia sysvanguard.ps1
    El despliegue por consola / CLI se encuentra deprecado. Se recomienda iniciar con -Gui.
#>
param(
    [Alias("Preset")]
    [string]$PresetName = "",
    [ValidateRange(1, 3600)]
    [int]$BenchmarkSeconds = 60,
    [switch]$Gui
)

if (-not $Gui) {
    Write-Host "[DEPRECADO] 'sondeo.ps1' y el despliegue por consola (CLI) estan deprecados. Usa 'sysvanguard.ps1 -Gui'." -ForegroundColor Yellow
}

$root = Split-Path -Parent $MyInvocation.MyCommand.Path
& "$root\sysvanguard.ps1" -PresetName $PresetName -BenchmarkSeconds $BenchmarkSeconds -Gui:$Gui
