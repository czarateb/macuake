import Testing
@testable import Macuake

struct TypingEffectTests {
    @Test func offHasNoShader() {
        #expect(TypingEffect.off.shaderSource == nil)
        #expect(TypingEffect.off.configLines() == "")
    }

    @Test(arguments: [TypingEffect.trail, .pulse, .sparks])
    func shadersAreShadertoyStyleAndUseCursorUniforms(_ effect: TypingEffect) throws {
        let source = try #require(effect.shaderSource)
        #expect(source.contains("void mainImage(out vec4 fragColor, in vec2 fragCoord)"))
        #expect(source.contains("iTimeCursorChange"))
        #expect(source.contains("texture(iChannel0"))
        #expect(effect.shaderPath.hasSuffix("shaders/typing-\(effect.rawValue).glsl"))
    }

    @Test func unknownSavedValueFallsBackToOff() {
        #expect(TypingEffect(rawValue: "confetti") == nil)
        #expect(TypingEffect.allCases.first == .off)
    }
}
