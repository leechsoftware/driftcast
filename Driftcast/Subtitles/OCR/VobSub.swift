//
// VobSub.swift
// macSubtitleOCR
//
// Created by Ethan Dye on 10/4/24.
// Copyright © 2024-2026 Ethan Dye. All rights reserved.
//

import Foundation
import os

struct VobSub {
    // MARK: - Properties

    private var logger = Logger(subsystem: "com.ecdye.macSubtitleOCR", category: "VobSub")
    private(set) var subtitles = [Subtitle]()
    private(set) var language: String?

    // MARK: - Lifecycle

    /// `track` asks for one language of an index that holds several (`VobSubIDX.languages(in:)`).
    init(_ sub: URL, _ idx: URL, track: Int? = nil) throws {
        let data = try Data(contentsOf: sub)
        let idx = try VobSubIDX(idx, track: track)
        language = idx.language
        try data.withUnsafeBytes { (buffer: UnsafeRawBufferPointer) in
            try extractSubtitleImages(buffer: buffer, idx: idx)
        }
    }

    init(_ buffer: UnsafeRawBufferPointer, _ idxData: String) throws {
        let idx = try VobSubIDX(idxData)
        try extractSubtitleImages(buffer: buffer, idx: idx)
    }

    // MARK: - Methods

    private mutating func extractSubtitleImages(buffer: UnsafeRawBufferPointer, idx: VobSubIDX) throws {
        if buffer.count == 0 {
            logger.debug("Found empty VobSub buffer, skipping track")
            return
        }
        // Every line of an index can point at the same picture, each read afresh and its run-length
        // data kept: past the limits the reading stops with what it has (2026-12-04).
        var keptBytes = 0
        for index in idx.offsets.indices {
            if Task.isCancelled {
                throw CancellationError()
            }
            let offset = idx.offsets[index]
            let timestamp = idx.timestamps[index]
            logger.debug("Parsing subtitle \(index + 1), offset: \(offset), timestamp: \(timestamp)")

            let nextOffset: UInt64 = if index + 1 < idx.offsets.count {
                idx.offsets[index + 1]
            } else {
                UInt64(buffer.count)
            }
            // One picture that can't be read costs that picture, not the film.
            do {
                let subtitle = try VobSubParser(
                    index: subtitles.count + 1,
                    buffer: buffer,
                    timestamp: timestamp,
                    offset: offset,
                    nextOffset: nextOffset,
                    idxPalette: idx.palette).subtitle
                let size = subtitle.encodedImage?.byteCount ?? 0
                guard subtitles.count < PictureLimits.trackPictures,
                      keptBytes + size <= PictureLimits.trackBytes else {
                    logger.warning("Stopping at VobSub picture \(index + 1): more pictures than any real track holds")
                    break
                }
                keptBytes += size
                subtitles.append(subtitle)
            } catch let error as macSubtitleOCRError {
                logger.warning("Skipping VobSub picture \(index + 1): \(String(describing: error))")
            }
        }
        // A palette missing from the index spoils every picture; say so rather than "nothing recognized".
        if subtitles.isEmpty, !idx.offsets.isEmpty, idx.palette.count < 48 {
            throw macSubtitleOCRError.invalidInputFile("The VobSub index has no 16 color palette.")
        }
    }
}
