<#
    Tweaks.psm1
    Gestor de Perfiles y Tweaks Reversibles para SysVanguard.
    Soporta:
      - Descubrimiento dinamico de cualquier seccion definida en 'config/essential.json' (sin listas fijas).
      - Metadatos de presentacion leidos desde '_metadata.secciones' (titulo, subtitulo, color, color_hex).
      - Deteccion en tiempo real (<150ms via API nativa .NET Registry).
      - Almacenamiento endurecido en '%ProgramData%\SondeoPC\tweaks_state.json' (protegido contra EoP via Storage.psm1).
      - Inyeccion opcional de -CatalogPath y -StateFilePath para pruebas automatizadas aisladas.
      - Prevencion y auto-saneamiento de snapshots contaminados y lista blanca estricta en Undo-Tweak.
#>

if (-not (Get-Command Get-SysVanguardDataDir -ErrorAction SilentlyContinue)) {
    $coreStorage = Join-Path (Split-Path -Parent $PSScriptRoot) "Core\Storage.psm1"
    if (Test-Path -LiteralPath $coreStorage) {
        Import-Module $coreStorage -Force -WarningAction SilentlyContinue
    }
}

function Get-TweakCatalog {
    param([string]$Path = "")

    if ($Path) {
        if (Test-Path -LiteralPath $Path) {
            return (Get-Content -LiteralPath $Path -Raw -Encoding UTF8 | ConvertFrom-Json)
        }
        Write-Host "No se encontro el archivo de catalogo especificado: $Path" -ForegroundColor Yellow
        return $null
    }

    $candidatos = @(
        (Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) "config\essential.json"),
        (Join-Path $PSScriptRoot "..\..\config\essential.json")
    )

    foreach ($cand in $candidatos) {
        if ($cand -and (Test-Path -LiteralPath $cand)) {
            return (Get-Content -LiteralPath $cand -Raw -Encoding UTF8 | ConvertFrom-Json)
        }
    }

    Write-Host "No se encontro el archivo de catalogo config\essential.json" -ForegroundColor Yellow
    return $null
}

function Get-TweakSectionNames {
    param($Catalog)
    if (-not $Catalog) { return @() }
    return @($Catalog.PSObject.Properties | Where-Object { $_.Name -notlike '_*' } | Select-Object -ExpandProperty Name)
}

function Get-TweakStateFilePath {
    param([string]$StateFilePath = "")

    if ($StateFilePath) {
        $parentDir = Split-Path -Parent $StateFilePath
        if ($parentDir -and -not (Test-Path -LiteralPath $parentDir)) {
            New-Item -Path $parentDir -ItemType Directory -Force -ErrorAction SilentlyContinue | Out-Null
        }
        if (-not (Test-Path -LiteralPath $StateFilePath)) {
            $init = [ordered]@{
                UltimaActualizacion = (Get-Date).ToString('s')
                Equipo              = $env:COMPUTERNAME
                Tweaks              = [ordered]@{}
            }
            ($init | ConvertTo-Json -Depth 6) | Out-File -FilePath $StateFilePath -Encoding UTF8
        }
        return $StateFilePath
    }

    $dir = if (Get-Command Get-SysVanguardDataDir -ErrorAction SilentlyContinue) {
        Get-SysVanguardDataDir
    } else {
        $d = Join-Path $env:ProgramData "SondeoPC"
        New-Item -Path $d -ItemType Directory -Force -ErrorAction SilentlyContinue | Out-Null
        $d
    }

    $primary = Join-Path $dir "tweaks_state.json"
    $isAdmin = if (Get-Command Test-SysVanguardAdmin -ErrorAction SilentlyContinue) { Test-SysVanguardAdmin } else { $true }

    try {
        if (-not (Test-Path -LiteralPath $primary)) {
            $init = [ordered]@{
                UltimaActualizacion = (Get-Date).ToString('s')
                Equipo              = $env:COMPUTERNAME
                Tweaks              = [ordered]@{}
            }
            ($init | ConvertTo-Json -Depth 6) | Out-File -FilePath $primary -Encoding UTF8 -ErrorAction Stop
        }
        return $primary
    } catch {
        # SEGURIDAD: Nunca caer a %TEMP% si corremos como Administrador (evita lectura/escritura en carpeta insegura de usuario)
        if ($isAdmin) {
            return $primary
        }
        $fallbackDir = Join-Path $env:TEMP "SondeoPC"
        New-Item -Path $fallbackDir -ItemType Directory -Force -ErrorAction SilentlyContinue | Out-Null
        return (Join-Path $fallbackDir "tweaks_state.json")
    }
}

function Get-TweakSavedState {
    param([string]$StateFilePath = "")

    $path = Get-TweakStateFilePath -StateFilePath $StateFilePath
    if (Test-Path -LiteralPath $path) {
        try {
            $raw = Get-Content -LiteralPath $path -Raw -Encoding UTF8 | ConvertFrom-Json
            if ($raw -and $raw.PSObject.Properties['Tweaks']) {
                return $raw
            }
        } catch {}
    }
    return [PSCustomObject]@{
        UltimaActualizacion = (Get-Date).ToString('s')
        Equipo              = $env:COMPUTERNAME
        Tweaks              = [PSCustomObject]@{}
    }
}

function Save-TweakSavedState {
    param(
        $StateObj,
        [string]$StateFilePath = ""
    )
    $path = Get-TweakStateFilePath -StateFilePath $StateFilePath
    $StateObj.UltimaActualizacion = (Get-Date).ToString('s')
    ($StateObj | ConvertTo-Json -Depth 8) | Out-File -FilePath $path -Encoding UTF8
}

function ConvertTo-RegistryType {
    param([string]$TypeName)
    switch -Regex ($TypeName) {
        '^DWord$'        { return 'DWord' }
        '^QWord$'        { return 'QWord' }
        '^String$'       { return 'String' }
        '^ExpandString$' { return 'ExpandString' }
        '^MultiString$'  { return 'MultiString' }
        '^Binary$'       { return 'Binary' }
        default          { return 'String' }
    }
}

function Get-RegistryValueFast {
    param(
        [string]$PsPath,
        [string]$Name
    )
    try {
        if ($PsPath -match '^(HKLM|HKCU):\\(.*)$') {
            $hiveName = $matches[1]
            $subKeyPath = $matches[2]
            $hive = if ($hiveName -eq 'HKLM') { [Microsoft.Win32.Registry]::LocalMachine } else { [Microsoft.Win32.Registry]::CurrentUser }
            $subKey = $hive.OpenSubKey($subKeyPath, $false)
            if ($null -ne $subKey) {
                $val = $subKey.GetValue($Name, $null)
                $subKey.Close()
                return $val
            }
        }
    } catch {}
    return $null
}

