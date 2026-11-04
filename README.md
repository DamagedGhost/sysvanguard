# SysVanguard (v0.8.0)

Suite modular de diagnóstico, medición de rendimiento pasivo, comparativa estadística ("Antes vs. Después") y optimización técnica para PCs con Windows, diseñada para soporte técnico profesional e independiente. Estrictamente Windows — nada de modding destructivo ni desbloqueo de equipos, y sin desarme físico.

---

## Filosofía del proyecto: Seguridad Primero (Security First)

SysVanguard opera bajo un principio inquebrantable de separación de fases:

1. **Sondeo y Auditoría por Etapa de Trabajo**: Diagnóstico de solo lectura estructurado según el flujo real del técnico (`[ENTRADA / Antes]`, `[SALIDA / Después]`, `[RAPIDO]` o `[A MEDIDA]`). La única acción opcional que modifica el sistema es la creación preventiva de un Punto de Restauración.
2. **Medición de Rendimiento Pasivo (Benchmark Stand-by)**: Muestreo estadístico en reposo (CPU, RAM, temperatura y procesos de fondo) sin aplicar estrés térmico destructivo, protegiendo hardware con refrigeración comprometida.
3. **Comparativa Estadística ("Antes vs. Ahora")**: Seguimiento automático de métricas entre la recepción del equipo (`Entrada`) y la entrega (`Salida`), con cálculo de diferencias porcentuales y gráficos de barras en el reporte HTML.
4. **Acciones / Tweaks (BLOQUEADOS PREVENTIVAMENTE)**: Catálogo curado de 19 directivas basadas en WinUtil clasificado por nivel de riesgo. **Permanece deshabilitado por política de seguridad en el código** hasta completar validaciones de reversibilidad en laboratorio.

> [!IMPORTANT]
> **Regla de oro de SysVanguard:** Una herramienta técnica jamás debe "arreglar cosas sola" sin consentimiento informado ni aplicar ajustes que puedan comprometer la estabilidad del sistema del cliente.

---

## Estructura Modular del Proyecto

```text
sysvanguard/
│
├── config/                               # Catálogos y configuración declarativa
│   ├── presets.psd1                      # Presets por etapa (Entrada, Salida, Rapido, BenchmarkSolo, Completo)
│   ├── essential.json                    # Catálogo curado de 19 tweaks (Seguros, RiesgoMedio, RiesgoCritico)
│   └── tweaks.json                       # Catálogo original de referencia (WinUtil)
│
├── modules/                              # Módulos organizados por dominio
│   ├── Audit/                            # Diagnóstico profundo de solo lectura
│   │   ├── Hardware.psm1                 # Salud de discos + Contadores SMART, batería, espacio y temp WMI
│   │   ├── Persistence.psm1              # Arranque, Tareas Programadas, scripts, COM Handlers y firmas
│   │   ├── SystemState.psm1              # Uptime, activación, Red/DNS/Proxy/hosts, eventos e inventario
│   │   └── Defender.psm1                 # Detección de AV (bitmask decodificado) y scan no bloqueante
│   │
│   ├── Actions/                          # Modificación controlada del sistema
│   │   ├── RestorePoint.psm1             # Puntos de restauración e idempotencia diaria
│   │   └── Tweaks.psm1                   # Motor de optimizaciones (BLOQUEADO PREVENTIVAMENTE)
│   │
│   ├── Benchmark/                        # Medición de rendimiento cuantitativo
│   │   └── Benchmark.psm1                # Muestreo pasivo de reposo (Stand-by Baseline)
│   │
│   └── Report/                           # Documentación, comparativa y seguimiento
│       └── Report.psm1                   # Reporte HTML interactivo, barras Antes/Ahora e historial JSON
│
├── sysvanguard.ps1                       # ORQUESTADOR UNIFICADO (Menú por etapas + Constructor [X] + CLI)
├── sondeo.ps1                            # Alias ligero hacia sysvanguard.ps1 para retrocompatibilidad CLI
└── README.md
```

---

## Requisitos

- Windows 10 u 11 (64-bit).
- Windows PowerShell 5.1 (nativa del sistema, no requiere PowerShell 7).
- Permisos de Administrador.

---

## Cómo ejecutarlo

### 1. Menú Principal Unificado (Por Etapa de Trabajo)
```powershell
powershell -ExecutionPolicy Bypass -File .\sysvanguard.ps1
```
Presenta un tablero claro organizado según qué estás haciendo con el equipo:
* `1) [ENTRADA] Auditoría Inicial de Recepción (Antes)`: Punto de Restauración + Hardware/SMART + Red/Hosts + Arranque + AV/Defender + Benchmark (60s). Guarda la corrida con etiqueta `Entrada (Antes)` como línea base del cliente.
* `2) [SALIDA] Auditoría Final de Entrega (Después)`: Hardware/SMART + Red/Hosts + Arranque + AV + Estado + Benchmark (60s). Compara automáticamente contra la medición de `Entrada` y genera el reporte final de mejora.
* `3) [RAPIDO] Chequeo Express de Salud (~10 seg)`: Ejecuta todos los diagnósticos de hardware, SMART, red, `hosts`, arranque, antivirus y eventos sin esperas de escaneo de Defender ni de Benchmark.
* `4) [REPOSO] Solo Benchmark Pasivo Stand-by (60s / 120s / 180s)`: Mide uso de CPU, RAM, temperatura y procesos en segundo plano, guardando en historial y comparando resultados.
* `5) [A MEDIDA] Sondeo Personalizado (Casillas [X])`: Constructor interactivo para activar/desactivar cada módulo individualmente (`1`-`9`), elegir duración del benchmark y etiqueta de la corrida.
* `6) [HISTORIAL] Ver Comparativa Estadística y Corridas`: Muestra en consola las últimas 10 corridas del equipo y la tabla comparativa `Antes -> Ahora` sin necesidad de correr un nuevo escaneo.
* `7) [BLOQUEADO] Catálogo de Optimizaciones y Tweaks`: Aviso de seguridad y visor del catálogo en modo de solo lectura.

