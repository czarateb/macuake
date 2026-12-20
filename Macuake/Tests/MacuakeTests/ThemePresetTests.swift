import Testing
import AppKit
@testable import Macuake

struct ThemePresetTests {

    @Test func allPresets_haveUniqueIDs() {
        let ids = ThemePreset.all.map(\.id)
        #expect(Set(ids).count == ids.count)
    }

    @Test func allPresets_have16ValidPaletteColors() {
        for preset in ThemePreset.all {
            #expect(preset.palette.count == 16, "\(preset.id)")
            for hex in preset.palette {
                #expect(NSColor(hex: hex) != nil, "\(preset.id): \(hex)")
            }
        }
    }

    @Test func allPresets_haveValidBaseColors() {
        for preset in ThemePreset.all {
            for hex in [preset.background, preset.foreground, preset.cursor, preset.selectionBackground] {
                #expect(NSColor(hex: hex) != nil, "\(preset.id): \(hex)")
            }
        }
    }

    @Test func defaultID_existsInPresets() {
        #expect(ThemePreset.all.contains { $0.id == ThemePreset.defaultID })
    }

    @Test func presetLookup_unknownIDFallsBackToDefault() {
        #expect(ThemePreset.preset(id: "does-not-exist").id == ThemePreset.defaultID)
    }

    @Test func ghosttyConfig_containsColorsAndFullPalette() {
        let preset = ThemePreset.preset(id: "dracula")
        let config = preset.ghosttyConfig
        #expect(config.contains("background = #282a36"))
        #expect(config.contains("foreground = #f8f8f2"))
        #expect(config.contains("cursor-color = #f8f8f2"))
        #expect(config.contains("palette = 0=#21222c"))
        #expect(config.contains("palette = 15=#ffffff"))
        let paletteLines = config.split(separator: "\n").filter { $0.hasPrefix("palette = ") }
        #expect(paletteLines.count == 16)
    }

    @Test func isLight_detectsLightAndDarkBackgrounds() {
        #expect(ThemePreset.preset(id: "solarized-light").isLight)
        #expect(!ThemePreset.preset(id: "dracula").isLight)
        #expect(!ThemePreset.preset(id: "homebrew").isLight)
    }

    @Test func hexParsing_handlesValidAndInvalidInput() {
        let c = NSColor(hex: "#ff8000")
        #expect(c != nil)
        #expect(abs((c?.redComponent ?? 0) - 1.0) < 0.001)
        #expect(abs((c?.greenComponent ?? 0) - 128.0 / 255.0) < 0.001)
        #expect(NSColor(hex: "ff8000") != nil)
        #expect(NSColor(hex: "#ff80") == nil)
        #expect(NSColor(hex: "#gggggg") == nil)
    }
}
