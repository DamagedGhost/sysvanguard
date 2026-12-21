<#
    Icons.psm1
    Iconografia vectorial ligera (WPF Geometry) con colores de marca para el catalogo WinGet de SysVanguard.
    - 100% offline, sin descargas externas ni imagenes pesadas.
    - Escalado nitido en cualquier DPI tanto en tema Claro como Oscuro.
#>

$script:GlyphShapes = @{
    Globe      = 'M12,2 A10,10 0 1,0 22,12 A10,10 0 0,0 12,2 Z M4.2,11 H8.1 A15.5,15.5 0 0,1 9.4,5.1 A8,8 0 0,0 4.2,11 Z M12,4.1 C10.9,5.6 10.2,8.1 10.1,11 H13.9 C13.8,8.1 13.1,5.6 12,4.1 Z M14.6,5.1 A15.5,15.5 0 0,1 15.9,11 H19.8 A8,8 0 0,0 14.6,5.1 Z M4.2,13 A8,8 0 0,0 9.4,18.9 A15.5,15.5 0 0,1 8.1,13 Z M12,19.9 C13.1,18.4 13.8,15.9 13.9,13 H10.1 C10.2,15.9 10.9,18.4 12,19.9 Z M14.6,18.9 A8,8 0 0,0 19.8,13 H15.9 A15.5,15.5 0 0,1 14.6,18.9 Z'
    Flame      = 'M13.5,2 C13.5,2 18.5,6 18.5,11.5 C18.5,16.2 15.4,20 11.5,20 C7.6,20 4.5,16.8 4.5,12.7 C4.5,10 6,7.6 8,6.3 C7.7,8.5 9,10.2 10.6,10.4 C9.9,7.6 11.1,4.2 13.5,2 Z'
    Zen        = 'M12,2 A10,10 0 1,0 22,12 A10,10 0 0,0 12,2 Z M12,5.5 A6.5,6.5 0 1,1 5.5,12 A6.5,6.5 0 0,1 12,5.5 Z M12,9 A3,3 0 1,0 15,12 A3,3 0 0,0 12,9 Z'
    Onion      = 'M12,2 C10.5,4.2 7,6.8 7,12.2 A5,5 0 0,0 17,12.2 C17,6.8 13.5,4.2 12,2 Z M12,7.2 C13.3,8.8 14.5,10.4 14.5,12.4 A2.5,2.5 0 0,1 9.5,12.4 C9.5,10.4 10.7,8.8 12,7.2 Z'
    Shield     = 'M12,2 L4,5.5 V11.5 C4,16.8 7.4,21.5 12,22.8 C16.6,21.5 20,16.8 20,11.5 V5.5 L12,2 Z M10.6,16.2 L7.2,12.8 L8.6,11.4 L10.6,13.4 L15.4,8.6 L16.8,10 L10.6,16.2 Z'
    Compass    = 'M12,2 A10,10 0 1,0 22,12 A10,10 0 0,0 12,2 Z M14.3,14.3 L7.5,16.5 L9.7,9.7 L16.5,7.5 L14.3,14.3 Z'
    Archive    = 'M3,4 H21 V8 H3 V4 Z M5,9 H19 V20 H5 V9 Z M10,12 V14 H14 V12 H10 Z'
    Document   = 'M6,2 H14 L19,7 V21 H6 V2 Z M13,3.5 V8 H17.5 L13,3.5 Z M8.5,11 V13 H16.5 V11 H8.5 Z M8.5,15 V17 H14.5 V15 H8.5 Z'
    Camera     = 'M9,3 L7.3,5 H4 V19 H20 V5 H16.7 L15,3 H9 Z M12,7.5 A4.5,4.5 0 1,1 7.5,12 A4.5,4.5 0 0,1 12,7.5 Z'
    Search     = 'M10.5,3 A7.5,7.5 0 1,0 15.2,16.3 L20,21.1 L21.4,19.7 L16.6,14.9 A7.5,7.5 0 0,0 10.5,3 Z M10.5,5.5 A5,5 0 1,1 5.5,10.5 A5,5 0 0,1 10.5,5.5 Z'
    Grid       = 'M3,3 H11 V11 H3 V3 Z M13,3 H21 V11 H13 V3 Z M3,13 H11 V21 H3 V13 Z M13,13 H21 V21 H13 V13 Z'
    Eye        = 'M12,5 C6.5,5 2.2,8.4 1,12 C2.2,15.6 6.5,19 12,19 C17.5,19 21.8,15.6 23,12 C21.8,8.4 17.5,5 12,5 Z M12,8.2 A3.8,3.8 0 1,1 8.2,12 A3.8,3.8 0 0,1 12,8.2 Z'
    Send       = 'M2,21 L22,12 L2,3 L2,10 L16,12 L2,14 L2,21 Z'
    Pie        = 'M11,2 V13 H22 A10,10 0 1,1 11,2 Z M13,2.2 A9.8,9.8 0 0,1 21.8,11 H13 V2.2 Z'
    Trash      = 'M9,3 V4 H4 V6 H20 V4 H15 V3 H9 Z M6,8 V20 H18 V8 H6 Z M9.5,10.5 H11 V17.5 H9.5 V10.5 Z M13,10.5 H14.5 V17.5 H13 V10.5 Z'
    Drive      = 'M4,3 H20 V21 H4 V3 Z M7,6 V11 H17 V6 H7 Z M8,16 A1.5,1.5 0 1,0 9.5,17.5 A1.5,1.5 0 0,0 8,16 Z M13,16.7 H17 V18.2 H13 V16.7 Z'
    Chip       = 'M9,2 V4 H7 V6 H4 V8 H2 V10 H4 V14 H2 V16 H4 V18 H7 V20 H9 V22 H11 V20 H13 V22 H15 V20 H17 V18 H20 V16 H22 V14 H20 V10 H22 V8 H20 V6 H17 V4 H15 V2 H13 V4 H11 V2 H9 Z M8,8 H16 V16 H8 V8 Z'
    Gauge      = 'M12,3 A9,9 0 0,0 3,12 C3,15.4 4.8,18.3 7.5,19.8 L8.6,18 A7,7 0 1,1 15.4,18 L16.5,19.8 C19.2,18.3 21,15.4 21,12 A9,9 0 0,0 12,3 Z M15.5,8.5 L10.8,12.2 A1.8,1.8 0 1,0 12.8,14.2 L15.5,8.5 Z'
    Pulse      = 'M2,13 H6.5 L9.5,5 L14,19 L17.2,11 L19,13 H22 V11 H19.8 L17,8 L14,15.2 L9.6,1.5 L5.3,11 H2 V13 Z'
    Network    = 'M12,3 A3,3 0 1,0 15,6 A3,3 0 0,0 12,3 Z M5,15 A3,3 0 1,0 8,18 A3,3 0 0,0 5,15 Z M19,15 A3,3 0 1,0 22,18 A3,3 0 0,0 19,15 Z M11,8.8 V12 H6 V14.5 H8 V13.5 H16 V14.5 H18 V12 H13 V8.8 H11 Z'
    Cube       = 'M12,2 L3,7 V17 L12,22 L21,17 V7 L12,2 Z M12,4.3 L18.5,7.9 L12,11.5 L5.5,7.9 L12,4.3 Z M5,9.8 L11,13.1 V19.3 L5,15.9 V9.8 Z M13,13.1 L19,9.8 V15.9 L13,19.3 V13.1 Z'
    Git        = 'M7,3 A2.5,2.5 0 0,0 6,7.8 V16.2 A2.5,2.5 0 1,0 8,16.2 V13 H14 A3,3 0 0,0 17,10 V8.8 A2.5,2.5 0 1,0 15,8.8 V10 A1,1 0 0,1 14,11 H8 V7.8 A2.5,2.5 0 0,0 7,3 Z'
    Code       = 'M8.7,16.6 L4.1,12 L8.7,7.4 L7.3,6 L1.3,12 L7.3,18 L8.7,16.6 Z M15.3,16.6 L19.9,12 L15.3,7.4 L16.7,6 L22.7,12 L16.7,18 L15.3,16.6 Z'
    Terminal   = 'M3,4 H21 V20 H3 V4 Z M6.5,8.5 L10,12 L6.5,15.5 L8,17 L13,12 L8,7 L6.5,8.5 Z M13,15 V17 H18 V15 H13 Z'
    Rocket     = 'M14,2 C14,2 19.5,2.5 21.5,4.5 C19.5,10 15.5,14 11.5,16.5 L7.5,12.5 C10,8.5 14,4.5 14,2 Z M5.5,13.5 L10.5,18.5 L6.5,20.5 L3.5,17.5 L5.5,13.5 Z'
    Coffee     = 'M4,8 H17 V14 A5,5 0 0,1 12,19 H9 A5,5 0 0,1 4,14 V8 Z M17,9.5 H19.5 A2,2 0 0,1 19.5,13.5 H17 V15 H19.5 A3.5,3.5 0 0,0 19.5,8 H17 V9.5 Z M4,20.5 H18 V22 H4 V20.5 Z M8,3 H9.5 V6.5 H8 V3 Z M12,3 H13.5 V6.5 H12 V3 Z'
    Cloud      = 'M17.5,19 H7 A5,5 0 0,1 6.5,9.1 A6.5,6.5 0 0,1 19.2,10.8 A4.2,4.2 0 0,1 17.5,19 Z'
    Containers = 'M3,13 H21 C20.5,17.8 16.8,20.5 11.5,20.5 C6.2,20.5 3.2,17.5 3,13 Z M5,9.5 H8.5 V12 H5 V9.5 Z M9.5,9.5 H13 V12 H9.5 V9.5 Z M14,9.5 H17.5 V12 H14 V9.5 Z M9.5,6 H13 V8.5 H9.5 V6 Z'
    Database   = 'M12,3 C7,3 3,4.8 3,7 V17 C3,19.2 7,21 12,21 C17,21 21,19.2 21,17 V7 C21,4.8 17,3 12,3 Z M12,5 C15.9,5 18.8,6.1 18.8,7 C18.8,7.9 15.9,9 12,9 C8.1,9 5.2,7.9 5.2,7 C5.2,6.1 8.1,5 12,5 Z M5.2,11.5 C6.9,12.5 9.3,13 12,13 C14.7,13 17.1,12.5 18.8,11.5 V14 C18.8,14.9 15.9,16 12,16 C8.1,16 5.2,14.9 5.2,14 V11.5 Z'
    Gamepad    = 'M6.5,7 H17.5 A4.5,4.5 0 0,1 21.8,12.8 L20.7,17.2 A2.3,2.3 0 0,1 16.8,18.2 L14.5,15.5 H9.5 L7.2,18.2 A2.3,2.3 0 0,1 3.3,17.2 L2.2,12.8 A4.5,4.5 0 0,1 6.5,7 Z M7,9.5 V11 H5.5 V12.5 H7 V14 H8.5 V12.5 H10 V11 H8.5 V9.5 H7 Z M15.5,10 A1.2,1.2 0 1,0 16.7,11.2 A1.2,1.2 0 0,0 15.5,10 Z M18,12 A1.2,1.2 0 1,0 19.2,13.2 A1.2,1.2 0 0,0 18,12 Z'
    Chat       = 'M4,4 H20 A2,2 0 0,1 22,6 V15 A2,2 0 0,1 20,17 H8 L3,21 V6 A2,2 0 0,1 4,4 Z M8.5,9.5 A1.5,1.5 0 1,0 10,11 A1.5,1.5 0 0,0 8.5,9.5 Z M15.5,9.5 A1.5,1.5 0 1,0 17,11 A1.5,1.5 0 0,0 15.5,9.5 Z'
    Music      = 'M12,3 V13.6 A3.5,3.5 0 1,0 14,16.8 V7 H19 V3 H12 Z'
    Broadcast  = 'M12,2 A10,10 0 1,0 22,12 A10,10 0 0,0 12,2 Z M10,8.5 L16,12 L10,15.5 V8.5 Z'
    Cone       = 'M12,3 L6.5,19 H4 V21 H20 V19 H17.5 L12,3 Z M9.8,13 H14.2 L15.2,16 H8.8 L9.8,13 Z'
    Palette    = 'M12,3 A9,9 0 0,0 3,12 A9,9 0 0,0 12,21 A2,2 0 0,0 14,19 C14,18.4 13.8,18 13.5,17.6 C13.2,17.2 13.5,16.5 14.2,16.5 H16 A5,5 0 0,0 21,11.5 C21,6.8 16.9,3 12,3 Z M7.5,11 A1.5,1.5 0 1,1 9,9.5 A1.5,1.5 0 0,1 7.5,11 Z M11,8 A1.5,1.5 0 1,1 12.5,6.5 A1.5,1.5 0 0,1 11,8 Z M15.5,9 A1.5,1.5 0 1,1 17,7.5 A1.5,1.5 0 0,1 15.5,9 Z'
    Headphones = 'M12,3 A9,9 0 0,0 3,12 V18 A2,2 0 0,0 5,20 H8 V13 H5 V12 A7,7 0 0,1 19,12 V13 H16 V20 H19 A2,2 0 0,0 21,18 V12 A9,9 0 0,0 12,3 Z'
    Lock       = 'M12,2 A5,5 0 0,0 7,7 V10 H5 V21 H19 V10 H17 V7 A5,5 0 0,0 12,2 Z M9,7 A3,3 0 0,1 15,7 V10 H9 V7 Z M12,13.5 A1.8,1.8 0 0,1 13,16.8 V18.5 H11 V16.8 A1.8,1.8 0 0,1 12,13.5 Z'
    Key        = 'M7.5,7 A4.5,4.5 0 1,0 11.7,13 H16 V15.5 H18.5 V13 H21 V10.5 H11.7 A4.5,4.5 0 0,0 7.5,7 Z M7.5,9.8 A1.7,1.7 0 1,1 5.8,11.5 A1.7,1.7 0 0,1 7.5,9.8 Z'
    Download   = 'M11,3 H13 V12.2 L16.6,8.6 L18,10 L12,16 L6,10 L7.4,8.6 L11,12.2 V3 Z M4,18 H20 V20 H4 V18 Z'
}