function Invoke-IsolatedCatalogScript {
    param(
        [string[]]$Lines,
        [string]$ContextId
    )
    if (-not $Lines -or $Lines.Count -eq 0) { return }
    $scriptText = ($Lines -join "`n")
    try {
        # Ejecutar en un child scope aislado (& scriptblock) en lugar de Invoke-Expression
        $sb = [scriptblock]::Create($scriptText)
        & $sb
    } catch {
        Write-Host "     [WARN] Aviso ejecutando script de $ContextId : $($_.Exception.Message)" -ForegroundColor Yellow
    }
}

function Test-SingleTweakActive {
    param(
        [string]$TweakId,
        $TweakObj,
        $SavedState = $null,
        [string]$StateFilePath = ""
    )
    if ($null -eq $SavedState) { $SavedState = Get-TweakSavedState -StateFilePath $StateFilePath }
    $savedEntry = if ($SavedState.Tweaks.PSObject.Properties[$TweakId]) { $SavedState.Tweaks.$TweakId } else { $null }

    # 1. Si el tweak define claves de registro, verificar en vivo via API nativa .NET Registry (<1ms)
    if ($TweakObj.PSObject.Properties['registry'] -and $TweakObj.registry -and @($TweakObj.registry).Count -gt 0) {
        $regItems = @($TweakObj.registry)
        $total = $regItems.Count
        $coinciden = 0

        foreach ($r in $regItems) {
            $valActual = Get-RegistryValueFast -PsPath $r.Path -Name $r.Name
            if ($null -ne $valActual -and ([string]$valActual -eq [string]$r.Value)) {
                $coinciden++
            }
        }

        if ($TweakId -eq 'WPFTweaksWidget' -and $coinciden -eq 0) {
            try {
                $appxSub = [Microsoft.Win32.Registry]::LocalMachine.OpenSubKey('SOFTWARE\Microsoft\Windows\CurrentVersion\Appx\AppxAllUserStore\Applications', $false)
                if ($appxSub) {
                    $hasWebExp = @($appxSub.GetSubKeyNames() | Where-Object { $_ -like '*WebExperience*' }).Count -gt 0
                    $appxSub.Close()
                    if (-not $hasWebExp) {
                        return [PSCustomObject]@{
                            Id          = $TweakId
                            Activo      = $true
                            Completo    = $true
                            Parcial     = $false
                            EstadoTexto = "ACTIVO (Paquete removido)"
                            TieneBackup = ($null -ne $savedEntry)
                        }
                    }
                }
            } catch {}
        }

        $activo  = ($coinciden -eq $total -and $total -gt 0)
        $parcial = ($coinciden -gt 0 -and $coinciden -lt $total)
        $detalle = if ($activo) { "ACTIVO ($coinciden/$total claves)" } elseif ($parcial) { "PARCIAL ($coinciden/$total claves)" } else { "INACTIVO" }

        return [PSCustomObject]@{
            Id          = $TweakId
            Activo      = ($activo -or $parcial)
            Completo    = $activo
            Parcial     = $parcial
            EstadoTexto = $detalle
            TieneBackup = ($null -ne $savedEntry -and $null -ne $savedEntry.RegSnapshot)
        }
    }

    # 2. Casos especiales basados en InvokeScript sin array 'registry'
    if ($TweakId -eq 'WPFTweaksServices') {
        $valSvc = Get-RegistryValueFast -PsPath 'HKLM:\SYSTEM\CurrentControlSet\Control' -Name 'SvcHostSplitThresholdInKB'
        $esActivo = ($null -ne $valSvc -and [int64]$valSvc -ne 380000)
        return [PSCustomObject]@{
            Id          = $TweakId
            Activo      = $esActivo
            Completo    = $esActivo
            Parcial     = $false
            EstadoTexto = if ($esActivo) { "ACTIVO (Umbral: $valSvc KB)" } else { "INACTIVO (380000 KB)" }
            TieneBackup = ($null -ne $savedEntry)
        }
    }

    if ($TweakId -eq 'WPFTweaksDisableStoreSearch') {
        $storeDb = "$env:LocalAppData\Packages\Microsoft.WindowsStore_8wekyb3d8bbwe\LocalState\store.db"
        $tieneDeny = $false
        if (Test-Path -LiteralPath $storeDb -ErrorAction SilentlyContinue) {
            try {
                $acl = Get-Acl -LiteralPath $storeDb -ErrorAction Stop
                $denyRules = @($acl.Access | Where-Object { $_.AccessControlType -eq 'Deny' })
                $tieneDeny = ($denyRules.Count -gt 0)
            } catch {}
        }
        return [PSCustomObject]@{
            Id          = $TweakId
            Activo      = $tieneDeny
            Completo    = $tieneDeny
            Parcial     = $false
            EstadoTexto = if ($tieneDeny) { "ACTIVO (ACL Deny activo)" } else { "INACTIVO (Permisos normales)" }
            TieneBackup = ($null -ne $savedEntry)
        }
    }

    # 3. Verificacion en vivo via CheckScript opcional (para tweaks basados en servicios/tareas sin claves 'registry')
    if ($TweakObj.PSObject.Properties['CheckScript'] -and $TweakObj.CheckScript -and @($TweakObj.CheckScript).Count -gt 0) {
        try {
            $checkCode = ($TweakObj.CheckScript -join "`n")
            $checkSb = [scriptblock]::Create($checkCode)
            $checkRes = & $checkSb
            if ($checkRes -is [bool]) {
                return [PSCustomObject]@{
                    Id          = $TweakId
                    Activo      = $checkRes
                    Completo    = $checkRes
                    Parcial     = $false
                    EstadoTexto = if ($checkRes) { "ACTIVO (Verificado)" } else { "INACTIVO" }
                    TieneBackup = ($null -ne $savedEntry)
                }
            }
        } catch {}
    }

    # 4. Para acciones unicas (no reversibles) u otros scripts, consultar propiedad 'reversible' y estado registrado
    $esAccionUnica = ($TweakObj.PSObject.Properties['reversible'] -and $TweakObj.reversible -eq $false) -or ($TweakId -in @('WPFTweaksDeleteTempFiles', 'WPFTweaksDiskCleanup'))
    if ($esAccionUnica) {
        $fueEjecutado = ($null -ne $savedEntry -and $savedEntry.Fecha)
        $textoAccion  = if ($fueEjecutado) { "ACCIÓN ÚNICA (Última ejecución: $($savedEntry.Fecha))" } else { "ACCIÓN ÚNICA" }
        return [PSCustomObject]@{
            Id          = $TweakId
            Activo      = $false
            Completo    = $false
            Parcial     = $false
            EstadoTexto = $textoAccion
            TieneBackup = $false
        }
    }

    $activoGuardado = ($null -ne $savedEntry -and $savedEntry.Activo -eq $true)
    $texto = if ($activoGuardado) { "ACTIVO" } else { "INACTIVO" }

    return [PSCustomObject]@{
        Id          = $TweakId
        Activo      = $activoGuardado
        Completo    = $activoGuardado
        Parcial     = $false
        EstadoTexto = $texto
        TieneBackup = ($null -ne $savedEntry)
    }
}

