import SwiftUI

/// Grid of built-in themes, each drawn as a mini terminal swatch. Click to apply.
struct ThemePickerView: View {
    @ObservedObject var store: ThemeStore

    private let columns = [GridItem(.adaptive(minimum: 150), spacing: 10)]

    var body: some View {
        LazyVGrid(columns: columns, alignment: .leading, spacing: 10) {
            ForEach(ThemePreset.all) { preset in
                ThemeSwatch(preset: preset, isSelected: preset.id == store.current.id)
                    .onTapGesture { store.select(preset) }
                    .help(preset.name)
            }
        }
    }
}

private struct ThemeSwatch: View {
    let preset: ThemePreset
    let isSelected: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            // Mini prompt in the theme's own colors
            HStack(spacing: 0) {
                Text("~ ").foregroundColor(color(4))
                Text("$ ").foregroundColor(color(2))
                Text("ls").foregroundColor(preset.foregroundColor)
            }
            .font(.system(size: 11, design: .monospaced))

            // Normal ANSI colors 1–6
            HStack(spacing: 3) {
                ForEach(1..<7) { i in
                    RoundedRectangle(cornerRadius: 2)
                        .fill(color(i))
                        .frame(width: 12, height: 8)
                }
            }

            Text(preset.name)
                .font(.system(size: 10, weight: .medium))
                .foregroundColor(preset.foregroundColor.opacity(0.85))
                .lineLimit(1)
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(preset.backgroundColor)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(isSelected ? Color.accentColor : Color.white.opacity(0.12),
                        lineWidth: isSelected ? 2 : 1)
        )
        .overlay(alignment: .topTrailing) {
            if isSelected {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 12))
                    .foregroundStyle(.white, Color.accentColor)
                    .padding(5)
            }
        }
        .contentShape(Rectangle())
    }

    private func color(_ index: Int) -> Color {
        Color(nsColor: NSColor(hex: preset.palette[index]) ?? .gray)
    }
}
