import Foundation

/// Ghostty surfaces need a GPU and are only created in tests when
/// MACUAKE_TEST_GHOSTTY=1 (see GhosttyApp.initialize).
let ghosttySurfacesAvailable = ProcessInfo.processInfo.environment["MACUAKE_TEST_GHOSTTY"] != nil
