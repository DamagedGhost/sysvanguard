# Avisos de terceros (Third-Party Notices)

SysVanguard se distribuye bajo la **Licencia Apache 2.0** (ver [`LICENSE`](LICENSE)).

Este repositorio incluye material derivado de proyectos de terceros que se publican bajo sus propias licencias. Este archivo reproduce los avisos de copyright y los textos de licencia que esas licencias exigen conservar. La licencia Apache 2.0 de SysVanguard **no** reemplaza ni modifica las licencias de los componentes listados aquí.

---

## 1. WinUtil (Windows Utility) — Chris Titus Tech

| | |
|---|---|
| **Proyecto** | WinUtil (Windows Utility) |
| **Autor / titular** | Chris Titus (ChrisTitusTech) / CT Tech Group LLC |
| **Repositorio** | https://github.com/ChrisTitusTech/winutil |
| **Documentación** | https://winutil.christitus.com |
| **Licencia** | MIT License |

### Qué material de WinUtil contiene SysVanguard

- **`config/tweaks.json`**: catálogo de referencia derivado del catálogo de ajustes de WinUtil.
- **`config/essential.json`**: subconjunto curado de 19 ajustes basados en definiciones de WinUtil. Cada entrada conserva el identificador original (prefijo `WPF`) y un enlace a su documentación en el campo `fuente_original`.

Del catálogo se derivan las claves de registro, los valores, los scripts de aplicación (`InvokeScript`) y de reversión (`UndoScript`), y el esquema general de cada ajuste.

### Qué es original de SysVanguard

- Los módulos PowerShell (`modules/**`) y el orquestador (`sysvanguard.ps1`), incluido el motor de aplicación y reversión con snapshots, la validación por lista blanca y el endurecimiento de permisos.
- La clasificación en tres niveles de riesgo (`Seguros`, `RiesgoMedio`, `RiesgoCritico`) y los campos añadidos `categoria_riesgo`, `advertencia_riesgo` y `requiere_reinicio`.
- Las descripciones y advertencias en español, la interfaz gráfica, los reportes y las pruebas.

### Modificaciones respecto al original

Los ajustes de WinUtil fueron seleccionados, traducidos al español, reclasificados por nivel de riesgo y adaptados al formato de catálogo de SysVanguard. Algunas definiciones pueden diferir del original en valores, alcance o comportamiento de reversión. **Los autores de WinUtil no han revisado ni avalado estas modificaciones y no son responsables de ellas.**

### Texto de la licencia (MIT)

```text
MIT License

Copyright (c) 2022 CT Tech Group LLC

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

---

## 2. Software y marcas de terceros (no incluidos en este repositorio)

- SysVanguard **no distribuye** binarios de terceros. El instalador (`modules/Actions/Software.psm1`) invoca Microsoft WinGet para descargar paquetes desde su origen oficial; cada uno se rige por su propia licencia, que el usuario acepta al instalarlo.
- Los ajustes de registro y políticas que SysVanguard aplica corresponden a interfaces de configuración documentadas públicamente por sus fabricantes (por ejemplo Microsoft, Brave, Google y Mozilla). SysVanguard no incluye el código de esos productos.
- Windows, Microsoft Edge, WinGet, Brave, Chrome, Firefox, 7-Zip, VLC y demás nombres mencionados son marcas de sus respectivos titulares. Su uso en este proyecto es solo descriptivo y no implica afiliación ni respaldo.

---

## 3. Exención de responsabilidad

SysVanguard modifica configuraciones del sistema operativo. Se entrega "tal cual", sin garantías de ningún tipo, conforme a la sección 7 de la Licencia Apache 2.0. Revisa los niveles de riesgo y crea un punto de restauración antes de aplicar ajustes.

---