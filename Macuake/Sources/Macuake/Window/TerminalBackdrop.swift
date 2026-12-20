import SwiftUI
import AppKit

/// Background behind the terminal surfaces and the tab bar.
///
/// - Opaque (opacity 1.0): the theme's solid background color.
/// - Translucent: optional behind-window blur, plus `tint` of the theme color at the
///   current opacity. The terminal area passes `tint: false` because Ghostty already
///   paints its own background at `background-opacity` — tinting twice would make it
///   look more opaque than the slider says.
struct TerminalBackdrop: View {
    @ObservedObject var store: ThemeStore
    var tint: Bool
    /// Extra darkening on top (used to set the tab bar apart from the terminal).
    var shade: Double = 0

    var body: some View {
        let theme = store.current
        ZStack {
            if store.isTranslucent {
                if store.blur {
                    VisualEffectBlur(isLight: theme.isLight)
                }
                if tint {
                    theme.backgroundColor.opacity(store.opacity)
                }
            } else {
                theme.backgroundColor
            }
            if shade > 0 {
                Color.black.opacity(shade * (store.isTranslucent ? store.opacity : 1))
            }
        }
    }
}

/// Background for non-terminal tabs (Settings, Help): the standard window color,
/// following the same opacity/blur settings as the terminal.
struct PageBackdrop: View {
    @ObservedObject var store: ThemeStore = .shared

    var body: some View {
        // The tab content area's TerminalBackdrop underneath already supplies the
        // blur when enabled, so only the tint needs the opacity here.
        Color(nsColor: .windowBackgroundColor)
            .opacity(store.isTranslucent ? store.opacity : 1)
    }
}

/// Behind-window blur (NSVisualEffectView). Always `.active`, since the panel is a
/// non-activating window and would otherwise render the inactive (flat) material.
struct VisualEffectBlur: NSViewRepresentable {
    var isLight: Bool

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.blendingMode = .behindWindow
        view.state = .active
        configure(view)
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {
        configure(view)
    }

    private func configure(_ view: NSVisualEffectView) {
        view.material = isLight ? .popover : .hudWindow
        view.appearance = NSAppearance(named: isLight ? .aqua : .darkAqua)
    }
}
