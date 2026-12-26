<#
    RestorePoint.psm1
    Gestiona puntos de restauracion del sistema preservando SystemRestorePointCreationFrequency,
    audita la salud y cuota de Shadow Storage (VSS) y permite repararla al 10% con confirmacion.
#>

function Test-RestorePointToday {
    $hoy = (Get-Date).Date
    $puntos = Get-ComputerRestorePoint -ErrorAction SilentlyContinue
    foreach ($p in $puntos) {
        $fecha = $null
        try { $fecha = [System.Management.ManagementDateTimeConverter]::ToDateTime($p.CreationTime) }
        catch {
            try { $fecha = [datetime]$p.CreationTime } catch { continue }
        }
        if ($fecha -and $fecha.Date -eq $hoy) { return $true }
    }
    return $false
}

function Get-SystemRestoreHealth {
    param(
        [string]$Drive = $env:SystemDrive,
        [hashtable]$MockInput = $null
    )

    if ($null -ne $MockInput) {
        $en  = if ($MockInput.ContainsKey('Enabled')) { [bool]$MockInput.Enabled } else { $true }
        $pct = if ($MockInput.ContainsKey('MaxPercent')) { [double]$MockInput.MaxPercent } else { 10.0 }
        $gb  = if ($MockInput.ContainsKey('MaxSpaceGB')) { [double]$MockInput.MaxSpaceGB } else { 20.0 }
        if (-not $en) {
            return [ordered]@{
                Enabled        = $false
                Status         = 'Disabled'
                NeedsAttention = $true
                MaxSpaceGB     = 0.0
                MaxPercent     = 0.0
                Detalle        = 'Protección del Sistema desactivada en la unidad principal.'
            }
        }
        if ($gb -gt 0 -and $gb -lt 4.0 -and $pct -lt 5.0) {
            return [ordered]@{
                Enabled        = $true
                Status         = 'LowQuota'
                NeedsAttention = $true
                MaxSpaceGB     = [math]::Round($gb, 1)
                MaxPercent     = [math]::Round($pct, 1)
                Detalle        = "Límite de espacio para puntos de restauración muy bajo ($([math]::Round($gb, 1)) GB / $([math]::Round($pct, 1))%)."
            }
        }
        return [ordered]@{
            Enabled        = $true
            Status         = 'Healthy'
            NeedsAttention = $false
            MaxSpaceGB     = [math]::Round($gb, 1)
            MaxPercent     = [math]::Round($pct, 1)
            Detalle        = "Protección del Sistema activa (límite $([math]::Round($pct, 1))%)."
        }
    }

    $driveNorm = if ($Drive) { ($Drive.TrimEnd('\')) } else { 'C:' }
    $srKey     = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\SystemRestore'
    $polKey    = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows NT\SystemRestore'

    $disabledByPolicy = $false
    try {
        if (Test-Path -LiteralPath $polKey -ErrorAction SilentlyContinue) {
            $polProps = Get-ItemProperty -LiteralPath $polKey -ErrorAction SilentlyContinue
            if ($polProps -and (($polProps.PSObject.Properties['DisableSR'] -and $polProps.DisableSR -eq 1) -or ($polProps.PSObject.Properties['DisableConfig'] -and $polProps.DisableConfig -eq 1))) {
                $disabledByPolicy = $true
            }
        }
    } catch {}

    $enabled = (-not $disabledByPolicy)
    try {
        if (Test-Path -LiteralPath $srKey -ErrorAction SilentlyContinue) {
            $srProps = Get-ItemProperty -LiteralPath $srKey -ErrorAction SilentlyContinue
            if ($srProps -and $srProps.PSObject.Properties['RPSessionInterval'] -and [int]$srProps.RPSessionInterval -eq 0) {
                $enabled = $false
            }
            if ($srProps -and $srProps.PSObject.Properties['DisableSR'] -and [int]$srProps.DisableSR -eq 1) {
                $enabled = $false
            }
        }
    } catch {}

    if (-not $enabled) {
        return [ordered]@{
            Enabled        = $false
            Status         = 'Disabled'
            NeedsAttention = $true
            MaxSpaceGB     = 0.0
            MaxPercent     = 0.0
            Detalle        = "Protección del Sistema desactivada en $driveNorm."
        }
    }

    $isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    if (-not $isAdmin) {
        return [ordered]@{
            Enabled        = $true
            Status         = 'Healthy'
            NeedsAttention = $false
            MaxSpaceGB     = $null
            MaxPercent     = $null
            Detalle        = "Protección del Sistema habilitada en $driveNorm."
        }
    }

    $totalBytes = 0.0
    try {
        $ld = Get-CimInstance -ClassName Win32_LogicalDisk -Filter "DeviceID='$driveNorm'" -ErrorAction SilentlyContinue
        if ($ld -and $ld.Size) { $totalBytes = [double]$ld.Size }
    } catch {}

    try {
        $shadows = @(Get-CimInstance -ClassName Win32_ShadowStorage -ErrorAction SilentlyContinue)
        if ($shadows.Count -gt 0) {
            $targetShadow = $shadows[0]
            try {
                $vol = Get-CimInstance -ClassName Win32_Volume -Filter "DriveLetter='$driveNorm'" -ErrorAction SilentlyContinue | Select-Object -First 1
                if ($vol -and $vol.DeviceID) {
                    $escapedId = ($vol.DeviceID -replace '\\', '\\')
                    $matched = $shadows | Where-Object { $_.Volume -like "*$escapedId*" -or $_.Volume -like "*$($vol.DeviceID.Trim('\'))*" } | Select-Object -First 1
                    if ($matched) { $targetShadow = $matched }
                }
            } catch {}

            $maxBytes = [double]$targetShadow.MaxSpace
            # MaxSpace = [uint64]::MaxValue o negativo en Int64 representa 'Sin limite'
            if ($maxBytes -gt 0 -and $maxBytes -lt 1e16) {
                $maxGB  = [math]::Round($maxBytes / 1GB, 1)
                $maxPct = if ($totalBytes -gt 0) { [math]::Round(($maxBytes / $totalBytes) * 100.0, 1) } else { 10.0 }
                if ($maxGB -lt 4.0 -and $maxPct -lt 5.0) {
                    return [ordered]@{
                        Enabled        = $true
                        Status         = 'LowQuota'
                        NeedsAttention = $true
                        MaxSpaceGB     = $maxGB
                        MaxPercent     = $maxPct
                        Detalle        = "Espacio reservado para puntos de restauración muy bajo ($maxGB GB / $maxPct% en $driveNorm)."
                    }
                }
                return [ordered]@{
                    Enabled        = $true
                    Status         = 'Healthy'
                    NeedsAttention = $false
                    MaxSpaceGB     = $maxGB
                    MaxPercent     = $maxPct
                    Detalle        = "Protección del Sistema activa ($maxGB GB / $maxPct% máx. en $driveNorm)."
                }
            }
        }
    } catch {}

    return [ordered]@{
        Enabled        = $true
        Status         = 'Healthy'
        NeedsAttention = $false
        MaxSpaceGB     = $null
        MaxPercent     = $null
        Detalle        = "Protección del Sistema habilitada en $driveNorm."
    }
}

function Repair-SystemRestoreQuota {
    param(
        [ValidateRange(5, 25)]
        [int]$MaxPercent = 10,
        [string]$Drive = $env:SystemDrive
    )

    $isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    if (-not $isAdmin) {
        return [ordered]@{ Exito = $false; Mensaje = "Se requieren permisos de Administrador para ajustar Protección del Sistema." }
    }

    $driveNorm = if ($Drive) { ($Drive.TrimEnd('\')) } else { 'C:' }
    try {
        $polKey = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows NT\SystemRestore'
        if (Test-Path -LiteralPath $polKey -ErrorAction SilentlyContinue) {
            Remove-ItemProperty -LiteralPath $polKey -Name 'DisableSR' -Force -ErrorAction SilentlyContinue
            Remove-ItemProperty -LiteralPath $polKey -Name 'DisableConfig' -Force -ErrorAction SilentlyContinue
        }

        Enable-ComputerRestore -Drive "$driveNorm\" -ErrorAction Stop

        & vssadmin.exe resize shadowstorage "/For=$driveNorm" "/On=$driveNorm" "/MaxSize=${MaxPercent}%" 2>&1 | Out-Null
        if ($LASTEXITCODE -ne 0) {
            & vssadmin.exe add shadowstorage "/For=$driveNorm" "/On=$driveNorm" "/MaxSize=${MaxPercent}%" 2>&1 | Out-Null
        }

        return [ordered]@{
            Exito   = $true
            Mensaje = "Protección del Sistema activada en $driveNorm con límite máximo del ${MaxPercent}%."
        }
    } catch {
        return [ordered]@{
            Exito   = $false
            Mensaje = "No se pudo configurar la cuota de restauración: $($_.Exception.Message)"
        }
    }
}

function Open-SystemRestoreProtectionPanel {
    $exe = Join-Path $env:SystemRoot 'System32\SystemPropertiesProtection.exe'
    if (Test-Path -LiteralPath $exe) {
        Start-Process -FilePath $exe
        return $true
    }
    Start-Process -FilePath 'control.exe' -ArgumentList 'sysdm.cpl,,4'
    return $true
}

function Ensure-RestorePoint {
    param(
        [switch]$Forzar
    )

    if (-not $Forzar -and (Test-RestorePointToday)) {
        Write-Host "Ya existe un punto de restauracion de hoy, se omite." -ForegroundColor DarkGray
        return [ordered]@{ Status = "Omitido"; Motivo = "Ya existia uno de hoy" }
    }

    $srHealth = Get-SystemRestoreHealth
    if ($srHealth.NeedsAttention) {
        Write-Host "  [AVISO] $($srHealth.Detalle)" -ForegroundColor Yellow
    }

    $srKey = "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\SystemRestore"
    $freqName = "SystemRestorePointCreationFrequency"
    $freqExisted = $false
    $prevFreqVal = $null

    try {
        if (Test-Path -LiteralPath $srKey -ErrorAction SilentlyContinue) {
            $existing = Get-ItemProperty -LiteralPath $srKey -Name $freqName -ErrorAction SilentlyContinue
            if ($null -ne $existing -and $existing.PSObject.Properties[$freqName]) {
                $freqExisted = $true
                $prevFreqVal = $existing.$freqName
            }
        } else {
            New-Item -Path $srKey -Force -ErrorAction SilentlyContinue | Out-Null
        }

        Set-ItemProperty -LiteralPath $srKey -Name $freqName -Value 0 -Type DWord -ErrorAction SilentlyContinue

        Enable-ComputerRestore -Drive "$env:SystemDrive\" -ErrorAction SilentlyContinue
        Checkpoint-Computer -Description "SysVanguard $(Get-Date -Format 'yyyy-MM-dd HH:mm')" -RestorePointType MODIFY_SETTINGS -ErrorAction Stop

        Write-Host "Punto de restauracion creado OK" -ForegroundColor Green
        return [ordered]@{ Status = "OK"; Timestamp = (Get-Date) }
    }
    catch {
        Write-Host "FALLO crear el punto de restauracion: $($_.Exception.Message)" -ForegroundColor Red
        return [ordered]@{ Status = "FALLO"; Error = $_.Exception.Message }
    }
    finally {
        try {
            if ($freqExisted) {
                Set-ItemProperty -LiteralPath $srKey -Name $freqName -Value ([int]$prevFreqVal) -Type DWord -ErrorAction SilentlyContinue
            } elseif (Test-Path -LiteralPath $srKey -ErrorAction SilentlyContinue) {
                Remove-ItemProperty -LiteralPath $srKey -Name $freqName -Force -ErrorAction SilentlyContinue
            }
        } catch {}
    }
}

Export-ModuleMember -Function Ensure-RestorePoint, Test-RestorePointToday, Get-SystemRestoreHealth, Repair-SystemRestoreQuota, Open-SystemRestoreProtectionPanel
