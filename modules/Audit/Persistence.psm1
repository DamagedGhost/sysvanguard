<#
    Persistence.psm1
    Items de arranque (Win32_StartupCommand) + TODAS las acciones de tareas programadas de terceros,
    con verificacion de firma digital Authenticode, soporte para comandos sin extension,
    resolucion de COM Handlers (64/32-bit + deteccion de COM Hijacking en HKCU),
    deteccion de argumentos fileless/ofuscados en LOLBins (powershell -enc, mshta, iwr, etc.)
    y alerta por rutas temporales o de usuario.
#>

function Resolve-ComClassId {
    param([string]$ClassId)
    if (-not $ClassId) { return $null }
    $regPaths = @(
        @{ Path = "HKCU:\SOFTWARE\Classes\CLSID\$ClassId\InprocServer32";             FromHKCU = $true }
        @{ Path = "HKCU:\SOFTWARE\Classes\CLSID\$ClassId\LocalServer32";              FromHKCU = $true }
        @{ Path = "HKCU:\SOFTWARE\Classes\WOW6432Node\CLSID\$ClassId\InprocServer32"; FromHKCU = $true }
        @{ Path = "HKCU:\SOFTWARE\Classes\WOW6432Node\CLSID\$ClassId\LocalServer32";  FromHKCU = $true }
        @{ Path = "HKLM:\SOFTWARE\Classes\CLSID\$ClassId\InprocServer32";             FromHKCU = $false }
        @{ Path = "HKLM:\SOFTWARE\Classes\CLSID\$ClassId\LocalServer32";              FromHKCU = $false }
        @{ Path = "HKLM:\SOFTWARE\Classes\WOW6432Node\CLSID\$ClassId\InprocServer32"; FromHKCU = $false }
        @{ Path = "HKLM:\SOFTWARE\Classes\WOW6432Node\CLSID\$ClassId\LocalServer32";  FromHKCU = $false }
    )
    foreach ($entry in $regPaths) {
        $rp = $entry.Path
        if (Test-Path -LiteralPath $rp -ErrorAction SilentlyContinue) {
            try {
                $val = (Get-ItemProperty -LiteralPath $rp -ErrorAction Stop).'(default)'
                if ($val) {
                    $exp = [Environment]::ExpandEnvironmentVariables($val).Trim('"')
                    $binPath = if ($exp -match '^([a-zA-Z]:\\[^"]+\.(?:dll|exe))') { $matches[1] } else { $exp }
                    return [PSCustomObject]@{
                        Path     = $binPath
                        FromHKCU = [bool]$entry.FromHKCU
                    }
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
        $comResolved = Resolve-ComClassId -ClassId $ComClassId
        $comTarget = if ($comResolved) { $comResolved.Path } else { $null }
        $fromHkcu  = if ($comResolved) { $comResolved.FromHKCU } else { $false }

        $sigStatus = "COM Handler ($ComClassId)"
        $esSospechoso = $false
        $motivosCom = @()

        if ($comTarget -and (Test-Path -LiteralPath $comTarget -ErrorAction SilentlyContinue)) {
            try { $sigStatus = [string](Get-AuthenticodeSignature -FilePath $comTarget).Status }
            catch { $sigStatus = "Error" }
            if ($sigStatus -ne 'Valid') {
                $esSospechoso = $true
                $motivosCom += "COM DLL sin firma ($sigStatus)"
            }
        }
        if ($fromHkcu) {
            $esSospechoso = $true
            $motivosCom += "COM registrado en HKCU (posible COM Hijack)"
        }

        return [ordered]@{
            Ruta         = if ($comTarget) { "COM $ComClassId -> $comTarget" } else { "COM Handler $ComClassId" }
            Firma        = $sigStatus
            Sospechoso   = $esSospechoso
            MotivoAlerta = if ($motivosCom.Count -gt 0) { $motivosCom -join ' | ' } else { "OK (COM Handler)" }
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
        $firstToken = ([Environment]::ExpandEnvironmentVariables($RawCommand).Trim('"') -split '\s+')[0]
        if ($firstToken) { $targetPath = $firstToken }
    }

    # 2. Detectar si el comando invoca un script/DLL secundario como argumento (local o UNC)
    $payloadPath = $null
    if ($expanded -match '(?i)(?:(?:[a-z]:\\|\\\\[^\\\s]+\\)[^"''\s]+\.(?:ps1|vbs|vbe|bat|cmd|js|jse|wsf|hta|dll)|"(?:[a-z]:\\|\\\\[^\\\s]+\\)[^"]+\.(?:ps1|vbs|vbe|bat|cmd|js|jse|wsf|hta|dll)")') {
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

    # Detectar ubicaciones de alto riesgo (Temp, AppData\Roaming scripts, Users\Public, rutas UNC remotas)
    $rutaCombinada = "$targetPath $payloadPath $expanded"
    $enRutaRiesgosa = [bool]($rutaCombinada -match '(?i)(\\AppData\\Local\\Temp\\|\\Windows\\Temp\\|\\Users\\Public\\|\\\\[^\\\s]+\\|\\AppData\\Roaming\\[^\\]+\.(?:vbs|bat|cmd|ps1|js|hta))')

    # Detectar abuso fileless / argumentos ofuscados en interpretes firmados de Windows (LOLBins)
    $exeLeaf = if ($targetPath) { (Split-Path -Leaf $targetPath).ToLower() } else { "" }
    $esLolBin = $exeLeaf -in @('powershell.exe', 'pwsh.exe', 'cmd.exe', 'wscript.exe', 'cscript.exe', 'mshta.exe', 'rundll32.exe', 'regsvr32.exe', 'certutil.exe', 'bitsadmin.exe')
    $argumentosSospechosos = $false
    if ($esLolBin -and $expanded -match '(?i)(\s-e(?:nc|ncodedcommand)?\s+[A-Za-z0-9+/=]{16,}|frombase64string|downloadstring|downloadfile|invoke-webrequest|\biwr\b|\birm\b|invoke-restmethod|https?://|javascript:|vbscript:|scrobj\.dll|-w(?:indowstyle)?\s+hidden)') {
        $argumentosSospechosos = $true
    }
    $payloadInexistente = ($null -ne $payloadPath -and -not (Test-Path -LiteralPath $payloadPath -ErrorAction SilentlyContinue))

    $motivos = @()
    if ($sigStatus -ne 'Valid') { $motivos += "Firma: $sigStatus" }
    if ($payloadPath) { $motivos += "Invoca script/DLL ($(Split-Path -Leaf $payloadPath))" }
    if ($payloadInexistente) { $motivos += "Script/DLL destino no existe en disco" }
    if ($enRutaRiesgosa) { $motivos += "Ubicacion temporal/remota riesgosa" }
    if ($argumentosSospechosos) { $motivos += "Argumentos fileless/ofuscados en $exeLeaf" }

    $esSospechoso = ($sigStatus -ne 'Valid') -or $enRutaRiesgosa -or $argumentosSospechosos -or $payloadInexistente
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

    $startupResults = @(foreach ($item in $startupItems) {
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
    })

    # ---------- Tareas programadas de terceros (auditando TODAS las acciones de cada tarea) ----------
    Write-Host "`n--- Tareas programadas de terceros ---" -ForegroundColor Cyan
    $tareasTerceros = Get-ScheduledTask -ErrorAction SilentlyContinue |
        Where-Object {
            $_.TaskPath -notlike '\Microsoft\*' -and
            $_.TaskPath -notlike '\MicrosoftEdgeUpdate*' -and
            $_.State -ne 'Disabled'
        }

    $taskResults = @(foreach ($tarea in $tareasTerceros) {
        $acciones = @($tarea.Actions)
        if ($acciones.Count -eq 0) { continue }

        $idxAccion = 0
        foreach ($accion in $acciones) {
            $idxAccion++
            $execCmd = if ($accion -and $accion.PSObject.Properties['Execute'] -and $accion.Execute) { $accion.Execute } else { "" }
            $execArg = if ($accion -and $accion.PSObject.Properties['Arguments'] -and $accion.Arguments) { $accion.Arguments } else { "" }
            $workDir = if ($accion -and $accion.PSObject.Properties['WorkingDirectory'] -and $accion.WorkingDirectory) { $accion.WorkingDirectory } else { "" }
            $classId = if ($accion -and $accion.PSObject.Properties['ClassId'] -and $accion.ClassId) { $accion.ClassId } else { "" }

            $info = Resolve-PersistenceTarget -RawCommand $execCmd -RawArguments $execArg -WorkingDirectory $workDir -ComClassId $classId
            $taskLabel = if ($acciones.Count -gt 1) { "$($tarea.TaskName) [Accion $idxAccion/$($acciones.Count)]" } else { $tarea.TaskName }

            [PSCustomObject]@{
                Origen       = "ScheduledTask"
                Name         = $taskLabel
                Location     = $tarea.TaskPath
                Ruta         = $info.Ruta
                Firma        = $info.Firma
                Sospechoso   = $info.Sospechoso
                MotivoAlerta = $info.MotivoAlerta
            }
        }
    })

    $results = @($startupResults) + @($taskResults)

    $results | Select-Object Origen, Name, Firma, Sospechoso, MotivoAlerta, Ruta | Format-Table -AutoSize | Out-Host

    $sospechosos = @($results | Where-Object Sospechoso)
    $color = if ($sospechosos.Count -gt 0) { 'Yellow' } else { 'Green' }
    Write-Host "Items con alerta o sin firma valida: $($sospechosos.Count) de $($results.Count) (startup: $($startupResults.Count), acciones de tareas: $($taskResults.Count))" -ForegroundColor $color

    return $results
}

Export-ModuleMember -Function Get-StartupAudit, Resolve-PersistenceTarget
