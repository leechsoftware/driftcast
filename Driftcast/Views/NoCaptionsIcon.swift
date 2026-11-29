import SwiftUI

/// The captions symbol behind a red circle and slash: the video has no closed captions in
/// the language chosen in Settings > Subtitles. Drawn here because SF Symbols has no
/// slashed captions glyph. Now only in small sizes ("None in English." in the details
/// panel), where the "CC" of `NoCCIcon` would be too small to read.
struct NoCaptionsIcon: View {
    var size: CGFloat = 20

    var body: some View {
        ZStack {
            Image(systemName: "captions.bubble")
                .font(.system(size: size * 0.55, weight: .medium))
                .foregroundStyle(.secondary)
            Circle()
                .strokeBorder(Color.red, lineWidth: max(1.5, size * 0.09))
            Capsule()
                .fill(Color.red)
                .frame(width: max(1.5, size * 0.09), height: size * 0.82)
                .rotationEffect(.degrees(45))
        }
        .frame(width: size, height: size)
        .accessibilityLabel("No captions in your language")
    }
}

/// The closed-captions mark: "CC" cut out of a rounded box, as on TV listings and remotes.
/// `height` is the box's; it is one and a half times as wide.
struct CCMark: View {
    var height: CGFloat = 12
    var color: Color = .secondary

    var body: some View {
        RoundedRectangle(cornerRadius: height * 0.24, style: .continuous)
            .fill(color)
            .frame(width: height * 1.5, height: height)
            .overlay(
                Text(verbatim: "CC")
                    .font(.system(size: height * 0.7, weight: .heavy, design: .rounded))
                    .tracking(-height * 0.02)
                    .blendMode(.destinationOut)   // the letters are holes in the box
            )
            .compositingGroup()
    }
}

/// "CC" behind a red circle and slash: the video has no closed captions in the language chosen
/// in Settings > Subtitles. The video window's captions bar shows it in place of the words
/// "No closed captions" (the user's request, 2026-11-28).
struct NoCCIcon: View {
    var size: CGFloat = 26

    var body: some View {
        ZStack {
            CCMark(height: size * 0.5, color: Color.primary.opacity(0.8))
            Circle()
                .strokeBorder(Color.red, lineWidth: max(1.5, size * 0.085))
            Capsule()
                .fill(Color.red)
                .frame(width: max(1.5, size * 0.085), height: size * 0.86)
                .rotationEffect(.degrees(-45))
        }
        .frame(width: size, height: size)
        // One element, or VoiceOver read its letters, "CC", and nothing more.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("No captions in your language")
    }
}

/// The captions symbol in the accent color, or when `missing` the crossed-out "CC", a little
/// larger so its letters can be read (the details panel's, like the player's, since the
/// user's choice on 2026-11-28; it was the captions bubble crossed out).
struct CaptionsIcon: View {
    var missing: Bool
    var filled = true
    var size: CGFloat = 20

    var body: some View {
        if missing {
            NoCCIcon(size: size * 1.2)
        } else {
            Image(systemName: filled ? "captions.bubble.fill" : "captions.bubble")
                .font(.system(size: size * 0.7))
                .foregroundStyle(Color.accentColor)
                .frame(width: size, height: size)
        }
    }
}