function Get-AllTweaksStatus {
    param(
        [string]$CatalogPath = "",
        [string]$StateFilePath = ""
    )

    $cat = Get-TweakCatalog -Path $CatalogPath
    if (-not $cat) { return $null }
    $saved = Get-TweakSavedState -StateFilePath $StateFilePath

    $sectionNames = Get-TweakSectionNames -Catalog $cat
    $metaSecciones = if ($cat.PSObject.Properties['_metadata'] -and $cat._metadata -and $cat._metadata.PSObject.Properties['secciones']) {
        $cat._metadata.secciones
    } else {
        $null
    }

    $nivelesResult = @()
    $todosLosTweaks = @()
    $globalIdx = 1
    $secNum = 1

    foreach ($secName in $sectionNames) {
        $secObj = $cat.$secName
        if (-not $secObj) { continue }

        $secMeta = if ($metaSecciones -and $metaSecciones.PSObject.Properties[$secName]) { $metaSecciones.$secName } else { $null }
        $tituloBase = if ($secMeta -and $secMeta.PSObject.Properties['titulo'] -and $secMeta.titulo) { $secMeta.titulo } else { $secName }
        $subtitulo  = if ($secMeta -and $secMeta.PSObject.Properties['subtitulo'] -and $secMeta.subtitulo) { $secMeta.subtitulo } else { "" }
        $color      = if ($secMeta -and $secMeta.PSObject.Properties['color'] -and $secMeta.color) { $secMeta.color } else { "Cyan" }
        $colorHex   = if ($secMeta -and $secMeta.PSObject.Properties['color_hex'] -and $secMeta.color_hex) { $secMeta.color_hex } else { "#58A6FF" }
        $tituloFull = "Nivel ${secNum}: $tituloBase"

        $itemsNivel = @()
        foreach ($prop in $secObj.PSObject.Properties) {
            $tId = $prop.Name
            $tVal = $prop.Value
            $st = Test-SingleTweakActive -TweakId $tId -TweakObj $tVal -SavedState $saved -StateFilePath $StateFilePath

            $reqReboot    = ($tVal.PSObject.Properties['requiere_reinicio'] -and $tVal.requiere_reinicio -eq $true)
            $esReversible = (-not $tVal.PSObject.Properties['reversible']) -or ([bool]$tVal.reversible)
            if ($tId -in @('WPFTweaksDeleteTempFiles', 'WPFTweaksDiskCleanup') -and -not $tVal.PSObject.Properties['reversible']) {
                $esReversible = $false
            }
            $comoRevierte = if ($tVal.PSObject.Properties['como_se_revierte'] -and $tVal.como_se_revierte) {
                [string]$tVal.como_se_revierte
            } elseif ($esReversible) {
                "Con el botón Revertir: restaura automáticamente los valores originales respaldados."
            } else {
                "Acción única (no reversible)."
            }

            $itemInfo = [PSCustomObject]@{
                Indice           = $globalIdx
                Id               = $tId
                NivelKey         = $secName
                NivelNumero      = $secNum
                Nombre           = $tVal.nombre
                Descripcion      = $tVal.descripcion
                Advertencia      = $tVal.advertencia_riesgo
                ComoSeRevierte   = $comoRevierte
                Reversible       = $esReversible
                RequiereReinicio = $reqReboot
                Activo           = $st.Activo
                Completo         = $st.Completo
                Parcial          = $st.Parcial
                EstadoTexto      = $st.EstadoTexto
                TieneBackup      = $st.TieneBackup
                TweakDefinition  = $tVal
            }
            $itemsNivel += $itemInfo
            $todosLosTweaks += $itemInfo
            $globalIdx++
        }

        $reversiblesNivel = @($itemsNivel | Where-Object Reversible)
        $activosCount     = @($reversiblesNivel | Where-Object Activo).Count
        $totalCount       = $itemsNivel.Count
        $metaTotal        = if ($reversiblesNivel.Count -gt 0) { $reversiblesNivel.Count } else { $totalCount }
        $estadoPerfil     = if ($activosCount -eq 0) { "INACTIVO" }
                            elseif ($activosCount -eq $metaTotal) { "PERFIL ACTIVO ($activosCount/$metaTotal)" }
                            else { "PARCIALMENTE ACTIVO ($activosCount/$metaTotal)" }

        $nivelesResult += [PSCustomObject]@{
            Key          = $secName
            Numero       = $secNum
            Titulo       = $tituloFull
            Subtitulo    = $subtitulo
            Color        = $color
            ColorHex     = $colorHex
            Total        = $totalCount
            Activos      = $activosCount
            EstadoPerfil = $estadoPerfil
            PerfilActivo = ($activosCount -gt 0)
            Items        = $itemsNivel
        }
        $secNum++
    }

    return [PSCustomObject]@{
        Niveles = $nivelesResult
        Tweaks  = $todosLosTweaks
    }
}

