//
// VobSubIDX.swift
// macSubtitleOCR
//
// Created by Ethan Dye on 10/4/24.
// Copyright © 2024-2026 Ethan Dye. All rights reserved.
//

import Foundation

struct VobSubIDX {
    // MARK: - Properties

    private(set) var timestamps: [TimeInterval] = []
    private(set) var offsets: [UInt64] = []
    private(set) var palette: [UInt8] = []
    private(set) var language: String?

    // MARK: - Lifecycle

    /// `track` asks for one language of an index that holds several, by its place in
    /// `languages(in:)`. Without it the language `langidx:` names (or the first) is read.
    init(_ url: URL, track: Int? = nil) throws {
        do {
            // Only its ASCII lines matter. An index from an old Windows ripper can hold a comment
            // in another encoding ("# Français" in Windows-1252), which isn't UTF-8 and made the
            // whole file unreadable (until 1.1.7).
            let idxData = String(decoding: try Data(contentsOf: url), as: UTF8.self)
            try parseIdxFile(idxData: idxData, track: track)
        } catch {
            throw macSubtitleOCRError.fileReadError("Failed to parse IDX file: \(error)")
        }
    }

    init(_ idxData: String, track: Int? = nil) throws {
        do {
            try parseIdxFile(idxData: idxData, track: track)
        } catch {
            throw macSubtitleOCRError.fileReadError("Failed to parse IDX file: \(error)")
        }
    }

    // MARK: - Methods

    /// The languages an index holds, in the order players count them: one for each `index:` number
    /// among the `id:` sections that have pictures, by where it first comes. A section with no
    /// timestamps is no language of its own, and one that repeats an earlier section's number
    /// carries that one on. ffmpeg, which draws picture subtitles into the video when OCR can't read
    /// them, makes its subtitle streams of an index the same way, so a language's place here is
    /// also its stream there.
    static func languages(in idxData: String) -> [String?] {
        tracks(lines(of: idxData)).map(\.language)
    }

