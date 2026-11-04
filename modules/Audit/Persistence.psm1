<#
    Persistence.psm1
    Items de arranque (Win32_StartupCommand) + tareas programadas de terceros,
    con verificacion de firma digital Authenticode, soporte para comandos sin extension
    (ej. 'cmd', 'powershell'), resolucion de COM Handlers (CLSID -> DLL/EXE),
    deteccion de scripts (.ps1, .vbs, .bat, .cmd, .js, .hta, .dll) y alerta por rutas temporales.
#>

function Resolve-ComClassId {
    param([string]$ClassId)
    if (-not $ClassId) { return $null }
    $regPaths = @(
        "HKLM:\SOFTWARE\Classes\CLSID\$ClassId\InprocServer32",
        "HKLM:\SOFTWARE\Classes\CLSID\$ClassId\LocalServer32",
        "HKCU:\SOFTWARE\Classes\CLSID\$ClassId\InprocServer32",
        "HKCU:\SOFTWARE\Classes\CLSID\$ClassId\LocalServer32"
    )
    foreach ($rp in $regPaths) {
        if (Test-Path -LiteralPath $rp -ErrorAction SilentlyContinue) {
            try {
                $val = (Get-ItemProperty -LiteralPath $rp -ErrorAction Stop).'(default)'
                if ($val) {
                    $exp = [Environment]::ExpandEnvironmentVariables($val).Trim('"')
                    if ($exp -match '^([a-zA-Z]:\\[^"]+\.(?:dll|exe))') { return $matches[1] }
                    return $exp
                }
            } catch {}
        }
    }
    return $null
}

function Resolve-PersistenceTarget {
    param(
        [string]$RawCommand,
        [string]$RawArguments = "",
        [string]$WorkingDirectory = "",
        [string]$ComClassId = ""
    )

    # Caso especial: Tarea programada basada en COM Handler (MSFT_TaskComHandlerAction)
    if (-not $RawCommand -and $ComClassId) {
        $comTarget = Resolve-ComClassId -ClassId $ComClassId
        $sigStatus = "COM Handler ($ComClassId)"
        $esSospechoso = $false
        if ($comTarget -and (Test-Path -LiteralPath $comTarget -ErrorAction SilentlyContinue)) {
            try { $sigStatus = [string](Get-AuthenticodeSignature -FilePath $comTarget).Status }
            catch { $sigStatus = "Error" }
            $esSospechoso = ($sigStatus -ne 'Valid')
        }
        return [ordered]@{
            Ruta         = if ($comTarget) { "COM $ComClassId -> $comTarget" } else { "COM Handler $ComClassId" }
            Firma        = $sigStatus
            Sospechoso   = $esSospechoso
            MotivoAlerta = if ($esSospechoso) { "COM DLL sin firma ($sigStatus)" } else { "OK (COM Handler)" }
        }
    }

    $fullLine = "$RawCommand $RawArguments".Trim()
    $expanded = [Environment]::ExpandEnvironmentVariables($fullLine)

    # 1. Extraer ejecutable o script principal al inicio del comando
    $targetPath = $null
    if ($expanded -match '^"([^"]+\.(?:exe|bat|cmd|vbs|vbe|ps1|js|jse|wsf|hta|msc))"') {
        $targetPath = $matches[1].Trim()
    } elseif ($expanded -match '^(.*?\.(?:exe|bat|cmd|vbs|vbe|ps1|js|jse|wsf|hta|msc))\b') {
        $targetPath = $matches[1].Trim()
    } elseif ($RawCommand) {
        # Soportar ejecutables invocados sin extension '.exe' (ej. 'cmd /c ...' o 'powershell ...')
        $firstToken = ([Environment]::ExpandEnvironmentVariables($RawCommand).Trim('"') -split '\s+')[0]
        if ($firstToken) { $targetPath = $firstToken }
    }

    # 2. Detectar si el comando invoca un script/DLL secundario como argumento
    $payloadPath = $null
    if ($expanded -match '(?i)(?:[a-z]:\\[^"''\s]+\.(?:ps1|vbs|vbe|bat|cmd|js|jse|wsf|hta|dll)|"[^"]+\.(?:ps1|vbs|vbe|bat|cmd|js|jse|wsf|hta|dll)")') {
        $candidate = $matches[0].Trim('"')
        if ($candidate -ne $targetPath) {
            $payloadPath = $candidate
        }
    }

    # Resolver en WorkingDirectory o en PATH si no existe como ruta directa
    if ($targetPath -and -not (Test-Path -LiteralPath $targetPath -ErrorAction SilentlyContinue)) {
        if ($WorkingDirectory) {
            $wdCandidate = Join-Path ([Environment]::ExpandEnvironmentVariables($WorkingDirectory)) $targetPath
            if (Test-Path -LiteralPath $wdCandidate -ErrorAction SilentlyContinue) {
                $targetPath = $wdCandidate
            }
        }
        if (-not (Test-Path -LiteralPath $targetPath -ErrorAction SilentlyContinue)) {
            $cmdResolved = Get-Command $targetPath -ErrorAction SilentlyContinue | Select-Object -First 1 -ExpandProperty Source
            if ($cmdResolved) { $targetPath = $cmdResolved }
        }
    }

    # Evaluar firma del archivo objetivo (si existe un payload script/dll en disco, auditar su firma)
    $sigStatus = "No resoluble"
    $archivoAuditar = if ($payloadPath -and (Test-Path -LiteralPath $payloadPath -ErrorAction SilentlyContinue)) { $payloadPath } else { $targetPath }

    if ($archivoAuditar -and (Test-Path -LiteralPath $archivoAuditar -ErrorAction SilentlyContinue)) {
        try { $sigStatus = [string](Get-AuthenticodeSignature -FilePath $archivoAuditar).Status }
        catch { $sigStatus = "Error" }
    }

    # Detectar ubicaciones de alto riesgo (Temp, AppData\Roaming, Users\Public)
    $rutaCombinada = "$targetPath $payloadPath $expanded"
    $enRutaRiesgosa = [bool]($rutaCombinada -match '(?i)(\\AppData\\Local\\Temp\\|\\Windows\\Temp\\|\\Users\\Public\\|\\AppData\\Roaming\\[^\\]+\.(?:vbs|bat|cmd|ps1|js|hta))')

    $motivos = @()
    if ($sigStatus -ne 'Valid') { $motivos += "Firma: $sigStatus" }
    if ($payloadPath) { $motivos += "Invoca script/DLL ($(Split-Path -Leaf $payloadPath))" }
    if ($enRutaRiesgosa) { $motivos += "Ubicacion temporal/riesgosa" }

    $esSospechoso = ($sigStatus -ne 'Valid') -or $enRutaRiesgosa
    $motivoTexto  = if ($motivos.Count -gt 0) { $motivos -join ' | ' } else { "OK (Firmado)" }
    $rutaMostrar  = if ($payloadPath) { "$targetPath -> $payloadPath" } elseif ($targetPath) { $targetPath } else { $expanded }

    return [ordered]@{
        Ruta         = $rutaMostrar
        Firma        = $sigStatus
        Sospechoso   = $esSospechoso
        MotivoAlerta = $motivoTexto
    }
}

