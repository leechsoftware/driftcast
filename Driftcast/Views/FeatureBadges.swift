import AppKit
import SwiftUI

/// The marks under a video's title in the details panel: the age rating, then what the file
/// holds, "4K", "Dolby Vision", "Dolby Atmos", "5.1", "AD" and a captions bubble
/// (`FeatureBadge`), drawn like Netflix's (the user's request and screenshot, 2026-12-12).
/// They go on to a second line when the panel is too narrow for them.
struct FeatureBadgeRow: View {
    let badges: [FeatureBadge]

    var body: some View {
        FlowLayout(spacing: 9, lineSpacing: 6) {
            ForEach(badges, id: \.self) { FeatureBadgeView(badge: $0) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("What the video has")
    }
}

private struct FeatureBadgeView: View {
    let badge: FeatureBadge

    /// macOS 26's own head among sound waves, which is Netflix's "Spatial Audio" mark; before
    /// it, a head with waves either side.
    private static let spatialSymbol = NSImage(systemSymbolName: "person.spatialaudio.fill", accessibilityDescription: nil) != nil
        ? "person.spatialaudio.fill" : "person.wave.2.fill"

    var body: some View {
        look
            .foregroundStyle(Color.primary.opacity(0.8))
            .help(badge.help)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(badge.help)
    }

    @ViewBuilder private var look: some View {
        switch badge.look {
        case .boxed:
            boxText
                .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(Color.primary.opacity(0.55), lineWidth: 1.2))
        case .filled:
            boxText
                .background(RoundedRectangle(cornerRadius: 3).fill(Color.secondary.opacity(0.28)))
        case .stacked(let top, let bottom, let icon):
            HStack(spacing: 3) {
                if icon == .spatial {
                    Image(systemName: Self.spatialSymbol).font(.system(size: 17, weight: .regular))
                }
                VStack(alignment: .leading, spacing: -2) {
                    Text(top).font(.system(size: 12, weight: .bold))
                    Text(bottom).font(.system(size: 9.5, weight: .regular))
                }
                .fixedSize()
            }
        case .audioDescription:
            HStack(spacing: 0) {
                Text("AD").font(.system(size: 14, weight: .heavy)).italic()
                Image(systemName: "wave.3.right").font(.system(size: 10, weight: .bold))
            }
            .fixedSize()
        case .symbol(let name):
            Image(systemName: name).font(.system(size: 16, weight: .regular))
                .overlay(alignment: .bottomTrailing) {
                    if badge.checked {
                        // Installed by themselves: a green checkmark at the lower right, on a
                        // ring of the panel's own color so it stands clear of the bubble.
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 9, weight: .bold))
                            .symbolRenderingMode(.palette)
                            .foregroundStyle(.white, .green)
                            .background(Circle().fill(.background).padding(-1.5))
                            .offset(x: 4, y: 3)
                    }
                }
        }
    }

    private var boxText: some View {
        Text(badge.text)
            .font(.system(size: 11, weight: .bold))
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 4)
            .padding(.vertical, 1.5)
    }
}

/// A full-width, rounded Play button, like a streaming service's (the user's request,
/// 2026-12-12). The user left its color to me: white with black words in Dark Mode, as on
/// their Netflix screenshot, and black with white words in Light Mode, where white would
/// vanish into the panel.
struct PlayPillButton: View {
    let title: String
    let systemImage: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: systemImage).font(.system(size: 16, weight: .bold))
                Text(title).font(.system(size: 16, weight: .semibold))
            }
            .frame(maxWidth: .infinity)
            .frame(height: 36)
            .contentShape(Capsule())
        }
        .buttonStyle(PillStyle())
    }

    private struct PillStyle: ButtonStyle {
        @Environment(\.colorScheme) private var scheme
        @Environment(\.isEnabled) private var isEnabled

        func makeBody(configuration: Configuration) -> some View {
            let dark = scheme == .dark
            configuration.label
                .foregroundColor(dark ? .black : .white)
                .background(Capsule().fill(dark ? Color.white : Color.black))
                .opacity(!isEnabled ? 0.35 : configuration.isPressed ? 0.75 : 1)
        }
    }
}

/// Lays its views out left to right, going on to a new line when the next one doesn't fit.
struct FlowLayout: Layout {
    var spacing: CGFloat = 6
    var lineSpacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        let placed = place(subviews, width: width)
        let used = placed.map { $0.frame.maxX }.max() ?? 0
        return CGSize(width: proposal.width ?? used, height: placed.map { $0.frame.maxY }.max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for item in place(subviews, width: bounds.width) {
            subviews[item.index].place(at: CGPoint(x: bounds.minX + item.frame.minX, y: bounds.minY + item.frame.minY),
                                       proposal: ProposedViewSize(item.frame.size))
        }
    }

    /// Where each view goes, each line's views centered on one another.
    private func place(_ subviews: Subviews, width: CGFloat) -> [(index: Int, frame: CGRect)] {
        var lines: [[(index: Int, size: CGSize)]] = [[]]
        var x: CGFloat = 0
        for (index, view) in subviews.enumerated() {
            let size = view.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width {
                lines.append([])
                x = 0
            }
            lines[lines.count - 1].append((index, size))
            x += size.width + spacing
        }
        var result: [(index: Int, frame: CGRect)] = []
        var y: CGFloat = 0
        for line in lines where !line.isEmpty {
            let height = line.map(\.size.height).max() ?? 0
            var x: CGFloat = 0
            for item in line {
                result.append((item.index, CGRect(x: x, y: y + (height - item.size.height) / 2,
                                                  width: item.size.width, height: item.size.height)))
                x += item.size.width + spacing
            }
            y += height + lineSpacing
        }
        return result
    }
}
