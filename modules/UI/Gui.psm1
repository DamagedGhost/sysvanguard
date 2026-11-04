<#
    Gui.psm1
    Prototipo de Interfaz Grafica Nativa (WPF / XAML) estilo WinUtil para SysVanguard.
    Se invoca como feature opcional desde el menu principal (Show-SysVanguardGui).
    Divide la interfaz en pestanas superiores (Sondeo/Benchmark, Tweaks por Nivel, Historial/Comparativa)
    reutilizando el 100% de los modulos actuales.
#>

function Show-SysVanguardGui {
    param(
        [string]$ScriptVersion = "0.8.0"
    )

    # WPF requiere que el hilo sea STA (Single-Threaded Apartment).
    # En Windows 10/11 PowerShell 5.1 inicia en STA por defecto; si no lo esta, relanzamos en STA.
    if ([System.Threading.Thread]::CurrentThread.ApartmentState -ne 'STA') {
        Write-Host "Iniciando ventana WPF en hilo STA..." -ForegroundColor Cyan
        $rootDir = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
        powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -Command "& { Get-ChildItem '$rootDir\modules\*.psm1' -Recurse | Import-Module -Force; Show-SysVanguardGui -ScriptVersion '$ScriptVersion' }"
        return
    }

    Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase

    [xml]$xaml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="SysVanguard v$ScriptVersion - Suite Tecnica Windows (Prototipo GUI)"
        Width="1120" Height="740" MinWidth="960" MinHeight="640"
        WindowStartupLocation="CenterScreen"
        Background="#141619" Foreground="#E6EDF3"
        FontFamily="Segoe UI">

    <Window.Resources>
        <!-- Estilo de Botones de Navegacion Superior (Estilo WinUtil) -->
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
                        <Border Background="{TemplateBinding Background}"
                                BorderBrush="{TemplateBinding BorderBrush}"
                                BorderThickness="{TemplateBinding BorderThickness}"
                                CornerRadius="5" Padding="{TemplateBinding Padding}">
                            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
                        </Border>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <!-- Estilo de Botones de Accion -->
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
                        <Border Background="{TemplateBinding Background}"
                                BorderBrush="{TemplateBinding BorderBrush}"
                                BorderThickness="{TemplateBinding BorderThickness}"
                                CornerRadius="4" Padding="{TemplateBinding Padding}">
                            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
                        </Border>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <!-- Estilo de Botones Secundarios -->
        <Style x:Key="SecondaryButton" TargetType="Button" BasedOn="{StaticResource ActionButton}">
            <Setter Property="Background" Value="#21262D"/>
            <Setter Property="BorderBrush" Value="#30363D"/>
            <Setter Property="Foreground" Value="#C9D1D9"/>
        </Style>

        <!-- Estilo de Botones de Peligro / Revertir -->
        <Style x:Key="DangerButton" TargetType="Button" BasedOn="{StaticResource ActionButton}">
            <Setter Property="Background" Value="#9E6A03"/>
            <Setter Property="BorderBrush" Value="#D29922"/>
            <Setter Property="Foreground" Value="White"/>
        </Style>

        <!-- Estilo de CheckBox Oscuro -->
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
            <RowDefinition Height="36"/>
        </Grid.RowDefinitions>

        <!-- BARRA SUPERIOR ESTILO WINUTIL -->
        <Border Grid.Row="0" Background="#161B22" BorderBrush="#30363D" BorderThickness="0,0,0,1" Padding="18,0">
            <Grid>
                <Grid.ColumnDefinitions>
                    <ColumnDefinition Width="Auto"/>
                    <ColumnDefinition Width="*"/>
                    <ColumnDefinition Width="Auto"/>
                </Grid.ColumnDefinitions>

                <!-- Logo y Titulo -->
                <StackPanel Grid.Column="0" Orientation="Horizontal" VerticalAlignment="Center" Margin="0,0,28,0">
                    <TextBlock Text="SYSVANGUARD" FontSize="18" FontWeight="Bold" Foreground="#58A6FF" VerticalAlignment="Center"/>
                    <Border Background="#1F6FEB" CornerRadius="4" Padding="6,2" Margin="8,0,0,0" VerticalAlignment="Center">
                        <TextBlock Text="v$ScriptVersion GUI" FontSize="11" FontWeight="SemiBold" Foreground="White"/>
                    </Border>
                </StackPanel>

                <!-- Botones de Pestanas -->
                <StackPanel Grid.Column="1" Orientation="Horizontal" VerticalAlignment="Center">
                    <Button x:Name="BtnTabSondeo" Content="1. Sondeo y Benchmark" Style="{StaticResource NavTabButton}" Background="#1F6FEB" BorderBrush="#388BFD"/>
                    <Button x:Name="BtnTabTweaks" Content="2. Tweaks y Perfiles (3 Niveles)" Style="{StaticResource NavTabButton}"/>
                    <Button x:Name="BtnTabComparativa" Content="3. Comparativa Antes / Ahora" Style="{StaticResource NavTabButton}"/>
                </StackPanel>

                <!-- Info del Equipo -->
                <StackPanel Grid.Column="2" VerticalAlignment="Center" HorizontalAlignment="Right">
                    <TextBlock x:Name="TxtMachineInfo" Text="Equipo: $env:COMPUTERNAME" FontSize="12" Foreground="#8B949E" HorizontalAlignment="Right"/>
                    <TextBlock x:Name="TxtProfileSummary" Text="Detectando estado..." FontSize="11" Foreground="#58A6FF" HorizontalAlignment="Right"/>
                </StackPanel>
            </Grid>
        </Border>

        <!-- CONTENEDOR CENTRAL DE VISTAS -->
        <Grid Grid.Row="1" Margin="16">

            <!-- ========================================================= -->
            <!-- VISTA 1: SONDEO, DIAGNOSTICO Y BENCHMARK PASIVO           -->
            <!-- ========================================================= -->
            <Grid x:Name="ViewSondeo" Visibility="Visible">
                <Grid.ColumnDefinitions>
                    <ColumnDefinition Width="420"/>
                    <ColumnDefinition Width="16"/>
                    <ColumnDefinition Width="*"/>
                </Grid.ColumnDefinitions>

                <!-- Columna Izquierda: Presets por Etapa y Modulos -->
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

                <!-- Columna Derecha: Consola de Salida y Resumen -->
                <Border Grid.Column="2" Background="#161B22" BorderBrush="#30363D" BorderThickness="1" CornerRadius="6" Padding="16">
                    <Grid>
                        <Grid.RowDefinitions>
                            <RowDefinition Height="Auto"/>
                            <RowDefinition Height="*"/>
                        </Grid.RowDefinitions>
                        <TextBlock Grid.Row="0" Text="REGISTRO DE ACTIVIDAD Y RESUMEN EN VIVO" FontSize="13" FontWeight="Bold" Foreground="#58A6FF" Margin="0,0,0,10"/>
                        <TextBox x:Name="TxtLogSondeo" Grid.Row="1" Background="#0D1117" Foreground="#7EE787" BorderBrush="#30363D"
                                 FontFamily="Consolas" FontSize="12" IsReadOnly="True" TextWrapping="Wrap"
                                 VerticalScrollBarVisibility="Auto" Padding="10"
                                 Text="Listo. Selecciona un flujo a la izquierda (ej. Recepcion, Entrega o Chequeo Express) y presiona 'Ejecutar Sondeo'."/>
                    </Grid>
                </Border>
            </Grid>

            <!-- ========================================================= -->
            <!-- VISTA 2: TWEAKS Y PERFILES (ESTILO WINUTIL 2 COLUMNAS)    -->
            <!-- ========================================================= -->
            <Grid x:Name="ViewTweaks" Visibility="Collapsed">
                <Grid.RowDefinitions>
                    <RowDefinition Height="Auto"/>
                    <RowDefinition Height="*"/>
                    <RowDefinition Height="Auto"/>
                </Grid.RowDefinitions>

                <!-- Barra superior de seleccion rapida de Perfiles -->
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

                <!-- Columnas de Tweaks estilo WinUtil -->
                <Grid Grid.Row="1">
                    <Grid.ColumnDefinitions>
                        <ColumnDefinition Width="*"/>
                        <ColumnDefinition Width="14"/>
                        <ColumnDefinition Width="*"/>
                    </Grid.ColumnDefinitions>

                    <!-- Columna 1: NIVEL 1 - SEGUROS -->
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

                    <!-- Columna 2: NIVEL 2 (MEDIO) Y NIVEL 3 (CRITICO) -->
                    <Grid Grid.Column="2">
                        <Grid.RowDefinitions>
                            <RowDefinition Height="*"/>
                            <RowDefinition Height="12"/>
                            <RowDefinition Height="*"/>
                        </Grid.RowDefinitions>

                        <!-- Nivel 2: Riesgo Medio -->
                        <Border Grid.Row="0" Background="#161B22" BorderBrush="#30363D" BorderThickness="1" CornerRadius="6" Padding="14">
                            <Grid>
                                <Grid.RowDefinitions>
                                    <RowDefinition Height="Auto"/>
                                    <RowDefinition Height="*"/>
                                </Grid.RowDefinitions>
                                <StackPanel Grid.Row="0" Margin="0,0,0,8">
                                    <TextBlock x:Name="HdrNivel2" Text="NIVEL 2: RIESGO MEDIO (AVANZADOS / TELEMETRIA)" FontSize="13.5" FontWeight="Bold" Foreground="#D29922"/>
                                    <TextBlock Text="Pueden mostrar avisos de 'administrado por tu organizacion' o remover el panel de Widgets." FontSize="11" Foreground="#8B949E" TextWrapping="Wrap"/>
                                </StackPanel>
                                <ScrollViewer Grid.Row="1" VerticalScrollBarVisibility="Auto">
                                    <StackPanel x:Name="PanelTweaksMedio"/>
                                </ScrollViewer>
                            </Grid>
                        </Border>

                        <!-- Nivel 3: Riesgo Critico -->
                        <Border Grid.Row="2" Background="#161B22" BorderBrush="#30363D" BorderThickness="1" CornerRadius="6" Padding="14">
                            <Grid>
                                <Grid.RowDefinitions>
                                    <RowDefinition Height="Auto"/>
                                    <RowDefinition Height="*"/>
                                </Grid.RowDefinitions>
                                <StackPanel Grid.Row="0" Margin="0,0,0,8">
                                    <TextBlock x:Name="HdrNivel3" Text="NIVEL 3: RIESGO CRITICO (PRECAUCION)" FontSize="13.5" FontWeight="Bold" Foreground="#F85149"/>
                                    <TextBlock Text="Pueden afectar notificaciones en segundo plano (WhatsApp/Alarmas), Microsoft Store o OfficeHub." FontSize="11" Foreground="#8B949E" TextWrapping="Wrap"/>
                                </StackPanel>
                                <ScrollViewer Grid.Row="1" VerticalScrollBarVisibility="Auto">
                                    <StackPanel x:Name="PanelTweaksCritico"/>
                                </ScrollViewer>
                            </Grid>
                        </Border>
                    </Grid>
                </Grid>

                <!-- Barra Inferior de Ejecucion y Reversion -->
                <Border Grid.Row="2" Background="#161B22" BorderBrush="#30363D" BorderThickness="1" CornerRadius="6" Padding="12,10" Margin="0,12,0,0">
                    <Grid>
                        <Grid.ColumnDefinitions>
                            <ColumnDefinition Width="*"/>
                            <ColumnDefinition Width="Auto"/>
                        </Grid.ColumnDefinitions>
                        <TextBlock x:Name="TxtTweaksHint" Grid.Column="0" VerticalAlignment="Center" Foreground="#8B949E" FontSize="12"
                                   Text="Pasa el cursor sobre cualquier ajuste para leer su descripcion tecnica y advertencias."/>
                        <StackPanel Grid.Column="1" Orientation="Horizontal">
                            <Button x:Name="BtnAplicarTweaks" Content="Aplicar Tweaks Marcados (Con Backup)" Style="{StaticResource ActionButton}"/>
                            <Button x:Name="BtnRevertirTweaks" Content="Revertir Tweaks Marcados" Style="{StaticResource DangerButton}"/>
                            <Button x:Name="BtnRevertirTodo" Content="EMERGENCIA: Revertir TODO a Original" Style="{StaticResource DangerButton}" Background="#B62324" BorderBrush="#F85149"/>
                        </StackPanel>
                    </Grid>
                </Border>
            </Grid>

            <!-- ========================================================= -->
            <!-- VISTA 3: COMPARATIVA ANTES VS AHORA E HISTORIAL           -->
            <!-- ========================================================= -->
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

        <!-- BARRA DE ESTADO INFERIOR -->
        <Border Grid.Row="2" Background="#0D1117" BorderBrush="#30363D" BorderThickness="0,1,0,0" Padding="18,0">
            <Grid>
                <TextBlock x:Name="TxtStatusBar" Text="Estado: Listo | Modo seguro con respaldo pre-aplicacion activo" VerticalAlignment="Center" FontSize="11.5" Foreground="#8B949E"/>
                <TextBlock Text="Inspirado en la arquitectura modular de WinUtil - SysVanguard" VerticalAlignment="Center" HorizontalAlignment="Right" FontSize="11" Foreground="#484F58"/>
            </Grid>
        </Border>
    </Grid>
</Window>
"@

    $reader = New-Object System.Xml.XmlNodeReader $xaml
    $window = [Windows.Markup.XamlReader]::Load($reader)

    # Obtener referencias a controles XAML
    $BtnTabSondeo      = $window.FindName("BtnTabSondeo")
    $BtnTabTweaks      = $window.FindName("BtnTabTweaks")
    $BtnTabComparativa = $window.FindName("BtnTabComparativa")

    $ViewSondeo        = $window.FindName("ViewSondeo")
    $ViewTweaks        = $window.FindName("ViewTweaks")
    $ViewComparativa   = $window.FindName("ViewComparativa")

    $TxtProfileSummary = $window.FindName("TxtProfileSummary")
    $TxtStatusBar      = $window.FindName("TxtStatusBar")

    # Controles Vista 1 (Sondeo)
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

    # Controles Vista 2 (Tweaks)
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

    # Controles Vista 3 (Comparativa / Historial)
    $BtnRefrescarHist   = $window.FindName("BtnRefrescarHist")
    $GridComparativa    = $window.FindName("GridComparativa")
    $GridHistorial      = $window.FindName("GridHistorial")

    # Mapa de checkboxes de tweaks generados dinamicamente
    $script:TweakCheckboxes = @{}

    $UpdateSelectionCounter = {
        $marcados = @($script:TweakCheckboxes.Values | Where-Object { $_.IsChecked -eq $true }).Count
        $BtnAplicarTweaks.Content  = "Aplicar Marcados ($marcados)"
        $BtnRevertirTweaks.Content = "Revertir Marcados ($marcados)"
    }

    # Funcion para poblar y refrescar el estado en vivo de los 19 tweaks
    # IMPORTANTE: Todas las casillas inician DESMARCADAS ($false) para que el usuario solo ejecute lo que marque explicitamente.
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

    # Funcion para poblar tablas de Comparativa e Historial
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

    # Navegacion entre pestanas superiores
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
        & $RefreshTweaksUi
        & $SetActiveTab 'Tweaks'
    })
    $BtnTabComparativa.Add_Click({
        & $RefreshHistoryUi
        & $SetActiveTab 'Comparativa'
    })

    # Botones de Presets rapidos en Vista 1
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

    # Ejecutar Sondeo desde GUI
    $BtnEjecutarSondeo.Add_Click({
        $etq = $CmbEtiqueta.SelectedItem.Content.ToString()
        $TxtLogSondeo.Text = "=== Iniciando flujo [$etq] ($(Get-Date -Format 'HH:mm:ss')) ===`r`n"
        $TxtStatusBar.Text = "Ejecutando auditoria [$etq]... Por favor espere."
        [System.Windows.Forms.Application]::DoEvents() 2>$null
        $window.Dispatcher.Invoke([Action]{}, [Windows.Threading.DispatcherPriority]::Background)

        $rep = [ordered]@{ Etiqueta = $etq }

        if ($ChkRestorePoint.IsChecked) {
            $TxtLogSondeo.AppendText("-> Verificando/creando Punto de Restauracion...`r`n")
            $window.Dispatcher.Invoke([Action]{}, [Windows.Threading.DispatcherPriority]::Background)
            $rep.RestorePoint = Ensure-RestorePoint -Forzar
        } else {
            $rep.RestorePoint = [ordered]@{ Status = "Omitido desde GUI" }
        }

        if ($ChkHardware.IsChecked) {
            $TxtLogSondeo.AppendText("-> Auditando Hardware, Discos, Contadores SMART y Bateria...`r`n")
            $window.Dispatcher.Invoke([Action]{}, [Windows.Threading.DispatcherPriority]::Background)
            $rep.Hardware = Get-HardwareStatus
        }
        if ($ChkNetwork.IsChecked) {
            $TxtLogSondeo.AppendText("-> Auditando Red, DNS, Proxy y archivo hosts...`r`n")
            $window.Dispatcher.Invoke([Action]{}, [Windows.Threading.DispatcherPriority]::Background)
            $rep.NetworkAudit = Get-NetworkAndHostsAudit
        }
        if ($ChkPersistence.IsChecked) {
            $TxtLogSondeo.AppendText("-> Auditando Persistencia (Arranque, Tareas Programadas y Firmas)...`r`n")
            $window.Dispatcher.Invoke([Action]{}, [Windows.Threading.DispatcherPriority]::Background)
            $rep.Persistence = Get-StartupAudit
        }
        if ($ChkAntivirus.IsChecked) {
            $TxtLogSondeo.AppendText("-> Consultando Antivirus (SecurityCenter2 decodificado)...`r`n")
            $window.Dispatcher.Invoke([Action]{}, [Windows.Threading.DispatcherPriority]::Background)
            $rep.Antivirus = Get-InstalledAntivirus
        }
        if ($ChkSystemState.IsChecked) {
            $TxtLogSondeo.AppendText("-> Consultando Estado del Sistema, Eventos Criticos (7d) e Inventario...`r`n")
            $window.Dispatcher.Invoke([Action]{}, [Windows.Threading.DispatcherPriority]::Background)
            $rep.SystemState    = Get-SystemState
            $rep.CriticalEvents = Get-CriticalEvents
            $rep.Programs       = Get-ProgramInventory
        }
        if ($ChkDefender.IsChecked) {
            $TxtLogSondeo.AppendText("-> Ejecutando Quick Scan con Windows Defender (MpCmdRun)...`r`n")
            $window.Dispatcher.Invoke([Action]{}, [Windows.Threading.DispatcherPriority]::Background)
            $rep.Defender = Invoke-DefenderScan
        }
        if ($ChkBenchmark.IsChecked) {
            $TxtLogSondeo.AppendText("-> Muestreando rendimiento pasivo en reposo (60 segundos)...`r`n")
            $window.Dispatcher.Invoke([Action]{}, [Windows.Threading.DispatcherPriority]::Background)
            $rep.Benchmark = Measure-SystemBaseline -DurationSeconds 60 -IntervalSeconds 3
        }

        $histPath = Save-History $rep $ScriptVersion $etq
        $outHtml  = New-HtmlReport $rep $histPath $ScriptVersion

        $TxtLogSondeo.AppendText("`r`n[COMPLETADO] Historial actualizado y reporte HTML abierto:`r`n$outHtml`r`n")
        $TxtStatusBar.Text = "Sondeo [$etq] completado. Reporte generado en Escritorio."
        & $RefreshHistoryUi
    })

    # Botones de la Vista 2 (Tweaks)
    $BtnSelSeguros.Add_Click({
        foreach ($kv in $script:TweakCheckboxes.GetEnumerator()) {
            $tag = $kv.Value.Tag
            # Marca solo los de Nivel 1 (Seguros) que aun NO estan activos (excluyendo limpiezas puntuales salvo que se marquen a mano)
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
        $TxtStatusBar.Text = "Estado de Tweaks actualizado en milisegundos desde el Registro de Windows."
    })

    $BtnAplicarTweaks.Add_Click({
        $seleccionados = @($script:TweakCheckboxes.Values | Where-Object { $_.IsChecked -eq $true } | ForEach-Object { $_.Tag })
        if ($seleccionados.Count -eq 0) {
            [System.Windows.MessageBox]::Show("Marca al menos una casilla [X] de los ajustes que deseas aplicar.", "SysVanguard", 'OK', 'Information') | Out-Null
            return
        }
        $listaNombres = ($seleccionados | ForEach-Object { " - [$($_.NivelKey)] $($_.Nombre)" }) -join "`n"
        $msg = "Se aplicaran UNICAMENTE los siguientes $($seleccionados.Count) ajuste(s) marcados:`n`n$listaNombres`n`n(Con respaldo automatico en tweaks_state.json). ¿Continuar?"
        $res = [System.Windows.MessageBox]::Show($msg, "Confirmar Aplicacion ($($seleccionados.Count) ajustes)", 'YesNo', 'Question')
        if ($res -eq 'Yes') {
            $idx = 0
            foreach ($t in $seleccionados) {
                $idx++
                $TxtStatusBar.Text = "Aplicando ($idx/$($seleccionados.Count)): $($t.Nombre)..."
                $window.Dispatcher.Invoke([Action]{}, [Windows.Threading.DispatcherPriority]::Background)
                Invoke-Tweak -TweakId $t.Id -NivelKey $t.NivelKey | Out-Null
            }
            & $RefreshTweaksUi
            $TxtStatusBar.Text = "Listo: Se aplicaron $($seleccionados.Count) ajuste(s) correctamente."
            [System.Windows.MessageBox]::Show("Se aplicaron los $($seleccionados.Count) ajustes seleccionados de forma instantanea.", "SysVanguard", 'OK', 'Information') | Out-Null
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
        if ($res -eq 'Yes') {
            $idx = 0
            foreach ($t in $seleccionados) {
                $idx++
                $TxtStatusBar.Text = "Revirtiendo ($idx/$($seleccionados.Count)): $($t.Nombre)..."
                $window.Dispatcher.Invoke([Action]{}, [Windows.Threading.DispatcherPriority]::Background)
                Undo-Tweak -TweakId $t.Id | Out-Null
            }
            & $RefreshTweaksUi
            $TxtStatusBar.Text = "Listo: Se revirtieron $($seleccionados.Count) ajuste(s) a su estado original."
            [System.Windows.MessageBox]::Show("Se revirtieron los $($seleccionados.Count) ajustes seleccionados.", "SysVanguard", 'OK', 'Information') | Out-Null
        }
    })

    $BtnRevertirTodo.Add_Click({
        $msg = "Esta accion desactivara TODOS los perfiles y restaurara los valores originales de Registro y Servicios para los 19 tweaks.`n`n¿Confirmas la reversion total?"
        $res = [System.Windows.MessageBox]::Show($msg, "Reversion Total de Emergencia", 'YesNo', 'Warning')
        if ($res -eq 'Yes') {
            $stAll = Get-AllTweaksStatus
            foreach ($t in $stAll.Tweaks) {
                if ($t.Activo -or $t.TieneBackup) {
                    Undo-Tweak -TweakId $t.Id | Out-Null
                }
            }
            & $RefreshTweaksUi
            $TxtStatusBar.Text = "Reversion total completada: todos los tweaks fueron restaurados."
            [System.Windows.MessageBox]::Show("Todos los perfiles fueron revertidos al estado original.", "SysVanguard", 'OK', 'Information') | Out-Null
        }
    })

    $BtnRefrescarHist.Add_Click({ & $RefreshHistoryUi })

    # Inicializar datos al abrir la ventana
    & $RefreshTweaksUi
    & $RefreshHistoryUi

    [void]$window.ShowDialog()
}

Export-ModuleMember -Function Show-SysVanguardGui