$script:PackageIconMap = @{
    # Navegadores (Firefox / Gecko)
    'Zen-Team.Zen-Browser'                  = @{ Color = '#F45D48'; Shape = 'Zen' }
    'Mozilla.Firefox'                       = @{ Color = '#FF7139'; Shape = 'Flame' }
    'LibreWolf.LibreWolf'                   = @{ Color = '#0098E6'; Shape = 'Shield' }
    'Ablaze.Floorp'                         = @{ Color = '#2563EB'; Shape = 'Compass' }
    'TorProject.TorBrowser'                 = @{ Color = '#7D4698'; Shape = 'Onion' }

    # Navegadores (Chromium)
    'Brave.Brave'                           = @{ Color = '#FB542B'; Shape = 'Shield' }
    'Google.Chrome'                         = @{ Color = '#1A73E8'; Shape = 'Globe' }
    'eloston.ungoogled-chromium'            = @{ Color = '#475569'; Shape = 'Globe' }
    'Vivaldi.Vivaldi'                       = @{ Color = '#EF3939'; Shape = 'Compass' }

    # Compresion y Utilidades
    '7zip.7zip'                             = @{ Color = '#334155'; Shape = 'Archive' }
    'RARLab.WinRAR'                         = @{ Color = '#7E22CE'; Shape = 'Archive' }
    'M2Team.NanaZip'                        = @{ Color = '#0284C7'; Shape = 'Archive' }
    'Giorgiotani.Peazip'                    = @{ Color = '#16A34A'; Shape = 'Archive' }
    'Notepad++.Notepad++'                   = @{ Color = '#65A30D'; Shape = 'Code' }
    'SumatraPDF.SumatraPDF'                 = @{ Color = '#D97706'; Shape = 'Document' }
    'ShareX.ShareX'                         = @{ Color = '#2563EB'; Shape = 'Camera' }
    'voidtools.Everything'                  = @{ Color = '#EA580C'; Shape = 'Search' }
    'Microsoft.PowerToys'                   = @{ Color = '#0078D4'; Shape = 'Grid' }
    'QL-Win.QuickLook'                      = @{ Color = '#7C3AED'; Shape = 'Eye' }
    'LocalSend.LocalSend'                   = @{ Color = '#0D9488'; Shape = 'Send' }

    # Forense, Diagnostico y Limpieza
    'AntibodySoftware.WizTree'              = @{ Color = '#059669'; Shape = 'Pie' }
    'WinDirStat.WinDirStat'                 = @{ Color = '#10B981'; Shape = 'Pie' }
    'Klocman.BulkCrapUninstaller'           = @{ Color = '#DC2626'; Shape = 'Trash' }
    'BleachBit.BleachBit'                   = @{ Color = '#E11D48'; Shape = 'Trash' }
    'CrystalDewWorld.CrystalDiskInfo'       = @{ Color = '#0284C7'; Shape = 'Drive' }
    'CrystalDewWorld.CrystalDiskMark'       = @{ Color = '#2563EB'; Shape = 'Gauge' }
    'CPUID.HWMonitor'                       = @{ Color = '#4F46E5'; Shape = 'Gauge' }
    'REALiX.HWiNFO'                         = @{ Color = '#0369A1'; Shape = 'Chip' }
    'CPUID.CPU-Z'                           = @{ Color = '#6D28D9'; Shape = 'Chip' }
    'TechPowerUp.GPU-Z'                     = @{ Color = '#15803D'; Shape = 'Chip' }
    'Microsoft.Sysinternals.Autoruns'       = @{ Color = '#0078D4'; Shape = 'Shield' }
    'Microsoft.Sysinternals.ProcessExplorer'= @{ Color = '#0369A1'; Shape = 'Pulse' }
    'Microsoft.Sysinternals.ProcessMonitor' = @{ Color = '#1D4ED8'; Shape = 'Pulse' }
    'Microsoft.Sysinternals.TCPView'        = @{ Color = '#0284C7'; Shape = 'Network' }
    'WiresharkFoundation.Wireshark'         = @{ Color = '#0369A1'; Shape = 'Network' }
    'Insecure.Nmap'                         = @{ Color = '#334155'; Shape = 'Eye' }
    'Microsoft.VCRedist.2015+.x64'          = @{ Color = '#5B21B6'; Shape = 'Cube' }

    # Programacion, Runtimes y Cloud
    'Git.Git'                               = @{ Color = '#F05032'; Shape = 'Git' }
    'GitHub.cli'                            = @{ Color = '#24292F'; Shape = 'Terminal' }
    'Microsoft.VisualStudioCode'            = @{ Color = '#007ACC'; Shape = 'Code' }
    'Microsoft.WindowsTerminal'             = @{ Color = '#334155'; Shape = 'Terminal' }
    'Starship.Starship'                     = @{ Color = '#DB2777'; Shape = 'Rocket' }
    'OpenJS.NodeJS.LTS'                     = @{ Color = '#4F9A3E'; Shape = 'Cube' }
    'Python.Python.3.12'                    = @{ Color = '#3776AB'; Shape = 'Code' }
    'Python.Python.3.13'                    = @{ Color = '#2B5B84'; Shape = 'Code' }
    'EclipseAdoptium.Temurin.21.JDK'        = @{ Color = '#EA580C'; Shape = 'Coffee' }
    'Oracle.JDK.21'                         = @{ Color = '#C2410C'; Shape = 'Coffee' }
    'GoLang.Go'                             = @{ Color = '#0097BD'; Shape = 'Code' }
    'Rustlang.Rustup'                       = @{ Color = '#B45309'; Shape = 'Chip' }
    'Microsoft.DotNet.SDK.8'                = @{ Color = '#512BD4'; Shape = 'Cube' }
    'Amazon.AWSCLI'                         = @{ Color = '#D97706'; Shape = 'Cloud' }
    'Docker.DockerDesktop'                  = @{ Color = '#2496ED'; Shape = 'Containers' }
    'Postman.Postman'                       = @{ Color = '#FF6C37'; Shape = 'Rocket' }
    'DBeaver.DBeaver.Community'             = @{ Color = '#785549'; Shape = 'Database' }

    # Gaming, Comunicacion y Ligeras
    'Valve.Steam'                           = @{ Color = '#1B2838'; Shape = 'Gamepad' }
    'EpicGames.EpicGamesLauncher'           = @{ Color = '#334155'; Shape = 'Gamepad' }
    'Playnite.Playnite'                     = @{ Color = '#EA580C'; Shape = 'Gamepad' }
    'Discord.Discord'                       = @{ Color = '#5865F2'; Shape = 'Chat' }
    'Vencord.Vesktop'                       = @{ Color = '#DB2777'; Shape = 'Chat' }
    'Spotify.Spotify'                       = @{ Color = '#16A34A'; Shape = 'Music' }
    'KRTirtho.Spotube'                      = @{ Color = '#059669'; Shape = 'Music' }
    'OBSProject.OBSStudio'                  = @{ Color = '#374151'; Shape = 'Broadcast' }

    # Multimedia, Seguridad y Red
    'VideoLAN.VLC'                          = @{ Color = '#EA580C'; Shape = 'Cone' }
    'TheDocumentFoundation.LibreOffice'     = @{ Color = '#15803D'; Shape = 'Document' }
    'GIMP.GIMP.3'                           = @{ Color = '#4B5563'; Shape = 'Palette' }
    'Audacity.Audacity'                     = @{ Color = '#1D4ED8'; Shape = 'Headphones' }
    'Bitwarden.Bitwarden'                   = @{ Color = '#175DDC'; Shape = 'Lock' }
    'KeePassXCTeam.KeePassXC'               = @{ Color = '#65A30D'; Shape = 'Key' }
    'Tailscale.Tailscale'                   = @{ Color = '#0F172A'; Shape = 'Network' }
    'qBittorrent.qBittorrent'               = @{ Color = '#2563EB'; Shape = 'Download' }
}

