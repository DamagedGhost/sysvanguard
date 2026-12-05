# SysVanguard

Suite modular de diagnóstico profundo, medición de rendimiento pasivo, comparativa estadística (*Antes vs. Ahora*), gestión de software vía Microsoft WinGet y ajustes reversibles para equipos Windows, diseñada para soporte técnico profesional e independiente. Estrictamente Windows PowerShell 5.1+ — sin modding destructivo ni estrés térmico riesgoso.

La versión activa del proyecto se define en una única fuente de verdad: [`config/version.psd1`](config/version.psd1).

---

## Ejecución e Instalación Rápida (Bootstrapper)

Abre **PowerShell como Administrador** y ejecuta el lanzador verificador (`install.ps1`), que descarga el release fijado, valida estrictamente su hash **SHA-256** antes de tocar `%ProgramFiles%\SysVanguard` y preserva tu [`config/branding.psd1`](config/branding.psd1) local:

```powershell
# Descarga verificada (tag fijo por defecto) e inicio en consola
irm https://raw.githubusercontent.com/DamagedGhost/sysvanguard/main/install.ps1 | iex
```

Con parámetros opcionales:

```powershell
# Abrir directamente la interfaz gráfica nativa (WPF)
& ([scriptblock]::Create((irm https://raw.githubusercontent.com/DamagedGhost/sysvanguard/main/install.ps1))) -Gui

# Ejecutar un preset desatendido (Entrada, Salida, Rapido, BenchmarkSolo, Completo)
& ([scriptblock]::Create((irm https://raw.githubusercontent.com/DamagedGhost/sysvanguard/main/install.ps1))) -Preset Rapido

# Descargar e instalar sin iniciar la aplicación (-NoRun) o restaurar branding de fábrica (-ResetConfig)
& ([scriptblock]::Create((irm https://raw.githubusercontent.com/DamagedGhost/sysvanguard/main/install.ps1))) -NoRun
```

---

## Filosofía: Seguridad Primero (*Security First*)

1. **Diagnóstico por Etapa de Trabajo**: Flujos de solo lectura pensados para taller y soporte remoto (`Entrada`, `Salida`, `Rapido`, `BenchmarkSolo` o `A medida`).
2. **Almacenamiento Endurecido Anti-EoP (`Storage.psm1`)**: `%ProgramData%\SondeoPC` rompe herencia y restringe permisos de escritura exclusivamente a `SYSTEM` y `Administradores` por SID, además de validar cada clave restaurada contra la lista blanca del catálogo.
3. **Benchmark Pasivo en Reposo (*Stand-by*)**: Muestreo estadístico de CPU, RAM, temperatura y procesos en segundo plano sin someter el equipo a cargas térmicas destructivas.
4. **Ajustes Dinámicos 100% Reversibles**: Directivas basadas en GPOs oficiales y ajustes verificados organizadas dinámicamente en [`config/essential.json`](config/essential.json) (`Seguros`, `Navegadores` con Edge y Brave, `RiesgoMedio` y `RiesgoCritico`), con snapshot previo, auto-saneamiento de estados legados e indicador de reinicio requerido `(R)`.
5. **Interfaz Unificada en 5 Secciones (CLI + GUI WPF Asíncrona)**: Menú en consola y ventana nativa WPF sobre `Runspace` en segundo plano (sin congelar la UI), con selector de tema en vivo (**`Ghost`**, **`Oscuro`** y **`Claro`**) persistido en [`config/branding.psd1`](config/branding.psd1).
6. **Informes HTML/PDF Autónomos (Cero Recursos Externos)**: Reportes listos para entregar al cliente en tema **`Archivo`** (claro técnico, por defecto) o **`Ghost`** (oscuro), con hoja `@media print` dedicada para exportar a PDF (`Ctrl + P`), panel `01 // VEREDICTO` ordenado por severidad (`[ FAIL ]` → `[ WARN ]` → `[ OK ]`), barras segmentadas *Antes / Ahora*, índice lateral y tablas extensas desplegables con auto-expansión al imprimir.

---

## Modelo de 5 Secciones (GUI y Consola)

| Sección | Propósito |
| :--- | :--- |
| **`01 PANEL`** | Lectura rápida del equipo, estado de línea base *Entrada*, corridas registradas, tweaks activos, reinicio pendiente y disponibilidad de WinGet. |
| **`02 DIAGNÓSTICO`** | Presets canónicos (`Entrada`, `Salida`, `Rapido`, `Solo Reposo`) y constructor modular a medida con generación de reporte HTML. |
| **`03 AJUSTES`** | Catálogo reversible con subfiltros (`Todo`, `Sistema`, `Navegadores`), perfiles rápidos por nivel y reversión individual o total de emergencia. |
| **`04 SOFTWARE`** | Catálogo curado por lista blanca para Microsoft WinGet con Kits rápidos (`Basico`, `Oficina`, `Soporte`) y acciones de **Instalar**, **Actualizar** y **Desinstalar**. |
| **`05 ARCHIVO`** | Comparativa estadística *Antes vs. Ahora*, historial local de corridas (`historial.json`) y acceso directo a reportes HTML generados. |

---

## Estructura del Proyecto