function Get-StartupAudit {
    Write-Host "`n=== Auditoria de arranque / persistencia ===" -ForegroundColor Cyan

    # ---------- Run keys / carpeta Startup ----------
    $startupItems = Get-CimInstance Win32_StartupCommand -ErrorAction SilentlyContinue | Select-Object Name, Command, Location, User

    $startupResults = foreach ($item in $startupItems) {
        $info = Resolve-PersistenceTarget -RawCommand $item.Command
        [PSCustomObject]@{
            Origen       = "Startup"
            Name         = $item.Name
            Location     = $item.Location
            Ruta         = $info.Ruta
            Firma        = $info.Firma
            Sospechoso   = $info.Sospechoso
            MotivoAlerta = $info.MotivoAlerta
        }
    }

    # ---------- Tareas programadas de terceros ----------
    Write-Host "`n--- Tareas programadas de terceros ---" -ForegroundColor Cyan
    $tareasTerceros = Get-ScheduledTask -ErrorAction SilentlyContinue |
        Where-Object {
            $_.TaskPath -notlike '\Microsoft\*' -and
            $_.TaskPath -notlike '\MicrosoftEdgeUpdate*' -and
            $_.State -ne 'Disabled'
        }

    $taskResults = foreach ($tarea in $tareasTerceros) {
        $accion  = $tarea.Actions | Select-Object -First 1
        $execCmd = if ($accion -and $accion.PSObject.Properties['Execute'] -and $accion.Execute) { $accion.Execute } else { "" }
        $execArg = if ($accion -and $accion.PSObject.Properties['Arguments'] -and $accion.Arguments) { $accion.Arguments } else { "" }
        $workDir = if ($accion -and $accion.PSObject.Properties['WorkingDirectory'] -and $accion.WorkingDirectory) { $accion.WorkingDirectory } else { "" }
        $classId = if ($accion -and $accion.PSObject.Properties['ClassId'] -and $accion.ClassId) { $accion.ClassId } else { "" }

        $info = Resolve-PersistenceTarget -RawCommand $execCmd -RawArguments $execArg -WorkingDirectory $workDir -ComClassId $classId

        [PSCustomObject]@{
            Origen       = "ScheduledTask"
            Name         = $tarea.TaskName
            Location     = $tarea.TaskPath
            Ruta         = $info.Ruta
            Firma        = $info.Firma
            Sospechoso   = $info.Sospechoso
            MotivoAlerta = $info.MotivoAlerta
        }
    }

    $results = @($startupResults) + @($taskResults)

    $results | Select-Object Origen, Name, Firma, Sospechoso, MotivoAlerta, Ruta | Format-Table -AutoSize | Out-Host

    $sospechosos = @($results | Where-Object Sospechoso)
    $color = if ($sospechosos.Count -gt 0) { 'Yellow' } else { 'Green' }
    Write-Host "Items con alerta o sin firma valida: $($sospechosos.Count) de $($results.Count) (startup: $(@($startupResults).Count), tareas: $(@($taskResults).Count))" -ForegroundColor $color

    return $results
}

Export-ModuleMember -Function Get-StartupAudit
