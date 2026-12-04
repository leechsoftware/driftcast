//
// TimeIntervalExtensions.swift
// macSubtitleOCR
//
// Created by Ethan Dye on 10/24/24.
// Copyright © 2024-2026 Ethan Dye. All rights reserved.
//

import Foundation

extension TimeInterval {
    /// This timestamp written the way SubRip spells one, `HH:MM:SS,mmm`.
    ///
    /// Held between 0 and about 115 days first: `Int(self)` traps on infinity, NaN or anything past
    /// `Int`'s range, and a damaged index or stream can hand over any of those (2026-12-04).
    var srtTimestamp: String {
        let time = isFinite ? Swift.min(Swift.max(self, 0), 10_000_000) : 0
        let whole = Int(time)
        let hours = whole / 3600
        let minutes = (whole % 3600) / 60
        let seconds = whole % 60
        let milliseconds = Int((time - TimeInterval(whole)) * 1000)

        return String(format: "%02d:%02d:%02d,%03d", hours, minutes, seconds, milliseconds)
    }
}
