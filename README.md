# SysVanguard

**SysVanguard** es una herramienta pensada para hacer mantenimiento, diagnóstico y puesta a punto en equipos con Windows sin complicaciones, sin programas residentes y sin aplicar trucos agresivos que terminen rompiendo el sistema.

Nació para resolver un problema muy común en soporte técnico y uso personal: saber **cómo estaba realmente un PC antes de tocarlo**, aplicar solo mejoras seguras (y **100% reversibles**), instalar programas esenciales limpios desde **Microsoft WinGet** y demostrar con números claros (*Antes vs. Ahora*) cuánto mejoró el equipo.

---

## Cómo iniciarlo en un paso

Abre **PowerShell como Administrador** (clic derecho en el menú Inicio → *Terminal (Administrador)* o *PowerShell (Administrador)*) y pega este comando:

```powershell
& ([scriptblock]::Create((irm https://raw.githubusercontent.com/DamagedGhost/sysvanguard/main/install.ps1))) -Gui
```

### ¿Qué pasa si ejecutas este comando varias veces?
- **Primera vez (o cuando sale una versión nueva)**: descarga la versión oficial, comprueba que el archivo esté íntegro, la guarda en `C:\Program Files\SysVanguard` (respetando tu configuración personal si ya tenías una) y abre la ventana gráfica.
- **Siguientes veces**: detecta que **ya está instalado**, no vuelve a descargar ni sobrescribe nada, te avisa en una línea y **abre el programa directamente**.
- Si alguna vez quieres forzar una reinstalación limpia desde cero, solo agrega `-Force` al final del comando.

---

## Qué significan los mensajes al iniciar

Cuando usas el comando de arriba, la consola muestra una sola línea de resumen para no llenarte la pantalla de texto innecesario:

| Mensaje en consola | Qué significa en simple |
| :--- | :--- |
| `[OK] Integridad OK (...) - Instalacion verificada...` | La descarga llegó completa, original y sin alteraciones. El programa quedó instalado y listo para abrirse. |
| `[OK] SysVanguard (...) ya esta instalado. Iniciando programa...` | Ya tienes esa versión en tu PC, así que se salta la descarga para no reinstalar encima y abre la ventana de inmediato. |
| `[ERROR] Verificacion de integridad fallida. No se modifico el equipo.` | La descarga se cortó o el archivo no coincide con el original publicado. Por seguridad, se cancela todo sin tocar nada en tu PC. |
| `[ERROR] Abre PowerShell como Administrador...` | Falta abrir la consola con permisos de Administrador (necesarios para leer sensores de disco, revisar el arranque o instalar apps). |
| `[OK] SysVanguard y sus archivos locales fueron eliminados sin dejar rastro.` | Se quitó el programa del equipo sin dejar registros locales. |

---

## Qué incluye la interfaz gráfica

Al abrirse, SysVanguard **adopta automáticamente el tema actual de tu Windows (Claro u Oscuro)**, y desde la esquina superior derecha puedes cambiar entre **Claro** y **Oscuro** cuando quieras.

Está organizado en **6 pestañas limpias** y dos botones estándar en la esquina superior derecha (**Configuración `⚙`** y **Más opciones `•••`**):

