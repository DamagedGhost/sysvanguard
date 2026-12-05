<#
    Tweaks.Tests.ps1
    Pruebas Pester aisladas de ida y vuelta (Invoke -> Verify -> Undo -> Verify)
    sobre HKCU:\Software\SysVanguardTest y archivos temporales en %TEMP%.
    Compatible con Pester 3.4.0 (incluido en Windows) y Pester 5+.
#>

Describe 'Motor de Tweaks - Ida y Vuelta, Saneamiento de Snapshots y Secciones Dinamicas' {

    BeforeAll {
        $here = if ($PSScriptRoot) { $PSScriptRoot } elseif ($PSCommandPath) { Split-Path -Parent $PSCommandPath } else { Split-Path -Parent $MyInvocation.MyCommand.Path }
        $repoRoot = Split-Path -Parent $here
        Import-Module (Join-Path $repoRoot 'modules\Core\Storage.psm1') -Force
        Import-Module (Join-Path $repoRoot 'modules\Actions\Tweaks.psm1') -Force

        $script:TestRegRoot = 'HKCU:\Software\SysVanguardTest'

        function script:Assert-True {
            param($Condition, [string]$Message = 'Se esperaba condicion verdadera.')
            if (-not $Condition) { throw $Message }
        }

        function script:Assert-Equal {
            param($Actual, $Expected, [string]$Message = '')
            if ([string]$Actual -ne [string]$Expected) {
                $prefix = if ($Message) { "$Message - " } else { "" }
                throw "${prefix}Esperado: '$Expected', Actual: '$Actual'"
            }
        }

        function script:Assert-NullOrMissing {
            param([string]$RegPath, [string]$PropName, [string]$Message = '')
            if (Test-Path -LiteralPath $RegPath) {
                $p = Get-ItemProperty -LiteralPath $RegPath -Name $PropName -ErrorAction SilentlyContinue
                if ($null -ne $p -and $null -ne $p.PSObject.Properties[$PropName]) {
                    throw "$Message - La propiedad '$PropName' no deberia existir en '$RegPath' (valor=$($p.$PropName))"
                }
            }
        }
    }

    It '1. Ida y vuelta con <RemoveEntry>: aplica clave nueva, detecta ACTIVO y al revertir la elimina' {
        $regRoot = 'HKCU:\Software\SysVanguardTest'
        $tmpDir = Join-Path $env:TEMP ("sv_pester_" + [guid]::NewGuid().ToString('N'))
        New-Item -Path $tmpDir -ItemType Directory -Force | Out-Null
        $catPath   = Join-Path $tmpDir 'catalog.json'
        $statePath = Join-Path $tmpDir 'tweaks_state.json'

        try {
            $catObj = [ordered]@{
                _metadata = @{ secciones = @{ Seguros = @{ titulo = 'Seguros'; color = 'Green'; color_hex = '#7EE787' } } }
                Seguros   = @{
                    TestRemoveEntry = @{
                        nombre             = 'Tweak RemoveEntry'
                        descripcion        = 'Test'
                        advertencia_riesgo = 'Ninguna'
                        requiere_reinicio  = $false
                        registry           = @(
                            @{ Path = "$regRoot\Case1"; Name = 'EnableFeature'; Value = '1'; Type = 'DWord'; OriginalValue = '<RemoveEntry>' }
                        )
                    }
                }
            }
            [System.IO.File]::WriteAllText($catPath, ($catObj | ConvertTo-Json -Depth 8), [System.Text.UTF8Encoding]::new($false))

            $st0 = Get-AllTweaksStatus -CatalogPath $catPath -StateFilePath $statePath
            Assert-Equal $st0.Tweaks[0].Activo $false 'Debe iniciar INACTIVO'

            Invoke-Tweak -TweakId 'TestRemoveEntry' -CatalogPath $catPath -StateFilePath $statePath | Out-Null

            $valAfter = (Get-ItemProperty -LiteralPath "$regRoot\Case1" -Name 'EnableFeature').EnableFeature
            Assert-Equal $valAfter '1' 'Debe haber escrito 1'

            $st1 = Get-AllTweaksStatus -CatalogPath $catPath -StateFilePath $statePath
            Assert-Equal $st1.Tweaks[0].Completo $true 'Debe detectar Completo=$true'

            Undo-Tweak -TweakId 'TestRemoveEntry' -CatalogPath $catPath -StateFilePath $statePath
            Assert-NullOrMissing -RegPath "$regRoot\Case1" -PropName 'EnableFeature' -Message 'Debe eliminar la clave al revertir <RemoveEntry>'

            $st2 = Get-AllTweaksStatus -CatalogPath $catPath -StateFilePath $statePath
            Assert-Equal $st2.Tweaks[0].Activo $false 'Debe quedar INACTIVO tras revertir'
        } finally {
            Remove-Item -LiteralPath $regRoot -Recurse -Force -ErrorAction SilentlyContinue
            Remove-Item -LiteralPath $tmpDir -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    It '2. Ida y vuelta preservando valor personalizado previo del usuario (123 -> 506 -> 123)' {
        $regRoot = 'HKCU:\Software\SysVanguardTest'
        $tmpDir = Join-Path $env:TEMP ("sv_pester_" + [guid]::NewGuid().ToString('N'))
        New-Item -Path $tmpDir -ItemType Directory -Force | Out-Null
        $catPath   = Join-Path $tmpDir 'catalog.json'
        $statePath = Join-Path $tmpDir 'tweaks_state.json'

        try {
            New-Item -Path "$regRoot\Case2" -Force | Out-Null
            Set-ItemProperty -LiteralPath "$regRoot\Case2" -Name 'Flags' -Value 123 -Type DWord

            $catObj = [ordered]@{
                Seguros = @{
                    TestCustomPrev = @{
                        nombre             = 'Tweak Custom PreviousVal'
                        descripcion        = 'Test'
                        advertencia_riesgo = 'Ninguna'
                        registry           = @(
                            @{ Path = "$regRoot\Case2"; Name = 'Flags'; Value = '506'; Type = 'DWord'; OriginalValue = '58' }
                        )
                    }
                }
            }
            [System.IO.File]::WriteAllText($catPath, ($catObj | ConvertTo-Json -Depth 8), [System.Text.UTF8Encoding]::new($false))

            Invoke-Tweak -TweakId 'TestCustomPrev' -CatalogPath $catPath -StateFilePath $statePath | Out-Null
            Assert-Equal ((Get-ItemProperty -LiteralPath "$regRoot\Case2" -Name 'Flags').Flags) '506' 'Debe aplicar 506'

            Undo-Tweak -TweakId 'TestCustomPrev' -CatalogPath $catPath -StateFilePath $statePath
            Assert-Equal ((Get-ItemProperty -LiteralPath "$regRoot\Case2" -Name 'Flags').Flags) '123' 'Debe restaurar el valor exacto 123 que tenia el usuario y no 58'
        } finally {
            Remove-Item -LiteralPath $regRoot -Recurse -Force -ErrorAction SilentlyContinue
            Remove-Item -LiteralPath $tmpDir -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    It '3. Prevencion de snapshot contaminado: si el tweak ya venia aplicado externamente (0), Undo restaura OriginalValue (1)' {
        $regRoot = 'HKCU:\Software\SysVanguardTest'
        $tmpDir = Join-Path $env:TEMP ("sv_pester_" + [guid]::NewGuid().ToString('N'))
        New-Item -Path $tmpDir -ItemType Directory -Force | Out-Null
        $catPath   = Join-Path $tmpDir 'catalog.json'
        $statePath = Join-Path $tmpDir 'tweaks_state.json'

        try {
            # Simular equipo donde WinUtil ya dejo BingSearchEnabled = 0 antes de usar SysVanguard
            New-Item -Path "$regRoot\Case3" -Force | Out-Null
            Set-ItemProperty -LiteralPath "$regRoot\Case3" -Name 'BingSearchEnabled' -Value 0 -Type DWord

            $catObj = [ordered]@{
                Seguros = @{
                    TestPreApplied = @{
                        nombre             = 'Tweak Pre-Aplicado'
                        descripcion        = 'Test'
                        advertencia_riesgo = 'Ninguna'
                        registry           = @(
                            @{ Path = "$regRoot\Case3"; Name = 'BingSearchEnabled'; Value = '0'; Type = 'DWord'; OriginalValue = '1' }
                        )
                    }
                }
            }
            [System.IO.File]::WriteAllText($catPath, ($catObj | ConvertTo-Json -Depth 8), [System.Text.UTF8Encoding]::new($false))

            $rec = Invoke-Tweak -TweakId 'TestPreApplied' -CatalogPath $catPath -StateFilePath $statePath
            Assert-True $rec.RegSnapshot[0].WasAlreadyApplied 'Debe marcar WasAlreadyApplied=$true'

            Undo-Tweak -TweakId 'TestPreApplied' -CatalogPath $catPath -StateFilePath $statePath
            Assert-Equal ((Get-ItemProperty -LiteralPath "$regRoot\Case3" -Name 'BingSearchEnabled').BingSearchEnabled) '1' 'Debe restaurar OriginalValue=1 aunque al capturar ya valia 0'
        } finally {
            Remove-Item -LiteralPath $regRoot -Recurse -Force -ErrorAction SilentlyContinue
            Remove-Item -LiteralPath $tmpDir -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    It '4. Auto-saneamiento de snapshot legado contaminado en tweaks_state.json' {
        $regRoot = 'HKCU:\Software\SysVanguardTest'
        $tmpDir = Join-Path $env:TEMP ("sv_pester_" + [guid]::NewGuid().ToString('N'))
        New-Item -Path $tmpDir -ItemType Directory -Force | Out-Null
        $catPath   = Join-Path $tmpDir 'catalog.json'
        $statePath = Join-Path $tmpDir 'tweaks_state.json'

        try {
            New-Item -Path "$regRoot\Case4" -Force | Out-Null
            Set-ItemProperty -LiteralPath "$regRoot\Case4" -Name 'HideFileExt' -Value 0 -Type DWord

            $catObj = [ordered]@{
                Seguros = @{
                    TestLegacyContaminated = @{
                        nombre             = 'Tweak Legado Contaminado'
                        descripcion        = 'Test'
                        advertencia_riesgo = 'Ninguna'
                        registry           = @(
                            @{ Path = "$regRoot\Case4"; Name = 'HideFileExt'; Value = '0'; Type = 'DWord'; OriginalValue = '1' }
                        )
                    }
                }
            }
            [System.IO.File]::WriteAllText($catPath, ($catObj | ConvertTo-Json -Depth 8), [System.Text.UTF8Encoding]::new($false))

            # Escribir manualmente un snapshot legado sin WasAlreadyApplied y con PreviousVal == Value (0)
            $legacyState = [ordered]@{
                UltimaActualizacion = (Get-Date).ToString('s')
                Equipo              = $env:COMPUTERNAME
                Tweaks              = @{
                    TestLegacyContaminated = @{
                        Id          = 'TestLegacyContaminated'
                        Nivel       = 'Seguros'
                        Nombre      = 'Tweak Legado Contaminado'
                        Activo      = $true
                        Fecha       = '2026-01-01 00:00:00'
                        RegSnapshot = @(
                            @{ Path = "$regRoot\Case4"; Name = 'HideFileExt'; Type = 'DWord'; KeyExisted = $true; PropExisted = $true; PreviousVal = 0; FallbackVal = '1' }
                        )
                        SvcSnapshot = @()
                    }
                }
            }
            [System.IO.File]::WriteAllText($statePath, ($legacyState | ConvertTo-Json -Depth 8), [System.Text.UTF8Encoding]::new($false))

            Undo-Tweak -TweakId 'TestLegacyContaminated' -CatalogPath $catPath -StateFilePath $statePath
            Assert-Equal ((Get-ItemProperty -LiteralPath "$regRoot\Case4" -Name 'HideFileExt').HideFileExt) '1' 'Debe sanear el snapshot legado y restaurar 1 en lugar de 0'
        } finally {
            Remove-Item -LiteralPath $regRoot -Recurse -Force -ErrorAction SilentlyContinue
            Remove-Item -LiteralPath $tmpDir -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    It '5. Lista blanca estricta en Undo-Tweak ignora claves manipuladas fuera del catalogo' {
        $regRoot = 'HKCU:\Software\SysVanguardTest'
        $tmpDir = Join-Path $env:TEMP ("sv_pester_" + [guid]::NewGuid().ToString('N'))
        New-Item -Path $tmpDir -ItemType Directory -Force | Out-Null
        $catPath   = Join-Path $tmpDir 'catalog.json'
        $statePath = Join-Path $tmpDir 'tweaks_state.json'

        try {
            $catObj = [ordered]@{
                Seguros = @{
                    TestWhitelist = @{
                        nombre             = 'Tweak Whitelist'
                        descripcion        = 'Test'
                        advertencia_riesgo = 'Ninguna'
                        registry           = @(
                            @{ Path = "$regRoot\Case5"; Name = 'LegitProp'; Value = '1'; Type = 'DWord'; OriginalValue = '<RemoveEntry>' }
                        )
                    }
                }
            }
            [System.IO.File]::WriteAllText($catPath, ($catObj | ConvertTo-Json -Depth 8), [System.Text.UTF8Encoding]::new($false))

            # Inyectar clave maliciosa fuera de essential.json en tweaks_state.json
            $tamperedState = [ordered]@{
                UltimaActualizacion = (Get-Date).ToString('s')
                Equipo              = $env:COMPUTERNAME
                Tweaks              = @{
                    TestWhitelist = @{
                        Id          = 'TestWhitelist'
                        Nivel       = 'Seguros'
                        Nombre      = 'Tweak Whitelist'
                        Activo      = $true
                        Fecha       = '2026-01-01 00:00:00'
                        RegSnapshot = @(
                            @{ Path = "$regRoot\Inyectada"; Name = 'EvilRun'; Type = 'String'; KeyExisted = $true; PropExisted = $true; PreviousVal = 'calc.exe'; FallbackVal = 'calc.exe' }
                        )
                        SvcSnapshot = @()
                    }
                }
            }
            [System.IO.File]::WriteAllText($statePath, ($tamperedState | ConvertTo-Json -Depth 8), [System.Text.UTF8Encoding]::new($false))

            Undo-Tweak -TweakId 'TestWhitelist' -CatalogPath $catPath -StateFilePath $statePath
            Assert-True (-not (Test-Path -LiteralPath "$regRoot\Inyectada")) 'No debe crear ni escribir en HKCU:\Software\SysVanguardTest\Inyectada'
        } finally {
            Remove-Item -LiteralPath $regRoot -Recurse -Force -ErrorAction SilentlyContinue
            Remove-Item -LiteralPath $tmpDir -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    It '6. Descubrimiento dinamico de secciones arbitrarias (Seguros, Navegadores, ExperimentalCustom)' {
        $regRoot = 'HKCU:\Software\SysVanguardTest'
        $tmpDir = Join-Path $env:TEMP ("sv_pester_" + [guid]::NewGuid().ToString('N'))
        New-Item -Path $tmpDir -ItemType Directory -Force | Out-Null
        $catPath   = Join-Path $tmpDir 'catalog.json'
        $statePath = Join-Path $tmpDir 'tweaks_state.json'

        try {
            $catObj = [ordered]@{
                _metadata          = @{ secciones = @{ Navegadores = @{ titulo = 'Navegadores GPO'; color = 'Cyan'; color_hex = '#58A6FF' } } }
                Seguros            = @{ T1 = @{ nombre = 'T1'; descripcion = 'D1'; advertencia_riesgo = 'N'; registry = @(@{ Path = "$regRoot\Dyn1"; Name = 'A'; Value = '1'; Type = 'DWord'; OriginalValue = '<RemoveEntry>' }) } }
                Navegadores        = @{ T2 = @{ nombre = 'T2'; descripcion = 'D2'; advertencia_riesgo = 'N'; registry = @(@{ Path = "$regRoot\DynNav"; Name = 'B'; Value = '0'; Type = 'DWord'; OriginalValue = '1' }) } }
                ExperimentalCustom = @{ T3 = @{ nombre = 'T3'; descripcion = 'D3'; advertencia_riesgo = 'N'; registry = @(@{ Path = "$regRoot\DynExp"; Name = 'C'; Value = '1'; Type = 'DWord'; OriginalValue = '<RemoveEntry>' }) } }
            }
            [System.IO.File]::WriteAllText($catPath, ($catObj | ConvertTo-Json -Depth 8), [System.Text.UTF8Encoding]::new($false))

            New-Item -Path "$regRoot\DynNav" -Force | Out-Null
            Set-ItemProperty -LiteralPath "$regRoot\DynNav" -Name 'B' -Value 1 -Type DWord

            $st = Get-AllTweaksStatus -CatalogPath $catPath -StateFilePath $statePath
            Assert-Equal $st.Niveles.Count 3 'Debe detectar exactamente 3 secciones dinamicas'
            Assert-Equal $st.Niveles[1].Key 'Navegadores' 'Segunda seccion debe ser Navegadores'
            Assert-Equal $st.Niveles[2].Key 'ExperimentalCustom' 'Tercera seccion arbitraria sin metadata debe cargarse con valores por defecto'

            Enable-TweakProfile -NivelKey 'Navegadores' -CatalogPath $catPath -StateFilePath $statePath -Force
            Assert-Equal ((Get-ItemProperty -LiteralPath "$regRoot\DynNav" -Name 'B').B) '0' 'Enable-TweakProfile debe funcionar sobre seccion Navegadores'

            Disable-TweakProfile -NivelKey 'Navegadores' -CatalogPath $catPath -StateFilePath $statePath -Force
            Assert-Equal ((Get-ItemProperty -LiteralPath "$regRoot\DynNav" -Name 'B').B) '1' 'Disable-TweakProfile debe revertir seccion Navegadores a 1'
        } finally {
            Remove-Item -LiteralPath $regRoot -Recurse -Force -ErrorAction SilentlyContinue
            Remove-Item -LiteralPath $tmpDir -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
}
