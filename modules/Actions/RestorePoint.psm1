<#
    RestorePoint.psm1
    Crea el punto de restauracion preservando el estado original de la frecuencia
    de restauracion de Windows (SystemRestorePointCreationFrequency) en un bloque finally.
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

function Ensure-RestorePoint {
    param(
        [switch]$Forzar
    )

    if (-not $Forzar -and (Test-RestorePointToday)) {
        Write-Host "Ya existe un punto de restauracion de hoy, se omite." -ForegroundColor DarkGray
        return [ordered]@{ Status = "Omitido"; Motivo = "Ya existia uno de hoy" }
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

Export-ModuleMember -Function Ensure-RestorePoint, Test-RestorePointToday
