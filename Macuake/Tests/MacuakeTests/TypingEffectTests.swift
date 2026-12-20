import Testing
@testable import Macuake

struct TypingEffectTests {
    @Test func offHasNoShader() {
        #expect(TypingEffect.off.shaderSource == nil)
        #expect(TypingEffect.off.configLines() == "")
    }

    @Test(arguments: TypingEffect.allCases.filter { $0 != .off })
    func shadersAreShadertoyStyleAndUseCursorUniforms(_ effect: TypingEffect) throws {
        let source = try #require(effect.shaderSource)
        #expect(source.contains("void mainImage(out vec4 fragColor, in vec2 fragCoord)"))
        #expect(source.contains("iTimeCursorChange"))
        #expect(source.contains("texture(iChannel0"))
        #expect(effect.shaderPath.hasSuffix("shaders/typing-\(effect.rawValue).glsl"))
        // GLSL reserved words that glslang rejects (caught "active" once).
        for word in ["active", "input", "output", "filter", "sample", "common", "partition"] {
            #expect(!source.contains("bool \(word) ") && !source.contains("float \(word) ")
                    && !source.contains("vec2 \(word) ") && !source.contains("vec4 \(word) "))
        }
    }

    @Test func unknownSavedValueFallsBackToOff() {
        #expect(TypingEffect(rawValue: "confetti") == nil)
        #expect(TypingEffect.allCases.first == .off)
    }
}