1. **`Panel`** — Vista rápida del estado actual del equipo (línea base *Entrada*, tweaks activos, estado de actualizaciones, firmas de Windows Defender, reinicio pendiente y WinGet) acompañada de una lista de **sugerencias accionables** con indicador semáforo (verde, amarillo y rojo) para saltar a la sección correspondiente o resolver hallazgos en un clic (como medir *Entrada*, ajustar el espacio para puntos de restauración al 10% o reiniciar).
2. **`Diagnóstico`** — Revisa salud de discos (SMART), errores de drivers, tiempos de arranque, pantallazos azules recientes, programas que inician solos, red/hosts, antivirus, días reales desde el último parche de Windows y consumo en reposo (sin estresar ni calentar el PC). Al terminar, genera un **informe HTML al estilo nativo de `Battery report` de Windows** listo para guardar en PDF con `Ctrl + P`.
3. **`Tweaks`** — Mejoras útiles de privacidad, rendimiento y limpieza de navegadores (Edge y Brave) con buscador instantáneo, filtros (`Todos`, `Sistema`, `Navegadores`) y selección por sección. Cada opción indica en lenguaje simple **qué hace**, **cuál es su riesgo** y **cómo se revierte**, distinguiendo ajustes 100% reversibles de limpiezas puntuales **`[ACCIÓN ÚNICA]`**.
4. **`Actualizaciones`** — Control seguro de actualizaciones adaptado automáticamente a la edición de Windows (**Home** o **Pro/Enterprise**): pausa temporal con fecha de vencimiento y reanudación automática (7 a 35 días), pausa parcial para aplazar versiones mayores recibiendo seguridad en ediciones Pro, exclusión de drivers, Microsoft Store, Office y resumen de programas con versión fijada, garantizando siempre que las **firmas de Windows Defender permanezcan activas y al día**.
5. **`WinUtil`** — Catálogo curado y categorizado con **70 aplicaciones verificadas en Microsoft WinGet**, cada una con su **icono PNG real 32×32 offline**, barra lateral con categorías y **Kits rápidos**, buscador instantáneo, opción para **fijar versión (`Pin`)** y desinstalación mediante el desinstalador oficial de cada programa *(para limpieza profunda de residuos se incluye `BCUninstaller` dentro del catálogo)*:
   - *Navegadores (Firefox / Gecko)*: Zen Browser, Firefox, LibreWolf, Floorp, Tor Browser.
   - *Navegadores (Chromium)*: Brave, Chrome, Ungoogled Chromium, Vivaldi.
   - *Compresión y Utilidades*: 7-Zip, WinRAR, NanaZip, PeaZip, Everything, PowerToys, QuickLook, LocalSend, Notepad++, SumatraPDF, ShareX.
   - *Forense, Diagnóstico y Limpieza*: WizTree, WinDirStat, BCUninstaller, BleachBit, HWiNFO, HWMonitor, CrystalDiskInfo, CrystalDiskMark, CPU-Z, GPU-Z, Sysinternals (Autoruns, Process Explorer, Process Monitor, TCPView), Wireshark, Nmap.
   - *Programación, Runtimes y Cloud*: Git, GitHub CLI, VS Code, Windows Terminal, Starship, Node.js LTS, Python, Java (Temurin / Oracle), Go, Rust, .NET 8, AWS CLI, Docker Desktop, Postman, DBeaver.
   - *Gaming, Comunicación y Alternativas Ligeras*: Steam, Epic Games, Playnite, Discord, Vesktop, Spotify, Spotube, OBS Studio.
   - *Multimedia, Seguridad y Red*: VLC, LibreOffice, GIMP 3, Audacity, Bitwarden, KeePassXC, Tailscale, qBittorrent.
6. **`Historial`** — Compara el estado *Antes vs. Ahora* del equipo y muestra el registro de los últimos diagnósticos con encabezados legibles en español.

### Botones de la esquina superior derecha
- **Configuración (`⚙`)**: preferencias internas del programa — tema (**Claro** / **Oscuro**), carpeta de guardado de reportes, nombre/contacto del encabezado en informes, acceso a la carpeta de datos y opción para desinstalar SysVanguard.
- **Más opciones (`•••`)**: menú secundario con *Abrir último reporte generado*, *Exportar historial (JSON)*, *Buscar actualizaciones*, *Repositorio y guía en GitHub* y *Acerca de SysVanguard*.

---

## Desinstalación

SysVanguard incluye una opción integrada para desinstalarse del equipo sin dejar registros locales.

---

## Personalización de informes para soporte técnico

Si entregas reportes a clientes, puedes editar [`config/branding.psd1`](config/branding.psd1) con tu nombre o contacto (el instalador conserva tus datos cuando actualizas de versión):

```powershell
@{
    NombreServicio  = 'SysVanguard report'
    Subtitulo       = 'Informe de diagnostico de hardware, seguridad, inicio y rendimiento'
    Contacto        = 'soporte@tudominio.com | +56 9 0000 0000'
    NotaPie         = 'Informe generado por SysVanguard. Para exportar a PDF presione Ctrl + P en su navegador.'
    Tema            = 'Estandar'  # Estilo limpio nativo estilo Battery report de Windows
    TemaGui         = 'Sistema'   # Inicia siempre con el tema predeterminado de Windows (Claro u Oscuro)
    CarpetaReportes = ''          # Vacio = Escritorio (configurable desde el boton de engranaje)
}
```

---

## Desarrollo local y pruebas

Si clonaste el repositorio para modificarlo o revisarlo:

```powershell
# Abrir la interfaz grafica desde tu copia local (como Administrador)
powershell -NoProfile -ExecutionPolicy Bypass -STA -File .\sysvanguard.ps1 -Gui

# Ejecutar la suite de pruebas automatizadas (no requiere Administrador)
powershell -NoProfile -ExecutionPolicy Bypass -File .\tests\SmokeTest.ps1
```

> [!WARNING]
> **Modo Consola / CLI (Deprecado)**: los parámetros antiguos de ejecución por consola (`-Cli`, `-Preset` y el alias `sondeo.ps1`) se encuentran **deprecados** y se mantienen únicamente por compatibilidad temporal. Todo el flujo principal de SysVanguard está enfocado en la interfaz gráfica (`-Gui`).

---

## Licencia

Distribuido bajo licencia [MIT](LICENSE). Consulta [`THIRD_PARTY_NOTICES.md`](THIRD_PARTY_NOTICES.md) para atribuciones de catálogos de referencia.
