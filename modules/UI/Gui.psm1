<#
    Gui.psm1
    Interfaz Grafica Nativa (WPF / XAML) estilo WinUtil para SysVanguard.
    - Ejecucion asincrona real mediante Runspace en segundo plano + DispatcherTimer:
      la ventana NUNCA se congela ("No responde") durante el Benchmark de 60s, Defender Scan
      ni al crear Puntos de Restauracion o aplicar Tweaks.
    - Proteccion contra doble clic, barra de progreso indeterminada y boton de Cancelacion limpia.
    - Escapado seguro XML para XAML y relanzamiento STA con -File libre de inyeccion.
#>

if (-not (Get-Command ConvertTo-XmlSafe -ErrorAction SilentlyContinue)) {
    $coreStorage = Join-Path (Split-Path -Parent $PSScriptRoot) "Core\Storage.psm1"
    if (Test-Path -LiteralPath $coreStorage) {
        Import-Module $coreStorage -Force -WarningAction SilentlyContinue
    }
}

function Show-SysVanguardGui {
    param(
        [string]$ScriptVersion = "0.8.1"
    )

    $rootDir = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)

    # WPF requiere hilo STA. Si se invoco desde un host MTA, relanzar de forma segura con -File (sin interpolacion -Command)
    if ([System.Threading.Thread]::CurrentThread.ApartmentState -ne 'STA') {
        Write-Host "Iniciando ventana WPF en hilo STA..." -ForegroundColor Cyan
        $entryScript = Join-Path $rootDir "sysvanguard.ps1"
        & powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -File $entryScript -Gui
        return
    }

    Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase

    $safeVerXml  = [System.Security.SecurityElement]::Escape([string]$ScriptVersion)
    $safeHostXml = [System.Security.SecurityElement]::Escape([string]$env:COMPUTERNAME)

    [xml]$xaml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="SysVanguard v$safeVerXml - Suite Tecnica Windows (GUI)"
        Width="1140" Height="760" MinWidth="960" MinHeight="640"
        WindowStartupLocation="CenterScreen"
        Background="#141619" Foreground="#E6EDF3"
        FontFamily="Segoe UI">

    <Window.Resources>
        <Style x:Key="NavTabButton" TargetType="Button">
            <Setter Property="Background" Value="#21262D"/>
            <Setter Property="Foreground" Value="#E6EDF3"/>
            <Setter Property="BorderBrush" Value="#30363D"/>
            <Setter Property="BorderThickness" Value="1"/>
            <Setter Property="Padding" Value="18,8"/>
            <Setter Property="Margin" Value="0,0,8,0"/>
            <Setter Property="FontSize" Value="13"/>
            <Setter Property="FontWeight" Value="SemiBold"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border x:Name="Bd" Background="{TemplateBinding Background}"
                                BorderBrush="{TemplateBinding BorderBrush}"
                                BorderThickness="{TemplateBinding BorderThickness}"
                                CornerRadius="5" Padding="{TemplateBinding Padding}">
                            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsEnabled" Value="False">
                                <Setter TargetName="Bd" Property="Opacity" Value="0.45"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <Style x:Key="ActionButton" TargetType="Button">
            <Setter Property="Background" Value="#238636"/>
            <Setter Property="Foreground" Value="White"/>
            <Setter Property="BorderBrush" Value="#2EA043"/>
            <Setter Property="BorderThickness" Value="1"/>
            <Setter Property="Padding" Value="14,7"/>
            <Setter Property="Margin" Value="4"/>
            <Setter Property="FontSize" Value="12.5"/>
            <Setter Property="FontWeight" Value="SemiBold"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border x:Name="Bd" Background="{TemplateBinding Background}"
                                BorderBrush="{TemplateBinding BorderBrush}"
                                BorderThickness="{TemplateBinding BorderThickness}"
                                CornerRadius="4" Padding="{TemplateBinding Padding}">
                            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsEnabled" Value="False">
                                <Setter TargetName="Bd" Property="Opacity" Value="0.45"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <Style x:Key="SecondaryButton" TargetType="Button" BasedOn="{StaticResource ActionButton}">
            <Setter Property="Background" Value="#21262D"/>
            <Setter Property="BorderBrush" Value="#30363D"/>
            <Setter Property="Foreground" Value="#C9D1D9"/>
        </Style>

        <Style x:Key="DangerButton" TargetType="Button" BasedOn="{StaticResource ActionButton}">
            <Setter Property="Background" Value="#9E6A03"/>
            <Setter Property="BorderBrush" Value="#D29922"/>
            <Setter Property="Foreground" Value="White"/>
        </Style>

        <Style TargetType="CheckBox">
            <Setter Property="Foreground" Value="#E6EDF3"/>
            <Setter Property="FontSize" Value="12.5"/>
            <Setter Property="Margin" Value="0,5,0,5"/>
            <Setter Property="VerticalContentAlignment" Value="Center"/>
        </Style>
    </Window.Resources>

    <Grid>
        <Grid.RowDefinitions>
            <RowDefinition Height="64"/>
            <RowDefinition Height="*"/>
            <RowDefinition Height="42"/>
        </Grid.RowDefinitions>

        <!-- BARRA SUPERIOR ESTILO WINUTIL -->
        <Border Grid.Row="0" Background="#161B22" BorderBrush="#30363D" BorderThickness="0,0,0,1" Padding="18,0">
            <Grid>
                <Grid.ColumnDefinitions>
                    <ColumnDefinition Width="Auto"/>
                    <ColumnDefinition Width="*"/>
                    <ColumnDefinition Width="Auto"/>
                </Grid.ColumnDefinitions>

                <StackPanel Grid.Column="0" Orientation="Horizontal" VerticalAlignment="Center" Margin="0,0,28,0">
                    <TextBlock Text="SYSVANGUARD" FontSize="18" FontWeight="Bold" Foreground="#58A6FF" VerticalAlignment="Center"/>
                    <Border Background="#1F6FEB" CornerRadius="4" Padding="6,2" Margin="8,0,0,0" VerticalAlignment="Center">
                        <TextBlock Text="v$safeVerXml GUI" FontSize="11" FontWeight="SemiBold" Foreground="White"/>
                    </Border>
                </StackPanel>

                <StackPanel Grid.Column="1" Orientation="Horizontal" VerticalAlignment="Center">
                    <Button x:Name="BtnTabSondeo" Content="1. Sondeo y Benchmark" Style="{StaticResource NavTabButton}" Background="#1F6FEB" BorderBrush="#388BFD"/>
                    <Button x:Name="BtnTabTweaks" Content="2. Tweaks y Perfiles (3 Niveles)" Style="{StaticResource NavTabButton}"/>
                    <Button x:Name="BtnTabComparativa" Content="3. Comparativa Antes / Ahora" Style="{StaticResource NavTabButton}"/>
                </StackPanel>

                <StackPanel Grid.Column="2" VerticalAlignment="Center" HorizontalAlignment="Right">
                    <TextBlock x:Name="TxtMachineInfo" Text="Equipo: $safeHostXml" FontSize="12" Foreground="#8B949E" HorizontalAlignment="Right"/>
                    <TextBlock x:Name="TxtProfileSummary" Text="Detectando estado..." FontSize="11" Foreground="#58A6FF" HorizontalAlignment="Right"/>
                </StackPanel>
            </Grid>
        </Border>

        <!-- CONTENEDOR CENTRAL DE VISTAS -->
        <Grid Grid.Row="1" Margin="16">

            <!-- VISTA 1: SONDEO, DIAGNOSTICO Y BENCHMARK PASIVO -->
            <Grid x:Name="ViewSondeo" Visibility="Visible">
                <Grid.ColumnDefinitions>
                    <ColumnDefinition Width="420"/>
                    <ColumnDefinition Width="16"/>
                    <ColumnDefinition Width="*"/>
                </Grid.ColumnDefinitions>

                <Border Grid.Column="0" Background="#161B22" BorderBrush="#30363D" BorderThickness="1" CornerRadius="6" Padding="16">
                    <StackPanel>
                        <TextBlock Text="ETAPAS DE TRABAJO (SELECCION RAPIDA)" FontSize="13" FontWeight="Bold" Foreground="#58A6FF" Margin="0,0,0,8"/>
                        <TextBlock Text="Elige un flujo preconfigurado o marca las casillas a medida:" FontSize="11.5" Foreground="#8B949E" Margin="0,0,0,10"/>

                        <UniformGrid Columns="2" Margin="0,0,0,14">
                            <Button x:Name="BtnPresetEntrada" Content="Recepcion (Entrada)" Style="{StaticResource SecondaryButton}" ToolTip="Activa todos los modulos + Benchmark para fijar la linea base Antes"/>
                            <Button x:Name="BtnPresetSalida" Content="Entrega (Salida)" Style="{StaticResource SecondaryButton}" ToolTip="Auditoria post-mantenimiento + Benchmark para comparar contra Entrada"/>
                            <Button x:Name="BtnPresetRapido" Content="Chequeo Express (10s)" Style="{StaticResource SecondaryButton}" ToolTip="Diagnostico rapido sin esperas de Defender ni Benchmark"/>
                            <Button x:Name="BtnPresetSoloBm" Content="Solo Benchmark Reposo" Style="{StaticResource SecondaryButton}" ToolTip="Unicamente medicion pasiva de CPU, RAM y procesos de fondo"/>
                        </UniformGrid>

                        <Separator Background="#30363D" Margin="0,4,0,12"/>

                        <TextBlock Text="MODULOS DE AUDITORIA A EJECUTAR" FontSize="13" FontWeight="Bold" Foreground="#7EE787" Margin="0,0,0,8"/>
                        <CheckBox x:Name="ChkHardware" Content="Hardware, Discos, Contadores SMART y Bateria" IsChecked="True"/>
                        <CheckBox x:Name="ChkNetwork" Content="Red, Servidores DNS, Proxy y Archivo hosts" IsChecked="True"/>
                        <CheckBox x:Name="ChkPersistence" Content="Persistencia (Arranque, Tareas, Scripts y Firmas)" IsChecked="True"/>
                        <CheckBox x:Name="ChkAntivirus" Content="Antivirus Instalado (Estado y Firmas decodificadas)" IsChecked="True"/>
                        <CheckBox x:Name="ChkSystemState" Content="Estado del Sistema, Eventos Criticos (7d) y Apps" IsChecked="True"/>
                        <CheckBox x:Name="ChkDefender" Content="Escaneo Rapido con Windows Defender (MpCmdRun)" IsChecked="False"/>
                        <CheckBox x:Name="ChkBenchmark" Content="Benchmark Pasivo en Reposo (60 seg Stand-by)" IsChecked="False"/>
                        <CheckBox x:Name="ChkRestorePoint" Content="Crear Punto de Restauracion antes de iniciar" IsChecked="False"/>

                        <Separator Background="#30363D" Margin="0,12,0,12"/>

                        <StackPanel Orientation="Horizontal" VerticalAlignment="Center" Margin="0,0,0,12">
                            <TextBlock Text="Etiqueta de corrida:" VerticalAlignment="Center" Width="125" Foreground="#C9D1D9"/>
                            <ComboBox x:Name="CmbEtiqueta" Width="220" SelectedIndex="0" Padding="6,4">
                                <ComboBoxItem Content="Diagnostico Rapido"/>
                                <ComboBoxItem Content="Entrada (Antes)"/>
                                <ComboBoxItem Content="Salida (Despues)"/>
                                <ComboBoxItem Content="Personalizado"/>
                            </ComboBox>
                        </StackPanel>

                        <Button x:Name="BtnEjecutarSondeo" Content="EJECUTAR SONDEO Y GENERAR REPORTE HTML" Style="{StaticResource ActionButton}" Height="40" FontSize="13" Margin="0,6,0,0"/>
                    </StackPanel>
                </Border>

                <Border Grid.Column="2" Background="#161B22" BorderBrush="#30363D" BorderThickness="1" CornerRadius="6" Padding="16">
                    <Grid>
                        <Grid.RowDefinitions>
                            <RowDefinition Height="Auto"/>
                            <RowDefinition Height="*"/>
                        </Grid.RowDefinitions>
                        <TextBlock Grid.Row="0" Text="REGISTRO DE ACTIVIDAD EN SEGUNDO PLANO (SIN BLOQUEO DE UI)" FontSize="13" FontWeight="Bold" Foreground="#58A6FF" Margin="0,0,0,10"/>
                        <TextBox x:Name="TxtLogSondeo" Grid.Row="1" Background="#0D1117" Foreground="#7EE787" BorderBrush="#30363D"
                                 FontFamily="Consolas" FontSize="12" IsReadOnly="True" TextWrapping="Wrap"
                                 VerticalScrollBarVisibility="Auto" Padding="10"
                                 Text="Listo. Selecciona un flujo a la izquierda (ej. Recepcion, Entrega o Chequeo Express) y presiona 'Ejecutar Sondeo'."/>
                    </Grid>
                </Border>
            </Grid>

            <!-- VISTA 2: TWEAKS Y PERFILES (ESTILO WINUTIL 2 COLUMNAS) -->
            <Grid x:Name="ViewTweaks" Visibility="Collapsed">
                <Grid.RowDefinitions>
                    <RowDefinition Height="Auto"/>
                    <RowDefinition Height="*"/>
                    <RowDefinition Height="Auto"/>
                </Grid.RowDefinitions>

                <Border Grid.Row="0" Background="#161B22" BorderBrush="#30363D" BorderThickness="1" CornerRadius="6" Padding="12,8" Margin="0,0,0,12">
                    <Grid>
                        <Grid.ColumnDefinitions>
                            <ColumnDefinition Width="Auto"/>
                            <ColumnDefinition Width="*"/>
                            <ColumnDefinition Width="Auto"/>
                        </Grid.ColumnDefinitions>
                        <StackPanel Grid.Column="0" Orientation="Horizontal" VerticalAlignment="Center">
                            <TextBlock Text="Seleccion Rapida:" FontWeight="Bold" Foreground="#58A6FF" VerticalAlignment="Center" Margin="0,0,10,0"/>
                            <Button x:Name="BtnSelSeguros" Content="Marcar Faltantes Nivel 1 (Seguros)" Style="{StaticResource SecondaryButton}" ToolTip="Marca unicamente los ajustes Seguros que aun estan INACTIVOS en tu PC"/>
                            <Button x:Name="BtnSelMedio" Content="Marcar Faltantes Nivel 2 (Medio)" Style="{StaticResource SecondaryButton}" ToolTip="Marca unicamente los ajustes de Riesgo Medio que aun estan INACTIVOS"/>
                            <Button x:Name="BtnSelActivos" Content="Marcar Activos (Para Revertir)" Style="{StaticResource SecondaryButton}" ToolTip="Marca todos los tweaks actualmente ACTIVOS por si deseas revertirlos"/>
                            <Button x:Name="BtnSelNinguno" Content="Desmarcar Todos" Style="{StaticResource SecondaryButton}"/>
                        </StackPanel>
                        <Button x:Name="BtnRefrescarTweaks" Grid.Column="2" Content="Refrescar Estado Real del PC" Style="{StaticResource SecondaryButton}"/>
                    </Grid>
                </Border>

                <Grid Grid.Row="1">
                    <Grid.ColumnDefinitions>
                        <ColumnDefinition Width="*"/>
                        <ColumnDefinition Width="14"/>
                        <ColumnDefinition Width="*"/>
                    </Grid.ColumnDefinitions>

                    <Border Grid.Column="0" Background="#161B22" BorderBrush="#30363D" BorderThickness="1" CornerRadius="6" Padding="14">
                        <Grid>
                            <Grid.RowDefinitions>
                                <RowDefinition Height="Auto"/>
                                <RowDefinition Height="*"/>
                            </Grid.RowDefinitions>
                            <StackPanel Grid.Row="0" Margin="0,0,0,10">
                                <TextBlock x:Name="HdrNivel1" Text="NIVEL 1: SEGUROS (ESENCIALES - CERO RIESGO)" FontSize="13.5" FontWeight="Bold" Foreground="#7EE787"/>
                                <TextBlock Text="Las casillas empiezan desmarcadas: marca SOLO los ajustes que quieras Aplicar o Revertir ahora." FontSize="11" Foreground="#8B949E" TextWrapping="Wrap"/>
                            </StackPanel>
                            <ScrollViewer Grid.Row="1" VerticalScrollBarVisibility="Auto">
                                <StackPanel x:Name="PanelTweaksSeguros"/>
                            </ScrollViewer>
                        </Grid>
                    </Border>

                    <Grid Grid.Column="2">
                        <Grid.RowDefinitions>
                            <RowDefinition Height="*"/>
                            <RowDefinition Height="12"/>
                            <RowDefinition Height="*"/>
                        </Grid.RowDefinitions>

                        <Border Grid.Row="0" Background="#161B22" BorderBrush="#30363D" BorderThickness="1" CornerRadius="6" Padding="14">
                            <Grid>
                                <Grid.RowDefinitions>
                                    <RowDefinition Height="Auto"/>
                                    <RowDefinition Height="*"/>
                                </Grid.RowDefinitions>
                                <StackPanel Grid.Row="0" Margin="0,0,0,8">
                                    <TextBlock x:Name="HdrNivel2" Text="NIVEL 2: RIESGO MEDIO (AVANZADOS / TELEMETRIA)" FontSize="13.5" FontWeight="Bold" Foreground="#D29922"/>
                                    <TextBlock Text="Pueden mostrar avisos de 'administrado por tu organizacion' u ocultar el panel de Widgets." FontSize="11" Foreground="#8B949E" TextWrapping="Wrap"/>
                                </StackPanel>
                                <ScrollViewer Grid.Row="1" VerticalScrollBarVisibility="Auto">
                                    <StackPanel x:Name="PanelTweaksMedio"/>
                                </ScrollViewer>
                            </Grid>
                        </Border>

                        <Border Grid.Row="2" Background="#161B22" BorderBrush="#30363D" BorderThickness="1" CornerRadius="6" Padding="14">
                            <Grid>
                                <Grid.RowDefinitions>
                                    <RowDefinition Height="Auto"/>
                                    <RowDefinition Height="*"/>
                                </Grid.RowDefinitions>
                                <StackPanel Grid.Row="0" Margin="0,0,0,8">
                                    <TextBlock x:Name="HdrNivel3" Text="NIVEL 3: RIESGO CRITICO (PRECAUCION)" FontSize="13.5" FontWeight="Bold" Foreground="#F85149"/>
                                    <TextBlock Text="Pueden afectar notificaciones en segundo plano (WhatsApp/Alarmas), Microsoft Store o limpieza DISM." FontSize="11" Foreground="#8B949E" TextWrapping="Wrap"/>
                                </StackPanel>
                                <ScrollViewer Grid.Row="1" VerticalScrollBarVisibility="Auto">
                                    <StackPanel x:Name="PanelTweaksCritico"/>
                                </ScrollViewer>
                            </Grid>
                        </Border>
                    </Grid>
                </Grid>

                <Border Grid.Row="2" Background="#161B22" BorderBrush="#30363D" BorderThickness="1" CornerRadius="6" Padding="12,10" Margin="0,12,0,0">
                    <Grid>
                        <Grid.ColumnDefinitions>
                            <ColumnDefinition Width="*"/>
                            <ColumnDefinition Width="Auto"/>
                        </Grid.ColumnDefinitions>
                        <TextBlock x:Name="TxtTweaksHint" Grid.Column="0" VerticalAlignment="Center" Foreground="#8B949E" FontSize="12" TextTrimming="CharacterEllipsis" Margin="0,0,10,0"
                                   Text="Pasa el cursor sobre cualquier ajuste para leer su descripcion tecnica y advertencias."/>
                        <StackPanel Grid.Column="1" Orientation="Horizontal">
                            <Button x:Name="BtnAplicarTweaks" Content="Aplicar Marcados (0)" Style="{StaticResource ActionButton}"/>
                            <Button x:Name="BtnRevertirTweaks" Content="Revertir Marcados (0)" Style="{StaticResource DangerButton}"/>
                            <Button x:Name="BtnRevertirTodo" Content="EMERGENCIA: Revertir TODO a Original" Style="{StaticResource DangerButton}" Background="#B62324" BorderBrush="#F85149"/>
                        </StackPanel>
                    </Grid>
                </Border>
            </Grid>

            <!-- VISTA 3: COMPARATIVA ANTES VS AHORA E HISTORIAL -->
            <Grid x:Name="ViewComparativa" Visibility="Collapsed">
                <Grid.RowDefinitions>
                    <RowDefinition Height="Auto"/>
                    <RowDefinition Height="*"/>
                    <RowDefinition Height="12"/>
                    <RowDefinition Height="*"/>
                </Grid.RowDefinitions>

                <StackPanel Grid.Row="0" Orientation="Horizontal" Margin="0,0,0,10">
                    <TextBlock Text="COMPARATIVA ESTADISTICA (ANTES VS. AHORA) E HISTORIAL DEL EQUIPO" FontSize="14" FontWeight="Bold" Foreground="#58A6FF" VerticalAlignment="Center"/>
                    <Button x:Name="BtnRefrescarHist" Content="Actualizar Tablas" Style="{StaticResource SecondaryButton}" Margin="16,0,0,0"/>
                </StackPanel>

                <Border Grid.Row="1" Background="#161B22" BorderBrush="#30363D" BorderThickness="1" CornerRadius="6" Padding="12">
                    <Grid>
                        <Grid.RowDefinitions>
                            <RowDefinition Height="Auto"/>
                            <RowDefinition Height="*"/>
                        </Grid.RowDefinitions>
                        <TextBlock Grid.Row="0" Text="Comparativa de la ultima corrida contra Linea Base (Entrada / Previa)" FontWeight="SemiBold" Foreground="#7EE787" Margin="0,0,0,8"/>
                        <DataGrid x:Name="GridComparativa" Grid.Row="1" AutoGenerateColumns="True" IsReadOnly="True"
                                  Background="#0D1117" Foreground="#1F2328" RowBackground="#F6F8FA" AlternatingRowBackground="#EAEEEF"
                                  GridLinesVisibility="Horizontal" BorderBrush="#30363D"/>
                    </Grid>
                </Border>

                <Border Grid.Row="3" Background="#161B22" BorderBrush="#30363D" BorderThickness="1" CornerRadius="6" Padding="12">
                    <Grid>
                        <Grid.RowDefinitions>
                            <RowDefinition Height="Auto"/>
                            <RowDefinition Height="*"/>
                        </Grid.RowDefinitions>
                        <TextBlock Grid.Row="0" Text="Ultimas 10 corridas registradas en este equipo (%ProgramData%\SondeoPC\historial.json)" FontWeight="SemiBold" Foreground="#58A6FF" Margin="0,0,0,8"/>
                        <DataGrid x:Name="GridHistorial" Grid.Row="1" AutoGenerateColumns="True" IsReadOnly="True"
                                  Background="#0D1117" Foreground="#1F2328" RowBackground="#F6F8FA" AlternatingRowBackground="#EAEEEF"
                                  GridLinesVisibility="Horizontal" BorderBrush="#30363D"/>
                    </Grid>
                </Border>
            </Grid>

        </Grid>

        <!-- BARRA DE ESTADO INFERIOR CON PROGRESO Y CANCELACION ASINCRONA -->
        <Border Grid.Row="2" Background="#0D1117" BorderBrush="#30363D" BorderThickness="0,1,0,0" Padding="18,0">
            <Grid>
                <Grid.ColumnDefinitions>
                    <ColumnDefinition Width="*"/>
                    <ColumnDefinition Width="Auto"/>
                    <ColumnDefinition Width="Auto"/>
                </Grid.ColumnDefinitions>
                <TextBlock x:Name="TxtStatusBar" Grid.Column="0" Text="Estado: Listo | Ejecucion asincrona segura con respaldo pre-aplicacion" VerticalAlignment="Center" FontSize="11.5" Foreground="#8B949E"/>
                <ProgressBar x:Name="PrgBusy" Grid.Column="1" Width="160" Height="12" IsIndeterminate="True" Visibility="Collapsed" Margin="12,0" VerticalAlignment="Center"/>
                <Button x:Name="BtnCancelarTarea" Grid.Column="2" Content="Detener Tarea" Style="{StaticResource DangerButton}" Visibility="Collapsed" Padding="10,3" FontSize="11" Background="#B62324"/>
            </Grid>
        </Border>
    </Grid>
