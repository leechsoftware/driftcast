//
// Subtitle.swift
// macSubtitleOCR
//
// Created by Ethan Dye on 9/19/24.
// Copyright © 2024-2026 Ethan Dye. All rights reserved.
//

import CoreGraphics
import Foundation

/// How much of one track's pictures the readers keep in memory. Each picture is kept as the
/// run-length data its stream holds (`EncodedPicture`), and a damaged or hostile stream can show one
/// object over and over, or point every line of an index at one picture, until memory runs out.
/// Past either limit a reader stops and keeps what it has read (2026-12-04).
enum PictureLimits {
    /// Run-length bytes for a track. A DVD picture is at most 64 KB and most are a few, so a long
    /// film's come to 200 MB at the very most, and a Blu-ray film's whole track is seldom 100 MB.
    /// Until 1.1.7 build 24 the pictures were held decoded and this counted decoded bytes, 2 GB of them.
    static let trackBytes = 1 << 30
    /// Pictures for a track. A long film has a few thousand.
    static let trackPictures = 50_000
}

/// A subtitle's picture as a track keeps it: the run-length data its stream holds, with what
/// decoding it needs. Until 1.1.7 build 24 every picture of a track was decoded when the track was read and
/// held, a byte a pixel, until the last one had been recognized: over 1 GB for a long DVD film with
/// full frame pictures. A picture is now decoded when the recognizer takes it (`createImage`) and
/// let go once that one is read, so only the few being read at a time are held decoded.
struct EncodedPicture: Sendable {
    /// The bytes held for it, which `PictureLimits.trackBytes` counts.
    let byteCount: Int
    /// Decodes it to a byte a pixel, each an index into the subtitle's palette.
    let decode: @Sendable () throws -> Data
}

/// Subtitle instances are no longer shared across OCR tasks; they are only moved
/// between isolated contexts when collecting final results.
final class Subtitle: @unchecked Sendable {
    var index: Int
    var text: String?
    var startTimestamp: TimeInterval?
    var imageXOffset: Int?
    var imageYOffset: Int?
    var imageWidth: Int?
    var imageHeight: Int?
    var encodedImage: EncodedPicture?
    var imagePalette: [UInt8]?
    var imageAlpha: [UInt8]?
    var numberOfColors: Int?
    var endTimestamp: TimeInterval?
    var evenOffset: Int?
    var oddOffset: Int?

    init(index: Int, text: String? = nil, startTimestamp: TimeInterval? = nil, endTimestamp: TimeInterval? = nil,
         imageXOffset: Int? = nil, imageYOffset: Int? = nil, imageWidth: Int? = nil, imageHeight: Int? = nil,
         encodedImage: EncodedPicture? = nil, imagePalette: [UInt8]? = nil, imageAlpha: [UInt8]? = nil, numberOfColors: Int? = nil,
         evenOffset: Int? = nil, oddOffset: Int? = nil) {
        self.index = index
        self.text = text
        self.startTimestamp = startTimestamp
        self.endTimestamp = endTimestamp
        self.imageXOffset = imageXOffset
        self.imageYOffset = imageYOffset
        self.imageWidth = imageWidth
        self.imageHeight = imageHeight
        self.encodedImage = encodedImage
        self.imagePalette = imagePalette
        self.imageAlpha = imageAlpha
        self.numberOfColors = numberOfColors
        self.evenOffset = evenOffset
        self.oddOffset = oddOffset
    }

    // MARK: - Functions

    /// What the picture is drawn from. Nothing is decoded here: that waits for `createImage`.
    func makeImageSource() -> SubtitleImageSource? {
        guard
            let imageWidth,
            let encodedImage,
            let imagePalette,
            let numberOfColors,
            imageWidth > 0
        else {
            return nil
        }

        return SubtitleImageSource(width: imageWidth,
                                   height: imageHeight,
                                   encodedImage: encodedImage,
                                   imagePalette: imagePalette,
                                   numberOfColors: numberOfColors)
    }
}

