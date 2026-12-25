import AppKit
import DiskLensCore
import SwiftUI

extension Color {
    /// um tom para o modo claro e outro para o escuro
    init(_ light: UInt32, _ dark: UInt32) {
        self.init(nsColor: NSColor(name: nil) { appearance in
            let hex = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
        })
    }
}

/// Cores do design. A cor forte fica nos dados e nos botões; o resto é calmo.
enum Theme {
    static let background = Color(0xF3F4F9, 0x121318), sidebar = Color(0xE8EAF2, 0x1A1C23), card = Color(0xFFFFFF, 0x20222B)
    static let text = Color(0x14151A, 0xF6F7FB), secondary = Color(0x565B6B, 0xA8AEBF), line = Color(0xE3E5ED, 0x31343F), soft = Color(0xF0F1F7, 0x2A2D38)
    static let track = Color(0xDFE1E9, 0x343742), selected = Color(0xFFFFFF, 0x343847)
    static let action = Color(0x0A66F0, 0x0A66F0), link = Color(0x0A5FE0, 0x7FB4FF), good = Color(0x0B7A5C, 0x4FE0B0)
    static let blueSoft = Color(0xE3EEFF, 0x15305C), orangeSoft = Color(0xFFEBDB, 0x5E2C08), violetSoft = Color(0xF3E6FF, 0x3A1C57)
    static let orangeText = Color(0xA84300, 0xFFB27A), violetText = Color(0x7A1FD1, 0xDDB0FF)
}

extension Hue {
    private var hex: UInt32 {
        switch self {
        case .blue: 0x0A66F0
        case .azure: 0x0A9BFF
        case .sky: 0x3DBBFF
        case .violet: 0x8A3CFF
        case .magenta: 0xE0389A
        case .pink: 0xFF4F8B
        case .red: 0xFF4B3A
        case .ember: 0xFF7A1F
        case .orange: 0xFF8A00
        case .yellow: 0xFFC61A
        case .green: 0x00A67E
        case .teal: 0x00C7A9
        case .gray: 0xA3A9BC
        }
    }

    var color: Color { Color(hex, hex) }
    /// texto sobre a cor cheia: só azul e violeta aguentam branco
    var ink: Color { self == .blue || self == .violet ? .white : Color(0x14151A, 0x14151A) }
    /// símbolo grande dentro do quadradinho
    var symbolInk: Color { self == .yellow ? Color(0x14151A, 0x14151A) : .white }
}

struct Tile: View {
    let symbol: String, hue: Hue
    var size: CGFloat = 30

    var body: some View {
        Image(systemName: symbol).font(.system(size: size * 0.46, weight: .semibold)).foregroundStyle(hue.symbolInk)
            .frame(width: size, height: size).background(hue.color, in: .rect(cornerRadius: size * 0.3, style: .continuous))
            .accessibilityHidden(true)
    }
}

struct Card<Content: View>: View {
    var spacing: CGFloat = 14
    var padding: CGFloat = 22
    @ViewBuilder let content: Content
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(alignment: .leading, spacing: spacing) { content }
            .padding(padding).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Theme.card, in: .rect(cornerRadius: 24, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(.white.opacity(scheme == .dark ? 0.06 : 0)) }
            .shadow(color: Color(red: 0.08, green: 0.09, blue: 0.16).opacity(scheme == .dark ? 0 : 0.07), radius: 14, y: 6)
    }
}

struct Pill: ButtonStyle {
    enum Kind { case primary, plain, soft(Color, Color) }
    var kind: Kind = .primary
    var height: CGFloat = 42
    var wide = false
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        let colors: (Color, Color) = switch kind {
        case .primary: (Theme.action, .white)
        case .plain: (Theme.soft, Theme.text)
        case let .soft(background, text): (background, text)
        }
        configuration.label.font(.system(size: 14, weight: .semibold)).lineLimit(1).foregroundStyle(colors.1)
            .padding(.horizontal, 18).frame(maxWidth: wide ? .infinity : nil, minHeight: height).background(colors.0, in: .capsule).contentShape(.capsule)
            .opacity(enabled ? (configuration.isPressed ? 0.75 : 1) : 0.5)
    }
}

