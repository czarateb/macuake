import AppKit
import QuartzCore

/// How the panel appears and disappears. Runs as Core Animation on the panel's
/// root layer, so the Ghostty Metal layers inside move with it (a SwiftUI clip
/// doesn't animate AppKit/Metal content reliably).
enum PanelAnimation: String, CaseIterable, Identifiable {
    case slide
    case roll
    case drop
    case zoom
    case fade
    case curtain
    case none

    static let defaultsKey = "panelAnimation"

    var id: String { rawValue }

    var name: String {
        switch self {
        case .slide: return "Slide"
        case .roll: return "Roll"
        case .drop: return "Drop"
        case .zoom: return "Zoom"
        case .fade: return "Fade"
        case .curtain: return "Curtain"
        case .none: return "None"
        }
    }

    /// Saved choice. Before this setting existed "Disable animation" was a toggle.
    static var current: PanelAnimation {
        let defaults = UserDefaults.standard
        if let raw = defaults.string(forKey: defaultsKey), let value = PanelAnimation(rawValue: raw) {
            return value
        }
        return defaults.bool(forKey: "disableAnimation") ? .none : .slide
    }

    var showDuration: CFTimeInterval {
        switch self {
        case .drop: return 0.55
        case .fade: return 0.18
        case .none: return 0
        default: return 0.26
        }
    }

    var hideDuration: CFTimeInterval {
        switch self {
        case .fade: return 0.15
        case .none: return 0
        default: return 0.2
        }
    }
}

/// Geometry the animations need, in the root layer's (bottom-left origin) space.
struct PanelAnimationGeometry {
    /// Root layer bounds (the whole panel).
    var bounds: CGRect
    /// Height reserved above the terminal (menu bar / notch).
    var topInset: CGFloat
    /// Visible terminal height (content + tab bar).
    var terminalHeight: CGFloat

    /// Top-center of the terminal: pivot for zoom.
    var pivot: CGPoint { CGPoint(x: bounds.midX, y: bounds.maxY - topInset) }
}

enum PanelAnimator {
    private static let key = "macuake.panelAnimation"

    /// Animate `layer` in (`showing == true`) or out. `completion` runs when done
    /// (immediately for `.none`). Hide animations hold their final frame until
    /// `reset(_:)` is called, so the content stays hidden until the caller removes it.
    static func run(
        _ style: PanelAnimation,
        showing: Bool,
        on layer: CALayer,
        geometry g: PanelAnimationGeometry,
        completion: @escaping () -> Void
    ) {
        reset(layer)
        guard style != .none else { completion(); return }

        let duration = showing ? style.showDuration : style.hideDuration
        let timing = CAMediaTimingFunction(name: showing ? .easeOut : .easeIn)
        let hidden = hiddenTransform(style, geometry: g)

        CATransaction.begin()
        CATransaction.setCompletionBlock(completion)

        func basic(_ keyPath: String, from: Any, to: Any) -> CABasicAnimation {
            let a = CABasicAnimation(keyPath: keyPath)
            a.fromValue = from
            a.toValue = to
            a.duration = duration
            a.timingFunction = timing
            a.fillMode = .both
            a.isRemovedOnCompletion = false
            return a
        }

        switch style {
        case .slide, .zoom:
            let from = showing ? hidden : CATransform3DIdentity
            let to = showing ? CATransform3DIdentity : hidden
            let move = basic("transform", from: NSValue(caTransform3D: from), to: NSValue(caTransform3D: to))
            if style == .zoom {
                move.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.3, 1.0)
                layer.add(basic("opacity", from: showing ? 0 : 1, to: showing ? 1 : 0), forKey: key + ".opacity")
            }
            layer.add(move, forKey: key)

        case .drop:
            if showing {
                let spring = CASpringAnimation(keyPath: "transform")
                spring.fromValue = NSValue(caTransform3D: hidden)
                spring.toValue = NSValue(caTransform3D: CATransform3DIdentity)
                spring.damping = 14
                spring.stiffness = 170
                spring.mass = 1
                spring.initialVelocity = 0
                spring.duration = max(duration, spring.settlingDuration)
                spring.fillMode = .both
                spring.isRemovedOnCompletion = false
                layer.add(spring, forKey: key)
            } else {
                layer.add(basic("transform",
                                from: NSValue(caTransform3D: CATransform3DIdentity),
                                to: NSValue(caTransform3D: hidden)), forKey: key)
            }

        case .fade:
            layer.add(basic("opacity", from: showing ? 0 : 1, to: showing ? 1 : 0), forKey: key)

        case .roll, .curtain:
            // A mask that grows from the top edge (roll) or the center (curtain).
            let mask = CALayer()
            mask.backgroundColor = NSColor.black.cgColor
            let full = g.bounds
            let collapsed: CGRect
            if style == .roll {
                mask.anchorPoint = CGPoint(x: 0.5, y: 1)
                mask.position = CGPoint(x: full.midX, y: full.maxY)
                collapsed = CGRect(x: 0, y: 0, width: full.width, height: g.topInset)
            } else {
                mask.anchorPoint = CGPoint(x: 0.5, y: 0.5)
                mask.position = CGPoint(x: full.midX, y: full.midY)
                collapsed = CGRect(x: 0, y: 0, width: 0, height: full.height)
            }
            let fullBounds = CGRect(origin: .zero, size: full.size)
            mask.bounds = showing ? fullBounds : collapsed
            layer.mask = mask
            mask.add(basic("bounds",
                           from: NSValue(rect: showing ? collapsed : fullBounds),
                           to: NSValue(rect: showing ? fullBounds : collapsed)), forKey: key)
            if !showing { mask.bounds = collapsed }

        case .none:
            break
        }
        CATransaction.commit()
    }

    /// Remove any running panel animation and its mask.
    static func reset(_ layer: CALayer) {
        layer.removeAnimation(forKey: key)
        layer.removeAnimation(forKey: key + ".opacity")
        layer.mask = nil
    }

    /// Transform for the off-screen / collapsed end of the animation.
    static func hiddenTransform(_ style: PanelAnimation, geometry g: PanelAnimationGeometry) -> CATransform3D {
        switch style {
        case .slide, .drop:
            // Move the terminal up past the top edge of the screen (+Y is up).
            return CATransform3DMakeTranslation(0, g.terminalHeight + g.topInset, 0)
        case .zoom:
            let s: CGFloat = 0.88
            var t = CATransform3DMakeTranslation(g.pivot.x, g.pivot.y, 0)
            t = CATransform3DScale(t, s, s, 1)
            return CATransform3DTranslate(t, -g.pivot.x, -g.pivot.y, 0)
        default:
            return CATransform3DIdentity
        }
    }
}
