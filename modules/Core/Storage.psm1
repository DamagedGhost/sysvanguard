<#
    Storage.psm1
    Carpeta de datos persistentes de SysVanguard (%ProgramData%\SondeoPC) con permisos endurecidos.

    POR QUE EXISTE:
      Por defecto, cualquier subcarpeta nueva de ProgramData hereda "BUILTIN\Usuarios: Escritura".
      Eso permitia que un usuario estandar (o malware sin privilegios) creara/editara tweaks_state.json,
      y SysVanguard, al ejecutarse como Administrador, restauraba esos valores en HKLM o en servicios
      (escalada de privilegios). Este modulo deja la carpeta como:
        - SYSTEM y Administradores: Control total
        - Usuarios: Solo lectura
        - Propietario: Administradores (se retira cualquier ACE explicita plantada previamente)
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
        $derechosEscritura = [System.Security.AccessControl.FileSystemRights]'Write, Modify, FullControl, CreateFiles, AppendData, WriteData, Delete, ChangePermissions, TakeOwnership'
        foreach ($ace in $acl.Access) {
            if ($ace.AccessControlType -ne 'Allow') { continue }
            $sid = $null
            try { $sid = $ace.IdentityReference.Translate([Security.Principal.SecurityIdentifier]).Value } catch { continue }
            $esInseguro = ($sid -in $sidsInseguros) -or ($sid -like 'S-1-5-21-*')
            if ($esInseguro -and (($ace.FileSystemRights -band $derechosEscritura) -ne 0)) { return $false }
        }
        $owner = (New-Object Security.Principal.NTAccount($acl.Owner)).Translate([Security.Principal.SecurityIdentifier]).Value
        return ($owner -in @('S-1-5-32-544', 'S-1-5-18'))
    } catch {
        return $false
    }
}

function Protect-SysVanguardDataDir {
    param([string]$Path)
    if (-not (Test-SysVanguardAdmin)) { return $false }
    if ($script:SvDataDirProtegido -eq $Path) { return $true }

    try {
        # 1. Tomar propiedad (Administradores) de la carpeta y de todo lo que contenga, incluso archivos plantados con DENY
        & takeown.exe /F "$Path" /A /R /D S 2>&1 | Out-Null
        if ($LASTEXITCODE -ne 0) { & takeown.exe /F "$Path" /A /R /D Y 2>&1 | Out-Null }

        # 2. Romper herencia de ProgramData y dejar solo SYSTEM/Admins (Control total) + Usuarios (Lectura)
        & icacls.exe "$Path" /inheritance:r /grant:r '*S-1-5-18:(OI)(CI)F' '*S-1-5-32-544:(OI)(CI)F' '*S-1-5-32-545:(OI)(CI)RX' /Q 2>&1 | Out-Null

        # 3. Retirar ACEs explicitas de los archivos existentes (ej. "felip: Control total") y heredar solo de la carpeta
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

Export-ModuleMember -Function Test-SysVanguardAdmin, Test-SysVanguardDataDirSecure, Protect-SysVanguardDataDir, Get-SysVanguardDataDir, ConvertTo-SafeHtml, ConvertTo-XmlSafe