/// Escolha entre poucas opções, como Ver e Organizar.
struct Segments<Value: Hashable>: View {
    let options: [(value: Value, title: String)]
    @Binding var selection: Value
    var height: CGFloat = 34
    var wide = false
    var tint: (Value) -> (Color, Color) = { _ in (Theme.action, .white) }

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.value) { option in
                let on = option.value == selection, colors = tint(option.value)
                Button { selection = option.value } label: {
                    Text(option.title).font(.system(size: 13, weight: .semibold)).lineLimit(1).padding(.horizontal, 11)
                        .frame(maxWidth: wide ? .infinity : nil, minHeight: height).foregroundStyle(on ? colors.1 : Theme.text)
                        .background(on ? colors.0 : .clear, in: .capsule).contentShape(.capsule)
                }
                .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(3).background(Theme.soft, in: .capsule)
    }
}

/// Caixa de seleção centralizada na linha inteira, que também é clicável.
struct CheckRow: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            HStack(spacing: 12) {
                Image(systemName: "checkmark").font(.system(size: 12, weight: .heavy)).foregroundStyle(.white).opacity(configuration.isOn ? 1 : 0)
                    .frame(width: 22, height: 22).background(configuration.isOn ? Theme.action : .clear, in: .rect(cornerRadius: 7, style: .continuous))
                    .overlay { RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(Theme.secondary, lineWidth: configuration.isOn ? 0 : 1.5) }
                configuration.label
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain).accessibilityAddTraits(configuration.isOn ? .isSelected : [])
    }
}

struct Meter: View {
    let value: Double, color: Color
    var height: CGFloat = 8

    var body: some View {
        GeometryReader { area in
            Capsule().fill(Theme.track)
            Capsule().fill(color).frame(width: max(height, area.size.width * min(1, max(0, value))))
        }
        .frame(height: height).accessibilityHidden(true)
    }
}

/// Barra única dividida em partes coloridas.
struct SplitBar: View {
    let parts: [(value: Double, color: Color)]
    var height: CGFloat = 16

    var body: some View {
        GeometryReader { area in
            let total = max(parts.reduce(0) { $0 + $1.value }, 0.0001), free = area.size.width - CGFloat(max(0, parts.count - 1)) * 3
            HStack(spacing: 3) {
                ForEach(parts.indices, id: \.self) { index in
                    Rectangle().fill(parts[index].color).frame(width: max(3, free * parts[index].value / total))
                }
            }
        }
        .frame(height: height).clipShape(.capsule).accessibilityHidden(true)
    }
}

struct TagLabel: View {
    let name: String
    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(TaggedItem.hue(name).color).frame(width: 10, height: 10)
            Text(name).font(.system(size: 13, weight: .semibold)).lineLimit(1)
        }
    }
}

struct Badge: View {
    let text: String, background: Color, color: Color
    var body: some View {
        Text(text).font(.system(size: 12, weight: .bold)).lineLimit(1).fixedSize().padding(.horizontal, 9).padding(.vertical, 2)
            .foregroundStyle(color).background(background, in: .capsule)
    }
}

extension View {
    func title(_ size: CGFloat = 17) -> some View { font(.system(size: size, weight: .bold)).foregroundStyle(Theme.text) }
    func detail(_ size: CGFloat = 13) -> some View { font(.system(size: size)).foregroundStyle(Theme.secondary) }
}

/// Cabeçalho e rolagem comuns a todas as telas.
struct Page<Actions: View, Content: View>: View {
    let title: String, subtitle: String
    @ViewBuilder let actions: Actions
    @ViewBuilder let content: Content

    var body: some View {
        GeometryReader { area in
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    HStack(alignment: .center, spacing: 10) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(title).font(.system(size: 30, weight: .bold)).accessibilityAddTraits(.isHeader)
                            Text(subtitle).detail(14)
                        }
                        Spacer(minLength: 16)
                        actions
                    }
                    content
                }
                .padding(.horizontal, 30).padding(.top, 26).padding(.bottom, 28)
                .frame(minHeight: area.size.height, alignment: .topLeading)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }
}
