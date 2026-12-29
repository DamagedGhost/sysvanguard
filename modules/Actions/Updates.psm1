<#
    Updates.psm1
    Gestion segura y transparente de actualizaciones para SysVanguard:
      - Deteccion real de edicion de Windows (Home vs. Pro / Enterprise / Education).
      - Historial real de parches via API nativa Microsoft.Update.Session (separando parches de calidad
        de Windows de las firmas diarias de Windows Defender para calcular DiasDesdeUltimoParche).
      - REGLA INNEGOCIABLE: Windows Defender SIEMPRE mantiene sus firmas al dia (canal directo MMPC
        garantizado incluso mientras Windows Update este en pausa temporal, mas boton de actualizacion inmediata).
      - Pausa temporal con fecha de vencimiento UTC (7, 14, 21 o 35 dias) y reanudacion automatica nativa.
      - Pausa parcial (solo parches de seguridad, aplazando versiones grandes) habilitada en Pro/Enterprise
        y explicada con transparencia cuando el equipo es Windows Home.
      - Subsistemas adicionales con snapshot reversible: Excluir drivers de Windows Update, Microsoft Store
        y Microsoft Office Click-to-Run.
#>

if (-not (Get-Command Get-SysVanguardDataDir -ErrorAction SilentlyContinue)) {
    $coreStorage = Join-Path (Split-Path -Parent $PSScriptRoot) "Core\Storage.psm1"
    if (Test-Path -LiteralPath $coreStorage) {
        Import-Module $coreStorage -Force -WarningAction SilentlyContinue
    }
}

function Get-UpdatesRegistryConfig {
    param([hashtable]$CustomConfig = $null)
    if ($null -ne $CustomConfig) { return $CustomConfig }

    $dir = if (Get-Command Get-SysVanguardDataDir -ErrorAction SilentlyContinue) {
        Get-SysVanguardDataDir
    } else {
        Join-Path $env:ProgramData "SondeoPC"
    }
    return @{
        UxSettingsPath    = 'HKLM:\SOFTWARE\Microsoft\WindowsUpdate\UX\Settings'
        WuPolicyPath      = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate'
        DefenderSigPath   = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows Defender\Signature Updates'
        StorePolicyPath   = 'HKLM:\SOFTWARE\Policies\Microsoft\WindowsStore'
        StoreWuPath       = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsStore\WindowsUpdate'
        OfficeC2RPath     = 'HKLM:\SOFTWARE\Microsoft\Office\ClickToRun\Configuration'
        NtCurrentVerPath  = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
        StateFilePath     = (Join-Path $dir 'updates_state.json')
        LegacyTweaksPath  = (Join-Path $dir 'tweaks_state.json')
        SkipDefenderSync  = $false
    }
}

function Get-UpdatesSavedState {
    param([string]$StateFilePath = "")
    if (-not $StateFilePath) {
        $StateFilePath = (Get-UpdatesRegistryConfig).StateFilePath
    }
    if (Test-Path -LiteralPath $StateFilePath) {
        try {
            $obj = Get-Content -LiteralPath $StateFilePath -Raw -Encoding UTF8 | ConvertFrom-Json
            if ($obj -and $obj.PSObject.Properties['Snapshots']) {
                return $obj
            }
        } catch {}
    }
    return [PSCustomObject]@{
        UltimaActualizacion = (Get-Date).ToString('s')
        Equipo              = $env:COMPUTERNAME
        Snapshots           = [PSCustomObject]@{}
    }
}

function Save-UpdatesSavedState {
    param(
        $StateObj,
        [string]$StateFilePath = ""
    )
    if (-not $StateFilePath) {
        $StateFilePath = (Get-UpdatesRegistryConfig).StateFilePath
    }
    $parent = Split-Path -Parent $StateFilePath
    if ($parent -and -not (Test-Path -LiteralPath $parent)) {
        New-Item -Path $parent -ItemType Directory -Force -ErrorAction SilentlyContinue | Out-Null
    }
    $StateObj.UltimaActualizacion = (Get-Date).ToString('s')
    $json = ($StateObj | ConvertTo-Json -Depth 8)
    [System.IO.File]::WriteAllText($StateFilePath, $json, (New-Object System.Text.UTF8Encoding($false)))
}

function Save-RegistryValueSnapshot {
    param(
        [string]$ControlId,
        [array]$Targets,
        [string]$StateFilePath
    )
    $state = Get-UpdatesSavedState -StateFilePath $StateFilePath
    # Si ya hay un snapshot activo guardado, no sobrescribirlo con valores ya modificados
    if ($state.Snapshots.PSObject.Properties[$ControlId] -and $state.Snapshots.$ControlId.Activo) {
        return
    }
    $entries = @()
    foreach ($t in $Targets) {
        $p = $t.Path
        $n = $t.Name
        $keyExisted  = Test-Path -LiteralPath $p -ErrorAction SilentlyContinue
        $propExisted = $false
        $prevVal     = $null
        if ($keyExisted) {
            try {
                $item = Get-ItemProperty -LiteralPath $p -Name $n -ErrorAction SilentlyContinue
                if ($null -ne $item -and $null -ne $item.PSObject.Properties[$n]) {
                    $propExisted = $true
                    $prevVal = $item.$n
                }
            } catch {}
        }
        $entries += [ordered]@{
            Path        = $p
            Name        = $n
            Type        = $t.Type
            KeyExisted  = [bool]$keyExisted
            PropExisted = [bool]$propExisted
            PreviousVal = $prevVal
        }
    }
    $snapRecord = [PSCustomObject]@{
        Activo  = $true
        Fecha   = (Get-Date).ToString('s')
        Entries = $entries
    }
    if ($state.Snapshots.PSObject.Properties[$ControlId]) {
        $state.Snapshots.$ControlId = $snapRecord
    } else {
        $state.Snapshots | Add-Member -NotePropertyName $ControlId -NotePropertyValue $snapRecord -Force
    }
    Save-UpdatesSavedState -StateObj $state -StateFilePath $StateFilePath
}

