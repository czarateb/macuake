import Foundation
@testable import Macuake

/// Ghostty surfaces need a GPU and are only created in tests when
/// MACUAKE_TEST_GHOSTTY=1 (see GhosttyApp.initialize).
let ghosttySurfacesAvailable = ProcessInfo.processInfo.environment["MACUAKE_TEST_GHOSTTY"] != nil

/// Set the panel show/hide animation for a test; returns a closure that restores
/// the previous value (tests share the app's defaults domain).
func overridePanelAnimation(_ style: PanelAnimation) -> () -> Void {
    let defaults = UserDefaults.standard
    let previous = defaults.object(forKey: PanelAnimation.defaultsKey)
    defaults.set(style.rawValue, forKey: PanelAnimation.defaultsKey)
    return {
        if let previous { defaults.set(previous, forKey: PanelAnimation.defaultsKey) }
        else { defaults.removeObject(forKey: PanelAnimation.defaultsKey) }
    }
}
