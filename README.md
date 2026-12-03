# SysVanguard (v0.9.0)

Suite modular de diagnóstico profundo, medición de rendimiento pasivo, comparativa estadística ("Antes vs. Después"), instalación desatendida por WinGet y optimización reversible para PCs con Windows, diseñada para soporte técnico profesional e independiente. Estrictamente Windows — sin modding destructivo ni estrés térmico riesgoso.

---

## Filosofía del proyecto: Seguridad Primero (Security First)

1. **Sondeo y Auditoría por Etapa de Trabajo**: Diagnóstico de solo lectura estructurado según el flujo real del técnico (`[ENTRADA / Antes]`, `[SALIDA / Después]`, `[RAPIDO]` o `[A MEDIDA]`).
2. **Almacenamiento Endurecido Anti-EoP (`Storage.psm1`)**: Los respaldos de estado e historial en `%ProgramData%\SondeoPC` rompen herencia y restringen escritura exclusivamente a `SYSTEM` y `Administradores`, además de validar cada restauración contra una lista blanca estricta del catálogo.
3. **Medición de Rendimiento Pasivo (Benchmark Stand-by)**: Muestreo estadístico en reposo (CPU, RAM, temperatura y procesos de fondo) sin aplicar estrés térmico destructivo.
4. **Perfiles de Tweaks 100% Controlados y Reversibles**: 19 directivas basadas en GPOs oficiales y ajustes verificados de WinUtil divididos en 3 niveles (`Seguros`, `RiesgoMedio`, `RiesgoCritico`), con respaldo pre-aplicación, auto-saneamiento de snapshots e indicador de reinicio requerido.
5. **Interfaz Dual (Consola + Ventana Gráfica WPF Asíncrona)**: Menú rápido en consola y ventana nativa WPF en Modo Oscuro con 4 pestañas ejecutadas sobre un `Runspace` en segundo plano para que la ventana jamás deje de responder.

---

## Estructura Modular del Proyecto

```text
sysvanguard/
│
├── config/                               # Catálogos y configuración declarativa
│   ├── presets.psd1                      # Flujos por etapa (Entrada, Salida, Rapido, BenchmarkSolo, Completo)
│   ├── essential.json                    # Catálogo de 19 tweaks (3 niveles + flag requiere_reinicio)
│   ├── software.json                     # Catálogo verificado de 12 herramientas esenciales para WinGet
│   ├── branding.psd1                     # Personalización de marca/contacto para reportes HTML/PDF
│   └── tweaks.json                       # Catálogo original de referencia (WinUtil)
│
├── modules/                              # Módulos organizados por dominio
│   ├── Core/
│   │   └── Storage.psm1                  # Endurecimiento ACL de %ProgramData%\SondeoPC y escapado HTML/XML
│   ├── Audit/
│   │   ├── Hardware.psm1                 # Discos + SMART, Drivers PnP con error, espacio, temp y batería
│   │   ├── Persistence.psm1              # Arranque, Tareas multi-acción, COM Hijack, LOLBins y firmas
│   │   ├── SystemState.psm1              # Tiempo de Boot, BSOD (30d), BitLocker, Salud CBS, Red/hosts y Apps
│   │   └── Defender.psm1                 # AV decodificado y Quick Scan desacoplado (amenazas activas vs historial)
│   ├── Actions/
│   │   ├── RestorePoint.psm1             # Puntos de restauración preservando políticas del Registro
│   │   ├── Tweaks.psm1                   # Gestor de 3 Perfiles con snapshot seguro y rollback granular/total
│   │   └── Software.psm1                 # Instalador silencioso WinGet validado por lista blanca
│   ├── Benchmark/
│   │   └── Benchmark.psm1                # Muestreo pasivo en reposo (CPU, RAM, Temp y Top 5 procesos delta)
│   ├── Report/
│   │   └── Report.psm1                   # Reporte HTML/PDF (@media print), barras Antes/Ahora e historial
│   └── UI/
│       ├── MainWindow.xaml               # Definición declarativa WPF en Modo Oscuro (4 pestañas + Dark DataGrid)
│       └── Gui.psm1                      # Controlador WPF asíncrono (Runspace + DispatcherTimer + Cancelación)
│
├── tests/
│   └── SmokeTest.ps1                     # Suite automatizada de validación AST, seguridad, XAML y reportes
│
├── sysvanguard.ps1                       # ORQUESTADOR PRINCIPAL UNIFICADO (Consola + CLI + Lanzador GUI)
├── sondeo.ps1                            # Alias ligero para retrocompatibilidad CLI
└── README.md
```

---

## Cómo ejecutarlo

### 1. Menú Principal en Consola
```powershell
powershell -ExecutionPolicy Bypass -File .\sysvanguard.ps1
```
Opciones disponibles:
* `1) [ENTRADA]` Auditoría Inicial de Recepción (fija la línea base *Antes*).
* `2) [SALIDA]` Auditoría Final de Entrega (compara automáticamente contra *Entrada*).
* `3) [RAPIDO]` Chequeo Express de Salud (~10 segundos, sin esperas).
* `4) [REPOSO]` Solo Benchmark Pasivo Stand-by (60s / 120s / 180s).
* `5) [A MEDIDA]` Constructor interactivo con casillas `[X]`.
* `6) [HISTORIAL]` Tabla de corridas y comparativa `Antes -> Ahora` en consola.
* `7) [PERFILES]` Gestor de Tweaks Reversibles (3 Niveles + Control 1 por 1 + Reversión Total).
* `8) [WINGET]` Instalador de Software Esencial y Herramientas de Diagnóstico.
* `9) [GUI]` Ventana Gráfica Interactiva WPF en Modo Oscuro.

### 2. Abrir Directamente la Ventana Gráfica (WPF Dark GUI)
```powershell
powershell -ExecutionPolicy Bypass -File .\sysvanguard.ps1 -Gui
```

### 3. Modo CLI Desatendido y Suite de Pruebas
```powershell
# Ejecutar un flujo directo por CLI
powershell -ExecutionPolicy Bypass -File .\sysvanguard.ps1 -Preset Rapido

# Ejecutar pruebas automatizadas de integridad (no requiere permisos de Administrador)
powershell -NoProfile -ExecutionPolicy Bypass -File .\tests\SmokeTest.ps1
```

---

## Novedades Clave en Diagnóstico y Reportes (v0.9.0)

- **Tiempo real de arranque de Windows**: Mide los segundos del último inicio (`Diagnostics-Performance` ID 100 con fallback automático a inicio de servicios `EventLog` ID 6005) y lo incluye en la comparativa gráfica `Antes vs. Ahora`.
- **Auditoría de Drivers PnP**: Detecta dispositivos con errores en el Administrador de Dispositivos (`Win32_PnPEntity`) traduciendo códigos ConfigManager (`Código 10`, `28`, `43`, etc.).
- **Estabilidad, Cifrado e Integridad**: Reporta pantallazos azules recientes (`Minidump` / `WER BugCheck` últimos 30 días), estado de **BitLocker** en la unidad del sistema, reinicios pendientes (`RebootPending`) y salud rápida del almacén **DISM / CBS**.
- **Detección Anti-Evasión en Persistencia**: Audita todas las acciones de cada tarea programada, detecta *COM Hijacking* en `HKCU:` y alerta argumentos *fileless*/ofuscados en intérpretes firmados (`powershell -enc`, `mshta`, `rundll32`, `regsvr32`, etc.).
- **Reportes con Marca Propia e Impresión PDF**: Configurable desde `config/branding.psd1` y optimizado con `@media print` para guardar como PDF limpio desde el navegador (`Ctrl + P`).