function Get-SoftwareIconSpec {
    param(
        [string]$PackageId = "",
        [string]$Category = ""
    )

    if ($PackageId -and $script:PackageIconMap.ContainsKey($PackageId)) {
        $entry = $script:PackageIconMap[$PackageId]
        return @{
            Color = $entry.Color
            Path  = $script:GlyphShapes[$entry.Shape]
        }
    }

    if ($Category -match '(?i)navegador') { return @{ Color = '#2563EB'; Path = $script:GlyphShapes['Globe'] } }
    if ($Category -match '(?i)forense|diagnostico') { return @{ Color = '#0284C7'; Path = $script:GlyphShapes['Pulse'] } }
    if ($Category -match '(?i)programacion|cloud') { return @{ Color = '#4F46E5'; Path = $script:GlyphShapes['Code'] } }
    if ($Category -match '(?i)gaming|comunicacion') { return @{ Color = '#7C3AED'; Path = $script:GlyphShapes['Gamepad'] } }
    if ($Category -match '(?i)multimedia|seguridad') { return @{ Color = '#0D9488'; Path = $script:GlyphShapes['Shield'] } }
    return @{ Color = '#475569'; Path = $script:GlyphShapes['Cube'] }
}

function New-SoftwareIconBadge {
    param(
        [string]$PackageId = "",
        [string]$Category = ""
    )

    Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase -ErrorAction SilentlyContinue
    $spec = Get-SoftwareIconSpec -PackageId $PackageId -Category $Category

    $badge = New-Object System.Windows.Controls.Border
    $badge.Width = 22
    $badge.Height = 22
    $badge.CornerRadius = New-Object System.Windows.CornerRadius(5)
    $badge.Margin = New-Object System.Windows.Thickness(4, 0, 8, 0)
    $badge.VerticalAlignment = 'Center'
    $bgColor = [System.Windows.Media.ColorConverter]::ConvertFromString($spec.Color)
    $badge.Background = New-Object System.Windows.Media.SolidColorBrush($bgColor)

    $pathShape = New-Object System.Windows.Shapes.Path
    $pathShape.Data = [System.Windows.Media.Geometry]::Parse($spec.Path)
    $pathShape.Fill = [System.Windows.Media.Brushes]::White
    $pathShape.Stretch = 'Uniform'
    $pathShape.Width = 12.5
    $pathShape.Height = 12.5
    $pathShape.HorizontalAlignment = 'Center'
    $pathShape.VerticalAlignment = 'Center'

    $badge.Child = $pathShape
    return $badge
}

Export-ModuleMember -Function Get-SoftwareIconSpec, New-SoftwareIconBadge