function Invoke-Tweak {
    param(
        [Parameter(Mandatory = $true)]
        [string]$TweakId,
        [string]$NivelKey = "",
        [string]$CatalogPath = "",
        [string]$StateFilePath = ""
    )

    $cat = Get-TweakCatalog -Path $CatalogPath
    if (-not $cat) { return $null }

    $tweakObj = $null
    foreach ($sec in (Get-TweakSectionNames -Catalog $cat)) {
        if ($cat.$sec.PSObject.Properties[$TweakId]) {
            $tweakObj = $cat.$sec.$TweakId
            if (-not $NivelKey) { $NivelKey = $sec }
            break
        }
    }
    if (-not $tweakObj) {
        Write-Host "No se encontro el tweak '$TweakId' en el catalogo." -ForegroundColor Red
        return $null
    }

    $saved = Get-TweakSavedState -StateFilePath $StateFilePath
    $existingSaved = if ($saved.Tweaks.PSObject.Properties[$TweakId]) { $saved.Tweaks.$TweakId } else { $null }

    Write-Host "  -> Aplicando: $($tweakObj.nombre) [$TweakId]..." -ForegroundColor Cyan

    # 1. Capturar Snapshot de Registro previo (evitando contaminar el backup si el tweak YA estaba aplicado desde antes)
    $regSnapshots = @()
    if ($existingSaved -and $existingSaved.Activo -and $existingSaved.PSObject.Properties['RegSnapshot'] -and $existingSaved.RegSnapshot -and @($existingSaved.RegSnapshot).Count -gt 0) {
        $regSnapshots = @($existingSaved.RegSnapshot)
    } elseif ($tweakObj.PSObject.Properties['registry'] -and $tweakObj.registry) {
        foreach ($r in $tweakObj.registry) {
            $keyExisted = Test-Path -LiteralPath $r.Path -ErrorAction SilentlyContinue
            $propExisted = $false
            $prevVal = $null
            $wasAlreadyApplied = $false

            if ($keyExisted) {
                $curVal = Get-RegistryValueFast -PsPath $r.Path -Name $r.Name
                if ($null -ne $curVal) {
                    $propExisted = $true
                    if ([string]$curVal -eq [string]$r.Value -and [string]$r.OriginalValue -ne [string]$r.Value) {
                        # El registro ya tenia el valor del tweak; no guardar el valor del tweak como 'original'
                        $wasAlreadyApplied = $true
                        $prevVal = $null
                    } else {
                        $prevVal = $curVal
                    }
                }
            }
            $regSnapshots += [ordered]@{
                Path              = $r.Path
                Name              = $r.Name
                Type              = $r.Type
                KeyExisted        = [bool]$keyExisted
                PropExisted       = [bool]$propExisted
                WasAlreadyApplied = [bool]$wasAlreadyApplied
                PreviousVal       = $prevVal
                FallbackVal       = $r.OriginalValue
            }
        }
    } elseif ($TweakId -eq 'WPFTweaksServices') {
        $curThreshold = Get-RegistryValueFast -PsPath 'HKLM:\SYSTEM\CurrentControlSet\Control' -Name 'SvcHostSplitThresholdInKB'
        $yaModificado = ($null -ne $curThreshold -and [int64]$curThreshold -ne 380000)
        $regSnapshots += [ordered]@{
            Path              = 'HKLM:\SYSTEM\CurrentControlSet\Control'
            Name              = 'SvcHostSplitThresholdInKB'
            Type              = 'DWord'
            KeyExisted        = $true
            PropExisted       = ($null -ne $curThreshold)
            WasAlreadyApplied = $yaModificado
            PreviousVal       = if ($yaModificado) { 380000 } else { $curThreshold }
            FallbackVal       = '380000'
        }
    }

    # Snapshot de servicios si el InvokeScript modifica servicios con Set-Service
    $svcSnapshots = @()
    if ($existingSaved -and $existingSaved.Activo -and $existingSaved.PSObject.Properties['SvcSnapshot'] -and $existingSaved.SvcSnapshot -and @($existingSaved.SvcSnapshot).Count -gt 0) {
        $svcSnapshots = @($existingSaved.SvcSnapshot)
    } elseif ($tweakObj.PSObject.Properties['InvokeScript'] -and $tweakObj.InvokeScript) {
        foreach ($line in $tweakObj.InvokeScript) {
            if ($line -match 'Set-Service\s+-Name\s+([^\s]+)\s+-StartupType\s+([^\s]+)') {
                $svcName = $matches[1].Trim('"', "'")
                $targetStartType = $matches[2].Trim('"', "'")
                $svcObj = Get-Service -Name $svcName -ErrorAction SilentlyContinue
                if ($svcObj -and ([string]$svcObj.StartType -ne $targetStartType)) {
                    $svcSnapshots += [ordered]@{
                        Name              = $svcName
                        OriginalStartType = [string]$svcObj.StartType
                    }
                }
            }
        }
    }

    # 2. Aplicar cambios de Registro
    if ($tweakObj.PSObject.Properties['registry'] -and $tweakObj.registry) {
        foreach ($r in $tweakObj.registry) {
            try {
                if (-not (Test-Path -LiteralPath $r.Path -ErrorAction SilentlyContinue)) {
                    New-Item -Path $r.Path -Force -ErrorAction Stop | Out-Null
                }
                $regType = ConvertTo-RegistryType -TypeName $r.Type
                $valToSet = if ($regType -eq 'DWord' -or $regType -eq 'QWord') { [int64]$r.Value } else { $r.Value }
                Set-ItemProperty -LiteralPath $r.Path -Name $r.Name -Value $valToSet -Type $regType -Force -ErrorAction Stop
            } catch {
                Write-Host "     [WARN] No se pudo escribir $($r.Path)\$($r.Name): $($_.Exception.Message)" -ForegroundColor Yellow
            }
        }
    }

    # 3. Ejecutar InvokeScript en scope aislado
    if ($tweakObj.PSObject.Properties['InvokeScript'] -and $tweakObj.InvokeScript) {
        Invoke-IsolatedCatalogScript -Lines @($tweakObj.InvokeScript) -ContextId $TweakId
    }

    # 4. Guardar estado y snapshot
    $esAccionUnicaInvoke = ($tweakObj.PSObject.Properties['reversible'] -and $tweakObj.reversible -eq $false) -or ($TweakId -in @('WPFTweaksDeleteTempFiles', 'WPFTweaksDiskCleanup'))
    $record = [PSCustomObject]@{
        Id          = $TweakId
        Nivel       = $NivelKey
        Nombre      = $tweakObj.nombre
        Activo      = (-not $esAccionUnicaInvoke)
        Fecha       = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')
        RegSnapshot = $regSnapshots
        SvcSnapshot = $svcSnapshots
    }

    if ($saved.Tweaks.PSObject.Properties[$TweakId]) {
        $saved.Tweaks.$TweakId = $record
    } else {
        $saved.Tweaks | Add-Member -NotePropertyName $TweakId -NotePropertyValue $record -Force
    }
    Save-TweakSavedState -StateObj $saved -StateFilePath $StateFilePath

    Write-Host "     [OK] Aplicado y respaldado correctamente." -ForegroundColor Green
    return $record
}

