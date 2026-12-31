import SwiftUI

enum Theme {
    static let corner: CGFloat = 14
    static let margin: CGFloat = 20

    /// Window and card surfaces follow the system appearance.
    static let window = Color(nsColor: .windowBackgroundColor)
    static let card = Color(nsColor: .controlBackgroundColor)
    static let hairline = Color(nsColor: .separatorColor)

    static let good = Color(nsColor: .systemGreen)
    static let caution = Color(nsColor: .systemOrange)

    /// Cardboard, from the sunlit lid to the shaded inside.
    enum Kraft {
        static let light = Color(red: 0.91, green: 0.74, blue: 0.53)
        static let face = Color(red: 0.84, green: 0.64, blue: 0.42)
        static let shade = Color(red: 0.71, green: 0.51, blue: 0.31)
        static let inside = Color(red: 0.50, green: 0.34, blue: 0.20)
        static let tape = Color(red: 0.97, green: 0.90, blue: 0.78)
    }
}

/// Rounded surface that groups related controls.
struct Card<Content: View>: View {
    var padding: CGFloat = 14
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) { content }
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.card, in: .rect(cornerRadius: Theme.corner, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: Theme.corner, style: .continuous)
                    .strokeBorder(Theme.hairline.opacity(0.6), lineWidth: 1)
            }
    }
}

/// The one button that moves things forward.
struct MainButton: View {
    let title: LocalizedStringKey
    var systemImage: String?
    /// Whether Return presses the button.
    var isDefault = true
    let action: () -> Void

    init(
        _ title: LocalizedStringKey, systemImage: String? = nil, isDefault: Bool = true, action: @escaping () -> Void
    ) {
        self.title = title
        self.systemImage = systemImage
        self.isDefault = isDefault
        self.action = action
    }

    var body: some View {
        if #available(macOS 26, *) {
            button.buttonStyle(.glassProminent)
        } else {
            button.buttonStyle(.borderedProminent)
        }
    }

    private var button: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let systemImage { Image(systemName: systemImage) }
                Text(title)
            }
            .fontWeight(.semibold)
            .padding(.horizontal, 10)
        }
        .controlSize(.large)
        .keyboardShortcut(isDefault ? .defaultAction : nil)
    }
}

/// A line with a colored symbol, for checks and warnings.
struct StatusLine: View {
    enum Tone { case good, caution, neutral }

    let tone: Tone
    let text: LocalizedStringKey

    init(_ text: LocalizedStringKey, tone: Tone) {
        self.text = text
        self.tone = tone
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 7) {
            Image(systemName: symbol)
                .foregroundStyle(color)
                .accessibilityHidden(true)
            Text(text)
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(.callout)
    }

    private var symbol: String {
        switch tone {
        case .good: "checkmark.circle.fill"
        case .caution: "exclamationmark.triangle.fill"
        case .neutral: "info.circle.fill"
        }
    }

    private var color: Color {
        switch tone {
        case .good: Theme.good
        case .caution: Theme.caution
        case .neutral: .secondary
        }
    }
}

/// A big choice with a short explanation, used instead of a bare radio button.
struct ChoiceTile: View {
    let title: LocalizedStringKey
    let detail: LocalizedStringKey
    let isSelected: Bool
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 13, weight: .semibold))
                Text(detail)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(2, reservesSpace: true)
                    .multilineTextAlignment(.leading)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(fill, in: .rect(cornerRadius: 10, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(isSelected ? Color.accentColor : Theme.hairline, lineWidth: isSelected ? 2 : 1)
            }
            .contentShape(.rect(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var fill: Color {
        if isSelected { return Color.accentColor.opacity(0.12) }
        return isHovered ? Color.primary.opacity(0.05) : .clear
    }
}

extension Int64 {
    var fileSize: String { formatted(.byteCount(style: .file)) }
}
