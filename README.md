# SysVanguard

Suite modular de diagnóstico profundo, medición de rendimiento pasivo, comparativa estadística ("Antes vs. Después"), gestión de software vía WinGet y optimización reversible para PCs con Windows, diseñada para soporte técnico profesional e independiente. Estrictamente Windows — sin modding destructivo ni estrés térmico riesgoso.

La versión activa del proyecto se define en un único origen: [config/version.psd1](file:///c:/Users/felip/Proyectos/00_PROYECTOS_CORE/sysvanguard/config/version.psd1).

---

## Filosofía del proyecto: Seguridad Primero (Security First)

1. **Sondeo y Auditoría por Etapa de Trabajo**: Diagnóstico de solo lectura estructurado según el flujo real del técnico (`[ENTRADA / Antes]`, `[SALIDA / Después]`, `[RAPIDO]` o `[A MEDIDA]`).
2. **Almacenamiento Endurecido Anti-EoP (`Storage.psm1`)**: Los respaldos de estado e historial en `%ProgramData%\SondeoPC` rompen herencia y restringen escritura exclusivamente a `SYSTEM` y `Administradores`, además de validar cada restauración contra una lista blanca estricta del catálogo.
3. **Medición de Rendimiento Pasivo (Benchmark Stand-by)**: Muestreo estadístico en reposo (CPU, RAM, temperatura y procesos de fondo) sin aplicar estrés térmico destructivo.
4. **Catálogo de Tweaks Dinámico y 100% Reversible**: Directivas basadas en GPOs oficiales y ajustes verificados de WinUtil organizadas por secciones descubiertas dinámicamente en [essential.json](file:///c:/Users/felip/Proyectos/00_PROYECTOS_CORE/sysvanguard/config/essential.json) (`Seguros`, `Navegadores` con Edge + Brave, `RiesgoMedio` y `RiesgoCritico`), con respaldo pre-aplicación, auto-saneamiento de snapshots e indicador de reinicio requerido.
5. **Interfaz Dual (Consola + Ventana Gráfica WPF Asíncrona)**: Menú en consola y ventana nativa WPF en Modo Oscuro con 4 pestañas ejecutadas sobre un `Runspace` en segundo plano para que la ventana jamás deje de responder.

---

## Estructura Modular del Proyecto

```text
sysvanguard/
│
├── config/                               # Catálogos y configuración declarativa
│   ├── version.psd1                      # Fuente única de verdad de versión del proyecto
│   ├── presets.psd1                      # Flujos por etapa (Entrada, Salida, Rapido, BenchmarkSolo, Completo)
│   ├── essential.json                    # Catálogo dinámico de tweaks (Seguros, Navegadores, RiesgoMedio, RiesgoCritico)
│   ├── software.json                     # Catálogo y Kits configurables para Microsoft WinGet (incluye Zen Browser)
│   └── branding.psd1                     # Personalización de marca/contacto para reportes HTML/PDF
│
├── docs/
│   └── tweaks.json                       # Referencia histórica original (WinUtil) fuera del entorno activo
│
├── modules/                              # Módulos organizados por dominio
│   ├── Core/
│   │   └── Storage.psm1                  # Endurecimiento ACL de %ProgramData%\SondeoPC, versión y escapado HTML/XML
│   ├── Audit/
│   │   ├── Hardware.psm1                 # Discos + SMART, Drivers PnP con error, espacio, temp y batería
│   │   ├── Persistence.psm1              # Arranque, Tareas multi-acción, COM Hijack, LOLBins y firmas
│   │   ├── SystemState.psm1              # Tiempo de Boot, BSOD (30d), BitLocker, Salud CBS, Red/hosts y Apps
│   │   └── Defender.psm1                 # AV decodificado y Quick Scan desacoplado (amenazas activas vs historial)
│   ├── Actions/
│   │   ├── RestorePoint.psm1             # Puntos de restauración preservando políticas del Registro
│   │   ├── Tweaks.psm1                   # Motor dinámico por secciones con snapshot seguro y rollback granular/total
│   │   └── Software.psm1                 # Instalador, actualizador y desinstalador WinGet por lista blanca + Kits
│   ├── Benchmark/
│   │   └── Benchmark.psm1                # Muestreo pasivo en reposo (CPU, RAM, Temp y Top 5 procesos delta)
│   ├── Report/
│   │   └── Report.psm1                   # Reporte HTML/PDF (@media print), barras Antes/Ahora e historial
│   └── UI/
│       ├── MainWindow.xaml               # Definición declarativa WPF en Modo Oscuro (4 pestañas + Dark DataGrid)
│       └── Gui.psm1                      # Controlador WPF asíncrono dinámico (Runspace + DispatcherTimer)
│
├── tests/
│   ├── Tweaks.Tests.ps1                  # Pruebas Pester de ida y vuelta aisladas en HKCU:\Software\SysVanguardTest
│   └── SmokeTest.ps1                     # Suite automatizada determinista (AST, JSON, seguridad, Pester y XAML)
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
* `7) [PERFILES]` Gestor dinámico de Tweaks Reversibles (por sección + control 1 por 1 + reversión total).
* `8) [WINGET]` Gestor de Software Esencial (Instalar, Actualizar, Desinstalar y Kits rápidos).
* `9) [GUI]` Ventana Gráfica Interactiva WPF en Modo Oscuro.

### 2. Abrir Directamente la Ventana Gráfica (WPF Dark GUI)
```powershell
powershell -ExecutionPolicy Bypass -File .\sysvanguard.ps1 -Gui
```

### 3. CLI Desatendido y Suite de Pruebas
```powershell
# Ejecutar un flujo directo por CLI
powershell -ExecutionPolicy Bypass -File .\sysvanguard.ps1 -Preset Rapido

# Ejecutar pruebas Pester aisladas del motor de Tweaks (no requiere Admin)
powershell -NoProfile -ExecutionPolicy Bypass -Command "Import-Module Pester; Invoke-Pester .\tests\Tweaks.Tests.ps1"

# Ejecutar suite completa SmokeTest + Pester (no requiere Admin)
powershell -NoProfile -ExecutionPolicy Bypass -File .\tests\SmokeTest.ps1
```
