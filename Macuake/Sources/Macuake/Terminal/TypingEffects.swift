import Foundation

/// Cursor animations shown while typing and erasing, rendered by Ghostty as a
/// custom post-processing shader (`custom-shader`). Ghostty gives the shader the
/// current and previous cursor rectangles and the time of the last cursor move:
/// the cursor stepping right on the same row means a character was typed,
/// stepping left means one was erased.
enum TypingEffect: String, CaseIterable, Identifiable {
    case off
    case trail
    case pulse
    case sparks

    static let defaultsKey = "typingEffect"

    var id: String { rawValue }

    var name: String {
        switch self {
        case .off: return "Off"
        case .trail: return "Trail"
        case .pulse: return "Pulse"
        case .sparks: return "Sparks"
        }
    }

    var summary: String {
        switch self {
        case .off: return "No animation"
        case .trail: return "The cursor leaves a short fading smear as it moves"
        case .pulse: return "A ripple from each typed (cursor color) or erased (red) character"
        case .sparks: return "Sparks rise when typing, red debris falls when erasing"
        }
    }

    static var saved: TypingEffect {
        UserDefaults.standard.string(forKey: defaultsKey).flatMap(TypingEffect.init(rawValue:)) ?? .off
    }

    /// Where the generated shader lives (next to theme.conf).
    var shaderPath: String {
        let base = (ThemeStore.themeFilePath as NSString).deletingLastPathComponent
        return (base as NSString).appendingPathComponent("shaders/typing-\(rawValue).glsl")
    }

    /// Full GLSL source (Shadertoy-style `mainImage`), or nil for `.off`.
    var shaderSource: String? {
        let body: String
        switch self {
        case .off: return nil
        case .trail: body = Self.trailBody
        case .pulse: body = Self.pulseBody
        case .sparks: body = Self.sparksBody
        }
        return Self.common + body
    }

