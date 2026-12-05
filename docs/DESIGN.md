# SysVanguard — Guía de identidad visual ("Ghost")

Documento para quien edite la UI o los reportes (persona o IA). **Léelo completo antes de tocar XAML o CSS.**

Objetivo: dar a SysVanguard una identidad propia, de inspiración Nier Automata **solo en lo estético**, y ordenar los apartados para que cada función viva en un solo lugar.

---

## 0. Guardarraíles (no negociables)

1. **No renombrar ningún `x:Name`** de `MainWindow.xaml`. `Gui.psm1` los busca con `FindName` y `tests/SmokeTest.ps1` valida varios (`BtnTabSondeo`, `BtnTabTweaks`, `BtnTabSoftware`, `BtnTabComparativa`, `GridComparativa`, `PrgBusy`, `BtnCancelarTarea`, `BtnInstalarSoftware`). Agregar controles nuevos está bien.
2. **Restilizar no es cambiar lógica.** En fases visuales solo se tocan XAML, CSS y plantillas HTML. No se modifican consultas, catálogos ni el motor de tweaks.
3. **Todo texto dinámico del reporte pasa por `Encode-HtmlText` / `ConvertTo-SafeHtml`.** El SmokeTest (prueba 6) verifica que no haya XSS.
4. **Mantener `@media print`.** El reporte debe seguir guardándose como PDF limpio.
5. **Cero recursos externos:** sin CDN, sin Google Fonts, sin imágenes remotas. El reporte es un único HTML autocontenido (se abre sin internet en equipos de clientes). Íconos: Unicode, SVG inline o formas CSS.
6. **Compatibilidad:** Windows PowerShell 5.1 y WPF de .NET Framework. Evitar `DropShadowEffect`, blur y efectos pesados en listas grandes.
7. **Archivos:** UTF-8 y finales de línea CRLF en `.ps1/.psm1/.psd1/.xaml/.json` (ver `.gitattributes`).
8. **Tras cada fase:** ejecutar `powershell -NoProfile -ExecutionPolicy Bypass -File .\tests\SmokeTest.ps1`.
9. **Contraste mínimo 4.5:1** en texto. El estado nunca se comunica solo con color: siempre lleva texto (`[ OK ]`, `[ WARN ]`, `[ FAIL ]`).
10. **Derechos:** se toma el *lenguaje visual* (paleta, planitud, inversión de selección, tono), **no los activos**. Nada de logos, íconos, fuentes, música ni capturas del juego, ni el logo de YoRHa.

---

## 1. Arquitectura de secciones

Regla de oro: **Lectura vs Escritura.** Lo que solo lee el sistema va en marco neutro. Lo que lo modifica lleva acento, confirmación y punto de restauración.

| # | Sección | Contenido | Tipo | Hoy |
|---|---|---|---|---|
| 01 | **PANEL** | Estado de un vistazo: equipo/usuario, línea base "Entrada" registrada, nº de corridas, tweaks activos, reinicio pendiente, WinGet disponible | Lectura | Datos sueltos en banner y menú |
| 02 | **DIAGNÓSTICO** | Presets Entrada / Salida / Rápido / Solo reposo + "A medida". El benchmark es un módulo más | Lectura | Pestaña 1 |
| 03 | **AJUSTES** | Subsecciones *Sistema* (tweaks por nivel) y *Navegadores* (módulo nuevo). Revertir todo | Escritura | Pestaña 2 |
| 04 | **SOFTWARE** | Kits y catálogo WinGet con estado instalado | Escritura | Pestaña 3 |
| 05 | **ARCHIVO** | Historial, comparativa Antes/Ahora, abrir reportes anteriores | Lectura | Pestaña 4 |

Reglas para evitar solapamiento:

- Cada función vive en **una** sola sección. Ejemplo: Edge y Brave salen de "Sistema" y pasan a "Navegadores".
- La UI muestra solo los presets canónicos. Los alias `SoloLectura`, `ConBenchmark` y `Completo` quedan **solo en CLI** por retrocompatibilidad.
- El menú de consola replica las mismas 5 secciones (hoy son 9 opciones planas), para que consola y GUI compartan el mismo modelo mental.

---

## 2. Tokens de diseño

Los mismos nombres se usan en XAML (`SolidColorBrush x:Key`) y en CSS (`:root`). **Los hex son de inspiración, no oficiales:** ajusta a ojo y verifica el contraste.