function Undo-Tweak {
    param(
        [Parameter(Mandatory = $true)]
        [string]$TweakId,
        [string]$CatalogPath = "",
        [string]$StateFilePath = ""
    )

    $cat = Get-TweakCatalog -Path $CatalogPath
    if (-not $cat) { return $null }

    $tweakObj = $null
    foreach ($sec in (Get-TweakSectionNames -Catalog $cat)) {
        if ($cat.$sec.PSObject.Properties[$TweakId]) {
            $tweakObj = $cat.$sec.$TweakId
            break
        }
    }
    if (-not $tweakObj) {
        Write-Host "No se encontro el tweak '$TweakId' en el catalogo." -ForegroundColor Red
        return $null
    }

    if (($tweakObj.PSObject.Properties['reversible'] -and $tweakObj.reversible -eq $false) -or ($TweakId -in @('WPFTweaksDeleteTempFiles', 'WPFTweaksDiskCleanup'))) {
        Write-Host "  [i] '$($tweakObj.nombre)' es una accion unica (no reversible); se omite reversion." -ForegroundColor DarkGray
        return $null
    }

    $saved = Get-TweakSavedState -StateFilePath $StateFilePath
    $savedEntry = if ($saved.Tweaks.PSObject.Properties[$TweakId]) { $saved.Tweaks.$TweakId } else { $null }

    Write-Host "  <- Revirtiendo: $($tweakObj.nombre) [$TweakId]..." -ForegroundColor Yellow

    # Construir LISTA BLANCA estricta de claves de Registro permitidas para este Tweak
    $allowedRegMap = @{}
    if ($tweakObj.PSObject.Properties['registry'] -and $tweakObj.registry) {
        foreach ($r in $tweakObj.registry) {
            $k = ("$($r.Path)|$($r.Name)").ToLowerInvariant()
            $allowedRegMap[$k] = $r
        }
    }
    if ($TweakId -eq 'WPFTweaksServices') {
        $allowedRegMap['hklm:\system\currentcontrolset\control|svchostsplitthresholdinkb'] = [PSCustomObject]@{
            Path          = 'HKLM:\SYSTEM\CurrentControlSet\Control'
            Name          = 'SvcHostSplitThresholdInKB'
            Value         = ''
            Type          = 'DWord'
            OriginalValue = '380000'
        }
    }

    # 1. Revertir claves de Registro validando contra Lista Blanca y saneando snapshots contaminados
    if ($savedEntry -and $savedEntry.PSObject.Properties['RegSnapshot'] -and $savedEntry.RegSnapshot -and @($savedEntry.RegSnapshot).Count -gt 0) {
        foreach ($snap in $savedEntry.RegSnapshot) {
            $lookupKey = ("$($snap.Path)|$($snap.Name)").ToLowerInvariant()
            if (-not $allowedRegMap.ContainsKey($lookupKey)) {
                Write-Host "     [SEGURIDAD] Clave en snapshot fuera del catalogo omitida: $($snap.Path)\$($snap.Name)" -ForegroundColor Red
                continue
            }
            $catReg = $allowedRegMap[$lookupKey]

            $wasAlready = ($snap.PSObject.Properties['WasAlreadyApplied'] -and $snap.WasAlreadyApplied -eq $true)
            $contaminated = $wasAlready -or (
                $snap.PropExisted -and
                $null -ne $catReg.Value -and $catReg.Value -ne '' -and
                ([string]$snap.PreviousVal -eq [string]$catReg.Value) -and
                ([string]$catReg.OriginalValue -ne [string]$catReg.Value)
            )

            try {
                if ((-not $snap.PropExisted -and -not $contaminated) -or ($contaminated -and $catReg.OriginalValue -eq '<RemoveEntry>')) {
                    if (Test-Path -LiteralPath $catReg.Path -ErrorAction SilentlyContinue) {
                        Remove-ItemProperty -LiteralPath $catReg.Path -Name $catReg.Name -Force -ErrorAction SilentlyContinue
                    }
                } else {
                    $rawRestore = if ($contaminated -or $null -eq $snap.PreviousVal) { $catReg.OriginalValue } else { $snap.PreviousVal }
                    if ($rawRestore -eq '<RemoveEntry>') {
                        if (Test-Path -LiteralPath $catReg.Path -ErrorAction SilentlyContinue) {
                            Remove-ItemProperty -LiteralPath $catReg.Path -Name $catReg.Name -Force -ErrorAction SilentlyContinue
                        }
                    } elseif ($null -ne $rawRestore) {
                        if (-not (Test-Path -LiteralPath $catReg.Path -ErrorAction SilentlyContinue)) {
                            New-Item -Path $catReg.Path -Force -ErrorAction SilentlyContinue | Out-Null
                        }
                        $regType = ConvertTo-RegistryType -TypeName $catReg.Type
                        $valRestore = if ($regType -eq 'DWord' -or $regType -eq 'QWord') { [int64]$rawRestore } else { $rawRestore }
                        Set-ItemProperty -LiteralPath $catReg.Path -Name $catReg.Name -Value $valRestore -Type $regType -Force -ErrorAction SilentlyContinue
                    }
                }
            } catch {
                Write-Host "     [WARN] Error al restaurar clave $($catReg.Path)\$($catReg.Name): $($_.Exception.Message)" -ForegroundColor Yellow
            }
        }
    } elseif ($tweakObj.PSObject.Properties['registry'] -and $tweakObj.registry) {
        foreach ($r in $tweakObj.registry) {
            try {
                if ($r.OriginalValue -eq '<RemoveEntry>') {
                    if (Test-Path -LiteralPath $r.Path -ErrorAction SilentlyContinue) {
                        Remove-ItemProperty -LiteralPath $r.Path -Name $r.Name -Force -ErrorAction SilentlyContinue
                    }
                } elseif ($null -ne $r.OriginalValue) {
                    if (-not (Test-Path -LiteralPath $r.Path -ErrorAction SilentlyContinue)) {
                        New-Item -Path $r.Path -Force -ErrorAction SilentlyContinue | Out-Null
                    }
                    $regType = ConvertTo-RegistryType -TypeName $r.Type
                    $valRestore = if ($regType -eq 'DWord' -or $regType -eq 'QWord') { [int64]$r.OriginalValue } else { $r.OriginalValue }
                    Set-ItemProperty -LiteralPath $r.Path -Name $r.Name -Value $valRestore -Type $regType -Force -ErrorAction SilentlyContinue
                }
            } catch {}
        }
    }

    # 2. Ejecutar UndoScript del catalogo primero y luego aplicar SvcSnapshot validado contra lista blanca
    if ($tweakObj.PSObject.Properties['UndoScript'] -and $tweakObj.UndoScript) {
        Invoke-IsolatedCatalogScript -Lines @($tweakObj.UndoScript) -ContextId "$TweakId (Undo)"
    }

    if ($savedEntry -and $savedEntry.PSObject.Properties['SvcSnapshot'] -and $savedEntry.SvcSnapshot) {
        $allowedServices = @()
        foreach ($scriptArr in @($tweakObj.InvokeScript, $tweakObj.UndoScript)) {
            if ($scriptArr) {
                foreach ($ln in $scriptArr) {
                    if ($ln -match 'Set-Service\s+-Name\s+([^\s]+)') {
                        $allowedServices += $matches[1].Trim('"', "'").ToLowerInvariant()
                    }
                }
            }
        }
        foreach ($sSnap in $savedEntry.SvcSnapshot) {
            if (-not $sSnap.Name -or ($sSnap.Name.ToLowerInvariant() -notin $allowedServices)) {
                Write-Host "     [SEGURIDAD] Servicio en snapshot fuera del catalogo omitido: $($sSnap.Name)" -ForegroundColor Red
                continue
            }
            if ($sSnap.OriginalStartType -in @('Automatic', 'Manual', 'Disabled')) {
                try {
                    Set-Service -Name $sSnap.Name -StartupType $sSnap.OriginalStartType -ErrorAction SilentlyContinue
                } catch {}
            }
        }
    }

    # 3. Actualizar estado
    if ($savedEntry) {
        $savedEntry.Activo = $false
        $savedEntry.Fecha  = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')
        $saved.Tweaks.$TweakId = $savedEntry
        Save-TweakSavedState -StateObj $saved -StateFilePath $StateFilePath
    }

    Write-Host "     [OK] Revertido a su estado original." -ForegroundColor Green
}