    /// The languages of the index file at `url`, or nil for a file that can't be read. One far larger
    /// than any index counts as that: this is asked whenever a video's subtitles are listed, and
    /// shouldn't take a whole stray file into memory to find out it isn't an index.
    static func languages(at url: URL) -> [String?]? {
        guard let file = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? file.close() }
        guard let data = try? file.read(upToCount: listingLimit + 1), data.count <= listingLimit else { return nil }
        return languages(in: String(decoding: data, as: UTF8.self))
    }

    /// The largest file `languages(at:)` reads. A long film's index with eight languages is under 1 MB.
    private static let listingLimit = 4 << 20

    /// Split on any line break, so an index written on Windows (CRLF, the usual kind) is read rather
    /// than taken as one long line with nothing in it.
    private static func lines(of idxData: String) -> [String] {
        idxData.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
    }

    /// What `languages(in:)` lists, with each language's `index:` number, which its sections are
    /// found by.
    private static func tracks(_ lines: [String]) -> [(language: String?, index: Int)] {
        var tracks: [(language: String?, index: Int)] = []
        /// The `id:` line last read, until its first timestamp shows that it holds pictures.
        var section: (language: String?, index: Int)?
        for line in lines {
            if let named = parseLanguageLine(line) {
                section = named
            } else if let current = section, line.hasPrefix("timestamp:") {
                if !tracks.contains(where: { $0.index == current.index }) {
                    tracks.append(current)
                }
                section = nil
            }
        }
        return tracks
    }

    /// Reads the palette and, for one language, each picture's time and place in the .sub.
    ///
    /// An index can hold several languages, each an `id:` section with its own timestamps. One is
    /// read: the one `track` asks for, else the one `langidx:` names (or the first). Every section
    /// used to be merged into one track read in the last section's language, and until 1.1.7 build 24 a
    /// language couldn't be asked for, so an index's other languages couldn't be read at all.
    private mutating func parseIdxFile(idxData: String, track: Int?) throws {
        let lines = Self.lines(of: idxData)

        var chosenIndex: Int?
        for line in lines where line.hasPrefix("langidx:") {
            chosenIndex = Int(line.dropFirst("langidx:".count).trimmingCharacters(in: .whitespaces))
        }
        let sections = lines.compactMap(Self.parseLanguageLine)
        var chosen = sections.first { $0.index == chosenIndex } ?? sections.first
        if let track {
            let tracks = Self.tracks(lines)
            // An index that has changed since its languages were listed may no longer have this one.
            guard tracks.indices.contains(track) else { return }
            chosen = tracks[track]
        }

        // Timestamps before any `id:` line count only when the index has no sections at all.
        var inChosenSection = chosen == nil
        for line in lines {
            if line.hasPrefix("palette:") {
                palette = parsePalette(line: line)
            } else if let section = Self.parseLanguageLine(line) {
                inChosenSection = section.index == chosen?.index
                if inChosenSection {
                    language = section.language
                }
            } else if inChosenSection, line.hasPrefix("timestamp:"),
                      let timestamp = extractTimestamp(from: line), let offset = extractOffset(from: line) {
                offsets.append(offset)
                timestamps.append(timestamp)
            }
        }
        // The language it is listed under: the first section's, where sections share a number.
        if track != nil {
            language = chosen?.language
        }
    }

    /// "id: en, index: 0" as ("en", 0). A bare "id:" has no language and is read as index 0's.
    private static func parseLanguageLine(_ line: String) -> (language: String?, index: Int)? {
        guard line.hasPrefix("id:") else { return nil }
        let fields = line.dropFirst("id:".count).split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        let code = fields.first.flatMap { $0.isEmpty ? nil : $0 }
        let index = fields.dropFirst().first { $0.hasPrefix("index:") }
            .flatMap { Int($0.dropFirst("index:".count).trimmingCharacters(in: .whitespaces)) } ?? 0
        return (code, index)
    }

    /// Extract timestamp from a line starting with "timestamp:"
    private func extractTimestamp(from line: String) -> TimeInterval? {
        guard line.starts(with: "timestamp:") else { return nil }

        // Split line by " " to get timestamp part
        let components = line.split(separator: " ")
        guard components.count > 1 else { return nil }

        let timestampString = String(components[1].dropLast())
        return convertTimestampToTimeInterval(timestampString)
    }

    /// Extract file offset from a line starting with "filepos:"
    private func extractOffset(from line: String) -> UInt64? {
        guard let fileposRange = line.range(of: "filepos:") else { return nil }

        let offsetString = line[fileposRange.upperBound...].trimmingCharacters(in: .whitespaces)
        return UInt64(offsetString, radix: 16) // Convert hex string to UInt64
    }

    /// Convert "hh:mm:ss:ms" timestamp string to TimeInterval (seconds)
    ///
    /// Each part is whole digits. Read as Double, "inf", "nan" and "1e300" were times too, and one
    /// crashed the app when the cue's time was written out (2026-12-04). A time past about 115 days
    /// is damage as well; its picture is skipped.
    private func convertTimestampToTimeInterval(_ timestamp: String) -> TimeInterval? {
        let components = timestamp.split(separator: ":")

        guard components.count == 4,
              components.allSatisfy({ !$0.isEmpty && $0.allSatisfy { $0.isASCII && $0.isNumber } }),
              let hours = Double(components[0]),
              let minutes = Double(components[1]),
              let seconds = Double(components[2]),
              let milliseconds = Double(components[3])
        else {
            return nil
        }

        let time = (hours * 3600) + (minutes * 60) + seconds + (milliseconds / 1000)
        return time.isFinite && time <= 10_000_000 ? time : nil
    }

    /// Function to parse the palette from the line
    private func parsePalette(line: String) -> [UInt8] {
        let paletteString = line.replacingOccurrences(of: "palette: ", with: "")
        return paletteString.split(separator: ", ").compactMap { String($0).hexToBytes }.flatMap(\.self)
    }
}