### Tema `Ghost` (oscuro: GUI y reporte en pantalla)

| Token | Valor | Uso |
|---|---|---|
| `bg` | `#1B1A17` | Fondo de ventana |
| `panel` | `#24221E` | Tarjetas |
| `panel2` | `#2C2A25` | Filas alternas, hover sutil |
| `line` | `#3E3B33` | Bordes de 1px |
| `ink` | `#D8D2BE` | Texto principal (hueso) |
| `inkDim` | `#948E7B` | Texto secundario |
| `gold` | `#BFA46A` | Acción primaria, selección, acento |
| `ok` | `#8FA06A` | Correcto |
| `warn` | `#D1A24A` | Atención |
| `bad` | `#C4553B` | Alerta / peligro |
| `info` | `#7F9AA0` | Informativo |

### Tema `Archivo` (claro: reportes para clientes e impresión)

`bg #D6D1BC` · `panel #E3DFCC` · `line #A29C84` · `ink #38352C` · `inkDim #6B6654` · `accent #6E5B2E` · `ok #5C6B3A` · `warn #8F6A1E` · `bad #9C3A24`.
En `@media print`: fondo blanco, tinta oscura, sin rail de navegación.

El tema se elige en `config/branding.psd1` con un campo nuevo `Tema = 'Ghost' | 'Archivo'`. Los reportes de clientes usan `Archivo` y **sin texto de ambientación**.

### Tipografía (solo fuentes que ya trae Windows)

- **Títulos:** serif (`Georgia`), en mayúsculas. Coincide con el portafolio.
- **Etiquetas y UI:** `Bahnschrift` (Windows 10+), con respaldo `Segoe UI`.
- **Datos y logs:** `Consolas`.
- HTML: `Georgia, 'Times New Roman', serif` · `Bahnschrift, 'Segoe UI', Arial, sans-serif` · `Consolas, 'Courier New', monospace`.
- WPF no tiene espaciado entre letras en `TextBlock`: allí basta con mayúsculas + Bahnschrift. El tracking ancho (`letter-spacing: .12em`) queda para el HTML.

### Lenguaje de forma

- **Radio 0** en todo (`CornerRadius="0"`). Líneas de 1px. Sin sombras ni degradados.
- **Selección = inversión:** fondo `ink`/`gold` con texto `bg`, como en el menú del juego. Sin transición, o a lo sumo 80 ms.
- Viñetas con cuadrados `■ □`. Numeración tipo `01 //`.
- Marcos con **esquinas en L** (corner brackets) solo en la tarjeta principal de cada sección.
- Estado como insignia cuadrada con texto: `[ OK ]` `[ WARN ]` `[ FAIL ]`.
- Solo HTML en pantalla: textura de líneas finas al 3–4 % de opacidad (`repeating-linear-gradient`). Respetar `prefers-reduced-motion`.

### Micro-texto

Telegráfico, en mayúsculas para etiquetas, estilo log de sistema: `ANALIZANDO…`, `SIN REGISTROS`, `> Listo.`. Para clientes, versión neutra.

---

## 3. Componentes de la GUI

Los estilos ya existen en `MainWindow.xaml`; se **restilizan, no se reemplazan**.

| Estilo actual | Nueva especificación |
|---|---|
| `NavTabButton` | Texto `01 PANEL`, `02 DIAGNÓSTICO`… Activo = bloque invertido |
| `ActionButton` | Relleno `gold`, texto `bg`, radio 0 |
| `SecondaryButton` | Transparente, borde 1px `line`, hover = inversión |
| `DangerButton` | Borde `bad`, hover = relleno `bad` |
| `DarkDataGrid` | Sin líneas verticales, separador 1px `line`, filas alternas `panel2`, fila seleccionada invertida, encabezado en mayúsculas `inkDim` con línea inferior `gold` |
| Tarjetas (`Border`) | `panel`, borde 1px `line`, radio 0 |
| Listas de tweaks | Cabecera de nivel con insignia `[ SEGURO ]` `[ MEDIO ]` `[ CRÍTICO ]` en `ok` / `warn` / `bad` |
| Barra de estado | Consolas; a la izquierda `> mensaje`, a la derecha equipo y versión |
| `PrgBusy` | Línea fina de 2px en `gold` |

