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
| `[OK] SysVanguard y sus archivos locales fueron eliminados sin dejar rastro.` | Se desinstaló el programa y se borraron todos sus datos locales del equipo. |

---

## Qué incluye la interfaz gráfica

Al abrirse, SysVanguard **adopta automáticamente el tema actual de tu Windows (Claro u Oscuro)**, y desde la esquina superior derecha puedes cambiar entre **Claro** y **Oscuro** cuando quieras.

Está organizado en **5 pestañas claras**:

1. **`01 PANEL`** — Vista rápida del estado actual: nombre del equipo, si ya tienes una medición inicial (*Entrada*), cuántos ajustes tienes activos, si Windows pide reinicio y si WinGet está listo.
2. **`02 DIAGNÓSTICO`** — Revisa salud de discos (SMART), errores de drivers, tiempos de arranque, pantallazos azules recientes, programas que inician solos, red/hosts, antivirus y consumo real en reposo (sin estresar ni calentar el PC). Al terminar, genera un informe HTML limpio listo para leer o guardar en PDF (`Ctrl + P`).
3. **`03 AJUSTES`** — Mejoras útiles de privacidad, rendimiento y limpieza de navegadores (Edge y Brave). Cada ajuste explica qué hace, avisa si pide reinicio `(R)` y guarda un respaldo automático para que puedas **deshacer uno por uno o revertir todo con un clic**.
4. **`04 SOFTWARE`** — Catálogo curado y categorizado con cerca de **70 aplicaciones verificadas en Microsoft WinGet**, buscador instantáneo, filtro por categoría y **Kits rápidos**:
   - *Navegadores (Firefox / Gecko)*: Zen Browser, Firefox, LibreWolf, Floorp, Tor Browser.
   - *Navegadores (Chromium)*: Brave, Chrome, Ungoogled Chromium, Vivaldi.
   - *Compresión y Utilidades*: 7-Zip, WinRAR, NanaZip, PeaZip, Everything, PowerToys, QuickLook, LocalSend, Notepad++, SumatraPDF, ShareX.
   - *Forense, Diagnóstico y Limpieza*: WizTree, WinDirStat, BCUninstaller, BleachBit, HWiNFO, HWMonitor, CrystalDiskInfo, CrystalDiskMark, CPU-Z, GPU-Z, Sysinternals (Autoruns, Process Explorer, Process Monitor, TCPView), Wireshark, Nmap.
   - *Programación, Runtimes y Cloud*: Git, GitHub CLI, VS Code, Windows Terminal, Starship, Node.js LTS, Python, Java (Temurin / Oracle), Go, Rust, .NET 8, AWS CLI, Docker Desktop, Postman, DBeaver.
   - *Gaming, Comunicación y Alternativas Ligeras*: Steam, Epic Games, Playnite, Discord, Vesktop, Spotify, Spotube, OBS Studio.
   - *Multimedia, Seguridad y Red*: VLC, LibreOffice, GIMP 3, Audacity, Bitwarden, KeePassXC, Tailscale, qBittorrent.
5. **`05 ARCHIVO`** — Compara el estado *Antes vs. Ahora* del equipo, muestra el historial de diagnósticos, abre las carpetas locales de SysVanguard y permite desinstalarlo por completo.

---

## ¿Dónde guarda archivos SysVanguard y cómo borrarlo sin dejar rastro?

Uno de los mayores problemas en Windows son los programas que dejan basura escondida. **SysVanguard no instala servicios en segundo plano, no se agrega al inicio automático de Windows, no crea tareas programadas y no ensucia el Registro con claves propias.**

Todo lo que utiliza vive únicamente en tres lugares fáciles de ubicar (puedes abrirlos desde **`01 PANEL` → Ubicación de Archivos** o desde **`05 ARCHIVO`**):

1. **Carpeta del programa**: `C:\Program Files\SysVanguard`
2. **Carpeta de datos locales**: `C:\ProgramData\SondeoPC` *(guarda `historial.json` para las comparativas y `tweaks_state.json` para poder revertir ajustes a como estaban antes)*.
3. **Reportes generados**: en tu **Escritorio** (`sysvanguard-*.html`), solo cuando ejecutas un diagnóstico.

### Borrar todo sin dejar rastro
Cuando terminas de atender el PC de un cliente (o ya no necesitas la herramienta), tienes dos formas de eliminarla al 100%:

- **Desde el programa**: ve a **`05 ARCHIVO`** y pulsa **`Borrar SysVanguard sin Rastro`** (te preguntará si antes quieres revertir ajustes activos o conservar los informes HTML del Escritorio).
- **Desde PowerShell (como Administrador)**:
  ```powershell
  # Elimina el programa y su carpeta de datos locales
  & ([scriptblock]::Create((irm https://raw.githubusercontent.com/DamagedGhost/sysvanguard/main/install.ps1))) -Uninstall

  # Opcional: eliminar tambien los reportes HTML generados en el Escritorio
  & ([scriptblock]::Create((irm https://raw.githubusercontent.com/DamagedGhost/sysvanguard/main/install.ps1))) -Uninstall -PurgeReports
  ```

---

## Personalización de informes para soporte técnico

Si entregas reportes a clientes, puedes editar [`config/branding.psd1`](config/branding.psd1) con tu nombre o contacto (el instalador conserva tus datos cuando actualizas de versión):

```powershell
@{
    NombreServicio = 'SysVanguard - Soporte y Mantenimiento Tecnico'
    Subtitulo      = 'Informe Tecnico de Diagnostico, Seguridad y Rendimiento'
    Contacto       = 'soporte@tudominio.com | +56 9 0000 0000'
    NotaPie        = 'Documento generado de forma automatizada. Para guardar como PDF presione Ctrl + P en su navegador.'
    Tema           = 'Archivo'   # 'Archivo' (claro para entrega/PDF) o 'Ghost' (oscuro)
    TemaGui        = 'Sistema'   # Inicia siempre con el tema predeterminado de Windows (Claro u Oscuro)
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