function Restore-RegistryValueSnapshot {
    param(
        [string]$ControlId,
        [array]$AllowedTargets,
        [string]$StateFilePath
    )
    $allowedMap = @{}
    foreach ($at in $AllowedTargets) {
        $allowedMap[("$($at.Path)|$($at.Name)").ToLowerInvariant()] = $at
    }

    $state = Get-UpdatesSavedState -StateFilePath $StateFilePath
    $hasSnap = ($state.Snapshots.PSObject.Properties[$ControlId] -and $state.Snapshots.$ControlId.Entries)
    if ($hasSnap) {
        foreach ($e in $state.Snapshots.$ControlId.Entries) {
            $k = ("$($e.Path)|$($e.Name)").ToLowerInvariant()
            if (-not $allowedMap.ContainsKey($k)) { continue }
            $spec = $allowedMap[$k]
            if ($e.PropExisted -and $null -ne $e.PreviousVal) {
                if (-not (Test-Path -LiteralPath $spec.Path -ErrorAction SilentlyContinue)) {
                    New-Item -Path $spec.Path -Force -ErrorAction SilentlyContinue | Out-Null
                }
                $valCast = if ($spec.Type -eq 'DWord') { [int]$e.PreviousVal } else { [string]$e.PreviousVal }
                Set-ItemProperty -LiteralPath $spec.Path -Name $spec.Name -Value $valCast -Type $spec.Type -Force -ErrorAction SilentlyContinue
            } else {
                if (Test-Path -LiteralPath $spec.Path -ErrorAction SilentlyContinue) {
                    Remove-ItemProperty -LiteralPath $spec.Path -Name $spec.Name -Force -ErrorAction SilentlyContinue
                }
            }
        }
        $state.Snapshots.$ControlId.Activo = $false
        Save-UpdatesSavedState -StateObj $state -StateFilePath $StateFilePath
    } else {
        foreach ($at in $AllowedTargets) {
            if ($null -ne $at.DefaultOnRemove) {
                if (Test-Path -LiteralPath $at.Path -ErrorAction SilentlyContinue) {
                    Set-ItemProperty -LiteralPath $at.Path -Name $at.Name -Value $at.DefaultOnRemove -Type $at.Type -Force -ErrorAction SilentlyContinue
                }
            } elseif (Test-Path -LiteralPath $at.Path -ErrorAction SilentlyContinue) {
                Remove-ItemProperty -LiteralPath $at.Path -Name $at.Name -Force -ErrorAction SilentlyContinue
            }
        }
    }
}

function Get-WindowsEditionCapabilities {
    param(
        [string]$EditionOverride = "",
        [hashtable]$CustomConfig = $null
    )
    $cfg = Get-UpdatesRegistryConfig -CustomConfig $CustomConfig
    $editionId   = $EditionOverride
    $productName = "Windows"
    $displayVer  = ""
    $buildNum    = 0

    try {
        if (Test-Path -LiteralPath $cfg.NtCurrentVerPath -ErrorAction SilentlyContinue) {
            $cv = Get-ItemProperty -LiteralPath $cfg.NtCurrentVerPath -ErrorAction SilentlyContinue
            if ($cv) {
                if (-not $editionId -and $cv.PSObject.Properties['EditionID']) { $editionId = [string]$cv.EditionID }
                if ($cv.PSObject.Properties['ProductName'] -and $cv.ProductName) { $productName = [string]$cv.ProductName }
                if ($cv.PSObject.Properties['DisplayVersion'] -and $cv.DisplayVersion) { $displayVer = [string]$cv.DisplayVersion }
                if ($cv.PSObject.Properties['CurrentBuild'] -and $cv.CurrentBuild) { [void][int]::TryParse([string]$cv.CurrentBuild, [ref]$buildNum) }
            }
        }
    } catch {}

    # En Windows 11 el registro ProductName suele seguir diciendo "Windows 10 ..."; corregir si Build >= 22000
    if ($buildNum -ge 22000 -and $productName -match 'Windows 10') {
        $productName = ($productName -replace 'Windows 10', 'Windows 11')
    }
    if (-not $editionId) { $editionId = 'Professional' }

    $isHome = ($editionId -match '^(?i)(Core|CoreSingleLanguage|CoreCountrySpecific|CoreN|CoreConnected|Starter)$')
    $supportsDefer = (-not $isHome)
    $friendlyEd = if ($isHome) { "Windows Home" } else { $productName }
    if ($displayVer) { $friendlyEd = "$productName ($displayVer)" }

    return [PSCustomObject]@{
        EditionID             = $editionId
        EditionFriendly       = $friendlyEd
        DisplayVersion        = $displayVer
        Build                 = $buildNum
        IsHome                = [bool]$isHome
        SupportsDeferPolicies = [bool]$supportsDefer
    }
}

