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
    case materialize
    case explosion
    case glitch
    case fire

    static let defaultsKey = "typingEffect"

    var id: String { rawValue }

    var name: String {
        switch self {
        case .off: return "Off"
        case .trail: return "Trail"
        case .pulse: return "Pulse"
        case .sparks: return "Sparks"
        case .materialize: return "Materialize"
        case .explosion: return "Explosion"
        case .glitch: return "Glitch"
        case .fire: return "Fire"
        }
    }

    var summary: String {
        switch self {
        case .off: return "No animation"
        case .trail: return "The cursor leaves a short fading smear as it moves"
        case .pulse: return "A ripple from each typed (cursor color) or erased (red) character"
        case .sparks: return "Sparks rise when typing, red debris falls when erasing"
        case .materialize: return "Letters assemble from particles; erased ones turn to dust"
        case .explosion: return "Erasing blows the character up; typing makes a small pop"
        case .glitch: return "RGB split and torn lines on the edited row"
        case .fire: return "Flames rise from typed letters; erased ones burn away"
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
        case .materialize: body = Self.materializeBody
        case .explosion: body = Self.explosionBody
        case .glitch: body = Self.glitchBody
        case .fire: body = Self.fireBody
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

    // Smooth value noise in [0, 1].
    float vnoise(vec2 p) {
        vec2 i = floor(p);
        vec2 f = fract(p);
        f = f * f * (3.0 - 2.0 * f);
        float a = hash(i);
        float b = hash(i + vec2(1.0, 0.0));
        float c = hash(i + vec2(0.0, 1.0));
        float d = hash(i + vec2(1.0, 1.0));
        return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
    }

    // Cell (x, top y, width, height) of the edited character: a typed one sits
    // where the cursor was, an erased one where the cursor is now.
    vec4 editedCell(float direction) {
        vec4 c = direction > 0.0 ? iPreviousCursor : iCurrentCursor;
        float h = iCurrentCursor.w;
        float w = max(c.z, h * 0.5);
        return vec4(c.x, c.y - h, w, h);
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


    private static let materializeBody = """
    const float DURATION = 0.5;

    void mainImage(out vec4 fragColor, in vec2 fragCoord) {
        vec4 base = texture(iChannel0, fragCoord / iResolution.xy);
        fragColor = base;

        float elapsed = iTime - iTimeCursorChange;
        float direction = editDirection();
        if (iFocus == 0 || elapsed > DURATION || direction == 0.0) return;

        vec4 cell = editedCell(direction);
        float h = cell.w;
        vec2 center = cell.xy + cell.zw * 0.5;
        if (length(fragCoord - center) > h * 4.0) return;

        float progress = elapsed / DURATION;
        float seed = iTimeCursorChange;
        vec3 ink = iForegroundColor;
        bool inCell = fragCoord.x >= cell.x && fragCoord.x < cell.x + cell.z
                   && fragCoord.y >= cell.y && fragCoord.y < cell.y + cell.w;

        if (direction > 0.0) {
            // Integrate: the real glyph appears block by block…
            if (inCell) {
                vec2 block = floor((fragCoord - cell.xy) / max(h / 7.0, 1.0));
                float reveal = smoothstep(0.05, 0.75, progress);
                if (hash(block + vec2(seed, 3.0)) > reveal) {
                    fragColor = vec4(mix(base.rgb, iBackgroundColor, 0.92), base.a);
                }
            }
            // …while particles fly in and land inside the cell.
            float light = 0.0;
            for (int i = 0; i < 14; i++) {
                float fi = float(i);
                float a = hash(vec2(fi, seed)) * 6.2832;
                float r = h * mix(1.2, 2.6, hash(vec2(fi + 5.0, seed)));
                vec2 start = center + vec2(cos(a), sin(a)) * r;
                vec2 target = cell.xy + cell.zw * vec2(hash(vec2(fi, seed + 1.0)), hash(vec2(fi, seed + 2.0)));
                float t = clamp(progress * 1.6 - hash(vec2(fi + 9.0, seed)) * 0.3, 0.0, 1.0);
                vec2 pos = mix(start, target, 1.0 - pow(1.0 - t, 3.0));
                float size = h * 0.06;
                float d = length(fragCoord - pos);
                light += (1.0 - smoothstep(0.0, size, d)) * (1.0 - t * t);
            }
            fragColor = blendOver(fragColor, mix(ink, iCurrentCursorColor.rgb, 0.5), light);
        } else {
            // Disintegrate: the erased cell crumbles into drifting dust.
            float light = 0.0;
            for (int i = 0; i < 24; i++) {
                float fi = float(i);
                vec2 slot = vec2(mod(fi, 4.0), floor(fi / 4.0));            // 4 × 6 grid
                if (hash(slot + vec2(seed, 7.0)) < 0.35) continue;          // sparse, glyph-like
                vec2 start = cell.xy + (slot + 0.5) * cell.zw / vec2(4.0, 6.0);
                float r1 = hash(vec2(fi, seed + 4.0));
                float r2 = hash(vec2(fi, seed + 5.0));
                vec2 velocity = vec2(mix(0.6, 2.2, r1), -mix(0.4, 1.8, r2)) * h;
                float t = clamp(progress * 1.3 - slot.x * 0.06, 0.0, 1.0);
                vec2 wobble = vec2(sin(t * 9.0 + fi), cos(t * 7.0 + fi)) * h * 0.06 * t;
                vec2 pos = start + velocity * t + wobble;
                vec2 halfSize = cell.zw / vec2(8.0, 12.0) * (1.0 - t * 0.7);
                float d = sdBox(fragCoord, pos, halfSize);
                light += (1.0 - smoothstep(-0.5, 0.8, d)) * (1.0 - t);
            }
            fragColor = blendOver(base, mix(ink, iPalette[1], 0.35), light);
        }
    }
    """

    private static let explosionBody = """
    const float DURATION = 0.6;

    void mainImage(out vec4 fragColor, in vec2 fragCoord) {
        float elapsed = iTime - iTimeCursorChange;
        float direction = editDirection();
        bool running = iFocus != 0 && elapsed < DURATION && direction != 0.0;

        float progress = clamp(elapsed / DURATION, 0.0, 1.0);
        float h = max(iCurrentCursor.w, 1.0);
        float scale = direction < 0.0 ? 1.0 : 0.4;

        // A short screen shake when something blows up.
        vec2 offset = vec2(0.0);
        if (running && direction < 0.0 && elapsed < 0.18) {
            float s = pow(1.0 - elapsed / 0.18, 2.0) * h * 0.1;
            offset = s * vec2(sin(iTime * 93.0), cos(iTime * 71.0));
        }
        vec4 base = texture(iChannel0, (fragCoord + offset) / iResolution.xy);
        fragColor = base;
        if (!running) return;

        vec4 cell = editedCell(direction);
        vec2 center = cell.xy + cell.zw * 0.5;
        float R = h * 3.0 * scale;
        float d = length(fragCoord - center);
        if (d > R * 2.2) return;

        vec3 hot = vec3(1.0, 0.96, 0.8);
        vec3 warm = iPalette[3];
        vec3 deep = iPalette[1];

        // Flash
        float flash = exp(-(d * d) / (h * h * 0.8 * scale)) * (1.0 - smoothstep(0.0, 0.2, progress));

        // Fireball with a noisy edge, cooling from white to yellow to red
        float grow = 1.0 - pow(1.0 - min(progress * 1.4, 1.0), 3.0);
        float radius = R * 0.6 * grow;
        float angle = atan(fragCoord.y - center.y, fragCoord.x - center.x);
        float n = vnoise(vec2(angle * 2.5 + 10.0, iTime * 5.0)) * 0.5
                + vnoise(vec2(d / h * 3.0, iTime * 8.0)) * 0.5;
        float edge = radius * (0.75 + 0.5 * n);
        float ball = (1.0 - smoothstep(edge * 0.5, edge, d)) * pow(1.0 - progress, 1.4);
        vec3 fireColor = mix(hot, mix(warm, deep, progress), smoothstep(0.0, edge, d) * 0.7 + progress * 0.5);

        // Shockwave ring
        float sr = R * 1.5 * grow;
        float ring = exp(-pow((d - sr) / (h * 0.08), 2.0)) * pow(1.0 - progress, 2.0) * 0.6;

        // Debris
        float debris = 0.0;
        for (int i = 0; i < 12; i++) {
            float fi = float(i);
            float a = hash(vec2(fi, iTimeCursorChange)) * 6.2832;
            float sp = R * mix(1.2, 2.6, hash(vec2(fi + 3.0, iTimeCursorChange)));
            vec2 pos = center + vec2(cos(a), sin(a)) * sp * grow + vec2(0.0, h * 4.0 * progress * progress);
            float pd = length(fragCoord - pos);
            debris += (1.0 - smoothstep(0.0, h * 0.07 * scale + 0.8, pd)) * (1.0 - progress);
        }

        vec4 c = blendOver(base, fireColor, ball);
        c = blendOver(c, hot, flash * 0.9);
        c = blendOver(c, mix(warm, hot, 0.5), ring);
        fragColor = blendOver(c, warm, debris);
    }
    """

    private static let glitchBody = """
    void mainImage(out vec4 fragColor, in vec2 fragCoord) {
        vec2 uv = fragCoord / iResolution.xy;
        vec4 base = texture(iChannel0, uv);
        fragColor = base;

        float elapsed = iTime - iTimeCursorChange;
        float direction = editDirection();
        float duration = direction < 0.0 ? 0.3 : 0.2;
        if (iFocus == 0 || elapsed > duration || direction == 0.0) return;

        vec4 cell = editedCell(direction);
        float h = cell.w;
        vec2 center = cell.xy + cell.zw * 0.5;
        float progress = elapsed / duration;
        float intensity = pow(1.0 - progress, 2.0) * (direction < 0.0 ? 1.6 : 1.0);

        // Confine the damage to the edited row and a few cells around the edit.
        float band = 1.0 - smoothstep(h * 0.5, h * 1.4, abs(fragCoord.y - center.y));
        float span = 1.0 - smoothstep(h * 2.5, h * 8.0, abs(fragCoord.x - center.x));
        float mask = band * span * intensity;
        if (mask <= 0.001) return;

        // Torn horizontal slices that re-randomize ~30 times a second.
        float slice = floor(fragCoord.y / max(h * 0.22, 1.0));
        float tick = floor(iTime * 30.0);
        float jitter = (hash(vec2(slice, tick)) - 0.5) * h * 1.4 * mask;
        if (hash(vec2(slice + 3.0, tick)) < 0.45) jitter = 0.0;
        float split = h * 0.14 * mask;

        vec2 px = 1.0 / iResolution.xy;
        float r = texture(iChannel0, uv + vec2(jitter + split, 0.0) * px).r;
        vec4 g = texture(iChannel0, uv + vec2(jitter, 0.0) * px);
        float b = texture(iChannel0, uv + vec2(jitter - split, 0.0) * px).b;
        vec4 glitched = vec4(r, g.g, b, max(base.a, g.a));

        // Occasional tinted scan line
        float scan = step(0.82, hash(vec2(slice, tick + 1.0))) * 0.25 * mask;
        fragColor = blendOver(glitched, effectColor(direction), scan);
    }
    """

    private static let fireBody = """
    const float DURATION = 0.7;

    void mainImage(out vec4 fragColor, in vec2 fragCoord) {
        vec4 base = texture(iChannel0, fragCoord / iResolution.xy);
        fragColor = base;

        float elapsed = iTime - iTimeCursorChange;
        float direction = editDirection();
        if (iFocus == 0 || elapsed > DURATION || direction == 0.0) return;

        vec4 cell = editedCell(direction);
        float h = cell.w;
        float progress = elapsed / DURATION;
        float strength = direction < 0.0 ? 1.0 : 0.6;
        // Rise quickly, then die down.
        float life = sin(min(progress * 1.25, 1.0) * 3.14159) * strength;

        // Flame space: origin at the bottom-center of the cell, +up (Metal is y-down).
        vec2 p = (fragCoord - vec2(cell.x + cell.z * 0.5, cell.y + cell.w)) / h;
        float up = -p.y;
        if (up < -0.15 || up > 2.6 || abs(p.x) > 1.2) return;

        float t = iTime;
        float n = vnoise(vec2(p.x * 5.0, up * 4.0 - t * 7.0)) * 0.6
                + vnoise(vec2(p.x * 11.0, up * 9.0 - t * 12.0)) * 0.4;
        float height = 2.2 * life + 0.01;
        float width = 0.42 * (1.0 - clamp(up / height, 0.0, 1.0)) * (0.6 + 0.6 * n);
        float flame = smoothstep(0.0, 0.12, width - abs(p.x)) * smoothstep(-0.15, 0.05, up);
        float heat = clamp(flame * (1.2 - up / height), 0.0, 1.0);

        vec3 color = mix(iPalette[1], iPalette[3], heat);
        color = mix(color, vec3(1.0, 0.97, 0.85), smoothstep(0.75, 1.0, heat));
        vec4 c = blendOver(base, color, flame * life * 0.9);

        // Embers drifting up from a burning (erased) character.
        if (direction < 0.0) {
            float embers = 0.0;
            for (int i = 0; i < 10; i++) {
                float fi = float(i);
                float r1 = hash(vec2(fi, iTimeCursorChange));
                float r2 = hash(vec2(fi + 4.0, iTimeCursorChange));
                vec2 pos = vec2((r1 - 0.5) * 0.8 + sin(t * 6.0 + fi) * 0.08, progress * mix(1.5, 3.0, r2));
                float d = length(vec2(p.x, up) - pos);
                embers += (1.0 - smoothstep(0.0, 0.05, d)) * (1.0 - progress);
            }
            c = blendOver(c, iPalette[3], embers);
        }
        fragColor = c;
    }
    """
}