</Window>
"@

    $reader = New-Object System.Xml.XmlNodeReader $xaml
    $window = [Windows.Markup.XamlReader]::Load($reader)

    $BtnTabSondeo      = $window.FindName("BtnTabSondeo")
    $BtnTabTweaks      = $window.FindName("BtnTabTweaks")
    $BtnTabComparativa = $window.FindName("BtnTabComparativa")

    $ViewSondeo        = $window.FindName("ViewSondeo")
    $ViewTweaks        = $window.FindName("ViewTweaks")
    $ViewComparativa   = $window.FindName("ViewComparativa")

    $TxtProfileSummary = $window.FindName("TxtProfileSummary")
    $TxtStatusBar      = $window.FindName("TxtStatusBar")
    $PrgBusy           = $window.FindName("PrgBusy")
    $BtnCancelarTarea  = $window.FindName("BtnCancelarTarea")

    $BtnPresetEntrada  = $window.FindName("BtnPresetEntrada")
    $BtnPresetSalida   = $window.FindName("BtnPresetSalida")
    $BtnPresetRapido   = $window.FindName("BtnPresetRapido")
    $BtnPresetSoloBm   = $window.FindName("BtnPresetSoloBm")
    $ChkHardware       = $window.FindName("ChkHardware")
    $ChkNetwork        = $window.FindName("ChkNetwork")
    $ChkPersistence    = $window.FindName("ChkPersistence")
    $ChkAntivirus      = $window.FindName("ChkAntivirus")
    $ChkSystemState    = $window.FindName("ChkSystemState")
    $ChkDefender       = $window.FindName("ChkDefender")
    $ChkBenchmark      = $window.FindName("ChkBenchmark")
    $ChkRestorePoint   = $window.FindName("ChkRestorePoint")
    $CmbEtiqueta       = $window.FindName("CmbEtiqueta")
    $BtnEjecutarSondeo = $window.FindName("BtnEjecutarSondeo")
    $TxtLogSondeo      = $window.FindName("TxtLogSondeo")

    $PanelTweaksSeguros = $window.FindName("PanelTweaksSeguros")
    $PanelTweaksMedio   = $window.FindName("PanelTweaksMedio")
    $PanelTweaksCritico = $window.FindName("PanelTweaksCritico")
    $HdrNivel1          = $window.FindName("HdrNivel1")
    $HdrNivel2          = $window.FindName("HdrNivel2")
    $HdrNivel3          = $window.FindName("HdrNivel3")
    $BtnSelSeguros      = $window.FindName("BtnSelSeguros")
    $BtnSelMedio        = $window.FindName("BtnSelMedio")
    $BtnSelActivos      = $window.FindName("BtnSelActivos")
    $BtnSelNinguno      = $window.FindName("BtnSelNinguno")
    $BtnRefrescarTweaks = $window.FindName("BtnRefrescarTweaks")
    $BtnAplicarTweaks   = $window.FindName("BtnAplicarTweaks")
    $BtnRevertirTweaks  = $window.FindName("BtnRevertirTweaks")
    $BtnRevertirTodo    = $window.FindName("BtnRevertirTodo")
    $TxtTweaksHint      = $window.FindName("TxtTweaksHint")

    $BtnRefrescarHist   = $window.FindName("BtnRefrescarHist")
    $GridComparativa    = $window.FindName("GridComparativa")
    $GridHistorial      = $window.FindName("GridHistorial")

    $script:TweakCheckboxes = @{}
    $script:BgTask = @{
        Busy        = $false
        PowerShell  = $null
        Runspace    = $null
        AsyncResult = $null
        Timer       = $null
        LogQueue    = $null
        Cancelled   = $false
    }

    $SetUiBusy = {
        param([bool]$IsBusy, [string]$StatusMessage = "")
        $script:BgTask.Busy = $IsBusy
        $BtnEjecutarSondeo.IsEnabled  = (-not $IsBusy)
        $BtnAplicarTweaks.IsEnabled   = (-not $IsBusy)
        $BtnRevertirTweaks.IsEnabled  = (-not $IsBusy)
        $BtnRevertirTodo.IsEnabled    = (-not $IsBusy)
        $BtnRefrescarTweaks.IsEnabled = (-not $IsBusy)
        $PrgBusy.Visibility           = if ($IsBusy) { 'Visible' } else { 'Collapsed' }
        $BtnCancelarTarea.Visibility  = if ($IsBusy) { 'Visible' } else { 'Collapsed' }
        if ($StatusMessage) { $TxtStatusBar.Text = $StatusMessage }
    }

    $StartBackgroundWork = {
        param(
            [string]$BusyStatus,
            [scriptblock]$WorkerScript,
            [hashtable]$WorkerArgs,
            [bool]$LogToSondeoBox = $false,
            [scriptblock]$OnComplete = $null
        )

        if ($script:BgTask.Busy) { return }

        $logQueue = New-Object 'System.Collections.Concurrent.ConcurrentQueue[string]'
        $rs = [RunspaceFactory]::CreateRunspace()
        $rs.Open()

        $ps = [PowerShell]::Create()
        $ps.Runspace = $rs
        [void]$ps.AddScript($WorkerScript).AddArgument($rootDir).AddArgument($WorkerArgs).AddArgument($logQueue)

        $script:BgTask.PowerShell  = $ps
        $script:BgTask.Runspace    = $rs
        $script:BgTask.LogQueue    = $logQueue
        $script:BgTask.Cancelled   = $false
        $script:BgTask.AsyncResult = $ps.BeginInvoke()

        & $SetUiBusy $true $BusyStatus

        $timer = New-Object System.Windows.Threading.DispatcherTimer
        $timer.Interval = [TimeSpan]::FromMilliseconds(150)
        $script:BgTask.Timer = $timer

        $timer.Add_Tick(({
            $msg = $null
            while ($script:BgTask.LogQueue -and $script:BgTask.LogQueue.TryDequeue([ref]$msg)) {
                if ($LogToSondeoBox) {
                    $TxtLogSondeo.AppendText("$msg`r`n")
                    $TxtLogSondeo.ScrollToEnd()
                }
                $TxtStatusBar.Text = $msg
            }

            if ($script:BgTask.AsyncResult -and $script:BgTask.AsyncResult.IsCompleted) {
                $script:BgTask.Timer.Stop()
                $resultObj = $null
                $hadError = $null

                try {
                    if (-not $script:BgTask.Cancelled) {
                        $resultObj = $script:BgTask.PowerShell.EndInvoke($script:BgTask.AsyncResult)
                    }
                    if ($script:BgTask.PowerShell.Streams.Error.Count -gt 0) {
                        $hadError = ($script:BgTask.PowerShell.Streams.Error | Select-Object -First 1).Exception.Message
                    }
                } catch {
                    $hadError = $_.Exception.Message
                } finally {
                    try { $script:BgTask.PowerShell.Dispose() } catch {}
                    try { $script:BgTask.Runspace.Close(); $script:BgTask.Runspace.Dispose() } catch {}
                    $script:BgTask.PowerShell  = $null
                    $script:BgTask.Runspace    = $null
                    $script:BgTask.AsyncResult = $null
                }

                if ($script:BgTask.Cancelled) {
                    & $SetUiBusy $false "Operacion detenida por el usuario."
                    if ($LogToSondeoBox) { $TxtLogSondeo.AppendText("`r`n[CANCELADO] Tarea detenida por el usuario.`r`n") }
                } else {
                    $doneText = if ($hadError) { "Completado con aviso: $hadError" } else { "Operacion completada correctamente." }
                    & $SetUiBusy $false $doneText
                    if ($OnComplete) { & $OnComplete $resultObj $hadError }
                }
            }
        }).GetNewClosure())

        $timer.Start()
    }

    $BtnCancelarTarea.Add_Click({
        if ($script:BgTask.Busy -and $script:BgTask.PowerShell) {
            $script:BgTask.Cancelled = $true
            $TxtStatusBar.Text = "Deteniendo tarea en segundo plano..."
            try { [void]$script:BgTask.PowerShell.BeginStop($null, $null) } catch {}
        }
    })

    $window.Add_Closing({
        if ($script:BgTask.Busy) {
            $res = [System.Windows.MessageBox]::Show(
                "Hay una operacion en curso en segundo plano. ¿Deseas detenerla y cerrar la ventana?",
                "Tarea en ejecucion - SysVanguard",
                'YesNo',
                'Warning'
            )
            if ($res -ne 'Yes') {
                $_.Cancel = $true
                return
            }
            $script:BgTask.Cancelled = $true
            if ($script:BgTask.Timer) { $script:BgTask.Timer.Stop() }
            try { $script:BgTask.PowerShell.Stop(); $script:BgTask.PowerShell.Dispose() } catch {}
            try { $script:BgTask.Runspace.Close(); $script:BgTask.Runspace.Dispose() } catch {}
        }
    })

    $UpdateSelectionCounter = {
        $marcados = @($script:TweakCheckboxes.Values | Where-Object { $_.IsChecked -eq $true }).Count
        $BtnAplicarTweaks.Content  = "Aplicar Marcados ($marcados)"
        $BtnRevertirTweaks.Content = "Revertir Marcados ($marcados)"
    }

    $RefreshTweaksUi = {
        $PanelTweaksSeguros.Children.Clear()
        $PanelTweaksMedio.Children.Clear()
        $PanelTweaksCritico.Children.Clear()
        $script:TweakCheckboxes.Clear()

        $st = Get-AllTweaksStatus
        if (-not $st) { return }

        $activosTotal = @($st.Tweaks | Where-Object Activo).Count
        $TxtProfileSummary.Text = "Tweaks activos en el PC: $activosTotal de $($st.Tweaks.Count)"

        foreach ($niv in $st.Niveles) {
            if ($niv.Key -eq 'Seguros')           { $HdrNivel1.Text = "NIVEL 1: SEGUROS [$($niv.EstadoPerfil)]" }
            elseif ($niv.Key -eq 'RiesgoMedio')   { $HdrNivel2.Text = "NIVEL 2: RIESGO MEDIO [$($niv.EstadoPerfil)]" }
            elseif ($niv.Key -eq 'RiesgoCritico') { $HdrNivel3.Text = "NIVEL 3: RIESGO CRITICO [$($niv.EstadoPerfil)]" }

            foreach ($item in $niv.Items) {
                $cb = New-Object System.Windows.Controls.CheckBox
                $badgeTxt = if ($item.Completo) { "[ACTIVO]" } elseif ($item.Parcial) { "[PARCIAL]" } else { "[INACTIVO]" }
                $cb.Content = "$badgeTxt $($item.Nombre)"
                $cb.IsChecked = $false
                $cb.Tag = $item
                $cb.ToolTip = "Estado actual: $($item.EstadoTexto)`n`n$($item.Descripcion)`n`nAdvertencia: $($item.Advertencia)"
                $cb.Foreground = if ($item.Completo) {
                    [System.Windows.Media.Brushes]::LightGreen
                } elseif ($item.Parcial) {
                    [System.Windows.Media.Brushes]::Gold
                } else {
                    [System.Windows.Media.Brushes]::LightGray
                }

                $cb.Add_MouseEnter({
                    $info = $this.Tag
                    $TxtTweaksHint.Text = "[$($info.EstadoTexto)] $($info.Descripcion) | Advertencia: $($info.Advertencia)"
                })

                $cb.Add_Checked($UpdateSelectionCounter)
                $cb.Add_Unchecked($UpdateSelectionCounter)

                $script:TweakCheckboxes[$item.Id] = $cb

                if ($niv.Key -eq 'Seguros')         { [void]$PanelTweaksSeguros.Children.Add($cb) }
                elseif ($niv.Key -eq 'RiesgoMedio') { [void]$PanelTweaksMedio.Children.Add($cb) }
                else                                { [void]$PanelTweaksCritico.Children.Add($cb) }
            }
        }
        & $UpdateSelectionCounter
    }

    $RefreshHistoryUi = {
        $histPath = Get-DefaultHistoryPath
        $history = @(Get-HistoryEntries $histPath)
        $comp = @(Get-ComparisonData $history | Select-Object Metrica, Inicial, Antes, FechaAntes, Ahora, Diferencia)
        $GridComparativa.ItemsSource = $comp

        $ultimas = @($history | Select-Object -Last 10 | ForEach-Object {
            $fFmt = $_.Fecha
            try { $fFmt = ([datetime]$_.Fecha).ToString('dd/MM/yyyy HH:mm') } catch {}
            [PSCustomObject]@{
                Fecha       = $fFmt
                Etapa       = if ($_.PSObject.Properties['Etiqueta'] -and $_.Etiqueta) { $_.Etiqueta } else { "General" }
                CPU_Reposo  = if ($null -ne $_.CpuReposoPromedio) { "$($_.CpuReposoPromedio)%" } else { "-" }
                RAM_Uso     = if ($null -ne $_.RamUsoGB) { "$($_.RamUsoGB) GB ($($_.RamUsoPctPromedio)%)" } else { "-" }
                Procesos    = if ($null -ne $_.ProcesosPromedio) { $_.ProcesosPromedio } else { "-" }
                Disco_Libre = if ($null -ne $_.EspacioLibreC_GB) { "$($_.EspacioLibreC_GB) GB" } else { "-" }
                Sin_Firma   = if ($null -ne $_.ItemsSospechosos) { $_.ItemsSospechosos } else { "-" }
                Amenazas    = if ($null -ne $_.AmenazasDefender) { $_.AmenazasDefender } else { "-" }
            }
        })
        $GridHistorial.ItemsSource = $ultimas
    }

    $SetActiveTab = {
        param($ActiveName)
        $ViewSondeo.Visibility      = if ($ActiveName -eq 'Sondeo') { 'Visible' } else { 'Collapsed' }
        $ViewTweaks.Visibility      = if ($ActiveName -eq 'Tweaks') { 'Visible' } else { 'Collapsed' }
        $ViewComparativa.Visibility = if ($ActiveName -eq 'Comparativa') { 'Visible' } else { 'Collapsed' }

        $brushActive   = [System.Windows.Media.BrushConverter]::new().ConvertFromString("#1F6FEB")
        $brushInactive = [System.Windows.Media.BrushConverter]::new().ConvertFromString("#21262D")
        $BtnTabSondeo.Background      = if ($ActiveName -eq 'Sondeo') { $brushActive } else { $brushInactive }
        $BtnTabTweaks.Background      = if ($ActiveName -eq 'Tweaks') { $brushActive } else { $brushInactive }
        $BtnTabComparativa.Background = if ($ActiveName -eq 'Comparativa') { $brushActive } else { $brushInactive }
    }

    $BtnTabSondeo.Add_Click({ & $SetActiveTab 'Sondeo' })
    $BtnTabTweaks.Add_Click({
        if (-not $script:BgTask.Busy) { & $RefreshTweaksUi }
        & $SetActiveTab 'Tweaks'
    })
    $BtnTabComparativa.Add_Click({
        if (-not $script:BgTask.Busy) { & $RefreshHistoryUi }
        & $SetActiveTab 'Comparativa'
    })

    $BtnPresetEntrada.Add_Click({
        $ChkHardware.IsChecked = $true; $ChkNetwork.IsChecked = $true; $ChkPersistence.IsChecked = $true
        $ChkAntivirus.IsChecked = $true; $ChkSystemState.IsChecked = $true; $ChkDefender.IsChecked = $true
        $ChkBenchmark.IsChecked = $true; $ChkRestorePoint.IsChecked = $true
        $CmbEtiqueta.SelectedIndex = 1
        $TxtStatusBar.Text = "Flujo seleccionado: Recepcion (Entrada / Antes)"
    })
    $BtnPresetSalida.Add_Click({
        $ChkHardware.IsChecked = $true; $ChkNetwork.IsChecked = $true; $ChkPersistence.IsChecked = $true
        $ChkAntivirus.IsChecked = $true; $ChkSystemState.IsChecked = $true; $ChkDefender.IsChecked = $false
        $ChkBenchmark.IsChecked = $true; $ChkRestorePoint.IsChecked = $false
        $CmbEtiqueta.SelectedIndex = 2
        $TxtStatusBar.Text = "Flujo seleccionado: Entrega (Salida / Despues)"
    })
    $BtnPresetRapido.Add_Click({
        $ChkHardware.IsChecked = $true; $ChkNetwork.IsChecked = $true; $ChkPersistence.IsChecked = $true
        $ChkAntivirus.IsChecked = $true; $ChkSystemState.IsChecked = $true; $ChkDefender.IsChecked = $false
        $ChkBenchmark.IsChecked = $false; $ChkRestorePoint.IsChecked = $false
        $CmbEtiqueta.SelectedIndex = 0
        $TxtStatusBar.Text = "Flujo seleccionado: Chequeo Express (~10 seg)"
    })
    $BtnPresetSoloBm.Add_Click({
        $ChkHardware.IsChecked = $false; $ChkNetwork.IsChecked = $false; $ChkPersistence.IsChecked = $false
        $ChkAntivirus.IsChecked = $false; $ChkSystemState.IsChecked = $false; $ChkDefender.IsChecked = $false
        $ChkBenchmark.IsChecked = $true; $ChkRestorePoint.IsChecked = $false
        $CmbEtiqueta.SelectedIndex = 3
        $TxtStatusBar.Text = "Flujo seleccionado: Solo Benchmark Pasivo en Reposo (60s)"
    })

    # Ejecutar Sondeo de forma ASINCRONA (sin congelar la ventana WPF)
    $BtnEjecutarSondeo.Add_Click({
        $anyChecked = ($ChkHardware.IsChecked -or $ChkNetwork.IsChecked -or $ChkPersistence.IsChecked -or $ChkAntivirus.IsChecked -or $ChkSystemState.IsChecked -or $ChkDefender.IsChecked -or $ChkBenchmark.IsChecked)
        if (-not $anyChecked) {
            [System.Windows.MessageBox]::Show("Selecciona al menos un modulo de auditoria antes de iniciar.", "SysVanguard", 'OK', 'Information') | Out-Null
            return
        }

        $etq = if ($CmbEtiqueta.SelectedItem) { $CmbEtiqueta.SelectedItem.Content.ToString() } else { "Diagnostico Rapido" }
        $TxtLogSondeo.Text = "=== Iniciando flujo [$etq] en segundo plano ($(Get-Date -Format 'HH:mm:ss')) ===`r`n"

        $argsSondeo = @{
            Etiqueta      = $etq
            ScriptVersion = $ScriptVersion
            RestorePoint  = [bool]$ChkRestorePoint.IsChecked
            Hardware      = [bool]$ChkHardware.IsChecked
            Network       = [bool]$ChkNetwork.IsChecked
            Persistence   = [bool]$ChkPersistence.IsChecked
            Antivirus     = [bool]$ChkAntivirus.IsChecked
            SystemState   = [bool]$ChkSystemState.IsChecked
            Defender      = [bool]$ChkDefender.IsChecked
            Benchmark     = [bool]$ChkBenchmark.IsChecked
        }

        $workerSondeo = {
            param($RootPath, $Cfg, $Queue)
            $coreMod = Join-Path $RootPath "modules\Core\Storage.psm1"
            if (Test-Path -LiteralPath $coreMod) { Import-Module $coreMod -Force -WarningAction SilentlyContinue }
            Get-ChildItem "$RootPath\modules\*.psm1" -Recurse | Where-Object { $_.Name -notin @('Storage.psm1', 'Gui.psm1') } | ForEach-Object {
                Import-Module $_.FullName -Force -WarningAction SilentlyContinue
            }

            $rep = [ordered]@{ Etiqueta = $Cfg.Etiqueta }

            if ($Cfg.RestorePoint) {
                $Queue.Enqueue("-> Verificando/creando Punto de Restauracion...")
                $rep.RestorePoint = Ensure-RestorePoint -Forzar
            } else {
                $rep.RestorePoint = [ordered]@{ Status = "Omitido desde GUI" }
            }

            if ($Cfg.Hardware) {
                $Queue.Enqueue("-> Auditando Hardware, Discos, Contadores SMART y Bateria...")
                $rep.Hardware = Get-HardwareStatus
            }
            if ($Cfg.Network) {
                $Queue.Enqueue("-> Auditando Red, DNS, Proxy y archivo hosts...")
                $rep.NetworkAudit = Get-NetworkAndHostsAudit
            }
            if ($Cfg.Persistence) {
                $Queue.Enqueue("-> Auditando Persistencia (Arranque, Tareas Programadas y Firmas)...")
                $rep.Persistence = Get-StartupAudit
            }
            if ($Cfg.Antivirus) {
                $Queue.Enqueue("-> Consultando Antivirus (SecurityCenter2 decodificado)...")
                $rep.Antivirus = Get-InstalledAntivirus
            }
            if ($Cfg.SystemState) {
                $Queue.Enqueue("-> Consultando Estado del Sistema, Eventos Criticos (7d) e Inventario...")
                $rep.SystemState    = Get-SystemState
                $rep.CriticalEvents = Get-CriticalEvents
                $rep.Programs       = Get-ProgramInventory
            }
            if ($Cfg.Defender) {
                $Queue.Enqueue("-> Ejecutando Quick Scan con Windows Defender (MpCmdRun)...")
                $rep.Defender = Invoke-DefenderScan
            }
            if ($Cfg.Benchmark) {
                $Queue.Enqueue("-> Muestreando rendimiento pasivo en reposo (60 segundos - la ventana sigue activa)...")
                $rep.Benchmark = Measure-SystemBaseline -DurationSeconds 60 -IntervalSeconds 3
            }

            $Queue.Enqueue("-> Guardando historial y generando reporte HTML...")
            $histPath = Save-History $rep $Cfg.ScriptVersion $Cfg.Etiqueta
            $outHtml  = New-HtmlReport $rep $histPath $Cfg.ScriptVersion
            return $outHtml
        }

        & $StartBackgroundWork "Ejecutando sondeo [$etq]..." $workerSondeo $argsSondeo $true {
            param($OutResult, $ErrMsg)
            $htmlPath = if ($OutResult) { ($OutResult | Select-Object -Last 1) } else { "" }
            $TxtLogSondeo.AppendText("`r`n[COMPLETADO] Historial actualizado y reporte HTML abierto:`r`n$htmlPath`r`n")
            $TxtLogSondeo.ScrollToEnd()
            & $RefreshHistoryUi
        }
    })

    # Botones de la Vista 2 (Tweaks)
    $BtnSelSeguros.Add_Click({
        foreach ($kv in $script:TweakCheckboxes.GetEnumerator()) {
            $tag = $kv.Value.Tag
            $kv.Value.IsChecked = ($tag.NivelKey -eq 'Seguros' -and -not $tag.Completo -and $tag.Id -ne 'WPFTweaksDeleteTempFiles')
        }
        & $UpdateSelectionCounter
    })
    $BtnSelMedio.Add_Click({
        foreach ($kv in $script:TweakCheckboxes.GetEnumerator()) {
            $tag = $kv.Value.Tag
            if ($tag.NivelKey -eq 'RiesgoMedio' -and -not $tag.Completo) {
                $kv.Value.IsChecked = $true
            }
        }
        & $UpdateSelectionCounter
    })
    $BtnSelActivos.Add_Click({
        foreach ($kv in $script:TweakCheckboxes.GetEnumerator()) {
            $kv.Value.IsChecked = [bool]$kv.Value.Tag.Activo
        }
        & $UpdateSelectionCounter
    })
    $BtnSelNinguno.Add_Click({
        foreach ($kv in $script:TweakCheckboxes.GetEnumerator()) {
            $kv.Value.IsChecked = $false
        }
        & $UpdateSelectionCounter
    })
    $BtnRefrescarTweaks.Add_Click({
        & $RefreshTweaksUi
        $TxtStatusBar.Text = "Estado de Tweaks actualizado desde el Registro de Windows."
    })

    $BtnAplicarTweaks.Add_Click({
        $seleccionados = @($script:TweakCheckboxes.Values | Where-Object { $_.IsChecked -eq $true } | ForEach-Object { $_.Tag })
        if ($seleccionados.Count -eq 0) {
            [System.Windows.MessageBox]::Show("Marca al menos una casilla [X] de los ajustes que deseas aplicar.", "SysVanguard", 'OK', 'Information') | Out-Null
            return
        }

        $incluyeDism = ($seleccionados.Id -contains 'WPFTweaksDiskCleanup')
        $avisoDism = if ($incluyeDism) { "`n`n[!] ATENCION: Marcaste 'Limpieza DISM /ResetBase'. Ese proceso tarda de 15 a 45 minutos y elimina la opcion de desinstalar actualizaciones previas." } else { "" }

        $listaNombres = ($seleccionados | ForEach-Object { " - [$($_.NivelKey)] $($_.Nombre)" }) -join "`n"
        $msg = "Se aplicaran UNICAMENTE los siguientes $($seleccionados.Count) ajuste(s) marcados:`n`n$listaNombres$avisoDism`n`n(Con respaldo automatico en tweaks_state.json). ¿Continuar?"
        $res = [System.Windows.MessageBox]::Show($msg, "Confirmar Aplicacion ($($seleccionados.Count) ajustes)", 'YesNo', 'Question')
        if ($res -ne 'Yes') { return }

        # Ofrecer Punto de Restauracion si no existe uno de hoy (consistencia de seguridad con el modo consola)
        $crearRp = $false
        if ((Get-Command Test-RestorePointToday -ErrorAction SilentlyContinue) -and -not (Test-RestorePointToday)) {
            $rpChoice = [System.Windows.MessageBox]::Show(
                "No se detecto un Punto de Restauracion creado el dia de hoy.`n`n¿Deseas crear un Punto de Restauracion antes de aplicar los tweaks?`n(Si = Crear punto y aplicar | No = Aplicar sin punto | Cancelar = Abortar)",
                "Punto de Restauracion Preventivo",
                'YesNoCancel',
                'Question'
            )
            if ($rpChoice -eq 'Cancel') { return }
            $crearRp = ($rpChoice -eq 'Yes')
        }

        $itemsPayload = @($seleccionados | ForEach-Object { @{ Id = $_.Id; NivelKey = $_.NivelKey; Nombre = $_.Nombre } })
        $workerApply = {
            param($RootPath, $Cfg, $Queue)
            Import-Module (Join-Path $RootPath "modules\Core\Storage.psm1") -Force -WarningAction SilentlyContinue
            Import-Module (Join-Path $RootPath "modules\Actions\RestorePoint.psm1") -Force -WarningAction SilentlyContinue
            Import-Module (Join-Path $RootPath "modules\Actions\Tweaks.psm1") -Force -WarningAction SilentlyContinue

            if ($Cfg.CreateRestorePoint) {
                $Queue.Enqueue("Creando Punto de Restauracion del Sistema...")
                Ensure-RestorePoint -Forzar | Out-Null
            }

            $idx = 0
            $total = $Cfg.Items.Count
            foreach ($it in $Cfg.Items) {
                $idx++
                $Queue.Enqueue("Aplicando ($idx/$total): $($it.Nombre)...")
                Invoke-Tweak -TweakId $it.Id -NivelKey $it.NivelKey | Out-Null
            }
            return $total
        }

        & $StartBackgroundWork "Aplicando $($seleccionados.Count) ajuste(s)..." $workerApply @{ Items = $itemsPayload; CreateRestorePoint = $crearRp } $false {
            param($OutResult, $ErrMsg)
            & $RefreshTweaksUi
            [System.Windows.MessageBox]::Show("Se aplicaron y respaldaron los ajustes seleccionados correctamente.", "SysVanguard", 'OK', 'Information') | Out-Null
        }
    })

    $BtnRevertirTweaks.Add_Click({
        $seleccionados = @($script:TweakCheckboxes.Values | Where-Object { $_.IsChecked -eq $true } | ForEach-Object { $_.Tag })
        if ($seleccionados.Count -eq 0) {
            [System.Windows.MessageBox]::Show("Marca las casillas [X] de los tweaks que deseas revertir a su estado original.", "SysVanguard", 'OK', 'Information') | Out-Null
            return
        }
        $listaNombres = ($seleccionados | ForEach-Object { " - [$($_.NivelKey)] $($_.Nombre)" }) -join "`n"
        $msg = "Se revertiran UNICAMENTE los siguientes $($seleccionados.Count) ajuste(s) a sus valores originales:`n`n$listaNombres`n`n¿Deseas continuar?"
        $res = [System.Windows.MessageBox]::Show($msg, "Confirmar Reversion ($($seleccionados.Count) ajustes)", 'YesNo', 'Warning')
        if ($res -ne 'Yes') { return }

        $itemsPayload = @($seleccionados | ForEach-Object { @{ Id = $_.Id; Nombre = $_.Nombre } })
        $workerUndo = {
            param($RootPath, $Cfg, $Queue)
            Import-Module (Join-Path $RootPath "modules\Core\Storage.psm1") -Force -WarningAction SilentlyContinue
            Import-Module (Join-Path $RootPath "modules\Actions\Tweaks.psm1") -Force -WarningAction SilentlyContinue

            $idx = 0
            $total = $Cfg.Items.Count
            foreach ($it in $Cfg.Items) {
                $idx++
                $Queue.Enqueue("Revirtiendo ($idx/$total): $($it.Nombre)...")
                Undo-Tweak -TweakId $it.Id | Out-Null
            }
            return $total
        }

        & $StartBackgroundWork "Revirtiendo $($seleccionados.Count) ajuste(s)..." $workerUndo @{ Items = $itemsPayload } $false {
            param($OutResult, $ErrMsg)
            & $RefreshTweaksUi
            [System.Windows.MessageBox]::Show("Se revirtieron los ajustes seleccionados a su estado original.", "SysVanguard", 'OK', 'Information') | Out-Null
        }
    })

    $BtnRevertirTodo.Add_Click({
        $msg = "Esta accion desactivara TODOS los perfiles y restaurara los valores originales de Registro y Servicios.`n`n¿Confirmas la reversion total?"
        $res = [System.Windows.MessageBox]::Show($msg, "Reversion Total de Emergencia", 'YesNo', 'Warning')
        if ($res -ne 'Yes') { return }

        $workerUndoAll = {
            param($RootPath, $Cfg, $Queue)
            Import-Module (Join-Path $RootPath "modules\Core\Storage.psm1") -Force -WarningAction SilentlyContinue
            Import-Module (Join-Path $RootPath "modules\Actions\Tweaks.psm1") -Force -WarningAction SilentlyContinue

            $stAll = Get-AllTweaksStatus
            foreach ($t in $stAll.Tweaks) {
                if ($t.Id -in @('WPFTweaksDeleteTempFiles', 'WPFTweaksDiskCleanup')) { continue }
                if ($t.Activo -or $t.TieneBackup) {
                    $Queue.Enqueue("Restaurando: $($t.Nombre)...")
                    Undo-Tweak -TweakId $t.Id | Out-Null
                }
            }
        }

        & $StartBackgroundWork "Ejecutando reversion total de perfiles..." $workerUndoAll @{} $false {
            param($OutResult, $ErrMsg)
            & $RefreshTweaksUi
            [System.Windows.MessageBox]::Show("Todos los perfiles fueron revertidos al estado original.", "SysVanguard", 'OK', 'Information') | Out-Null
        }
    })

    $BtnRefrescarHist.Add_Click({ & $RefreshHistoryUi })

    & $RefreshTweaksUi
    & $RefreshHistoryUi

    [void]$window.ShowDialog()
}

Export-ModuleMember -Function Show-SysVanguardGui