function Get-WindowsUpdateHistorySummary {
    $lastQualityDate  = $null
    $lastQualityTitle = ""
    $sourceUsed       = "N/D"

    try {
        $session  = New-Object -ComObject 'Microsoft.Update.Session'
        $searcher = $session.CreateUpdateSearcher()
        $total    = $searcher.GetTotalHistoryCount()
        if ($total -gt 0) {
            $take = [math]::Min(100, [int]$total)
            $entries = $searcher.QueryHistory(0, $take)
            foreach ($ev in $entries) {
                if ($null -eq $ev) { continue }
                # Operation 1 = Installation; ResultCode 2 = Succeeded, 3 = SucceededWithErrors
                if ([int]$ev.Operation -ne 1 -or ([int]$ev.ResultCode -notin @(2, 3))) { continue }
                $title = [string]$ev.Title
                if (-not $title) { continue }
                # Excluir firmas diarias de Defender / Security Intelligence y drivers sueltos
                if ($title -match '(?i)(KB2267602|KB915597|KB890830|Security Intelligence|Inteligencia de seguridad|Definition Update|Actualizaci[oó]n de definiciones|Windows Defender Antivirus)') {
                    continue
                }
                if ($title -match '(?i)\s-\s(Display|Net|System|Media|Bluetooth|HIDClass|USB|Printer|Ports|MTD|SoftwareComponent)\s') {
                    continue
                }
                $evDate = [datetime]$ev.Date
                if ($evDate.Year -gt 2015) {
                    if ($null -eq $lastQualityDate -or $evDate -gt $lastQualityDate) {
                        $lastQualityDate  = $evDate
                        $lastQualityTitle = $title
                        $sourceUsed       = "Windows Update API"
                    }
                }
            }
        }
    } catch {}

    if ($null -eq $lastQualityDate) {
        try {
            $hf = Get-HotFix -ErrorAction SilentlyContinue | Where-Object { $_.InstalledOn } | Sort-Object InstalledOn -Descending | Select-Object -First 1
            if ($hf -and $hf.InstalledOn) {
                $lastQualityDate  = [datetime]$hf.InstalledOn
                $lastQualityTitle = "$($hf.Description) ($($hf.HotFixID))"
                $sourceUsed       = "HotFix CBS"
            }
        } catch {}
    }

    $daysSince = $null
    $healthState = 'warn'
    $resumenTexto = "Sin fecha verificable en el historial local"

    if ($null -ne $lastQualityDate) {
        $daysSince = [math]::Max(0, [int][math]::Floor(((Get-Date) - $lastQualityDate).TotalDays))
        $fechaStr  = $lastQualityDate.ToString('dd/MM/yyyy')
        $healthState = if ($daysSince -le 35) { 'ok' } elseif ($daysSince -le 60) { 'warn' } else { 'fail' }
        $resumenTexto = if ($daysSince -eq 0) {
            "Hoy ($fechaStr)"
        } elseif ($daysSince -eq 1) {
            "Hace 1 día ($fechaStr)"
        } else {
            "Hace $daysSince días ($fechaStr)"
        }
    }

    return [PSCustomObject]@{
        LastQualityDate   = $lastQualityDate
        LastQualityTitle  = $lastQualityTitle
        DaysSincePatch    = $daysSince
        HealthState       = $healthState
        SummaryText       = $resumenTexto
        Source            = $sourceUsed
    }
}

function Get-DefenderSignatureHealth {
    $mp = $null
    try { $mp = Get-MpComputerStatus -ErrorAction SilentlyContinue } catch {}

    if (-not $mp) {
        return [PSCustomObject]@{
            Available        = $false
            DefenderActive   = $false
            LastUpdated      = $null
            AgeDays          = $null
            SignatureVersion = ""
            State            = 'neutral'
            SummaryText      = 'No disponible (servicio no consultable)'
        }
    }

    $active = ([bool]$mp.AntivirusEnabled -and [bool]$mp.AMServiceEnabled)
    if (-not $active) {
        return [PSCustomObject]@{
            Available        = $true
            DefenderActive   = $false
            LastUpdated      = $mp.AntivirusSignatureLastUpdated
            AgeDays          = $null
            SignatureVersion = [string]$mp.AntivirusSignatureVersion
            State            = 'neutral'
            SummaryText      = 'Antivirus de terceros activo (Defender en modo pasivo)'
        }
    }

    $lastUpd = $null
    $ageDays = $null
    if ($mp.AntivirusSignatureLastUpdated) {
        try {
            $lastUpd = [datetime]$mp.AntivirusSignatureLastUpdated
            if ($lastUpd.Year -gt 2015) {
                $ageDays = [math]::Max(0, [int][math]::Floor(((Get-Date) - $lastUpd).TotalDays))
            }
        } catch {}
    }
    if ($null -eq $ageDays -and $null -ne $mp.AntivirusSignatureAge -and [int]$mp.AntivirusSignatureAge -lt 3650) {
        $ageDays = [int]$mp.AntivirusSignatureAge
    }

    $verStr = [string]$mp.AntivirusSignatureVersion
    $state = 'ok'
    $txt   = "Al día"
    if ($null -eq $ageDays) {
        $state = 'warn'
        $txt   = "Fecha de firmas desconocida"
    } elseif ($ageDays -le 3) {
        $state = 'ok'
        $when  = if ($ageDays -eq 0) { "hoy" } elseif ($ageDays -eq 1) { "hace 1 día" } else { "hace $ageDays días" }
        $txt   = "Al día ($when · v$verStr)"
    } elseif ($ageDays -le 7) {
        $state = 'warn'
        $txt   = "Revisar: firmas con $ageDays días sin actualizar"
    } else {
        $state = 'fail'
        $txt   = "Desactualizadas: $ageDays días sin actualizar firmas"
    }

    return [PSCustomObject]@{
        Available        = $true
        DefenderActive   = $true
        LastUpdated      = $lastUpd
        AgeDays          = $ageDays
        SignatureVersion = $verStr
        State            = $state
        SummaryText      = $txt
    }
}

function Enable-DefenderDirectChannel {
    param([hashtable]$CustomConfig = $null)
    $cfg = Get-UpdatesRegistryConfig -CustomConfig $CustomConfig
    $targets = @(
        @{ Path = $cfg.DefenderSigPath; Name = 'FallbackOrder'; Type = 'String'; DefaultOnRemove = $null }
    )
    Save-RegistryValueSnapshot -ControlId 'DefenderDirectMMPC' -Targets $targets -StateFilePath $cfg.StateFilePath
    if (-not (Test-Path -LiteralPath $cfg.DefenderSigPath -ErrorAction SilentlyContinue)) {
        New-Item -Path $cfg.DefenderSigPath -Force -ErrorAction SilentlyContinue | Out-Null
    }
    # MMPC primero garantiza que Defender descargue definiciones directo de Microsoft Security aunque Windows Update este pausado
    Set-ItemProperty -LiteralPath $cfg.DefenderSigPath -Name 'FallbackOrder' -Value 'MMPC|MicrosoftUpdateServer' -Type String -Force -ErrorAction SilentlyContinue

    if (-not $cfg.SkipDefenderSync) {
        $defHealth = Get-DefenderSignatureHealth
        if ($defHealth.DefenderActive -and ($null -eq $defHealth.AgeDays -or $defHealth.AgeDays -ge 1)) {
            [void](Update-DefenderSignaturesNow)
        }
    }
}

