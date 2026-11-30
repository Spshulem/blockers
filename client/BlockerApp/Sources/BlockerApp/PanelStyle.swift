import AppKit
import SwiftUI

enum PanelStyle {
    static let accent = Color(nsColor: NSColor(name: nil) { appearance in
        if appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua {
            return NSColor(srgbRed: 0.70, green: 0.72, blue: 1, alpha: 1)
        }
        return NSColor(srgbRed: 0.30, green: 0.28, blue: 0.73, alpha: 1)
    })
    static let attention = Color(nsColor: NSColor(name: nil) { appearance in
        if appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua {
            return NSColor(srgbRed: 1, green: 0.76, blue: 0.43, alpha: 1)
        }
        return NSColor(srgbRed: 0.53, green: 0.30, blue: 0.07, alpha: 1)
    })
    static let inset: CGFloat = 17
    static let radius: CGFloat = 13
    static let actionFill = Color(red: 0.33, green: 0.30, blue: 0.71)
}

extension View {
    @ViewBuilder
    func blockerButtonShape(circular: Bool = false) -> some View {
        if #available(macOS 14, *) {
            buttonBorderShape(circular ? .circle : .capsule)
        } else {
            self
        }
    }

    @ViewBuilder
    func blockerPrimaryAction() -> some View {
        #if compiler(>=6.2)
        if #available(macOS 26, *) {
            self.buttonStyle(.glassProminent).tint(PanelStyle.accent)
        } else {
            self.buttonStyle(.borderedProminent).tint(PanelStyle.accent)
        }
        #else
        self.buttonStyle(.borderedProminent).tint(PanelStyle.accent)
        #endif
    }
}

struct GlassToolbar<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        #if compiler(>=6.2)
        if #available(macOS 26, *) {
            GlassEffectContainer(spacing: 4, content: content)
        } else {
            content()
        }
        #else
        content()
        #endif
    }
}

extension View {
    @ViewBuilder
    func blockerToolbarAction() -> some View {
        #if compiler(>=6.2)
        if #available(macOS 26, *) {
            self.buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: Circle())
        } else {
            self.buttonStyle(.bordered)
        }
        #else
        self.buttonStyle(.bordered)
        #endif
    }

    @ViewBuilder
    func blockerGlassBar() -> some View {
        let bar = background(Color.primary.opacity(0.036), in: Capsule())
            .overlay { Capsule().strokeBorder(Color.primary.opacity(0.075)).allowsHitTesting(false) }
        #if compiler(>=6.2)
        if #available(macOS 26, *) {
            bar.glassEffect(.regular.interactive(), in: Capsule())
        } else {
            bar.background(.regularMaterial, in: Capsule())
        }
        #else
        bar.background(.regularMaterial, in: Capsule())
        #endif
    }
}

struct QueueActionStyle: ButtonStyle {
    var emphasized = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(emphasized ? PanelStyle.accent : Color(nsColor: .labelColor))
            .padding(.horizontal, 9)
            .frame(minHeight: 24)
            .background(emphasized ? PanelStyle.accent.opacity(0.14) : Color.primary.opacity(0.075), in: Capsule())
            .contentShape(Capsule())
            .opacity(isEnabled ? (configuration.isPressed ? 0.68 : 1) : 0.45)
    }
}

struct MemberBadge: View {
    let name: String
    var size: CGFloat = 25

    private var tint: Color {
        let swatches: [Color] = [PanelStyle.accent, .teal, .pink, .blue, .purple]
        let index = name.unicodeScalars.reduce(0) { ($0 + Int($1.value)) % swatches.count }
        return swatches[index]
    }

    var body: some View {
        Text(name.split(separator: " ").prefix(2).compactMap(\.first).map(String.init).joined().uppercased())
            .font(.system(size: size * 0.36, weight: .semibold))
            .foregroundStyle(.primary)
            .frame(width: size, height: size)
            .background(tint.opacity(0.16), in: Circle())
            .overlay { Circle().strokeBorder(tint.opacity(0.22)) }
            .accessibilityHidden(true)
    }
}

struct BlockerMark: View {
    var size: CGFloat = 28

    var body: some View {
        GeometryReader { geometry in
            let bounds = CGRect(origin: .zero, size: geometry.size)
            Path(BlockerGlyph.outline(in: bounds, flipped: true))
                .fill(.linearGradient(colors: [.white, Color(red: 0.78, green: 0.89, blue: 1)],
                                      startPoint: .topLeading, endPoint: .bottomTrailing))
        }
            .padding(size * 0.24)
            .frame(width: size, height: size)
            .background {
                RoundedRectangle(cornerRadius: size * 0.29)
                    .fill(.linearGradient(colors: [Color(red: 0.32, green: 0.35, blue: 0.87),
                                                   Color(red: 0.15, green: 0.14, blue: 0.49)],
                                          startPoint: .topLeading, endPoint: .bottomTrailing))
            }
            .overlay { RoundedRectangle(cornerRadius: size * 0.29).strokeBorder(.white.opacity(0.24)) }
            .accessibilityHidden(true)
    }
}

struct PageTitle: View {
    let title: String
    var subtitle: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 27, weight: .semibold))
                .tracking(-0.85)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            if let subtitle {
                Text(subtitle).font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

struct SectionHeading: View {
    let title: String
    var count: Int?
    var symbol: String?
    var emphasized: Bool

    init(_ title: String, count: Int? = nil, symbol: String? = nil, emphasized: Bool = false) {
        self.title = title
        self.count = count
        self.symbol = symbol
        self.emphasized = emphasized
    }

    var body: some View {
        HStack(spacing: 6) {
            if let symbol {
                Image(systemName: symbol)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(emphasized ? PanelStyle.accent : .secondary)
                    .accessibilityHidden(true)
            }
            Text(title).font(.subheadline.weight(.semibold))
            if let count {
                Text(count, format: .number)
                    .font(.caption.weight(.medium))
                    .monospacedDigit()
                    .foregroundStyle(emphasized ? PanelStyle.accent : .secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(emphasized ? PanelStyle.accent.opacity(0.12) : Color.primary.opacity(0.06), in: Capsule())
            }
        }
        .accessibilityAddTraits(.isHeader)
        .accessibilityElement(children: .combine)
    }
}

struct EmptyQueue: View {
    let icon: String
    let title: String
    let detail: String

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(width: 24, height: 20)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.callout.weight(.medium))
                Text(detail).font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(11)
        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: PanelStyle.radius))
        .accessibilityElement(children: .combine)
    }
}

struct PanelNotice: View {
    let text: String
    let icon: String

    var body: some View {
        Label {
            Text(text).fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: icon)
        }
        .font(.caption)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 7))
    }
}

struct SourceLink: View {
    let link: URL

    var body: some View {
        Link(destination: link) {
            Label(link.host ?? "Source", systemImage: "arrow.up.right")
                .foregroundStyle(PanelStyle.accent)
                .lineLimit(1)
        }
        .font(.caption)
        .accessibilityLabel("Open source link: \(link.host ?? "website")")
        .help(link.absoluteString)
    }
}