Los `MessageBox` son nativos de Windows y no se pueden tematizar; un diálogo propio queda como mejora opcional posterior.

---

## 4. Reporte HTML

Estructura (la misma lógica de 5 dominios):

1. **Cabecera:** título en serif mayúsculas + insignia de etapa + línea de metadatos (equipo · fecha · versión · contacto).
2. **`01 // VEREDICTO`:** cuadrícula de fichas cuadradas, una por módulo (Defender, Antivirus, Arranque, Red, Discos, Drivers, Estabilidad…), cada una con su insignia y una línea de resumen. Reemplaza al "resumen ejecutivo" en lista.
3. **`02 // ANTES / AHORA`:** barras segmentadas (`▮▮▮▯▯`) en vez de barras continuas.
4. **Secciones numeradas** agrupadas en Hardware · Seguridad · Sistema · Historial.
5. **Riel de navegación** pegajoso a la izquierda con anclas (solo en pantalla; oculto al imprimir).
6. **Tablas** de `ConvertTo-Html -Fragment` con clase `dt`: encabezado en mayúsculas, filas cebra, sin bordes verticales.
7. **Tablas largas** (Programas, Arranque) dentro de `<details>`, con un `beforeprint` que las abre todas. Se mantienen los filtros existentes.
8. **Pie:** `NotaPie` + "Generado por SysVanguard vX".

Para ordenar el código (hoy es concatenación de strings), crear un ayudante `New-ReportSection -Id -Number -Title -Body` y que todas las secciones lo usen.

---

## 5. Plan por fases y prompts para el editor

Orden pensado para no romper nada: primero tokens (sin cambio visual), después piel, después estructura.

**Fase 0 — Tokens (sin cambio visual)**
> Lee `docs/DESIGN.md`, secciones 0 y 2. En `MainWindow.xaml` define al inicio los `SolidColorBrush` con `x:Key` de los tokens y reemplaza cada color hex repetido por su recurso. En `Report.psm1` mueve los colores del CSS a variables en `:root`. No cambies ningún color visible todavía, no renombres ningún `x:Name` y no toques lógica. Ejecuta el SmokeTest.

**Fase 1 — Piel de la GUI**
> Lee `docs/DESIGN.md` secciones 2 y 3. Cambia los valores de los tokens al tema Ghost, usa `CornerRadius="0"`, fuente Bahnschrift con respaldo Segoe UI y Consolas en datos. Restiliza `NavTabButton`, `ActionButton`, `SecondaryButton`, `DangerButton` y `DarkDataGrid` según la tabla. Sin sombras ni degradados. No cambies layout ni nombres de controles. Ejecuta el SmokeTest.

**Fase 2 — Piel del reporte**
> Lee `docs/DESIGN.md` secciones 2 y 4. Implementa el tema Ghost en pantalla y el tema Archivo con `@media print` en blanco. Agrega `Tema` a `config/branding.psd1` (por defecto `Archivo`). Sin recursos externos. Mantén `Encode-HtmlText` en todo texto dinámico. Ejecuta el SmokeTest.

**Fase 3 — Reorganizar secciones**
> Lee `docs/DESIGN.md` sección 1. Renombra las pestañas a `01 PANEL`, `02 DIAGNÓSTICO`, `03 AJUSTES`, `04 SOFTWARE`, `05 ARCHIVO` y crea la vista PANEL con datos que ya se calculan (equipo, línea base Entrada, nº de corridas, tweaks activos, reinicio pendiente, WinGet). No renombres `x:Name` existentes: agrega los nuevos. Haz que el menú de consola siga las mismas 5 secciones. Ejecuta el SmokeTest.

**Fase 4 — Estructura del reporte**
> Lee `docs/DESIGN.md` sección 4. Crea `New-ReportSection`, el panel VEREDICTO con fichas, el riel de navegación y los `<details>` para tablas largas con `beforeprint`. No cambies qué datos se muestran ni su origen. Ejecuta el SmokeTest y abre un reporte en pantalla y en vista de impresión.

**Fase 5 — Micro-texto y detalles**
> Lee `docs/DESIGN.md` sección 2 ("Micro-texto"). Aplica el tono telegráfico a mensajes de estado y vacíos de la GUI, y la textura sutil al reporte en pantalla respetando `prefers-reduced-motion`. Los reportes con tema Archivo no llevan texto de ambientación.