function Update-DefenderSignaturesNow {
    $defHealth = Get-DefenderSignatureHealth
    if ($defHealth.Available -and -not $defHealth.DefenderActive) {
        return [ordered]@{ Exito = $false; Mensaje = "Windows Defender está en modo pasivo porque hay otro antivirus principal activo." }
    }

    $mpCmdRun = "$env:ProgramFiles\Windows Defender\MpCmdRun.exe"
    if (-not (Test-Path -LiteralPath $mpCmdRun)) {
        $mpCmdRun = Get-ChildItem "$env:ProgramData\Microsoft\Windows Defender\Platform" -Filter MpCmdRun.exe -Recurse -ErrorAction SilentlyContinue |
            Sort-Object FullName -Descending | Select-Object -First 1 -ExpandProperty FullName
    }

    try {
        if ($mpCmdRun -and (Test-Path -LiteralPath $mpCmdRun)) {
            $p = Start-Process -FilePath $mpCmdRun -ArgumentList "-SignatureUpdate -MMPC" -WindowStyle Hidden -PassThru -ErrorAction Stop
            if (-not $p.WaitForExit(90000)) {
                try { Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue } catch {}
                return [ordered]@{ Exito = $false; Mensaje = "Tiempo de espera agotado al actualizar firmas de Defender." }
            }
            if ($p.ExitCode -ne 0) {
                $p2 = Start-Process -FilePath $mpCmdRun -ArgumentList "-SignatureUpdate" -WindowStyle Hidden -PassThru -ErrorAction Stop
                [void]$p2.WaitForExit(90000)
            }
        } else {
            Update-MpSignature -ErrorAction Stop
        }
        $after = Get-DefenderSignatureHealth
        return [ordered]@{ Exito = $true; Mensaje = "Firmas de Windows Defender actualizadas ($($after.SummaryText))." }
    } catch {
        return [ordered]@{ Exito = $false; Mensaje = "No se pudieron actualizar las firmas: $($_.Exception.Message)" }
    }
}

