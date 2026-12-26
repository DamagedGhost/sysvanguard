<#
    Suggestions.psm1
    Motor declarativo de sugerencias y hallazgos accionables (Condicion -> Texto -> Accion)
    compartido entre la pestaña Panel de la GUI y el bloque de hallazgos del Informe HTML.
    Clasifica cada hallazgo con semaforo ('fail' = rojo, 'warn' = amarillo, 'ok' = verde)
    y ordena por severidad (rojo -> amarillo -> verde).
#>

function New-SuggestionContext {
    param(
        [hashtable]$OverrideContext = $null
    )
    if ($null -ne $OverrideContext) { return $OverrideContext }

    $hasBaseline = $false
    $runsCount   = 0
    try {
        if (Get-Command Get-HistoryEntries -ErrorAction SilentlyContinue) {
            $histPath = Get-DefaultHistoryPath
            $hist = @(Get-HistoryEntries $histPath)
            $runsCount = $hist.Count
            $hasBaseline = (@($hist | Where-Object { $_.PSObject.Properties['Etiqueta'] -and $_.Etiqueta -like 'Entrada*' }).Count -gt 0)
        }
    } catch {}

    $rebootPending = $false
    $rebootDetail  = "No"
    try {
        if (Get-Command Test-SystemRebootPending -ErrorAction SilentlyContinue) {
            $rb = Test-SystemRebootPending
            $rebootPending = [bool]$rb.Pendiente
            $rebootDetail  = [string]$rb.Detalle
        }
    } catch {}

    $vssNeedsAttention = $false
    $vssDetail         = ""
    try {
        if (Get-Command Get-SystemRestoreHealth -ErrorAction SilentlyContinue) {
            $sr = Get-SystemRestoreHealth
            $vssNeedsAttention = [bool]$sr.NeedsAttention
            $vssDetail         = [string]$sr.Detalle
        }
    } catch {}

    $updOverview = $null
    try {
        if (Get-Command Get-UpdatesOverview -ErrorAction SilentlyContinue) {
            $updOverview = Get-UpdatesOverview
        }
    } catch {}

    $sysDiskFreePct = $null
    $sysDiskFreeGB  = $null
    try {
        $sysDrv = if ($env:SystemDrive) { $env:SystemDrive.TrimEnd('\') } else { 'C:' }
        $ld = Get-CimInstance -ClassName Win32_LogicalDisk -Filter "DeviceID='$sysDrv'" -ErrorAction SilentlyContinue
        if ($ld -and $ld.Size -gt 0) {
            $sysDiskFreeGB  = [math]::Round($ld.FreeSpace / 1GB, 1)
            $sysDiskFreePct = [math]::Round(($ld.FreeSpace / $ld.Size) * 100.0, 1)
        }
    } catch {}

    $bitlockerActive = $false
    try {
        $shell = New-Object -ComObject Shell.Application
        $driveItem = $shell.NameSpace(17).ParseName("$env:SystemDrive\")
        if ($driveItem -and $driveItem.ExtendedProperty("System.Volume.BitLockerProtection") -eq 1) {
            $bitlockerActive = $true
        }
    } catch {}

    return @{
        HasBaseline            = $hasBaseline
        RunsCount              = $runsCount
        RebootPending          = $rebootPending
        RebootDetail           = $rebootDetail
        VssNeedsAttention      = $vssNeedsAttention
        VssDetail              = $vssDetail
        DefenderActive         = if ($updOverview -and $updOverview.Defender) { [bool]$updOverview.Defender.DefenderActive } else { $false }
        DefenderAgeDays        = if ($updOverview -and $updOverview.Defender) { $updOverview.Defender.AgeDays } else { 0 }
        DefenderSummary        = if ($updOverview -and $updOverview.Defender) { [string]$updOverview.Defender.SummaryText } else { "" }
        UpdatesPaused          = if ($updOverview -and $updOverview.PauseState) { [bool]$updOverview.PauseState.IsPaused } else { $false }
        UpdatesPauseSummary    = if ($updOverview -and $updOverview.PauseState) { [string]$updOverview.PauseState.SummaryText } else { "" }
        DaysSincePatch         = if ($updOverview -and $updOverview.History) { $updOverview.History.DaysSincePatch } else { $null }
        PatchSummary           = if ($updOverview -and $updOverview.History) { [string]$updOverview.History.SummaryText } else { "" }
        SysDiskFreePct         = $sysDiskFreePct
        SysDiskFreeGB          = $sysDiskFreeGB
        BitLockerActive        = $bitlockerActive
    }
}

function Get-ActionableSuggestions {
    param(
        [hashtable]$Context = $null,
        [switch]$ForHtmlReport
    )

    $ctx = New-SuggestionContext -OverrideContext $Context

    # Tabla declarativa de reglas: Condicion -> Severidad -> Texto -> Accion
    $ruleDefinitions = @(
        @{
            Id          = 'DefenderSignaturesStale'
            Modulo      = 'DEFENDER'
            Evaluate    = { param($c) ($c.DefenderActive -and $null -ne $c.DefenderAgeDays -and [int]$c.DefenderAgeDays -gt 3) }
            GetSeverity = { param($c) if ([int]$c.DefenderAgeDays -gt 7) { 'fail' } else { 'warn' } }
            GetTitle    = { param($c) "Firmas de Windows Defender desactualizadas ($($c.DefenderAgeDays) días)" }
            GetDetail   = { param($c) "Las definiciones contra virus deben mantenerse siempre al día, incluso si Windows Update está pausado." }
            ButtonText  = 'Actualizar firmas ahora'
            ActionId    = 'UpdateDefenderSignatures'
            TargetTab   = 'Actualizaciones'
            HtmlAdvice  = 'Actualizar definiciones de Windows Defender inmediatamente desde la pestaña Actualizaciones o Seguridad de Windows.'
        }
        @{
            Id          = 'DiskSpaceCritical'
            Modulo      = 'ESPACIO EN DISCO'
            Evaluate    = { param($c) ($null -ne $c.SysDiskFreePct -and [double]$c.SysDiskFreePct -lt 10.0) }
            GetSeverity = { param($c) if ([double]$c.SysDiskFreePct -lt 5.0) { 'fail' } else { 'warn' } }
            GetTitle    = { param($c) "Poco espacio libre en la unidad principal ($($c.SysDiskFreeGB) GB · $($c.SysDiskFreePct)%)" }
            GetDetail   = { param($c) "Con menos del 10% libre Windows se ralentiza y pueden fallar actualizaciones o puntos de restauración." }
            ButtonText  = 'Abrir WinUtil (Limpieza)'
            ActionId    = 'OpenWinUtilForense'
            TargetTab   = 'Software'
            HtmlAdvice  = 'Liberar espacio con WizTree, BCUninstaller o la limpieza de archivos temporales en Tweaks.'
        }
        @{
            Id          = 'UpdatesLongUnpatched'
            Modulo      = 'ACTUALIZACIONES'
            Evaluate    = { param($c) ($null -ne $c.DaysSincePatch -and [int]$c.DaysSincePatch -gt 40) }
            GetSeverity = { param($c) if ([int]$c.DaysSincePatch -gt 75) { 'fail' } else { 'warn' } }
            GetTitle    = { param($c) "El sistema lleva $($c.DaysSincePatch) días sin recibir parches de seguridad de Windows" }
            GetDetail   = { param($c) "Revisa si las actualizaciones están bloqueadas o pendientes de instalar." }
            ButtonText  = 'Revisar Actualizaciones'
            ActionId    = 'JumpTab'
            TargetTab   = 'Actualizaciones'
            HtmlAdvice  = 'Revisar Windows Update e instalar los parches acumulativos de seguridad pendientes.'
        }
        @{
            Id          = 'UpdatesCurrentlyPaused'
            Modulo      = 'PAUSA DE UPDATES'
            Evaluate    = { param($c) ([bool]$c.UpdatesPaused) }
            GetSeverity = { param($c) 'warn' }
            GetTitle    = { param($c) "Windows Update en pausa temporal: $($c.UpdatesPauseSummary)" }
            GetDetail   = { param($c) "Se reanudará automáticamente al llegar la fecha; Windows Defender mantiene sus firmas activas." }
            ButtonText  = 'Gestionar pausa'
            ActionId    = 'JumpTab'
            TargetTab   = 'Actualizaciones'
            HtmlAdvice  = 'Pausa temporal programada; Windows reanudará las actualizaciones automáticamente en la fecha indicada.'
        }
        @{
            Id          = 'BaselineMissing'
            Modulo      = 'LÍNEA BASE'
            Evaluate    = { param($c) (-not $ForHtmlReport -and -not [bool]$c.HasBaseline) }
            GetSeverity = { param($c) 'warn' }
            GetTitle    = { param($c) "Aún no has medido la línea base (Entrada) de este equipo" }
            GetDetail   = { param($c) "Medir el estado inicial antes de aplicar cambios permite comparar con cifras exactas el Antes vs. Ahora." }
            ButtonText  = 'Medir Entrada ahora'
            ActionId    = 'MeasureBaselineNow'
            TargetTab   = 'Sondeo'
            HtmlAdvice  = 'Ejecutar el perfil Recepción (Entrada) antes de realizar mantenimiento.'
        }
        @{
            Id          = 'RebootPending'
            Modulo      = 'REINICIO'
            Evaluate    = { param($c) ([bool]$c.RebootPending) }
            GetSeverity = { param($c) 'warn' }
            GetTitle    = { param($c) "Windows tiene un reinicio pendiente ($($c.RebootDetail))" }
            GetDetail   = { param($c) "Conviene reiniciar para terminar de aplicar cambios pendientes antes de medir rendimiento." }
            ButtonText  = 'Reiniciar Windows'
            ActionId    = 'PromptSystemReboot'
            TargetTab   = ''
            HtmlAdvice  = 'Reiniciar el equipo para completar operaciones pendientes del sistema o Windows Update.'
        }
        @{
            Id          = 'ShadowStorageLow'
            Modulo      = 'RESTAURACIÓN'
            Evaluate    = { param($c) ([bool]$c.VssNeedsAttention) }
            GetSeverity = { param($c) 'warn' }
            GetTitle    = { param($c) "$($c.VssDetail)" }
            GetDetail   = { param($c) "Sin espacio suficiente asignado, Windows puede fallar al crear puntos de restauración o borrar los anteriores." }
            ButtonText  = 'Configurar límite 10%'
            ActionId    = 'RepairShadowStorage'
            TargetTab   = ''
            HtmlAdvice  = 'Activar Protección del Sistema en la unidad principal con una reserva recomendada del 10%.'
        }
        @{
            Id          = 'BitLockerActiveNotice'
            Modulo      = 'BITLOCKER'
            Evaluate    = { param($c) ([bool]$c.BitLockerActive) }
            GetSeverity = { param($c) 'warn' }
            GetTitle    = { param($c) "Cifrado BitLocker activo en el disco del sistema" }
            GetDetail   = { param($c) "Asegúrate de que el propietario tenga respaldada su clave de recuperación de 48 dígitos antes de actualizar BIOS o drivers críticos." }
            ButtonText  = 'Ver Tweaks seguros'
            ActionId    = 'JumpTab'
            TargetTab   = 'Tweaks'
            HtmlAdvice  = 'Verificar respaldo de clave de recuperación de BitLocker (cuenta Microsoft o copia impresa) antes de cambios de firmware/BIOS.'
        }
    )

    $triggered = @()
    foreach ($rule in $ruleDefinitions) {
        $applies = $false
        try { $applies = [bool](& $rule.Evaluate $ctx) } catch { $applies = $false }
        if ($applies) {
            $sev = [string](& $rule.GetSeverity $ctx)
            $triggered += [PSCustomObject]@{
                Id         = $rule.Id
                Modulo     = $rule.Modulo
                Severidad  = $sev
                Titulo     = [string](& $rule.GetTitle $ctx)
                Detalle    = [string](& $rule.GetDetail $ctx)
                TextoBoton = $rule.ButtonText
                ActionId   = $rule.ActionId
                TargetTab  = $rule.TargetTab
                HtmlAdvice = $rule.HtmlAdvice
            }
        }
    }

    $ordered = @(
        @($triggered | Where-Object { $_.Severidad -eq 'fail' })
        @($triggered | Where-Object { $_.Severidad -eq 'warn' })
        @($triggered | Where-Object { $_.Severidad -eq 'ok' })
    )

    if ($ordered.Count -eq 0 -and -not $ForHtmlReport) {
        $ordered = @(
            [PSCustomObject]@{
                Id         = 'AllHealthy'
                Modulo     = 'ESTADO ÓPTIMO'
                Severidad  = 'ok'
                Titulo     = 'Sin acciones urgentes pendientes en este equipo'
                Detalle    = 'Línea base registrada, Windows Defender al día, espacio en disco saludable y sin reinicios pendientes.'
                TextoBoton = 'Ir a Diagnóstico'
                ActionId   = 'JumpTab'
                TargetTab  = 'Sondeo'
                HtmlAdvice = ''
            }
        )
    }

    return $ordered
}

Export-ModuleMember -Function New-SuggestionContext, Get-ActionableSuggestions
