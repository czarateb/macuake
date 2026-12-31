<p align="center"><img src="Macuake/Resources/macuake-icon.png" width="160" alt="Icono de macuake"></p>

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
- **Sale del borde de la pantalla** — el fondo de la terminal cubre la barra de menús, así el panel
  no parece flotar bajo ella; el texto empieza donde siempre. Se desactiva en Ajustes → Window → *Menu bar*.
- **Barra de estado junto al notch** — en la franja de la barra de menús (mismo tono que la barra de
  pestañas), a cada lado del notch, los indicadores que elijas en Ajustes → Window → *Status*:
  - *Terminal*: carpeta, comando en curso con su tiempo, resultado del último comando, resumen de las
    otras pestañas, número de pestaña.
  - *Proyecto*: rama git con estado al estilo Starship (`main ⇡1 ⇣2 +3 ~2 ?1 !1`: por delante/detrás,
    preparados, modificados, sin seguimiento, conflictos), tipo de proyecto (`Node · web@2.4.0`, Swift,
    Rust, Go, Python, Xcode…) y contexto de Kubernetes.
  - *Sistema*: hora, fecha, batería, CPU, memoria, velocidad de red y espacio libre en disco.

  Cada indicador tiene tooltip con el detalle, acción al hacer clic (abrir en Finder, copiar la rama,
  saltar a la pestaña que falló, abrir Calendario, Monitor de Actividad o el panel de Ajustes del
  Sistema correspondiente…) y menú contextual. Se resaltan en rojo los valores críticos (batería baja,
  CPU o memoria altas, disco casi lleno). Sin notch, van a los extremos.
- **Temas de prompt (zsh)** — en Ajustes → Shell → *Prompt*: *Minimal*, *Pure* (dos líneas),
  *Lambda*, *Classic*, *Blocks* o *Starship* (si está instalado), con vista previa. Muestran la rama git
  (`*` si hay cambios), la duración de los comandos lentos y un `❯` que se pone rojo cuando el último
  comando falla. Usan la paleta ANSI, así que siguen el tema de colores activo. Tu `~/.zshrc` se carga
  primero y nunca se modifica (macuake usa su propio `ZDOTDIR` solo durante el arranque). Con
  *Shell default* queda tu prompt de siempre.
- **Autocompletado inteligente (zsh)** — activado por defecto, se desactiva en Ajustes → Shell:
  - Sugerencia en gris mientras escribes, tomada de tu historial y ordenada por contexto: primero lo
    que corriste *en esta carpeta después del mismo comando anterior*, luego en esta carpeta, luego
    después del mismo comando, luego en cualquier sitio. Solo propone comandos que terminaron bien.
    `→` o `End` la aceptan entera, `⌥→` palabra por palabra.
  - Menú de `Tab` navegable con flechas, sin distinguir mayúsculas, con grupos y colores.
  - `↑`/`↓` buscan en el historial lo que empieza como lo ya escrito.

  El contexto se guarda en `~/Library/Application Support/Macuake/history/commands.tsv` (solo tu
  usuario puede leerlo; se recorta a los últimos 5 000). No se guardan los comandos de varias líneas
  ni los que empiezan con espacio. Si ya usas zsh-autosuggestions o tus propios estilos de
  completado, se respetan los tuyos.
- **Fijar (pin)** — evita que se oculte al perder el foco.

## Cambios respecto al original

Todo lo que esta versión añade o cambia frente a [menemy/macuake](https://github.com/menemy/macuake):

| Área | Cambio |
|------|--------|
| Alcance | Solo la terminal: fuera el servidor MCP, la API por socket, las vistas previas, Sparkle y el sitio web. Bundle ID propio (`com.solid.macuake`), convive con la app oficial. |
| Apariencia | 13 temas integrados que también tiñen Ajustes y Ayuda; barra de pestañas abajo; transparencia aplicada también a la barra. |
| Icono | Nuevo icono en formato Icon Composer (`AppIcon.icon`): fondo negro y `~` morado con brillo. En macOS 26+ se muestra con el tamaño estándar, sin el marco claro que el sistema pone a los `.icns` antiguos. |
| Ajustes | Diseño en varias columnas; los deslizadores de opacidad, ancho y alto se aplican al soltarlos (antes el panel se redimensionaba mientras arrastrabas). |
| Animaciones | Siete estilos para mostrar/ocultar el panel: *Slide*, *Roll*, *Drop*, *Zoom*, *Fade*, *Curtain* y *None*. |
| Barra de menús | El fondo del panel cubre la barra de menús en lugar de empezar bajo ella (desactivable). |
| Barra de estado | Indicadores configurables a cada lado del notch (terminal, proyecto y sistema), con estado de git, clic, tooltip y menú contextual. |
| Prompt | Seis temas de prompt para zsh que siguen la paleta del tema, sin tocar tus dotfiles. |
| Autocompletado | Sugerencias en línea según carpeta y comando anterior, menú de `Tab` con flechas y búsqueda por prefijo con `↑`/`↓`. |
| Efectos al escribir | Siete shaders del cursor: *Trail*, *Pulse*, *Sparks*, *Materialize*, *Explosion*, *Glitch* y *Fire*. |
| Pestañas | Nombres automáticos (`carpeta` o `comando · carpeta`), puntos de actividad (éxito, error, campana) y notificaciones para comandos largos. |
| Sesiones | Al reabrir se recuperan pestañas, nombres, divisiones y la carpeta de cada panel. |
| Carpetas | Favoritas (☆ / `⌘⇧O`) e integración con Finder (`⌘⇧F` y Servicios → *New macuake Tab Here*). |
| Tamaño | `⌘↩` ocupa toda la pantalla temporalmente y vuelve al tamaño normal. |
| Correcciones | Doble aparición al pulsar el atajo muy rápido; suite de tests en verde (más de 770 tests). |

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

- **Icono** — `Macuake/Resources/AppIcon.icon` (Icon Composer). `dev-run.sh` lo compila con `actool` a
  `Assets.car` y genera también `AppIcon.icns` para macOS anteriores a 26.
- **GhosttyKit** — xcframework de Ghostty (motor de terminal Metal), en `vendor/ghostty`.
- **KeyboardShortcuts** (sindresorhus) — hotkey global. Única dependencia SwiftPM.
- Bundle ID: `com.solid.macuake` (convive con la app oficial `com.maquake.app`).

## Licencia

MIT. Basado en macuake de menemy.
