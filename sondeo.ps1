#Requires -RunAsAdministrator
<#
    sondeo.ps1 - Alias / Acceso directo hacia el orquestador unificado sysvanguard.ps1
    Mantiene retrocompatibilidad con invocaciones CLI (ej. .\sondeo.ps1 -Preset Rapido o .\sondeo.ps1 -Gui)
    mientras redirige toda la logica y menus al motor unificado de SysVanguard.
#>
param(
    [Alias("Preset")]
    [string]$PresetName = "",
    [ValidateRange(1, 3600)]
    [int]$BenchmarkSeconds = 60,
    [switch]$Gui
)

$root = Split-Path -Parent $MyInvocation.MyCommand.Path
& "$root\sysvanguard.ps1" -PresetName $PresetName -BenchmarkSeconds $BenchmarkSeconds -Gui:$Gui
