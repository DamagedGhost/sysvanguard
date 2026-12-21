<#
    Icons.psm1
    Cargador de iconos reales (32x32 PNG locales en 'assets/icons/<PackageId>.png') para el catalogo WinUtil.
    - 100% offline dentro del paquete de SysVanguard.
    - Si un paquete futuro no tiene PNG local, intenta leer su icono real desde 'DisplayIcon' en el Registro.
    - Como ultimo recurso, muestra un monograma limpio de 2 caracteres para no fallar nunca.
#>

$script:BitmapCache = @{}

function Get-LocalPngIconSource {
    param([string]$FilePath)

    if (-not $FilePath -or -not (Test-Path -LiteralPath $FilePath)) { return $null }
    if ($script:BitmapCache.ContainsKey($FilePath)) { return $script:BitmapCache[$FilePath] }

    try {
        $bmp = New-Object System.Windows.Media.Imaging.BitmapImage
        $bmp.BeginInit()
        $bmp.CacheOption = [System.Windows.Media.Imaging.BitmapCacheOption]::OnLoad
        $bmp.UriSource = [System.Uri]::new($FilePath, [System.UriKind]::Absolute)
        $bmp.EndInit()
        $bmp.Freeze()
        $script:BitmapCache[$FilePath] = $bmp
        return $bmp
    } catch {
        return $null
    }
}

function Get-RegistryDisplayIconSource {
    param([string]$DetectionPattern)
    if (-not $DetectionPattern) { return $null }
    $cacheKey = "reg::$DetectionPattern"
    if ($script:BitmapCache.ContainsKey($cacheKey)) { return $script:BitmapCache[$cacheKey] }

    try {
        Add-Type -AssemblyName System.Drawing -ErrorAction SilentlyContinue
        $roots = @(
            'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*',
            'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*',
            'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*'
        )
        $pats = @($DetectionPattern -split '\|' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
        $entries = Get-ItemProperty $roots -ErrorAction SilentlyContinue | Where-Object {
            $dn = $_.DisplayName
            if (-not $dn) { return $false }
            foreach ($p in $pats) { if ($dn -like $p) { return $true } }
            return $false
        }
        foreach ($e in $entries) {
            $di = [string]$e.DisplayIcon
            if (-not $di) { continue }
            $exePath = ($di -replace ',\s*-?\d+$', '').Trim().Trim('"')
            if (-not (Test-Path -LiteralPath $exePath)) { continue }
            $ico = [System.Drawing.Icon]::ExtractAssociatedIcon($exePath)
            if ($ico) {
                $src = [System.Windows.Interop.Imaging]::CreateBitmapSourceFromHIcon(
                    $ico.Handle,
                    [System.Windows.Int32Rect]::Empty,
                    [System.Windows.Media.Imaging.BitmapSizeOptions]::FromWidthAndHeight(24, 24)
                )
                $src.Freeze()
                $ico.Dispose()
                $script:BitmapCache[$cacheKey] = $src
                return $src
            }
        }
    } catch {}
    return $null
}

function Get-SoftwareIconSpec {
    param(
        [string]$PackageId = "",
        [string]$Category = ""
    )
    $rootDir = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
    $pngPath = if ($PackageId) { Join-Path $rootDir "assets\icons\$PackageId.png" } else { "" }
    return @{
        PngPath = $pngPath
        Exists  = [bool]($pngPath -and (Test-Path -LiteralPath $pngPath))
    }
}

function New-SoftwareIconBadge {
    param(
        [string]$PackageId = "",
        [string]$Category = "",
        [string]$DetectionPattern = "",
        [string]$DisplayName = ""
    )

    Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase -ErrorAction SilentlyContinue

    $holder = New-Object System.Windows.Controls.Border
    $holder.Width = 24
    $holder.Height = 24
    $holder.Margin = New-Object System.Windows.Thickness(4, 0, 8, 0)
    $holder.VerticalAlignment = 'Center'
    $holder.Background = [System.Windows.Media.Brushes]::Transparent

    $rootDir = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
    $pngPath = if ($PackageId) { Join-Path $rootDir "assets\icons\$PackageId.png" } else { "" }
    $imgSrc  = if ($pngPath -and (Test-Path -LiteralPath $pngPath)) { Get-LocalPngIconSource -FilePath $pngPath } else { $null }

    if (-not $imgSrc -and $DetectionPattern) {
        $imgSrc = Get-RegistryDisplayIconSource -DetectionPattern $DetectionPattern
    }

    if ($imgSrc) {
        $img = New-Object System.Windows.Controls.Image
        $img.Source = $imgSrc
        $img.Width = 20
        $img.Height = 20
        $img.Stretch = 'Uniform'
        $img.HorizontalAlignment = 'Center'
        $img.VerticalAlignment = 'Center'
        [System.Windows.Media.RenderOptions]::SetBitmapScalingMode($img, [System.Windows.Media.BitmapScalingMode]::HighQuality)
        $holder.Child = $img
        return $holder
    }

    # Fallback minimalista (monograma de 2 letras) si aun no existe icono para un paquete nuevo
    $labelSrc = if ($DisplayName) { $DisplayName } elseif ($PackageId) { ($PackageId -split '\.')[-1] } else { 'SV' }
    $mono = ($labelSrc -replace '[^A-Za-z0-9]', '')
    $mono = if ($mono.Length -ge 2) { $mono.Substring(0, 2).ToUpper() } elseif ($mono.Length -eq 1) { $mono.ToUpper() } else { 'SV' }

    $holder.CornerRadius = New-Object System.Windows.CornerRadius(2)
    $holder.Background = New-Object System.Windows.Media.SolidColorBrush([System.Windows.Media.ColorConverter]::ConvertFromString('#334155'))
    $tb = New-Object System.Windows.Controls.TextBlock
    $tb.Text = $mono
    $tb.FontSize = 9.5
    $tb.FontWeight = 'SemiBold'
    $tb.Foreground = [System.Windows.Media.Brushes]::White
    $tb.HorizontalAlignment = 'Center'
    $tb.VerticalAlignment = 'Center'
    $holder.Child = $tb
    return $holder
}

Export-ModuleMember -Function Get-SoftwareIconSpec, New-SoftwareIconBadge