function Enable-TweakProfile {
    param(
        [Parameter(Mandatory = $true)]
        [string]$NivelKey,
        [string]$CatalogPath = "",
        [string]$StateFilePath = "",
        [switch]$Force
    )

    $statusAll = Get-AllTweaksStatus -CatalogPath $CatalogPath -StateFilePath $StateFilePath
    if (-not $statusAll) { return }
    $nivelObj = $statusAll.Niveles | Where-Object { $_.Key -eq $NivelKey } | Select-Object -First 1
    if (-not $nivelObj) {
        $validas = ($statusAll.Niveles | Select-Object -ExpandProperty Key) -join ', '
        throw "La seccion/perfil '$NivelKey' no existe en el catalogo. Secciones disponibles: $validas"
    }

    Write-Host "`n=======================================================================" -ForegroundColor $nivelObj.Color
    Write-Host "  ACTIVAR PERFIL: $($nivelObj.Titulo)" -ForegroundColor $nivelObj.Color
    Write-Host "  Cantidad de ajustes en este nivel: $($nivelObj.Total)" -ForegroundColor White
    Write-Host "=======================================================================" -ForegroundColor $nivelObj.Color

    if ($nivelObj.Subtitulo) {
        Write-Host "`n  [i] $($nivelObj.Subtitulo)" -ForegroundColor Gray
    }

    if (-not $Force) {
        $conf = Read-Host "`nConfirmas la ACTIVACION de los ajustes pendientes de '$NivelKey'? (escribe 's' para confirmar)"
        if ($conf -ne 's') {
            Write-Host "Operacion cancelada por el usuario." -ForegroundColor Yellow
            return
        }

        if (Get-Command Test-RestorePointToday -ErrorAction SilentlyContinue) {
            if (-not (Test-RestorePointToday)) {
                $crearRp = Read-Host "Se recomienda crear un Punto de Restauracion antes de aplicar el perfil. Crear ahora? (s/n, por defecto s)"
                if ($crearRp -eq '' -or $crearRp -eq 's') {
                    Ensure-RestorePoint -Forzar | Out-Null
                }
            } else {
                Write-Host "[OK] Ya existe un Punto de Restauracion creado el dia de hoy." -ForegroundColor DarkGray
            }
        }
    }

    Write-Host ""
    $requirioReinicio = $false
    foreach ($item in $nivelObj.Items) {
        if ($item.Completo -and $item.Reversible) {
            Write-Host "  [=] Ya estaba activo (omitido): $($item.Nombre)" -ForegroundColor DarkGray
            continue
        }
        if ($item.Id -eq 'WPFTweaksDiskCleanup' -and -not $Force) {
            $confDism = Read-Host "  [!] '$($item.Nombre)' ejecuta limpieza profunda DISM (puede tardar 10-30 min y es accion unica). Ejecutar tambien? (s/n, por defecto n)"
            if ($confDism -ne 's') {
                Write-Host "  [=] Omitida limpieza DISM." -ForegroundColor Yellow
                continue
            }
        }
        Invoke-Tweak -TweakId $item.Id -NivelKey $NivelKey -CatalogPath $CatalogPath -StateFilePath $StateFilePath | Out-Null
        if ($item.RequiereReinicio) { $requirioReinicio = $true }
    }
    Write-Host "`n[COMPLETADO] El perfil '$NivelKey' ha sido activado y respaldado." -ForegroundColor Green
    if ($requirioReinicio) {
        Write-Host "[AVISO] Al menos uno de los ajustes aplicados requiere REINICIAR Windows para surtir efecto completo." -ForegroundColor Yellow
    }
}

function Disable-TweakProfile {
    param(
        [Parameter(Mandatory = $true)]
        [string]$NivelKey,
        [string]$CatalogPath = "",
        [string]$StateFilePath = "",
        [switch]$Force
    )

    $statusAll = Get-AllTweaksStatus -CatalogPath $CatalogPath -StateFilePath $StateFilePath
    if (-not $statusAll) { return }
    $nivelObj = $statusAll.Niveles | Where-Object { $_.Key -eq $NivelKey } | Select-Object -First 1
    if (-not $nivelObj) {
        $validas = ($statusAll.Niveles | Select-Object -ExpandProperty Key) -join ', '
        throw "La seccion/perfil '$NivelKey' no existe en el catalogo. Secciones disponibles: $validas"
    }

    Write-Host "`n=======================================================================" -ForegroundColor Yellow
    Write-Host "  DESACTIVAR Y REVERTIR PERFIL: $($nivelObj.Titulo)" -ForegroundColor Yellow
    Write-Host "=======================================================================" -ForegroundColor Yellow

    if (-not $Force) {
        $conf = Read-Host "Confirmas REVERTIR todos los ajustes de '$NivelKey' a su estado original? (s/n)"
        if ($conf -ne 's') {
            Write-Host "Operacion cancelada." -ForegroundColor DarkGray
            return
        }
    }

    Write-Host ""
    foreach ($item in $nivelObj.Items) {
        if (-not $item.Reversible) { continue }
        Undo-Tweak -TweakId $item.Id -CatalogPath $CatalogPath -StateFilePath $StateFilePath | Out-Null
    }
    Write-Host "`n[COMPLETADO] El perfil '$NivelKey' ha sido desactivado y restaurado." -ForegroundColor Green
}

