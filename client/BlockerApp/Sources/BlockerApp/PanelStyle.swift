import AppKit
import SwiftUI

enum PanelStyle {
    static let accent = Color(nsColor: NSColor(name: nil) { appearance in
        if appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua {
            return NSColor(srgbRed: 0.70, green: 0.72, blue: 1, alpha: 1)
        }
        return NSColor(srgbRed: 0.30, green: 0.28, blue: 0.73, alpha: 1)
    })
    static let inset: CGFloat = 16
    static let radius: CGFloat = 10
}

extension View {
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
                .glassEffect(.regular.interactive(), in: Capsule())
        } else {
            self.buttonStyle(.bordered)
        }
        #else
        self.buttonStyle(.bordered)
        #endif
    }
}

struct MemberBadge: View {
    let name: String

    var body: some View {
        Text(String(name.prefix(1)).uppercased())
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
            .frame(width: 24, height: 24)
            .background(.quaternary, in: Circle())
            .accessibilityHidden(true)
    }
}

struct BlockerMark: View {
    var body: some View {
        Image(systemName: "link")
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(PanelStyle.accent)
            .frame(width: 32, height: 32)
            .background(PanelStyle.accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 9))
            .accessibilityHidden(true)
    }
}

struct SectionHeading: View {
    let title: String
    var count: Int?

    init(_ title: String, count: Int? = nil) {
        self.title = title
        self.count = count
    }

    var body: some View {
        HStack(spacing: 6) {
            Text(title).font(.subheadline.weight(.semibold))
            if let count {
                Text(count, format: .number)
                    .font(.caption.weight(.medium))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(.quaternary, in: Capsule())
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
