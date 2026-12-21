import Testing
import Foundation
import QuartzCore
@testable import Macuake

@MainActor
@Suite(.serialized)
struct PanelAnimationTests {
    private let geometry = PanelAnimationGeometry(
        bounds: CGRect(x: 0, y: 0, width: 1000, height: 800),
        topInset: 30,
        terminalHeight: 400
    )

    @Test func savedChoiceWins() {
        let restore = overridePanelAnimation(.roll)
        defer { restore() }
        #expect(PanelAnimation.current == .roll)
    }

    @Test func legacyDisableAnimationMapsToNone() {
        let defaults = UserDefaults.standard
        let previous = defaults.object(forKey: PanelAnimation.defaultsKey)
        let previousLegacy = defaults.object(forKey: "disableAnimation")
        defer {
            defaults.set(previous, forKey: PanelAnimation.defaultsKey)
            defaults.set(previousLegacy, forKey: "disableAnimation")
        }
        defaults.removeObject(forKey: PanelAnimation.defaultsKey)
        defaults.set(true, forKey: "disableAnimation")
        #expect(PanelAnimation.current == .none)
        defaults.set(false, forKey: "disableAnimation")
        #expect(PanelAnimation.current == .slide)
        defaults.set("bogus", forKey: PanelAnimation.defaultsKey)
        #expect(PanelAnimation.current == .slide)
    }

    @Test func slideMovesTerminalAboveTheScreen() {
        let t = PanelAnimator.hiddenTransform(.slide, geometry: geometry)
        #expect(t.m41 == 0)
        #expect(t.m42 == 430)
        #expect(CATransform3DEqualToTransform(t, PanelAnimator.hiddenTransform(.drop, geometry: geometry)))
    }

    @Test func zoomScalesAroundTopCenter() {
        let t = PanelAnimator.hiddenTransform(.zoom, geometry: geometry)
        let pivot = geometry.pivot
        #expect(pivot == CGPoint(x: 500, y: 770))
        // The pivot is a fixed point of the transform.
        let x = pivot.x * t.m11 + t.m41
        let y = pivot.y * t.m22 + t.m42
        #expect(abs(x - pivot.x) < 0.001 && abs(y - pivot.y) < 0.001)
        #expect(abs(t.m11 - 0.88) < 0.001)
    }

    @Test func maskStylesDontTransform() {
        for style in [PanelAnimation.roll, .curtain, .fade, .none] {
            #expect(CATransform3DIsIdentity(PanelAnimator.hiddenTransform(style, geometry: geometry)))
        }
    }

    @Test func noneCompletesImmediately() {
        let layer = CALayer()
        var done = false
        PanelAnimator.run(.none, showing: true, on: layer, geometry: geometry) { done = true }
        #expect(done)
        #expect(layer.animationKeys() == nil)
    }

    @Test func rollInstallsMaskAndResetRemovesIt() {
        let layer = CALayer()
        layer.frame = geometry.bounds
        PanelAnimator.run(.roll, showing: false, on: layer, geometry: geometry) {}
        #expect(layer.mask != nil)
        #expect(layer.mask?.bounds.height == geometry.topInset)
        PanelAnimator.reset(layer)
        #expect(layer.mask == nil)
        #expect(layer.animationKeys() == nil)
    }

    @Test func everyStyleHasNameAndSaneDurations() {
        for style in PanelAnimation.allCases {
            #expect(!style.name.isEmpty)
            #expect(style.showDuration >= 0 && style.showDuration < 1)
            #expect(style.hideDuration >= 0 && style.hideDuration < 1)
        }
        #expect(PanelAnimation.none.showDuration == 0)
    }
}