    /// Ghostty config lines enabling this effect ("" for `.off`). Writes the shader file.
    func configLines() -> String {
        guard let source = shaderSource else { return "" }
        let path = shaderPath
        try? FileManager.default.createDirectory(
            atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        try? source.write(toFile: path, atomically: true, encoding: .utf8)
        return """
        custom-shader = "\(path)"
        custom-shader-animation = true
        """
    }

    // MARK: - GLSL

    /// Shared helpers. Metal renders with +Y pointing down; the cursor uniform is
    /// (left x, bottom y, width, height), so a cursor spans [y - h, y] vertically.
    private static let common = """
    // macuake typing effect — generated, do not edit.

    float sdBox(vec2 p, vec2 center, vec2 halfSize) {
        vec2 d = abs(p - center) - halfSize;
        return length(max(d, 0.0)) + min(max(d.x, d.y), 0.0);
    }

    // "Over" blend that keeps the terminal's (possibly translucent) alpha.
    vec4 blendOver(vec4 base, vec3 color, float a) {
        a = clamp(a, 0.0, 1.0);
        return vec4(base.rgb * (1.0 - a) + color * a, base.a + a * (1.0 - base.a));
    }

    // Center of the character cell a cursor rectangle sits on. Bar and
    // underline cursors are thin, so estimate the cell width from the height.
    vec2 cellCenter(vec4 cursor) {
        float w = max(cursor.z, cursor.w * 0.5);
        return vec2(cursor.x + w * 0.5, cursor.y - cursor.w * 0.5);
    }

    float hash(vec2 p) {
        return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
    }

    // +1 typed (moved right), -1 erased (moved left), 0 anything else
    // (new line, jumps, first frame).
    float editDirection() {
        if (iPreviousCursor.w <= 0.0 || iCurrentCursor.w <= 0.0) return 0.0;
        float dy = abs(iCurrentCursor.y - iPreviousCursor.y);
        float dx = iCurrentCursor.x - iPreviousCursor.x;
        if (dy > 1.0 || abs(dx) < 0.5 || abs(dx) > iCurrentCursor.w * 4.0) return 0.0;
        return sign(dx);
    }

    vec3 effectColor(float direction) {
        return direction < 0.0 ? iPalette[1] : iCurrentCursorColor.rgb;
    }

    """

    private static let trailBody = """
    const float DURATION = 0.16;

    void mainImage(out vec4 fragColor, in vec2 fragCoord) {
        vec4 base = texture(iChannel0, fragCoord / iResolution.xy);
        fragColor = base;

        float elapsed = iTime - iTimeCursorChange;
        if (iFocus == 0 || elapsed > DURATION || iPreviousCursor.w <= 0.0) return;

        vec2 cur = cellCenter(iCurrentCursor);
        vec2 prev = cellCenter(iPreviousCursor);
        vec2 delta = cur - prev;
        float dist = length(delta);
        // Skip no-ops and big jumps (clear screen, scrolling output).
        if (dist < 0.5 || dist > iResolution.y * 0.4) return;

        float progress = elapsed / DURATION;
        float ease = 1.0 - pow(1.0 - progress, 3.0);
        vec2 tail = mix(prev, cur, ease);
        vec2 seg = cur - tail;

        float t = clamp(dot(fragCoord - tail, seg) / max(dot(seg, seg), 1e-4), 0.0, 1.0);
        vec2 halfSize = vec2(max(iCurrentCursor.z, iCurrentCursor.w * 0.5), iCurrentCursor.w) * 0.5;
        halfSize *= mix(0.45, 1.0, t);           // taper towards the tail
        float d = sdBox(fragCoord, tail + seg * t, halfSize);
        float shape = 1.0 - smoothstep(-1.0, 1.5, d);

        float direction = editDirection();
        vec3 color = direction == 0.0 ? iCurrentCursorColor.rgb : effectColor(direction);
        fragColor = blendOver(base, color, shape * mix(0.12, 0.5, t) * (1.0 - progress));
    }
    """

    private static let pulseBody = """
    const float DURATION = 0.38;

    void mainImage(out vec4 fragColor, in vec2 fragCoord) {
        vec4 base = texture(iChannel0, fragCoord / iResolution.xy);
        fragColor = base;

        float elapsed = iTime - iTimeCursorChange;
        float direction = editDirection();
        if (iFocus == 0 || elapsed > DURATION || direction == 0.0) return;

        // Typed: the new character is where the cursor was. Erased: it was
        // where the cursor is now.
        vec2 center = direction > 0.0 ? cellCenter(iPreviousCursor) : cellCenter(iCurrentCursor);
        float h = iCurrentCursor.w;
        float progress = elapsed / DURATION;
        float ease = 1.0 - pow(1.0 - progress, 2.0);
        float fade = (1.0 - progress) * (1.0 - progress);

        float d = length(fragCoord - center);
        float radius = mix(0.2, 1.6, ease) * h;
        float thickness = h * 0.12;
        float ring = exp(-pow((d - radius) / thickness, 2.0));
        float glow = exp(-(d * d) / (h * h * 0.35));

        fragColor = blendOver(base, effectColor(direction), (ring * 0.55 + glow * 0.3) * fade);
    }
    """

    private static let sparksBody = """
    const float DURATION = 0.45;
    const int COUNT = 9;

    void mainImage(out vec4 fragColor, in vec2 fragCoord) {
        vec4 base = texture(iChannel0, fragCoord / iResolution.xy);
        fragColor = base;

        float elapsed = iTime - iTimeCursorChange;
        float direction = editDirection();
        if (iFocus == 0 || elapsed > DURATION || direction == 0.0) return;

        vec2 origin = direction > 0.0 ? cellCenter(iPreviousCursor) : cellCenter(iCurrentCursor);
        float h = iCurrentCursor.w;
        float progress = elapsed / DURATION;
        float seed = iTimeCursorChange;
        vec3 color = effectColor(direction);

        float light = 0.0;
        for (int i = 0; i < COUNT; i++) {
            float fi = float(i);
            float r1 = hash(vec2(fi, seed));
            float r2 = hash(vec2(fi + 11.3, seed * 1.31));
            float r3 = hash(vec2(fi + 4.7, seed * 0.73));

            // Typing: a fan pointing up (-Y on Metal). Erasing: debris thrown
            // sideways that then falls (+Y) under gravity.
            float angle = direction > 0.0
                ? mix(-2.45, -0.7, r1)
                : mix(-2.8, -0.35, r1);
            float speed = h * mix(1.4, 3.2, r2);
            vec2 velocity = vec2(cos(angle), sin(angle)) * speed;
            float gravity = direction > 0.0 ? h * 1.5 : h * 9.0;
            float t = elapsed * mix(0.8, 1.2, r3);
            vec2 position = origin + velocity * t + vec2(0.0, 0.5 * gravity * t * t);

            float size = h * mix(0.05, 0.11, r3) * (1.0 - progress * 0.6);
            float d = length(fragCoord - position);
            light += (1.0 - smoothstep(0.0, size, d)) + 0.25 * exp(-(d * d) / (size * size * 9.0));
        }

        fragColor = blendOver(base, color, light * (1.0 - progress));
    }
    """
}
