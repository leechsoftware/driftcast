import SwiftUI

/// "Text Encoding" in the subtitle menus: for a subtitle whose accented letters come out wrong.
/// It is for that one subtitle of that video; Settings > Subtitles has the one for all of them.
/// The player is handed in, since a menu-bar menu has no environment.
struct SubtitleEncodingMenu: View {
    @ObservedObject var player: PlaybackController
    let item: MediaItem?
    let choice: SubtitleChoice?
    @AppStorage(Prefs.subtitleEncoding) private var usual = ""

    var body: some View {
        if let item, let choice, choice.hasTextEncoding {
            Menu("Text Encoding") {
                Picker("Text Encoding", selection: Binding(
                    get: { player.subtitleEncoding(of: choice, for: item) ?? "" },
                    set: { player.setSubtitleEncoding($0.isEmpty ? nil : $0, of: choice, for: item) })) {
                    Text(SubtitleEncoding.named(usual).map { "Default: \($0.title)" } ?? "Automatic").tag("")
                    Divider()
                    ForEach(SubtitleEncoding.all) { Text($0.title).tag($0.id) }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            }
        }
    }
}