function Restore-AllTweakProfiles {
    param(
        [string]$CatalogPath = "",
        [string]$StateFilePath = "",
        [switch]$Force
    )

    Write-Host "`n=======================================================================" -ForegroundColor Red
    Write-Host "  RESTAURACION GENERAL: DESACTIVAR TODOS LOS PERFILES" -ForegroundColor Yellow
    Write-Host "=======================================================================" -ForegroundColor Red
    Write-Host "Esta accion revertira todas las claves de registro, politicas y servicios"
    Write-Host "modificados por cualquiera de los perfiles a sus valores originales."

    if (-not $Force) {
        $conf = Read-Host "`nDeseas revertir TODOS los tweaks ahora? (escribe 's' para confirmar)"
        if ($conf -ne 's') {
            Write-Host "Operacion cancelada." -ForegroundColor DarkGray
            return
        }
    }

    $statusAll = Get-AllTweaksStatus -CatalogPath $CatalogPath -StateFilePath $StateFilePath
    Write-Host ""
    foreach ($t in $statusAll.Tweaks) {
        if (-not $t.Reversible) { continue }
        if ($t.Activo -or $t.TieneBackup) {
            Undo-Tweak -TweakId $t.Id -CatalogPath $CatalogPath -StateFilePath $StateFilePath | Out-Null
        }
    }
    Write-Host "`n[OK] Todos los perfiles y ajustes han sido revertidos al estado original." -ForegroundColor Green
}

function Show-IndividualTweaksMenu {
    param(
        [string]$CatalogPath = "",
        [string]$StateFilePath = ""
    )

    do {
        Clear-Host
        $statusAll = Get-AllTweaksStatus -CatalogPath $CatalogPath -StateFilePath $StateFilePath
        if (-not $statusAll) { return }

        Write-Host "=======================================================================" -ForegroundColor Cyan
        Write-Host "  CONTROL GRANULAR DE TWEAKS (ACTIVAR / DESACTIVAR 1 POR 1)" -ForegroundColor Yellow
        Write-Host "=======================================================================" -ForegroundColor Cyan

        foreach ($niv in $statusAll.Niveles) {
            Write-Host "`n  --- $($niv.Titulo) [$($niv.EstadoPerfil)] ---" -ForegroundColor $niv.Color
            foreach ($item in $niv.Items) {
                $badge = if ($item.Completo) { "[ACTIVO]  " } elseif ($item.Parcial) { "[PARCIAL] " } else { "[INACTIVO]" }
                $colorBadge = if ($item.Completo) { 'Green' } elseif ($item.Parcial) { 'Yellow' } else { 'DarkGray' }
                Write-Host ("  {0,2}) " -f $item.Indice) -NoNewline -ForegroundColor White
                Write-Host "$badge " -NoNewline -ForegroundColor $colorBadge
                Write-Host "$($item.Nombre)" -ForegroundColor White
            }
        }

        Write-Host "`n  Escribe el NUMERO (1-$($statusAll.Tweaks.Count)) para Activar/Desactivar ese ajuste, o 'V' para volver." -ForegroundColor Cyan
        $sel = (Read-Host "Seleccion").Trim().ToUpper()
        if ($sel -eq 'V' -or $sel -eq '0' -or $sel -eq '') { break }

        $num = 0
        if ([int]::TryParse($sel, [ref]$num)) {
            $chosen = $statusAll.Tweaks | Where-Object { $_.Indice -eq $num } | Select-Object -First 1
            if ($chosen) {
                Write-Host "`n-----------------------------------------------------------------------" -ForegroundColor DarkGray
                Write-Host "  Ajuste     : $($chosen.Nombre) ($($chosen.Id))" -ForegroundColor Cyan
                Write-Host "  Seccion    : $($chosen.NivelKey)" -ForegroundColor White
                Write-Host "  Estado hoy : $($chosen.EstadoTexto)" -ForegroundColor $(if ($chosen.Activo) { 'Green' } else { 'Yellow' })
                Write-Host "  Descripcion: $($chosen.Descripcion)" -ForegroundColor DarkGray
                Write-Host "  Advertencia: $($chosen.Advertencia)" -ForegroundColor Yellow
                Write-Host "-----------------------------------------------------------------------" -ForegroundColor DarkGray

                if ($chosen.Activo) {
                    $acc = Read-Host "Este ajuste esta ACTIVO. Deseas [D]esactivarlo (Revertir), [R]e-aplicarlo o [C]ancelar? (D/R/C)"
                    if ($acc -match '^[dD]') {
                        Undo-Tweak -TweakId $chosen.Id -CatalogPath $CatalogPath -StateFilePath $StateFilePath
                        Read-Host "`nPresiona Enter para continuar" | Out-Null
                    } elseif ($acc -match '^[rR]') {
                        Invoke-Tweak -TweakId $chosen.Id -NivelKey $chosen.NivelKey -CatalogPath $CatalogPath -StateFilePath $StateFilePath | Out-Null
                        Read-Host "`nPresiona Enter para continuar" | Out-Null
                    }
                } else {
                    $acc = Read-Host "Este ajuste esta INACTIVO. Deseas [A]ctivarlo ahora o [C]ancelar? (A/C)"
                    if ($acc -match '^[aA]') {
                        Invoke-Tweak -TweakId $chosen.Id -NivelKey $chosen.NivelKey -CatalogPath $CatalogPath -StateFilePath $StateFilePath | Out-Null
                        Read-Host "`nPresiona Enter para continuar" | Out-Null
                    }
                }
            }
        }
    } while ($true)
}

