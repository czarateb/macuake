# macuake (versión personal)

Terminal desplegable estilo Quake para macOS, con [Ghostty](https://ghostty.org) como motor.

Fork recortado de [menemy/macuake](https://github.com/menemy/macuake): solo la terminal. Sin servidor MCP,
sin API por socket, sin paneles de vista previa y sin auto-actualizaciones (Sparkle).

![macOS 14+](https://img.shields.io/badge/macOS-14%2B-black?logo=apple)
![License: MIT](https://img.shields.io/badge/License-MIT-blue)

## Funcionalidades

- **Hotkey global** — `Option+Space` (configurable) la despliega desde cualquier app. Sin icono en el Dock.
- **Acelerada por GPU** — renderer Metal de GhosttyKit: true color, ligaduras.
- **Pestañas y paneles divididos** horizontal/vertical. Barra de pestañas y herramientas en la parte
  inferior: la terminal empieza justo bajo la barra de menús.
- **Nombres de pestaña útiles** — la carpeta actual en reposo (`macuake`, `~`) y `comando · carpeta`
  mientras algo se ejecuta (`npm run dev · web`). Usa la shell integration de Ghostty, que viene
  incluida en la app (zsh, bash, fish…); renombrar una pestaña a mano tiene prioridad.
- **Temas integrados** — 13 paletas clásicas (Catppuccin, Dracula, Tokyo Night, One Dark, Nord, Gruvbox,
  Solarized, Monokai, Ubuntu, Homebrew…) elegibles en Ajustes → Theme, sin editar archivos.
- **Efectos al escribir** — Ajustes → Theme → *Typing effect*: *Trail* (estela del cursor), *Pulse*
  (onda), *Sparks* (chispas), *Materialize* (la letra se ensambla con partículas; al borrar se
  desintegra en polvo), *Explosion* (al borrar estalla con onda expansiva y sacudida), *Glitch*
  (separación RGB y líneas rasgadas) o *Fire* (llamas; lo borrado arde). Son shaders de Ghostty
  generados por la app y usan los colores del tema.
- **Animación al mostrar/ocultar** — Ajustes → Window → *Animation*: *Slide* (desliza desde arriba),
  *Roll* (se desenrolla como una persiana), *Drop* (cae con rebote), *Zoom*, *Fade*, *Curtain* (se abre
  desde el centro) o *None*.
- **Transparencia** — opacidad del fondo (30–100 %) y desenfoque opcional de lo que hay detrás.
  Los deslizadores de opacidad, ancho y alto se aplican al soltarlos.
- **Configuración de Ghostty opcional** — fuentes, padding, opacidad y atajos desde
  `~/.config/ghostty/config`. Sus colores quedan anulados por el tema elegido.
- **Avisos de actividad** — un punto en las pestañas de fondo: verde si un comando terminó bien,
  rojo si falló, amarillo si la terminal pidió atención (campana). Los comandos largos (umbral en
  Ajustes) envían una notificación de macOS si el panel está oculto o la pestaña en segundo plano;
  al pulsarla se abre esa pestaña.
- **Carpetas favoritas** — botón ☆ o `⌘⇧O` para abrir una pestaña en una de ellas.
- **Sesiones completas** — al reabrir recupera las pestañas con sus nombres, sus divisiones y la
  carpeta de cada panel.
- **Integración con Finder** — `⌘⇧F` o clic derecho en una carpeta → Servicios → *New macuake Tab Here*.
- **Multi-pantalla** — sigue al cursor entre monitores, respeta el notch.
- **Fijar (pin)** — evita que se oculte al perder el foco.

## Compilar y ejecutar

Requisitos: macOS 14+, Xcode (probado con Xcode 27.3 / Swift 6.4), [GitHub CLI](https://cli.github.com) (`gh`)
para descargar GhosttyKit precompilado.

```bash
git clone --recursive <url-de-tu-fork>
cd macuake
./scripts/dev-run.sh             # compila (debug), arma build.noindex/Macuake.app y la lanza
./scripts/dev-run.sh --release   # build optimizado
./scripts/build-install.sh       # release + instala/actualiza /Applications/Macuake.app
./scripts/test-all.sh            # tests unitarios
```

La primera vez, `dev-run.sh` inicializa el submódulo `vendor/ghostty` y descarga `GhosttyKit.xcframework`
(si no hay precompilado para esa versión, lo compila con Zig 0.15 vía Homebrew).

> Se usa `xcodebuild` y no `swift build`: SwiftPM por sí solo no carga los plugins de macros de SwiftUI
> que necesita KeyboardShortcuts en los SDK recientes.

## Atajos

| Atajo | Acción |
|-------|--------|
| `Option+Space` | Mostrar/ocultar terminal |
| `⌘T` / `⌘W` | Nueva pestaña / cerrar panel o pestaña |
| `⌘⇧T` | Reabrir última pestaña cerrada |
| `⌘1`..`⌘8` / `⌘9` | Ir a pestaña N / última pestaña |
| `Ctrl+Tab` / `Ctrl+⇧Tab` | Pestaña siguiente / anterior |
| `⌘D` / `⌘⇧D` | Dividir horizontal / vertical |
| `⌘]` / `⌘[` | Panel siguiente / anterior |
| `⌘F` / `⌘G` / `⌘⇧G` | Buscar / siguiente / anterior |
| `⌘⇧P` | Fijar (pin) |
| `⌘↩` | Ocupar toda la pantalla / volver al tamaño normal |
| `⌘⇧O` | Carpetas favoritas (luego `1`–`9`) |
| `⌘⇧F` | Nueva pestaña en la carpeta de la ventana de Finder |
| `⌘,` | Ajustes |

## Arquitectura

```
Macuake/Sources/Macuake/
├── Panes/      # PaneManager, árbol binario PaneNode, PaneSplitView
├── Settings/   # SettingsView, HelpView
├── Tabs/       # TabManager, TabBarView
├── Terminal/   # GhosttyApp, GhosttyBackend, GhosttyTerminalView
└── Window/     # WindowController, TerminalPanel, ScreenDetector
```

- **GhosttyKit** — xcframework de Ghostty (motor de terminal Metal), en `vendor/ghostty`.
- **KeyboardShortcuts** (sindresorhus) — hotkey global. Única dependencia SwiftPM.
- Bundle ID: `com.solid.macuake` (convive con la app oficial `com.maquake.app`).

## Licencia

MIT. Basado en macuake de menemy.
