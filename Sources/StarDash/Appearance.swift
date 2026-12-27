import SwiftUI

enum DashTheme: String, CaseIterable {
    case system, light, dark

    var title: String {
        switch self {
        case .system: return "系统"
        case .light: return "浅色"
        case .dark: return "深色"
        }
    }

    var appearance: NSAppearance? {
        switch self {
        case .system: return nil
        case .light: return NSAppearance(named: .aqua)
        case .dark: return NSAppearance(named: .darkAqua)
        }
    }
}

// Resolve against the window's appearance, including live system changes.
enum DashColor {
    static func pair(_ light: Int, _ dark: Int) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let hex = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: CGFloat(hex >> 16) / 255,
                           green: CGFloat((hex >> 8) & 255) / 255,
                           blue: CGFloat(hex & 255) / 255, alpha: 1)
        })
    }
    static let paper = pair(0xF3F6FC, 0x10131D)
    static let card = pair(0xFFFFFF, 0x1B202E)
    static let ink = pair(0x182438, 0xF3F6FF)
    static let muted = pair(0x56657B, 0xA9B3C8)
    static let track = pair(0xE1E7F1, 0x303849)
    static let edge = pair(0xD8E0EE, 0x303749)
    static let accent = pair(0x335AED, 0x4868EB)
}

extension View {
    func dashCard(radius: CGFloat = 13) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return background(DashColor.card, in: shape)
            .overlay(shape.strokeBorder(DashColor.edge, lineWidth: 0.75).allowsHitTesting(false))
    }
}

struct ThemeSwitcher: View {
    @Binding var selection: DashTheme

    var body: some View {
        HStack(spacing: 1) {
            ForEach(DashTheme.allCases, id: \.self) { theme in
                let active = selection == theme
                let label = theme == .system ? "跟随系统" : theme.title
                Button { selection = theme } label: {
                    Text(theme.title).font(.system(size: 11, weight: active ? .semibold : .medium))
                        .foregroundStyle(active ? DashColor.ink : DashColor.muted)
                        .frame(width: 38, height: 22)
                        .background(active ? DashColor.card : .clear, in: RoundedRectangle(cornerRadius: 7))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain).help(label).accessibilityLabel(label)
                .accessibilityAddTraits(active ? .isSelected : [])
            }
        }
        .padding(3)
        .background(DashColor.track, in: RoundedRectangle(cornerRadius: 10))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("外观")
    }
}

struct DashActionStyle: ButtonStyle {
    var destructive = false
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(enabled ? Color.white : DashColor.muted)
            .padding(.horizontal, 15).frame(height: 27)
            .background(enabled ? (destructive ? Color.red : DashColor.accent) : DashColor.track,
                        in: RoundedRectangle(cornerRadius: 8))
            .opacity(configuration.isPressed ? 0.72 : 1)
    }
}