### 2. Ejecución por Línea de Comandos (CLI / Desatendido)
Tanto `sysvanguard.ps1` como el atajo `sondeo.ps1` admiten el parámetro `-Preset`:
```powershell
powershell -ExecutionPolicy Bypass -File .\sysvanguard.ps1 -Preset Entrada
powershell -ExecutionPolicy Bypass -File .\sysvanguard.ps1 -Preset Salida
powershell -ExecutionPolicy Bypass -File .\sysvanguard.ps1 -Preset Rapido
powershell -ExecutionPolicy Bypass -File .\sondeo.ps1 -Preset BenchmarkSolo -BenchmarkSeconds 120
```

---

## Capacidades de Auditoría y Diagnóstico

1. **Hardware y Contadores SMART ([Hardware.psm1](file:///c:/Users/felip/Proyectos/00_PROYECTOS_CORE/sysvanguard/modules/Audit/Hardware.psm1))**:
   - Combina `Get-PhysicalDisk` con `Get-StorageReliabilityCounter` para exponer temperatura del disco, porcentaje de desgaste (`Wear`), horas de uso (`PowerOnHours`) y errores de lectura/escritura no corregidos.
   - Verifica espacio libre en unidades lógicas, temperatura térmica de CPU y desgaste real de batería (compatible con equipos de doble batería).
2. **Red, DNS, Proxy del Sistema y Archivo `hosts` ([SystemState.psm1](file:///c:/Users/felip/Proyectos/00_PROYECTOS_CORE/sysvanguard/modules/Audit/SystemState.psm1))**:
   - Detecta si hay un Proxy del sistema o script PAC activo en el registro (`Internet Settings`).
   - Audita `C:\Windows\System32\drivers\etc\hosts` en busca de redirecciones personalizadas o secuestros de dominios.
   - Lista adaptadores con IPv4 activa, puerta de enlace y servidores DNS configurados.
3. **Persistencia, Scripts y COM Handlers ([Persistence.psm1](file:///c:/Users/felip/Proyectos/00_PROYECTOS_CORE/sysvanguard/modules/Audit/Persistence.psm1))**:
   - Audita elementos de inicio (`Win32_StartupCommand`) y tareas programadas de terceros.
   - Resuelve comandos sin extensión (`cmd`, `powershell`), parámetros hacia scripts/DLLs (`.ps1`, `.vbs`, `.bat`, `.cmd`, `.js`, `.hta`, `.dll`) y tareas basadas en `MSFT_TaskComHandlerAction` (`CLSID` -> DLL en registro).
   - Alerta sobre ubicaciones temporales riesgosas (`%TEMP%`, `%APPDATA%`, `Users\Public`) y valida firmas digitales Authenticode.
4. **Antivirus con Bitmask Decodificado y Defender ([Defender.psm1](file:///c:/Users/felip/Proyectos/00_PROYECTOS_CORE/sysvanguard/modules/Audit/Defender.psm1))**:
   - Decodifica automáticamente el `productState` hexadecimal de `SecurityCenter2` a texto claro (`EstadoProteccion: Activo / Desactivado`, `Firmas: Actualizadas / Desactualizadas`).
   - Ejecuta escaneo rápido con `MpCmdRun.exe` desacoplado con timeout de seguridad de 5 minutos.

---

## Catálogo de Tweaks y Bloqueo de Seguridad (`config/essential.json`)

El catálogo de optimizaciones toma como base las directivas de código abierto de **WinUtil** por **Chris Titus Tech** (Licencia MIT), divididas en **Seguros (12)**, **Riesgo Medio (3)** y **Riesgo Crítico (4)**.

> [!CAUTION]
> **Estado de Ejecución:** El motor en [Tweaks.psm1](file:///c:/Users/felip/Proyectos/00_PROYECTOS_CORE/sysvanguard/modules/Actions/Tweaks.psm1) mantiene la directiva `$global:SysVanguardTweaksLocked = $true`. Cualquier llamada a `Invoke-Tweak` o `Undo-Tweak` está **bloqueada en el código**.

---

## Reportes Comparativos e Historial

- **Reporte HTML Comparativo:** Se genera y abre automáticamente en el Escritorio (`sysvanguard-<etapa>-v0.8.0-AAAAMMDD-HHMMSS.html`), incluyendo:
  - Semáforo ejecutivo de salud.
  - Tarjeta **Comparativa Estadística: Antes vs. Ahora** con barras visuales CSS de CPU y RAM, deltas numéricos y porcentajes de mejora.
  - Tablas interactivas con filtro de búsqueda en vivo para arranque, redirecciones `hosts`, programas y eventos críticos.
  - Tabla evolutiva con las **últimas 10 corridas** registradas en el equipo.
- **Historial del equipo:** Persistido en `%ProgramData%\SondeoPC\historial.json`.
