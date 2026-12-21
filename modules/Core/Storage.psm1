<#
    Storage.psm1
    Carpeta de datos persistentes de SysVanguard (%ProgramData%\SondeoPC) con permisos endurecidos,
    ubicacion transparente de archivos locales y desinstalacion limpia sin dejar rastro.

    POR QUE EXISTE:
      Por defecto, cualquier subcarpeta nueva de ProgramData hereda "BUILTIN\Usuarios: Escritura".
      Eso permitia que un usuario estandar (o malware sin privilegios) creara/editara tweaks_state.json,
      y SysVanguard, al ejecutarse como Administrador, restauraba esos valores en HKLM o en servicios
      (escalada de privilegios). Este modulo deja la carpeta como:
        - SYSTEM y Administradores: Control total
        - Usuarios: Solo lectura (RX)
        - Propietario: Administradores
#>

$script:SvDataDirProtegido = $null

function Test-SysVanguardAdmin {
    $id = [Security.Principal.WindowsIdentity]::GetCurrent()
    return ([Security.Principal.WindowsPrincipal]$id).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Test-SysVanguardDataDirSecure {
    param([string]$Path = (Join-Path $env:ProgramData 'SondeoPC'))
    if (-not (Test-Path -LiteralPath $Path)) { return $false }
    try {
        $acl = Get-Acl -LiteralPath $Path -ErrorAction Stop
        # SIDs de baja confianza que NUNCA deben poder escribir: Usuarios, Usuarios autenticados, Todos, CREATOR OWNER, INTERACTIVE
        $sidsInseguros = @('S-1-5-32-545', 'S-1-5-11', 'S-1-1-0', 'S-1-3-0', 'S-1-5-4')

        # IMPORTANTE: Usar SOLO bits atomicos de escritura/borrado/permisos (NO 'Modify' ni 'FullControl',
        # porque esos flags compuestos incluyen ReadAndExecute/Synchronize y daban falso positivo sobre Usuarios:RX)
        $writeBits = (
            [int][System.Security.AccessControl.FileSystemRights]::WriteData -bor
            [int][System.Security.AccessControl.FileSystemRights]::AppendData -bor
            [int][System.Security.AccessControl.FileSystemRights]::WriteExtendedAttributes -bor
            [int][System.Security.AccessControl.FileSystemRights]::WriteAttributes -bor
            [int][System.Security.AccessControl.FileSystemRights]::DeleteSubdirectoriesAndFiles -bor
            [int][System.Security.AccessControl.FileSystemRights]::Delete -bor
            [int][System.Security.AccessControl.FileSystemRights]::ChangePermissions -bor
            [int][System.Security.AccessControl.FileSystemRights]::TakeOwnership -bor
            0x40000000 -bor  # GENERIC_WRITE
            0x10000000       # GENERIC_ALL
        )

        foreach ($ace in $acl.Access) {
            if ($ace.AccessControlType -ne 'Allow') { continue }
            $sid = $null
            try { $sid = $ace.IdentityReference.Translate([Security.Principal.SecurityIdentifier]).Value } catch { continue }
            $esInseguro = ($sid -in $sidsInseguros) -or ($sid -like 'S-1-5-21-*')
            $rightsInt = [int]$ace.FileSystemRights
            if ($esInseguro -and (($rightsInt -band $writeBits) -ne 0)) { return $false }
        }
        $ownerSid = $acl.GetOwner([Security.Principal.SecurityIdentifier]).Value
        return (($ownerSid -in @('S-1-5-32-544', 'S-1-5-18')) -or ($ownerSid -match '^S-1-5-21-[\d\-]+-500$'))
    } catch {
        return $false
    }
}

function Protect-SysVanguardDataDir {
    param([string]$Path)
    if (-not (Test-SysVanguardAdmin)) { return $false }
    if ($script:SvDataDirProtegido -eq $Path) { return $true }

    # Si ya esta correctamente endurecida, marcar en cache y no volver a ejecutar icacls/takeown
    if (Test-SysVanguardDataDirSecure -Path $Path) {
        $script:SvDataDirProtegido = $Path
        return $true
    }

    try {
        # 1. Tomar propiedad (Administradores) de la carpeta y su contenido (independiente del idioma del SO)
        & takeown.exe /F "$Path" /A 2>&1 | Out-Null
        & takeown.exe /F "$Path" /A /R /D Y 2>&1 | Out-Null
        if ($LASTEXITCODE -ne 0) { & takeown.exe /F "$Path" /A /R /D S 2>&1 | Out-Null }
        & icacls.exe "$Path" /setowner '*S-1-5-32-544' /T /C /Q 2>&1 | Out-Null

        # 2. Romper herencia de ProgramData y dejar solo SYSTEM/Admins (F) + Usuarios (RX) por SID
        & icacls.exe "$Path" /inheritance:r /grant:r '*S-1-5-18:(OI)(CI)F' '*S-1-5-32-544:(OI)(CI)F' '*S-1-5-32-545:(OI)(CI)RX' /Q 2>&1 | Out-Null

        # 3. Restablecer ACEs explicitas de archivos hijos para que hereden solo de la carpeta endurecida
        if (Get-ChildItem -LiteralPath $Path -Force -ErrorAction SilentlyContinue) {
            & icacls.exe "$Path\*" /reset /T /C /Q 2>&1 | Out-Null
        }

        if (Test-SysVanguardDataDirSecure -Path $Path) {
            $script:SvDataDirProtegido = $Path
            return $true
        }
    } catch {}

    Write-Host "[SEGURIDAD] No se pudieron endurecer los permisos de $Path." -ForegroundColor Red
    return $false
}

function Get-SysVanguardDataDir {
    $dir = Join-Path $env:ProgramData 'SondeoPC'
    if (-not (Test-Path -LiteralPath $dir)) {
        New-Item -Path $dir -ItemType Directory -Force -ErrorAction SilentlyContinue | Out-Null
    }
    [void](Protect-SysVanguardDataDir -Path $dir)
    return $dir
}

function Get-SysVanguardLocations {
    $rootDir = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
    $desktopDir = [Environment]::GetFolderPath('Desktop')
    if (-not $desktopDir -or -not (Test-Path -LiteralPath $desktopDir)) {
        $desktopDir = Join-Path $env:USERPROFILE 'Desktop'
    }
    return [ordered]@{
        ProgramaDir     = $rootDir
        ProgramFilesDir = (Join-Path $env:ProgramFiles 'SysVanguard')
        DatosDir        = (Join-Path $env:ProgramData 'SondeoPC')
        TempFallbackDir = (Join-Path $env:TEMP 'SondeoPC')
        ReportesDir     = $desktopDir
    }
}

function Remove-SysVanguardTraces {
    param(
        [switch]$IncludeReports,
        [switch]$ScheduleProgramRemoval
    )

    $locs = Get-SysVanguardLocations
    $removed = [System.Collections.Generic.List[string]]::new()

    foreach ($d in @($locs.DatosDir, $locs.TempFallbackDir)) {
        if ($d -and (Test-Path -LiteralPath $d)) {
            try {
                Remove-Item -LiteralPath $d -Recurse -Force -ErrorAction Stop
                $removed.Add($d)
            } catch {}
        }
    }
    $script:SvDataDirProtegido = $null

    if ($IncludeReports -and $locs.ReportesDir -and (Test-Path -LiteralPath $locs.ReportesDir)) {
        $reps = @(Get-ChildItem -LiteralPath $locs.ReportesDir -Filter 'sysvanguard-*.html' -File -ErrorAction SilentlyContinue)
        foreach ($r in $reps) {
            try {
                Remove-Item -LiteralPath $r.FullName -Force -ErrorAction Stop
                $removed.Add($r.FullName)
            } catch {}
        }
    }

    if ($ScheduleProgramRemoval) {
        $pfTarget = $locs.ProgramFilesDir
        if ($pfTarget -and (Test-Path -LiteralPath $pfTarget)) {
            # Solo programar autolimpieza sobre la instalacion estandar en %ProgramFiles%\SysVanguard (nunca sobre un repo git de desarrollo)
            $gitFolder = Join-Path $pfTarget '.git'
            if (-not (Test-Path -LiteralPath $gitFolder)) {
                $cmdArgs = "/c ping 127.0.0.1 -n 3 > nul & rmdir /s /q `"$pfTarget`""
                Start-Process -FilePath 'cmd.exe' -ArgumentList $cmdArgs -WindowStyle Hidden | Out-Null
                $removed.Add("$pfTarget (programado al cerrar)")
            }
        }
    }

    return @($removed)
}

function ConvertTo-SafeHtml {
    param([AllowNull()]$Value)
    if ($null -eq $Value) { return '' }
    return [System.Net.WebUtility]::HtmlEncode([string]$Value)
}

function ConvertTo-XmlSafe {
    param([AllowNull()]$Value)
    if ($null -eq $Value) { return '' }
    return [System.Security.SecurityElement]::Escape([string]$Value)
}

function Get-SysVanguardVersion {
    $rootDir = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
    $versionPath = Join-Path $rootDir 'config\version.psd1'
    if (Test-Path -LiteralPath $versionPath) {
        try {
            $data = Import-PowerShellDataFile -LiteralPath $versionPath -ErrorAction Stop
            if ($data -and $data.ContainsKey('Version') -and $data['Version']) {
                return [string]$data['Version']
            }
        } catch {}
    }
    return '0.0.0'
}

Export-ModuleMember -Function Test-SysVanguardAdmin, Test-SysVanguardDataDirSecure, Protect-SysVanguardDataDir, Get-SysVanguardDataDir, Get-SysVanguardLocations, Remove-SysVanguardTraces, ConvertTo-SafeHtml, ConvertTo-XmlSafe, Get-SysVanguardVersion