```text
sysvanguard/
├── .github/workflows/
│   └── release.yml                       # CI (SmokeTest en PS 5.1) + empaquetado ZIP/SHA256 + GitHub Release
├── config/
│   ├── version.psd1                      # Fuente única de versión del proyecto
│   ├── presets.psd1                      # Flujos por etapa (Entrada, Salida, Rapido, BenchmarkSolo, Completo)
│   ├── essential.json                    # Catálogo dinámico de ajustes (Seguros, Navegadores, RiesgoMedio, RiesgoCritico)
│   ├── software.json                     # Catálogo y Kits configurables para WinGet
│   └── branding.psd1                     # Marca, contacto, tema de reporte (Archivo/Ghost) y TemaGui (Ghost/Oscuro/Claro)
├── docs/
│   ├── DESIGN.md                         # Especificación de diseño visual, tokens, accesibilidad e impresión
│   └── tweaks.json                       # Referencia histórica pasiva fuera del entorno de ejecución
├── modules/
│   ├── Core/Storage.psm1                 # Endurecimiento ACL por SID, lectura de versión y sanitización HTML/XML
│   ├── Audit/
│   │   ├── Hardware.psm1                 # Discos físicos + SMART, Drivers PnP con error, espacio lógico, temp y batería
│   │   ├── Persistence.psm1              # Arranque, tareas programadas, COM Hijack, LOLBins fileless y firmas Authenticode
│   │   ├── SystemState.psm1              # Tiempo de arranque, BSOD (30d), BitLocker, integridad DISM/CBS, Red/hosts y Apps
│   │   └── Defender.psm1                 # Antivirus (SecurityCenter2) y Quick Scan desacoplado con severidades traducidas
│   ├── Actions/
│   │   ├── RestorePoint.psm1             # Puntos de restauración preservando políticas originales del Registro
│   │   ├── Tweaks.psm1                   # Motor dinámico por secciones con snapshot seguro y rollback granular/total
│   │   └── Software.psm1                 # Instalar, actualizar y desinstalar paquetes WinGet validados por lista blanca
│   ├── Benchmark/Benchmark.psm1          # Muestreo pasivo en reposo (CPU, RAM, temperatura y Top 5 procesos delta)
│   ├── Report/Report.psm1                # Generador de informes HTML/PDF (temas Archivo/Ghost, Veredicto, @media print)
│   └── UI/
│       ├── MainWindow.xaml               # Interfaz declarativa WPF (5 vistas, DataGrid plano y tokens descongelados)
│       └── Gui.psm1                      # Controlador WPF asíncrono (Runspace + DispatcherTimer + Set-GuiTheme en vivo)
├── tests/
│   ├── Tweaks.Tests.ps1                  # Suite Pester (compatible v3/v5) aislada en HKCU:\Software\SysVanguardTest
│   └── SmokeTest.ps1                     # Validación determinista (AST, ASCII en install.ps1, JSON, HTML anti-XSS, XAML y Pester)
├── install.ps1                           # Bootstrapper remoto en ASCII puro con verificación estricta SHA-256
├── sysvanguard.ps1                       # Orquestador principal unificado (Consola + CLI + Lanzador GUI)
├── sondeo.ps1                            # Alias ligero de retrocompatibilidad CLI
├── LICENSE                               # Licencia MIT
└── THIRD_PARTY_NOTICES.md                # Avisos y atribuciones de terceros
```

---

## Ejecución Local / Repositorio Clonado

### 1. Menú Interactivo en Consola (como Administrador)
```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\sysvanguard.ps1
```
Opciones del menú unificado:
* `1) 01 // PANEL` — Estado general del equipo, línea base, reinicio pendiente y WinGet.
* `2) 02 // DIAGNOSTICO` — Presets `Entrada`, `Salida`, `Rapido`, `Solo Reposo` y selector `A medida`.
* `3) 03 // AJUSTES` — Subsecciones `Sistema` y `Navegadores`, perfiles por nivel y reversión.
* `4) 04 // SOFTWARE` — Kits y catálogo WinGet (instalar, actualizar y desinstalar).
* `5) 05 // ARCHIVO` — Historial de corridas, comparativa *Antes vs. Ahora* y apertura de reportes HTML.
* `G) [GUI]` — Abrir ventana gráfica interactiva WPF.

### 2. Interfaz Gráfica Directa (WPF)
```powershell
powershell -NoProfile -ExecutionPolicy Bypass -STA -File .\sysvanguard.ps1 -Gui
```

### 3. Modo CLI Desatendido
```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\sysvanguard.ps1 -Preset Entrada
powershell -NoProfile -ExecutionPolicy Bypass -File .\sysvanguard.ps1 -Preset Salida -BenchmarkSeconds 60
```

### 4. Suite de Pruebas Automatizadas (no requiere Administrador)
```powershell
# Ejecuta validación AST, pureza ASCII del bootstrapper, catálogos, anti-XSS HTML, instanciación WPF y Pester
powershell -NoProfile -ExecutionPolicy Bypass -File .\tests\SmokeTest.ps1
```

---

## Personalización de Marca y Temas

Edita [`config/branding.psd1`](config/branding.psd1) para personalizar los encabezados entregados a tus clientes y los temas por defecto (el instalador `install.ps1` conserva este archivo automáticamente al actualizar):

```powershell
@{
    NombreServicio = 'SysVanguard - Soporte y Mantenimiento Tecnico'
    Subtitulo      = 'Informe Tecnico de Diagnostico, Seguridad y Rendimiento'
    Contacto       = 'soporte@tudominio.com | +56 9 0000 0000'
    NotaPie        = 'Documento generado de forma automatizada. Para guardar como PDF presione Ctrl + P en su navegador.'
    Tema           = 'Archivo'   # 'Archivo' (claro para entrega/PDF) o 'Ghost' (oscuro)
    TemaGui        = 'Ghost'     # 'Ghost', 'Oscuro' o 'Claro' (también seleccionable en vivo desde la GUI)
}
```

---

## Licencia

Distribuido bajo licencia [MIT](LICENSE). Consulta [`THIRD_PARTY_NOTICES.md`](THIRD_PARTY_NOTICES.md) para atribuciones de catálogos de referencia.
