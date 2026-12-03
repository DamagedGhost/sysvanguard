<#
    Tweaks.psm1
    Gestor de Perfiles y Tweaks Reversibles para SysVanguard.
    Soporta:
      - Deteccion en tiempo real (<150ms via API nativa .NET Registry) de los 3 niveles (Seguros, RiesgoMedio, RiesgoCritico).
      - Almacenamiento endurecido en '%ProgramData%\SondeoPC\tweaks_state.json' (protegido contra EoP via Storage.psm1).
      - Prevencion y auto-saneamiento de snapshots contaminados (cuando el tweak ya venia activo desde WinUtil).
      - Lista blanca estricta contra el catalogo en Undo-Tweak y ejecucion aislada sin Invoke-Expression.
#>

if (-not (Get-Command Get-SysVanguardDataDir -ErrorAction SilentlyContinue)) {
    $coreStorage = Join-Path (Split-Path -Parent $PSScriptRoot) "Core\Storage.psm1"
    if (Test-Path -LiteralPath $coreStorage) {
        Import-Module $coreStorage -Force -WarningAction SilentlyContinue
    }
}

function Get-TweakCatalog {
    param([string]$Path = "")

    if ($Path -and (Test-Path -LiteralPath $Path)) {
        return (Get-Content -LiteralPath $Path -Raw -Encoding UTF8 | ConvertFrom-Json)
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

function Get-TweakStateFilePath {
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
    $path = Get-TweakStateFilePath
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
    param($StateObj)
    $path = Get-TweakStateFilePath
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
        # para evitar colisionar ni sobrescribir variables internas del modulo Tweaks.psm1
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
        $SavedState = $null
    )
    if ($null -eq $SavedState) { $SavedState = Get-TweakSavedState }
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

    # 3. Para limpiezas puntuales, consultar estado registrado en tweaks_state.json
    $activoGuardado = ($null -ne $savedEntry -and $savedEntry.Activo -eq $true)
    $esLimpieza = ($TweakId -in @('WPFTweaksDeleteTempFiles', 'WPFTweaksDiskCleanup'))
    $texto = if ($activoGuardado) {
        if ($esLimpieza) { "EJECUTADO ($($savedEntry.Fecha))" } else { "ACTIVO" }
    } else {
        "INACTIVO"
    }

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
    $cat = Get-TweakCatalog
    if (-not $cat) { return $null }
    $saved = Get-TweakSavedState

    $nivelesMeta = @(
        @{ Key = 'Seguros';       Numero = 1; Titulo = 'Nivel 1: SEGUROS (Esenciales / Cero Riesgo)';      Color = 'Green' }
        @{ Key = 'RiesgoMedio';   Numero = 2; Titulo = 'Nivel 2: RIESGO MEDIO (Avanzados / Telemetria)';   Color = 'Yellow' }
        @{ Key = 'RiesgoCritico'; Numero = 3; Titulo = 'Nivel 3: RIESGO CRITICO (Agresivos / Cuidado)';    Color = 'Red' }
    )

    $nivelesResult = @()
    $todosLosTweaks = @()
    $globalIdx = 1

    foreach ($nm in $nivelesMeta) {
        $secName = $nm.Key
        $secObj = $cat.$secName
        if (-not $secObj) { continue }

        $itemsNivel = @()
        foreach ($prop in $secObj.PSObject.Properties) {
            $tId = $prop.Name
            $tVal = $prop.Value
            $st = Test-SingleTweakActive -TweakId $tId -TweakObj $tVal -SavedState $saved

            $reqReboot = ($tVal.PSObject.Properties['requiere_reinicio'] -and $tVal.requiere_reinicio -eq $true)
            $itemInfo = [PSCustomObject]@{
                Indice           = $globalIdx
                Id               = $tId
                NivelKey         = $secName
                NivelNumero      = $nm.Numero
                Nombre           = $tVal.nombre
                Descripcion      = $tVal.descripcion
                Advertencia      = $tVal.advertencia_riesgo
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

        $activosCount = @($itemsNivel | Where-Object Activo).Count
        $totalCount   = $itemsNivel.Count
        $estadoPerfil = if ($activosCount -eq 0) { "INACTIVO" }
                        elseif ($activosCount -eq $totalCount) { "PERFIL ACTIVO ($activosCount/$totalCount)" }
                        else { "PARCIALMENTE ACTIVO ($activosCount/$totalCount)" }

        $nivelesResult += [PSCustomObject]@{
            Key          = $secName
            Numero       = $nm.Numero
            Titulo       = $nm.Titulo
            Color        = $nm.Color
            Total        = $totalCount
            Activos      = $activosCount
            EstadoPerfil = $estadoPerfil
            PerfilActivo = ($activosCount -gt 0)
            Items        = $itemsNivel
        }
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
        [string]$NivelKey = ""
    )

    $cat = Get-TweakCatalog
    if (-not $cat) { return $null }

    $tweakObj = $null
    foreach ($sec in @('Seguros', 'RiesgoMedio', 'RiesgoCritico')) {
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

    $saved = Get-TweakSavedState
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
                        # El registro ya tenia el valor del tweak (ej. aplicado antes con WinUtil); no guardar el valor del tweak como 'original'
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

    # 4. Guardar estado y snapshot en tweaks_state.json
    $record = [PSCustomObject]@{
        Id          = $TweakId
        Nivel       = $NivelKey
        Nombre      = $tweakObj.nombre
        Activo      = $true
        Fecha       = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')
        RegSnapshot = $regSnapshots
        SvcSnapshot = $svcSnapshots
    }

    if ($saved.Tweaks.PSObject.Properties[$TweakId]) {
        $saved.Tweaks.$TweakId = $record
    } else {
        $saved.Tweaks | Add-Member -NotePropertyName $TweakId -NotePropertyValue $record -Force
    }
    Save-TweakSavedState -StateObj $saved

    Write-Host "     [OK] Aplicado y respaldado correctamente." -ForegroundColor Green
    return $record
}

function Undo-Tweak {
    param(
        [Parameter(Mandatory = $true)]
        [string]$TweakId
    )

    $cat = Get-TweakCatalog
    if (-not $cat) { return $null }

    $tweakObj = $null
    foreach ($sec in @('Seguros', 'RiesgoMedio', 'RiesgoCritico')) {
        if ($cat.$sec.PSObject.Properties[$TweakId]) {
            $tweakObj = $cat.$sec.$TweakId
            break
        }
    }
    if (-not $tweakObj) {
        Write-Host "No se encontro el tweak '$TweakId' en el catalogo." -ForegroundColor Red
        return $null
    }

    $saved = Get-TweakSavedState
    $savedEntry = if ($saved.Tweaks.PSObject.Properties[$TweakId]) { $saved.Tweaks.$TweakId } else { $null }

    Write-Host "  <- Revirtiendo: $($tweakObj.nombre) [$TweakId]..." -ForegroundColor Yellow

    # Construir LISTA BLANCA estricta de claves de Registro permitidas para este Tweak desde config/essential.json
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

            # Detectar si el snapshot guardo accidentalmente el propio valor del tweak (cuando venia activo desde WinUtil)
            $wasAlready = ($snap.PSObject.Properties['WasAlreadyApplied'] -and $snap.WasAlreadyApplied -eq $true)
            $contaminated = $wasAlready -or (
                $snap.PropExisted -and
                $null -ne $catReg.Value -and $catReg.Value -ne '' -and
                ([string]$snap.PreviousVal -eq [string]$catReg.Value) -and
                ([string]$catReg.OriginalValue -ne [string]$catReg.Value)
            )

            try {
                if ($catReg.OriginalValue -eq '<RemoveEntry>' -or $snap.FallbackVal -eq '<RemoveEntry>' -or (-not $snap.PropExisted -and -not $contaminated)) {
                    if (Test-Path -LiteralPath $catReg.Path -ErrorAction SilentlyContinue) {
                        Remove-ItemProperty -LiteralPath $catReg.Path -Name $catReg.Name -Force -ErrorAction SilentlyContinue
                    }
                } else {
                    $rawRestore = if ($contaminated -or $null -eq $snap.PreviousVal) { $catReg.OriginalValue } else { $snap.PreviousVal }
                    if ($null -ne $rawRestore -and $rawRestore -ne '<RemoveEntry>') {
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

    # 2. Ejecutar UndoScript del catalogo primero (valores por defecto seguros) y luego aplicar SvcSnapshot validado contra lista blanca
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

    # 3. Actualizar estado en tweaks_state.json
    if ($savedEntry) {
        $savedEntry.Activo = $false
        $savedEntry.Fecha  = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')
        $saved.Tweaks.$TweakId = $savedEntry
        Save-TweakSavedState -StateObj $saved
    }

    Write-Host "     [OK] Revertido a su estado original." -ForegroundColor Green
}

function Enable-TweakProfile {
    param(
        [Parameter(Mandatory = $true)]
        [ValidateSet('Seguros', 'RiesgoMedio', 'RiesgoCritico')]
        [string]$NivelKey
    )

    $statusAll = Get-AllTweaksStatus
    $nivelObj = $statusAll.Niveles | Where-Object { $_.Key -eq $NivelKey } | Select-Object -First 1
    if (-not $nivelObj) { return }

    Write-Host "`n=======================================================================" -ForegroundColor $nivelObj.Color
    Write-Host "  ACTIVAR PERFIL: $($nivelObj.Titulo)" -ForegroundColor $nivelObj.Color
    Write-Host "  Cantidad de ajustes en este nivel: $($nivelObj.Total)" -ForegroundColor White
    Write-Host "=======================================================================" -ForegroundColor $nivelObj.Color

    if ($NivelKey -eq 'RiesgoCritico') {
        Write-Host "`n  [!] ADVERTENCIA DE RIESGO CRITICO:" -ForegroundColor Red
        Write-Host "      Este nivel incluye bloqueo de apps en 2do plano (afecta alarmas/WhatsApp)," -ForegroundColor Yellow
        Write-Host "      permisos ACL en Microsoft Store y limpieza DISM /ResetBase (tarda 15-45 min)." -ForegroundColor Yellow
    } elseif ($NivelKey -eq 'RiesgoMedio') {
        Write-Host "`n  [!] AVISO DE RIESGO MEDIO:" -ForegroundColor Yellow
        Write-Host "      Desactiva servicios de telemetria (DiagTrack), oculta Widgets y ajusta SvcHost." -ForegroundColor DarkGray
    }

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

    Write-Host ""
    $requirioReinicio = $false
    foreach ($item in $nivelObj.Items) {
        if ($item.Completo -and $item.Id -notin @('WPFTweaksDeleteTempFiles', 'WPFTweaksDiskCleanup')) {
            Write-Host "  [=] Ya estaba activo (omitido): $($item.Nombre)" -ForegroundColor DarkGray
            continue
        }
        # No ejecutar DISM /ResetBase en lote sin confirmacion especifica porque tarda 20-45 min y es irreversible
        if ($item.Id -eq 'WPFTweaksDiskCleanup') {
            $confDism = Read-Host "  [!] '$($item.Nombre)' ejecuta DISM /ResetBase (tarda 15-45 min y es irreversible). Ejecutar tambien? (s/n, por defecto n)"
            if ($confDism -ne 's') {
                Write-Host "  [=] Omitido DISM /ResetBase por seguridad." -ForegroundColor Yellow
                continue
            }
        }
        Invoke-Tweak -TweakId $item.Id -NivelKey $NivelKey | Out-Null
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
        [ValidateSet('Seguros', 'RiesgoMedio', 'RiesgoCritico')]
        [string]$NivelKey
    )

    $statusAll = Get-AllTweaksStatus
    $nivelObj = $statusAll.Niveles | Where-Object { $_.Key -eq $NivelKey } | Select-Object -First 1
    if (-not $nivelObj) { return }

    Write-Host "`n=======================================================================" -ForegroundColor Yellow
    Write-Host "  DESACTIVAR Y REVERTIR PERFIL: $($nivelObj.Titulo)" -ForegroundColor Yellow
    Write-Host "=======================================================================" -ForegroundColor Yellow

    $conf = Read-Host "Confirmas REVERTIR todos los ajustes de '$NivelKey' a su estado original? (s/n)"
    if ($conf -ne 's') {
        Write-Host "Operacion cancelada." -ForegroundColor DarkGray
        return
    }

    Write-Host ""
    foreach ($item in $nivelObj.Items) {
        if ($item.Id -in @('WPFTweaksDeleteTempFiles', 'WPFTweaksDiskCleanup')) { continue }
        Undo-Tweak -TweakId $item.Id | Out-Null
    }
    Write-Host "`n[COMPLETADO] El perfil '$NivelKey' ha sido desactivado y restaurado." -ForegroundColor Green
}

function Restore-AllTweakProfiles {
    Write-Host "`n=======================================================================" -ForegroundColor Red
    Write-Host "  RESTAURACION GENERAL: DESACTIVAR TODOS LOS PERFILES (NIVELES 1, 2 Y 3)" -ForegroundColor Yellow
    Write-Host "=======================================================================" -ForegroundColor Red
    Write-Host "Esta accion revertira todas las claves de registro, politicas y servicios"
    Write-Host "modificados por cualquiera de los 3 niveles a sus valores originales."

    $conf = Read-Host "`nDeseas revertir TODOS los tweaks ahora? (escribe 's' para confirmar)"
    if ($conf -ne 's') {
        Write-Host "Operacion cancelada." -ForegroundColor DarkGray
        return
    }

    $statusAll = Get-AllTweaksStatus
    Write-Host ""
    foreach ($t in $statusAll.Tweaks) {
        if ($t.Id -in @('WPFTweaksDeleteTempFiles', 'WPFTweaksDiskCleanup')) { continue }
        if ($t.Activo -or $t.TieneBackup) {
            Undo-Tweak -TweakId $t.Id | Out-Null
        }
    }
    Write-Host "`n[OK] Todos los perfiles y ajustes han sido revertidos al estado original." -ForegroundColor Green
}

function Show-IndividualTweaksMenu {
    do {
        Clear-Host
        $statusAll = Get-AllTweaksStatus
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
                Write-Host "  Nivel      : $($chosen.NivelKey)" -ForegroundColor White
                Write-Host "  Estado hoy : $($chosen.EstadoTexto)" -ForegroundColor $(if ($chosen.Activo) { 'Green' } else { 'Yellow' })
                Write-Host "  Descripcion: $($chosen.Descripcion)" -ForegroundColor DarkGray
                Write-Host "  Advertencia: $($chosen.Advertencia)" -ForegroundColor Yellow
                Write-Host "-----------------------------------------------------------------------" -ForegroundColor DarkGray

                if ($chosen.Activo) {
                    $acc = Read-Host "Este ajuste esta ACTIVO. Deseas [D]esactivarlo (Revertir), [R]e-aplicarlo o [C]ancelar? (D/R/C)"
                    if ($acc -match '^[dD]') {
                        Undo-Tweak -TweakId $chosen.Id
                        Read-Host "`nPresiona Enter para continuar" | Out-Null
                    } elseif ($acc -match '^[rR]') {
                        Invoke-Tweak -TweakId $chosen.Id -NivelKey $chosen.NivelKey | Out-Null
                        Read-Host "`nPresiona Enter para continuar" | Out-Null
                    }
                } else {
                    $acc = Read-Host "Este ajuste esta INACTIVO. Deseas [A]ctivarlo ahora o [C]ancelar? (A/C)"
                    if ($acc -match '^[aA]') {
                        Invoke-Tweak -TweakId $chosen.Id -NivelKey $chosen.NivelKey | Out-Null
                        Read-Host "`nPresiona Enter para continuar" | Out-Null
                    }
                }
            }
        }
    } while ($true)
}

function Show-TweaksMenu {
    do {
        Clear-Host
        $statePath = Get-TweakStateFilePath
        $statusAll = Get-AllTweaksStatus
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
        Write-Host "  --- ACTIVAR O DESACTIVAR PLANES POR NIVEL ---" -ForegroundColor Cyan
        Write-Host "  1) Gestionar Perfil NIVEL 1: SEGUROS (12 ajustes esenciales sin riesgo)" -ForegroundColor Green
        Write-Host "  2) Gestionar Perfil NIVEL 2: RIESGO MEDIO (3 ajustes de telemetria/widgets)" -ForegroundColor Yellow
        Write-Host "  3) Gestionar Perfil NIVEL 3: RIESGO CRITICO (4 ajustes agresivos)" -ForegroundColor Red
        Write-Host ""
        Write-Host "  --- CONTROL INDIVIDUAL Y RECUPERACION TOTAL ---" -ForegroundColor Cyan
        Write-Host "  4) Control Granular 1 por 1 (Ver estado de los 19 tweaks y activar/revertir cualquiera)" -ForegroundColor White
        Write-Host "  5) [BOTON DE REVERSION TOTAL] Desactivar TODOS los perfiles y restaurar valores originales" -ForegroundColor Magenta
        Write-Host "  6) Consultar Catalogo Completo (Descripciones tecnicas y advertencias)" -ForegroundColor DarkGray
        Write-Host "  0) Volver al menu principal de SysVanguard" -ForegroundColor Red
        Write-Host ""

        $op = (Read-Host "Selecciona una opcion (1-6, 0 para volver)").Trim()

        switch ($op) {
            { $_ -in @("1", "2", "3") } {
                $idx = [int]$op - 1
                $nivSel = $statusAll.Niveles[$idx]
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
                    Enable-TweakProfile -NivelKey $nivSel.Key
                    Read-Host "`nPresiona Enter para continuar..." | Out-Null
                } elseif ($accionNivel -eq 'D') {
                    Disable-TweakProfile -NivelKey $nivSel.Key
                    Read-Host "`nPresiona Enter para continuar..." | Out-Null
                }
            }
            "4" {
                Show-IndividualTweaksMenu
            }
            "5" {
                Restore-AllTweakProfiles
                Read-Host "`nPresiona Enter para continuar..." | Out-Null
            }
            "6" {
                Clear-Host
                $cat = Get-TweakCatalog
                if ($cat) {
                    Write-Host "=== CATALOGO DETALLADO DE TWEAKS (SOLO LECTURA) ===" -ForegroundColor Cyan
                    foreach ($niv in $statusAll.Niveles) {
                        Write-Host "`n--- $($niv.Titulo) ---" -ForegroundColor $niv.Color
                        foreach ($it in $niv.Items) {
                            Write-Host "  * [$($it.EstadoTexto)] $($it.Nombre)" -ForegroundColor $niv.Color
                            Write-Host "    Descripcion: $($it.Descripcion)" -ForegroundColor Gray
                            Write-Host "    Advertencia: $($it.Advertencia)" -ForegroundColor DarkGray
                        }
                    }
                }
                Read-Host "`nPresiona Enter para continuar..." | Out-Null
            }
            "0" {
                return
            }
        }
    } while ($op -ne "0")
}

Export-ModuleMember -Function Get-TweakCatalog, Get-TweakStateFilePath, Get-AllTweaksStatus, Test-SingleTweakActive, Invoke-Tweak, Undo-Tweak, Enable-TweakProfile, Disable-TweakProfile, Restore-AllTweakProfiles, Show-TweaksMenu