function Show-TweaksMenu {
    param(
        [string]$CatalogPath = "",
        [string]$StateFilePath = ""
    )

    do {
        Clear-Host
        $statePath = Get-TweakStateFilePath -StateFilePath $StateFilePath
        $statusAll = Get-AllTweaksStatus -CatalogPath $CatalogPath -StateFilePath $StateFilePath
        if (-not $statusAll) {
            Write-Host "Error cargando el catalogo de tweaks." -ForegroundColor Red
            Read-Host "Presiona Enter para regresar" | Out-Null
            return
        }

        Write-Host "=======================================================================" -ForegroundColor Cyan
        Write-Host "  GESTOR DE PERFILES Y TWEAKS REVERSIBLES - SYSVANGUARD" -ForegroundColor Yellow
        Write-Host "  Respaldo de Estado (Snapshot): $statePath" -ForegroundColor DarkGray
        Write-Host "=======================================================================" -ForegroundColor Cyan
        Write-Host ""
        Write-Host "  ESTADO EN VIVO DETECTADO EN ESTE EQUIPO:" -ForegroundColor White

        foreach ($niv in $statusAll.Niveles) {
            $estadoColor = if ($niv.Activos -eq $niv.Total -and $niv.Total -gt 0) { 'Green' }
                           elseif ($niv.Activos -gt 0) { 'Yellow' }
                           else { 'DarkGray' }
            Write-Host ("    Nivel {0} ({1,-13}) : " -f $niv.Numero, $niv.Key) -NoNewline -ForegroundColor $niv.Color
            Write-Host "[$($niv.EstadoPerfil)]" -ForegroundColor $estadoColor
        }

        Write-Host ""
        $sisNiveles = @($statusAll.Niveles | Where-Object { $_.Key -ne 'Navegadores' })
        $navNiveles = @($statusAll.Niveles | Where-Object { $_.Key -eq 'Navegadores' })
        if ($sisNiveles.Count -gt 0) {
            Write-Host "  --- SUBSECCION SISTEMA (POR NIVEL DE RIESGO) ---" -ForegroundColor Cyan
            foreach ($niv in $sisNiveles) {
                Write-Host ("  {0}) Gestionar Perfil {1} ({2} ajustes)" -f $niv.Numero, $niv.Titulo, $niv.Total) -ForegroundColor $niv.Color
            }
        }
        if ($navNiveles.Count -gt 0) {
            Write-Host "  --- SUBSECCION NAVEGADORES ---" -ForegroundColor Cyan
            foreach ($niv in $navNiveles) {
                Write-Host ("  {0}) Gestionar Perfil {1} ({2} ajustes)" -f $niv.Numero, $niv.Titulo, $niv.Total) -ForegroundColor $niv.Color
            }
        }
        Write-Host ""
        Write-Host "  --- CONTROL INDIVIDUAL Y RECUPERACION TOTAL ---" -ForegroundColor Cyan
        Write-Host "  G) Control Granular 1 por 1 (Ver estado de los $($statusAll.Tweaks.Count) tweaks y activar/revertir cualquiera)" -ForegroundColor White
        Write-Host "  R) [BOTON DE REVERSION TOTAL] Desactivar TODOS los perfiles y restaurar valores originales" -ForegroundColor Magenta
        Write-Host "  C) Consultar Catalogo Completo (Descripciones tecnicas y advertencias)" -ForegroundColor DarkGray
        Write-Host "  0) Volver al menu principal de SysVanguard" -ForegroundColor Red
        Write-Host ""

        $op = (Read-Host "Selecciona una opcion (1-$($statusAll.Niveles.Count), G, R, C, 0 para volver)").Trim().ToUpper()

        $numSel = 0
        if ([int]::TryParse($op, [ref]$numSel) -and $numSel -ge 1 -and $numSel -le $statusAll.Niveles.Count) {
            $nivSel = $statusAll.Niveles[$numSel - 1]
            Write-Host "`n=== $($nivSel.Titulo) ===" -ForegroundColor $nivSel.Color
            Write-Host "Estado actual detectado: [$($nivSel.EstadoPerfil)]" -ForegroundColor White
            Write-Host ""
            foreach ($it in $nivSel.Items) {
                $stIcon = if ($it.Completo) { "[ACTIVO]  " } elseif ($it.Parcial) { "[PARCIAL] " } else { "[INACTIVO]" }
                $stClr  = if ($it.Completo) { 'Green' } elseif ($it.Parcial) { 'Yellow' } else { 'DarkGray' }
                Write-Host "  $stIcon $($it.Nombre)" -ForegroundColor $stClr
            }
            Write-Host ""
            Write-Host "Que accion deseas realizar sobre el perfil '$($nivSel.Key)'?" -ForegroundColor Cyan
            Write-Host "  [A] ACTIVAR el perfil completo (con respaldo previo de valores originales)" -ForegroundColor Green
            Write-Host "  [D] DESACTIVAR y REVERTIR el perfil completo a su estado original" -ForegroundColor Yellow
            Write-Host "  [C] Cancelar y volver" -ForegroundColor DarkGray
            $accionNivel = (Read-Host "Elige (A/D/C)").Trim().ToUpper()

            if ($accionNivel -eq 'A') {
                Enable-TweakProfile -NivelKey $nivSel.Key -CatalogPath $CatalogPath -StateFilePath $StateFilePath
                Read-Host "`nPresiona Enter para continuar..." | Out-Null
            } elseif ($accionNivel -eq 'D') {
                Disable-TweakProfile -NivelKey $nivSel.Key -CatalogPath $CatalogPath -StateFilePath $StateFilePath
                Read-Host "`nPresiona Enter para continuar..." | Out-Null
            }
        } elseif ($op -eq 'G') {
            Show-IndividualTweaksMenu -CatalogPath $CatalogPath -StateFilePath $StateFilePath
        } elseif ($op -eq 'R') {
            Restore-AllTweakProfiles -CatalogPath $CatalogPath -StateFilePath $StateFilePath
            Read-Host "`nPresiona Enter para continuar..." | Out-Null
        } elseif ($op -eq 'C') {
            Clear-Host
            Write-Host "=== CATALOGO DETALLADO DE TWEAKS (SOLO LECTURA) ===" -ForegroundColor Cyan
            foreach ($niv in $statusAll.Niveles) {
                Write-Host "`n--- $($niv.Titulo) ---" -ForegroundColor $niv.Color
                foreach ($it in $niv.Items) {
                    Write-Host "  * [$($it.EstadoTexto)] $($it.Nombre)" -ForegroundColor $niv.Color
                    Write-Host "    Descripcion: $($it.Descripcion)" -ForegroundColor Gray
                    Write-Host "    Advertencia: $($it.Advertencia)" -ForegroundColor DarkGray
                }
            }
            Read-Host "`nPresiona Enter para continuar..." | Out-Null
        } elseif ($op -eq '0') {
            return
        }
    } while ($op -ne "0")
}

Export-ModuleMember -Function Get-TweakCatalog, Get-TweakSectionNames, Get-TweakStateFilePath, Get-TweakSavedState, Save-TweakSavedState, Get-AllTweaksStatus, Test-SingleTweakActive, Invoke-Tweak, Undo-Tweak, Enable-TweakProfile, Disable-TweakProfile, Restore-AllTweakProfiles, Show-TweaksMenu