function Get-WindowsUpdatePauseState {
    param([hashtable]$CustomConfig = $null)
    $cfg = Get-UpdatesRegistryConfig -CustomConfig $CustomConfig
    $isPaused    = $false
    $isExpired   = $false
    $expiryLocal = $null
    $daysLeft    = 0

    if (Test-Path -LiteralPath $cfg.UxSettingsPath -ErrorAction SilentlyContinue) {
        try {
            $ux = Get-ItemProperty -LiteralPath $cfg.UxSettingsPath -ErrorAction SilentlyContinue
            $rawExp = $null
            foreach ($propName in @('PauseUpdatesExpiryTime', 'PauseQualityUpdatesEndTime', 'PauseFeatureUpdatesEndTime')) {
                if ($ux -and $ux.PSObject.Properties[$propName] -and $ux.$propName) {
                    $rawExp = [string]$ux.$propName
                    break
                }
            }
            if ($rawExp) {
                $parsedUtc = [datetime]::MinValue
                if ([datetime]::TryParse($rawExp, [System.Globalization.CultureInfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::AdjustToUniversal, [ref]$parsedUtc)) {
                    $nowUtc = [datetime]::UtcNow
                    $expiryLocal = $parsedUtc.ToLocalTime()
                    if ($parsedUtc -gt $nowUtc) {
                        $isPaused = $true
                        $daysLeft = [math]::Max(1, [int][math]::Ceiling(($parsedUtc - $nowUtc).TotalDays))
                    } else {
                        $isExpired = $true
                    }
                }
            }
        } catch {}
    }

    $summary = if ($isPaused) {
        "Pausadas hasta $($expiryLocal.ToString('dd/MM/yyyy HH:mm')) ($daysLeft día(s) restantes)"
    } elseif ($isExpired) {
        "Activas (la última pausa ya venció el $($expiryLocal.ToString('dd/MM/yyyy')))"
    } else {
        "Activas normalmente"
    }

    return [PSCustomObject]@{
        IsPaused    = $isPaused
        IsExpired   = $isExpired
        ExpiryLocal = $expiryLocal
        DaysLeft    = $daysLeft
        SummaryText = $summary
    }
}

function Set-WindowsUpdateTemporaryPause {
    param(
        [ValidateSet(7, 14, 21, 35)]
        [int]$Days = 14,
        [hashtable]$CustomConfig = $null
    )
    $cfg = Get-UpdatesRegistryConfig -CustomConfig $CustomConfig
    $keyNames = @(
        'PauseUpdatesStartTime', 'PauseUpdatesExpiryTime',
        'PauseFeatureUpdatesStartTime', 'PauseFeatureUpdatesEndTime',
        'PauseQualityUpdatesStartTime', 'PauseQualityUpdatesEndTime'
    )
    $targets = @($keyNames | ForEach-Object { @{ Path = $cfg.UxSettingsPath; Name = $_; Type = 'String'; DefaultOnRemove = $null } })
    Save-RegistryValueSnapshot -ControlId 'PauseTotal' -Targets $targets -StateFilePath $cfg.StateFilePath

    $startUtc = [datetime]::UtcNow
    $endUtc   = $startUtc.AddDays($Days)
    $startIso = $startUtc.ToString('yyyy-MM-ddTHH:mm:ssZ', [System.Globalization.CultureInfo]::InvariantCulture)
    $endIso   = $endUtc.ToString('yyyy-MM-ddTHH:mm:ssZ', [System.Globalization.CultureInfo]::InvariantCulture)

    if (-not (Test-Path -LiteralPath $cfg.UxSettingsPath -ErrorAction SilentlyContinue)) {
        New-Item -Path $cfg.UxSettingsPath -Force -ErrorAction Stop | Out-Null
    }
    Set-ItemProperty -LiteralPath $cfg.UxSettingsPath -Name 'PauseUpdatesStartTime'        -Value $startIso -Type String -Force
    Set-ItemProperty -LiteralPath $cfg.UxSettingsPath -Name 'PauseUpdatesExpiryTime'       -Value $endIso   -Type String -Force
    Set-ItemProperty -LiteralPath $cfg.UxSettingsPath -Name 'PauseFeatureUpdatesStartTime' -Value $startIso -Type String -Force
    Set-ItemProperty -LiteralPath $cfg.UxSettingsPath -Name 'PauseFeatureUpdatesEndTime'   -Value $endIso   -Type String -Force
    Set-ItemProperty -LiteralPath $cfg.UxSettingsPath -Name 'PauseQualityUpdatesStartTime' -Value $startIso -Type String -Force
    Set-ItemProperty -LiteralPath $cfg.UxSettingsPath -Name 'PauseQualityUpdatesEndTime'   -Value $endIso   -Type String -Force

    # Garantizar canal directo de firmas de Windows Defender durante la pausa
    Enable-DefenderDirectChannel -CustomConfig $cfg

    $endLocalStr = $endUtc.ToLocalTime().ToString('dd/MM/yyyy HH:mm')
    return [ordered]@{
        Exito       = $true
        ExpiryLocal = $endUtc.ToLocalTime()
        Mensaje     = "Actualizaciones de Windows pausadas hasta $endLocalStr ($Days días). Las firmas de Windows Defender siguen activas y al día."
    }
}

function Resume-WindowsUpdatePause {
    param([hashtable]$CustomConfig = $null)
    $cfg = Get-UpdatesRegistryConfig -CustomConfig $CustomConfig
    $keyNames = @(
        'PauseUpdatesStartTime', 'PauseUpdatesExpiryTime',
        'PauseFeatureUpdatesStartTime', 'PauseFeatureUpdatesEndTime',
        'PauseQualityUpdatesStartTime', 'PauseQualityUpdatesEndTime'
    )
    $targets = @($keyNames | ForEach-Object { @{ Path = $cfg.UxSettingsPath; Name = $_; Type = 'String'; DefaultOnRemove = $null } })
    # Al reanudar explicitamente siempre limpiamos las 6 marcas de pausa (aunque hubieran sido puestas desde Configuracion de Windows)
    foreach ($kn in $keyNames) {
        if (Test-Path -LiteralPath $cfg.UxSettingsPath -ErrorAction SilentlyContinue) {
            Remove-ItemProperty -LiteralPath $cfg.UxSettingsPath -Name $kn -Force -ErrorAction SilentlyContinue
        }
    }
    $state = Get-UpdatesSavedState -StateFilePath $cfg.StateFilePath
    if ($state.Snapshots.PSObject.Properties['PauseTotal']) {
        $state.Snapshots.PauseTotal.Activo = $false
        Save-UpdatesSavedState -StateObj $state -StateFilePath $cfg.StateFilePath
    }

    $defTargets = @(
        @{ Path = $cfg.DefenderSigPath; Name = 'FallbackOrder'; Type = 'String'; DefaultOnRemove = $null }
    )
    Restore-RegistryValueSnapshot -ControlId 'DefenderDirectMMPC' -AllowedTargets $defTargets -StateFilePath $cfg.StateFilePath

    return [ordered]@{
        Exito   = $true
        Mensaje = "Pausa eliminada. Windows Update volvió a su funcionamiento automático normal."
    }
}

function Set-WindowsUpdateFeatureDeferral {
    param(
        [ValidateSet(90, 180, 365)]
        [int]$Days = 180,
        [string]$EditionOverride = "",
        [hashtable]$CustomConfig = $null
    )
    $cfg = Get-UpdatesRegistryConfig -CustomConfig $CustomConfig
    $ed  = Get-WindowsEditionCapabilities -EditionOverride $EditionOverride -CustomConfig $cfg
    if (-not $ed.SupportsDeferPolicies) {
        return [ordered]@{
            Exito   = $false
            Mensaje = "Esta opción requiere Windows Pro, Enterprise o Education (detectado: $($ed.EditionFriendly)). En Windows Home utiliza la pausa temporal con fecha."
        }
    }

    $targets = @(
        @{ Path = $cfg.WuPolicyPath; Name = 'DeferFeatureUpdates';             Type = 'DWord'; DefaultOnRemove = $null },
        @{ Path = $cfg.WuPolicyPath; Name = 'DeferFeatureUpdatesPeriodInDays'; Type = 'DWord'; DefaultOnRemove = $null }
    )
    Save-RegistryValueSnapshot -ControlId 'DeferFeatureUpdates' -Targets $targets -StateFilePath $cfg.StateFilePath

    if (-not (Test-Path -LiteralPath $cfg.WuPolicyPath -ErrorAction SilentlyContinue)) {
        New-Item -Path $cfg.WuPolicyPath -Force -ErrorAction Stop | Out-Null
    }
    Set-ItemProperty -LiteralPath $cfg.WuPolicyPath -Name 'DeferFeatureUpdates'             -Value 1     -Type DWord -Force
    Set-ItemProperty -LiteralPath $cfg.WuPolicyPath -Name 'DeferFeatureUpdatesPeriodInDays' -Value $Days -Type DWord -Force

    return [ordered]@{
        Exito   = $true
        Mensaje = "Pausa parcial activada: se aplazan cambios grandes de versión por $Days días, manteniendo al día los parches mensuales de seguridad y Windows Defender."
    }
}

function Remove-WindowsUpdateFeatureDeferral {
    param([hashtable]$CustomConfig = $null)
    $cfg = Get-UpdatesRegistryConfig -CustomConfig $CustomConfig
    $targets = @(
        @{ Path = $cfg.WuPolicyPath; Name = 'DeferFeatureUpdates';             Type = 'DWord'; DefaultOnRemove = $null },
        @{ Path = $cfg.WuPolicyPath; Name = 'DeferFeatureUpdatesPeriodInDays'; Type = 'DWord'; DefaultOnRemove = $null }
    )
    Restore-RegistryValueSnapshot -ControlId 'DeferFeatureUpdates' -AllowedTargets $targets -StateFilePath $cfg.StateFilePath
    return [ordered]@{
        Exito   = $true
        Mensaje = "Aplazamiento de versiones mayores desactivado."
    }
}

function Set-UpdatesSubsystemToggle {
    param(
        [Parameter(Mandatory = $true)]
        [ValidateSet('ExcludeDrivers', 'PauseStore', 'PauseOffice')]
        [string]$Subsystem,
        [Parameter(Mandatory = $true)]
        [bool]$Enable,
        [hashtable]$CustomConfig = $null
    )
    $cfg = Get-UpdatesRegistryConfig -CustomConfig $CustomConfig

    switch ($Subsystem) {
        'ExcludeDrivers' {
            $targets = @(
                @{ Path = $cfg.WuPolicyPath;   Name = 'ExcludeWUDriversInQualityUpdate'; Type = 'DWord'; DefaultOnRemove = $null },
                @{ Path = $cfg.UxSettingsPath; Name = 'ExcludeWUDriversInQualityUpdate'; Type = 'DWord'; DefaultOnRemove = $null }
            )
            if ($Enable) {
                Save-RegistryValueSnapshot -ControlId 'ExcludeDrivers' -Targets $targets -StateFilePath $cfg.StateFilePath
                foreach ($p in @($cfg.WuPolicyPath, $cfg.UxSettingsPath)) {
                    if (-not (Test-Path -LiteralPath $p -ErrorAction SilentlyContinue)) {
                        New-Item -Path $p -Force -ErrorAction SilentlyContinue | Out-Null
                    }
                    Set-ItemProperty -LiteralPath $p -Name 'ExcludeWUDriversInQualityUpdate' -Value 1 -Type DWord -Force
                }
                return [ordered]@{ Exito = $true; Mensaje = "Exclusión de drivers activada en Windows Update." }
            } else {
                Restore-RegistryValueSnapshot -ControlId 'ExcludeDrivers' -AllowedTargets $targets -StateFilePath $cfg.StateFilePath
                foreach ($p in @($cfg.WuPolicyPath, $cfg.UxSettingsPath)) {
                    if (Test-Path -LiteralPath $p -ErrorAction SilentlyContinue) {
                        Remove-ItemProperty -LiteralPath $p -Name 'ExcludeWUDriversInQualityUpdate' -Force -ErrorAction SilentlyContinue
                    }
                }
                # Limpiar estado legado en tweaks_state.json si venia de versiones anteriores
                if ($cfg.LegacyTweaksPath -and (Test-Path -LiteralPath $cfg.LegacyTweaksPath -ErrorAction SilentlyContinue)) {
                    try {
                        $twRaw = Get-Content -LiteralPath $cfg.LegacyTweaksPath -Raw -Encoding UTF8 | ConvertFrom-Json
                        if ($twRaw -and $twRaw.PSObject.Properties['Tweaks'] -and $twRaw.Tweaks.PSObject.Properties['SVTweaksExcludeWUDrivers']) {
                            $twRaw.Tweaks.SVTweaksExcludeWUDrivers.Activo = $false
                            [System.IO.File]::WriteAllText($cfg.LegacyTweaksPath, ($twRaw | ConvertTo-Json -Depth 8), (New-Object System.Text.UTF8Encoding($false)))
                        }
                    } catch {}
                }
                return [ordered]@{ Exito = $true; Mensaje = "Actualización automática de drivers restaurada a su comportamiento normal." }
            }
        }
        'PauseStore' {
            $targets = @(
                @{ Path = $cfg.StorePolicyPath; Name = 'AutoDownload'; Type = 'DWord'; DefaultOnRemove = $null }
            )
            if ($cfg.ContainsKey('StoreWuPath') -and $cfg.StoreWuPath) {
                $targets += @{ Path = $cfg.StoreWuPath; Name = 'AutoDownload'; Type = 'DWord'; DefaultOnRemove = $null }
            }
            $touchTasks = (-not $cfg.ContainsKey('SkipDefenderSync') -or -not $cfg.SkipDefenderSync)
            $storeTasks = @('ScanForUpdates', 'ScanForUpdatesAsUser')
            if ($Enable) {
                Save-RegistryValueSnapshot -ControlId 'PauseStore' -Targets $targets -StateFilePath $cfg.StateFilePath
                foreach ($t in $targets) {
                    if (-not (Test-Path -LiteralPath $t.Path -ErrorAction SilentlyContinue)) {
                        New-Item -Path $t.Path -Force -ErrorAction SilentlyContinue | Out-Null
                    }
                    Set-ItemProperty -LiteralPath $t.Path -Name 'AutoDownload' -Value 2 -Type DWord -Force -ErrorAction SilentlyContinue
                }
                if ($touchTasks) {
                    # En Windows 11 Home la GPO de WindowsStore suele ser ignorada; pausar tambien las tareas InstallService\ScanForUpdates*
                    foreach ($tn in $storeTasks) {
                        Get-ScheduledTask -TaskPath '\Microsoft\Windows\InstallService\' -TaskName $tn -ErrorAction SilentlyContinue |
                            Disable-ScheduledTask -ErrorAction SilentlyContinue | Out-Null
                    }
                }
                return [ordered]@{ Exito = $true; Mensaje = "Descargas automáticas de Microsoft Store pausadas (GPO + tareas de escaneo en segundo plano; puedes seguir actualizando manualmente)." }
            } else {
                Restore-RegistryValueSnapshot -ControlId 'PauseStore' -AllowedTargets $targets -StateFilePath $cfg.StateFilePath
                if ($touchTasks) {
                    foreach ($tn in $storeTasks) {
                        Get-ScheduledTask -TaskPath '\Microsoft\Windows\InstallService\' -TaskName $tn -ErrorAction SilentlyContinue |
                            Enable-ScheduledTask -ErrorAction SilentlyContinue | Out-Null
                    }
                }
                return [ordered]@{ Exito = $true; Mensaje = "Actualizaciones automáticas de Microsoft Store restauradas (política y tareas programadas)." }
            }
        }
        'PauseOffice' {
            if (-not (Test-Path -LiteralPath $cfg.OfficeC2RPath -ErrorAction SilentlyContinue)) {
                return [ordered]@{ Exito = $false; Mensaje = "Microsoft Office (Click-to-Run) no está instalado en este equipo." }
            }
            $targets = @(
                @{ Path = $cfg.OfficeC2RPath; Name = 'UpdatesEnabled'; Type = 'String'; DefaultOnRemove = 'True' }
            )
            if ($Enable) {
                Save-RegistryValueSnapshot -ControlId 'PauseOffice' -Targets $targets -StateFilePath $cfg.StateFilePath
                Set-ItemProperty -LiteralPath $cfg.OfficeC2RPath -Name 'UpdatesEnabled' -Value 'False' -Type String -Force
                return [ordered]@{ Exito = $true; Mensaje = "Actualizaciones automáticas de Microsoft Office pausadas." }
            } else {
                Restore-RegistryValueSnapshot -ControlId 'PauseOffice' -AllowedTargets $targets -StateFilePath $cfg.StateFilePath
                return [ordered]@{ Exito = $true; Mensaje = "Actualizaciones automáticas de Microsoft Office reactivadas." }
            }
        }
    }
}

function Get-UpdatesOverview {
    param(
        [string]$EditionOverride = "",
        [hashtable]$CustomConfig = $null,
        [switch]$SkipHistoryQuery
    )
    $cfg     = Get-UpdatesRegistryConfig -CustomConfig $CustomConfig
    $edition = Get-WindowsEditionCapabilities -EditionOverride $EditionOverride -CustomConfig $cfg
    $pause   = Get-WindowsUpdatePauseState -CustomConfig $cfg
    $history = if ($SkipHistoryQuery) {
        [PSCustomObject]@{ LastQualityDate = $null; LastQualityTitle = ''; DaysSincePatch = $null; HealthState = 'ok'; SummaryText = 'Omitido en prueba'; Source = 'Test' }
    } else {
        Get-WindowsUpdateHistorySummary
    }
    $defSig  = if ($SkipHistoryQuery) {
        [PSCustomObject]@{ Available = $true; DefenderActive = $true; LastUpdated = (Get-Date); AgeDays = 0; SignatureVersion = 'Test'; State = 'ok'; SummaryText = 'Al día' }
    } else {
        Get-DefenderSignatureHealth
    }

    # Estado de DeferFeatureUpdates
    $deferActive = $false
    $deferDays   = 0
    if (Test-Path -LiteralPath $cfg.WuPolicyPath -ErrorAction SilentlyContinue) {
        try {
            $wup = Get-ItemProperty -LiteralPath $cfg.WuPolicyPath -ErrorAction SilentlyContinue
            if ($wup -and $wup.PSObject.Properties['DeferFeatureUpdates'] -and [int]$wup.DeferFeatureUpdates -eq 1) {
                $deferDays = if ($wup.PSObject.Properties['DeferFeatureUpdatesPeriodInDays']) { [int]$wup.DeferFeatureUpdatesPeriodInDays } else { 0 }
                if ($deferDays -gt 0) { $deferActive = $true }
            }
        } catch {}
    }

    # Estado de ExcludeDrivers
    $driversExcluded = $false
    foreach ($p in @($cfg.WuPolicyPath, $cfg.UxSettingsPath)) {
        if (Test-Path -LiteralPath $p -ErrorAction SilentlyContinue) {
            try {
                $pr = Get-ItemProperty -LiteralPath $p -Name 'ExcludeWUDriversInQualityUpdate' -ErrorAction SilentlyContinue
                if ($pr -and $pr.PSObject.Properties['ExcludeWUDriversInQualityUpdate'] -and [int]$pr.ExcludeWUDriversInQualityUpdate -eq 1) {
                    $driversExcluded = $true
                    break
                }
            } catch {}
        }
    }

    # Estado de Store AutoDownload
    $storePaused = $false
    if (Test-Path -LiteralPath $cfg.StorePolicyPath -ErrorAction SilentlyContinue) {
        try {
            $sp = Get-ItemProperty -LiteralPath $cfg.StorePolicyPath -Name 'AutoDownload' -ErrorAction SilentlyContinue
            if ($sp -and $sp.PSObject.Properties['AutoDownload'] -and [int]$sp.AutoDownload -eq 2) {
                $storePaused = $true
            }
        } catch {}
    }

    # Estado de Office C2R
    $officeInstalled = Test-Path -LiteralPath $cfg.OfficeC2RPath -ErrorAction SilentlyContinue
    $officePaused    = $false
    if ($officeInstalled) {
        try {
            $op = Get-ItemProperty -LiteralPath $cfg.OfficeC2RPath -Name 'UpdatesEnabled' -ErrorAction SilentlyContinue
            if ($op -and $op.PSObject.Properties['UpdatesEnabled'] -and ([string]$op.UpdatesEnabled -match '^(?i)false$')) {
                $officePaused = $true
            }
        } catch {}
    }

    $controls = @(
        [PSCustomObject]@{
            Id                 = 'PauseTotal'
            Titulo             = 'Pausa temporal de Windows Update con vencimiento automático'
            QueHace            = 'Detiene temporalmente las actualizaciones del sistema durante 7, 14, 21 o 35 días usando el mismo mecanismo seguro de Configuración de Windows. Las firmas de Windows Defender siguen actualizándose al día.'
            Riesgo             = 'Bajo porque nunca es indefinida: al llegar la fecha elegida, Windows vuelve a actualizar solo aunque ya hayas desinstalado SysVanguard.'
            ComoSeRevierte     = 'Automáticamente al cumplirse la fecha límite, o en cualquier momento pulsando "Reanudar actualizaciones ahora".'
            SoportadoEnEdicion = $true
            MotivoNoSoportado  = ''
            Activo             = $pause.IsPaused
            EstadoTexto        = $pause.SummaryText
            DiasConfigurados   = $pause.DaysLeft
        }
        [PSCustomObject]@{
            Id                 = 'DeferFeatureUpdates'
            Titulo             = 'Pausa parcial: recibir parches de seguridad y aplazar saltos grandes de versión'
            QueHace            = 'Permite que entren normalmente los parches mensuales de seguridad y Windows Defender, pero pospone cambios grandes de versión anual (como saltar de 23H2 a 24H2) por 90, 180 o 365 días.'
            Riesgo             = 'Ninguno para la seguridad diaria; puede mostrar en Windows Update el aviso informativo "Algunas opciones las administra tu organización".'
            ComoSeRevierte     = 'Con el botón "Quitar aplazamiento": elimina la política y permite recibir nuevas versiones anuales de inmediato.'
            SoportadoEnEdicion = $edition.SupportsDeferPolicies
            MotivoNoSoportado  = if (-not $edition.SupportsDeferPolicies) { "Disponible solo en Windows Pro/Enterprise; en Windows Home Microsoft ignora esta política (usa la pausa temporal con fecha arriba)." } else { "" }
            Activo             = ($edition.SupportsDeferPolicies -and $deferActive)
            EstadoTexto        = if (-not $edition.SupportsDeferPolicies) { "No disponible en Windows Home" } elseif ($deferActive) { "Activo (aplazando versiones grandes por $deferDays días)" } else { "Inactivo" }
            DiasConfigurados   = $deferDays
        }
        [PSCustomObject]@{
            Id                 = 'ExcludeDrivers'
            Titulo             = 'Evitar que Windows Update cambie drivers automáticamente'
            QueHace            = 'Impide que Windows Update reemplace por su cuenta los controladores de tarjeta gráfica (NVIDIA/AMD/Intel), sonido o red cuando instala actualizaciones.'
            Riesgo             = 'Bajo y muy útil si Windows suele pisar tu driver de video; recuerda actualizar tus controladores importantes manualmente desde el fabricante.'
            ComoSeRevierte     = 'Desactivando la opción: restaura la descarga automática de controladores desde Windows Update.'
            SoportadoEnEdicion = $true
            MotivoNoSoportado  = ''
            Activo             = $driversExcluded
            EstadoTexto        = if ($driversExcluded) { "Activo (drivers excluidos de Windows Update)" } else { "Inactivo (Windows instala drivers)" }
            DiasConfigurados   = 0
        }
        [PSCustomObject]@{
            Id                 = 'PauseStore'
            Titulo             = 'Pausar actualización automática de apps de Microsoft Store'
            QueHace            = 'Evita que la Tienda de Windows descargue actualizaciones de aplicaciones en segundo plano sin avisar.'
            Riesgo             = 'Bajo. Puedes seguir abriendo Microsoft Store y pulsar "Obtener actualizaciones" manualmente cuando quieras.'
            ComoSeRevierte     = 'Desactivando la opción: elimina la política AutoDownload y reactiva las descargas automáticas de la Tienda.'
            SoportadoEnEdicion = $true
            MotivoNoSoportado  = ''
            Activo             = $storePaused
            EstadoTexto        = if ($storePaused) { "Activo (solo actualización manual en Store)" } else { "Inactivo (descarga automática)" }
            DiasConfigurados   = 0
        }
        [PSCustomObject]@{
            Id                 = 'PauseOffice'
            Titulo             = 'Pausar actualizaciones automáticas de Microsoft Office'
            QueHace            = 'Desactiva las actualizaciones silenciosas en segundo plano de Word, Excel y resto de Office Click-to-Run.'
            Riesgo             = 'Conviene reactivarlo periódicamente o actualizar desde Archivo -> Cuenta -> Opciones de actualización en Office para recibir correcciones.'
            ComoSeRevierte     = 'Desactivando la opción: restaura el valor original respaldado de UpdatesEnabled en Office.'
            SoportadoEnEdicion = $officeInstalled
            MotivoNoSoportado  = if (-not $officeInstalled) { "Microsoft Office (Click-to-Run) no está instalado en este equipo." } else { "" }
            Activo             = ($officeInstalled -and $officePaused)
            EstadoTexto        = if (-not $officeInstalled) { "No instalado" } elseif ($officePaused) { "Activo (actualizaciones de Office pausadas)" } else { "Inactivo (Office actualiza automático)" }
            DiasConfigurados   = 0
        }
    )

    return [PSCustomObject]@{
        Edition         = $edition
        PauseState      = $pause
        History         = $history
        Defender        = $defSig
        DeferActive     = ($edition.SupportsDeferPolicies -and $deferActive)
        DeferDays       = $deferDays
        DriversExcluded = $driversExcluded
        StorePaused     = $storePaused
        OfficeInstalled = $officeInstalled
        OfficePaused    = $officePaused
        Controls        = $controls
    }
}

Export-ModuleMember -Function Get-WindowsEditionCapabilities, Get-WindowsUpdateHistorySummary, Get-DefenderSignatureHealth, Enable-DefenderDirectChannel, Update-DefenderSignaturesNow, Get-WindowsUpdatePauseState, Set-WindowsUpdateTemporaryPause, Resume-WindowsUpdatePause, Set-WindowsUpdateFeatureDeferral, Remove-WindowsUpdateFeatureDeferral, Set-UpdatesSubsystemToggle, Get-UpdatesOverview