struct SubtitleImageSource {
    let width: Int
    /// The height the stream gives. The picture is drawn no further than its decoded data goes.
    let height: Int?
    let encodedImage: EncodedPicture
    let imagePalette: [UInt8]
    let numberOfColors: Int

    // MARK: - Methods

    /// Converts the image data to RGBA format using the palette
    private func imageDataToRGBA(_ imageData: Data, height: Int) -> Data {
        let bytesPerPixel = 4
        let pixelCount = width * height
        var rgbaData = Data(capacity: pixelCount * bytesPerPixel)

        for index in 0 ..< pixelCount {
            let colorIndex = Int(imageData[index])
            let paletteOffset = colorIndex * bytesPerPixel
            guard
                colorIndex >= 0,
                colorIndex < numberOfColors,
                paletteOffset + 3 < imagePalette.count
            else {
                rgbaData.append(contentsOf: [255, 255, 255, 255])
                continue
            }

            rgbaData.append(contentsOf: [
                imagePalette[paletteOffset],
                imagePalette[paletteOffset + 1],
                imagePalette[paletteOffset + 2],
                imagePalette[paletteOffset + 3]
            ])
        }

        return rgbaData
    }

    /// Converts the RGBA data to a CGImage
    func createImage(_ invert: Bool) -> CGImage? {
        // Decoded here, as the recognizer takes the picture, and gone again when this returns.
        guard let imageData = try? encodedImage.decode() else {
            return nil
        }
        let availableHeight = imageData.count / width
        let height = min(self.height ?? availableHeight, availableHeight)
        guard height > 0 else {
            return nil
        }

        var rgbaData = imageDataToRGBA(imageData, height: height)
        guard rgbaData.count == width * height * 4 else {
            return nil
        }

        var minX = width
        var maxX = -1
        var minY = height
        var maxY = -1

        for y in 0 ..< height {
            for x in 0 ..< width {
                let pixelIndex = (y * width + x) * 4
                let alpha = rgbaData[pixelIndex + 3]
                if alpha > 0 {
                    minX = min(minX, x)
                    maxX = max(maxX, x)
                    minY = min(minY, y)
                    maxY = max(maxY, y)
                    // Invert rather than flatten to a single color: subtitle glyphs are anti-aliased
                    // and usually carry an outline, and forcing every visible pixel to one value fattens
                    // the strokes until counters close up and OCR misreads them.
                    if !invert {
                        rgbaData[pixelIndex] = 255 - rgbaData[pixelIndex]
                        rgbaData[pixelIndex + 1] = 255 - rgbaData[pixelIndex + 1]
                        rgbaData[pixelIndex + 2] = 255 - rgbaData[pixelIndex + 2]
                    }
                } else {
                    // Transparent pixels become opaque white so the glyphs sit on a plain background.
                    rgbaData[pixelIndex] = 255
                    rgbaData[pixelIndex + 1] = 255
                    rgbaData[pixelIndex + 2] = 255
                    rgbaData[pixelIndex + 3] = 255
                }
            }
        }

        guard minX < width, maxX >= 0, minY < height, maxY >= 0 else {
            return nil
        }

        guard let provider = CGDataProvider(data: rgbaData as CFData) else { return nil }
        // Subtitle palettes carry straight alpha, so `premultipliedLast` is not what the buffer holds.
        // It composites to the same pixels regardless: wherever alpha is partial these palettes pin the
        // color to black or white, and both readings agree at either end. Recognition does not agree,
        // though. Vision reads the two differently despite the identical pixels, and declaring the
        // straight alpha it really is reads measurably worse, so the buffer is described this way on
        // purpose.
        let bitmapInfo = CGBitmapInfo.byteOrder32Big
            .union(CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue))
        let colorSpace = CGColorSpaceCreateDeviceRGB()

        let image = CGImage(
            width: width,
            height: height,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: bitmapInfo,
            provider: provider,
            decode: nil,
            shouldInterpolate: false,
            intent: .defaultIntent)

        let croppedRect = CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1)
        return image?.cropping(to: croppedRect)
    }
}
