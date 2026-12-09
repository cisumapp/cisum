//
//  FragmentedMP4.swift
//  PlaybackCore
//
//  The one edit the cache makes to the bytes it stores.
//

import Foundation

/// YouTube's fragmented AAC (itag 140) states the track's whole length in its `moov` *and* in the
/// fragments, and AVFoundation adds the two: the "duration measured at twice the real one" that
/// `PlaybackEngine` works around with `forwardPlaybackEndTime`. Zeroing the `moov`'s three
/// declarations (`mvhd`, `tkhd`, `mdhd`) leaves only the fragments' own timing.
enum FragmentedMP4 {
    /// Zeroes the durations in a fragmented file's `moov`, in place, if `data` holds the whole
    /// `moov`. Returns how many were zeroed: 0 for anything that is not a fragmented MP4 header.
    @discardableResult
    static func zeroDeclaredDurations(_ data: inout Data) -> Int {
        guard let moov = boxes(in: data, 0 ..< data.count).first(where: { $0.type == "moov" }),
              boxes(in: data, moov.content).contains(where: { $0.type == "mvex" })
        else { return 0 }
        var zeroed = 0
        for box in boxes(in: data, moov.content) {
            if box.type == "mvhd" { zeroed += zeroDuration(&data, box, v0: 16, v1: 24) }
            guard box.type == "trak" else { continue }
            for child in boxes(in: data, box.content) {
                if child.type == "tkhd" { zeroed += zeroDuration(&data, child, v0: 20, v1: 28) }
                if child.type == "mdia", let mdhd = boxes(in: data, child.content).first(where: { $0.type == "mdhd" }) {
                    zeroed += zeroDuration(&data, mdhd, v0: 16, v1: 24)
                }
            }
        }
        return zeroed
    }

    struct Box {
        let type: String
        /// The box's payload, after its 8-byte header.
        let content: Range<Int>
    }

    /// The boxes laid end to end in `range`. Stops at the first one that runs past the data.
    static func boxes(in data: Data, _ range: Range<Int>) -> [Box] {
        var found: [Box] = []
        var at = range.lowerBound
        while at + 8 <= range.upperBound {
            let size = Int(uint32(data, at))
            guard size >= 8, at + size <= range.upperBound else { break }
            let type = String(decoding: data[data.startIndex + at + 4 ..< data.startIndex + at + 8], as: UTF8.self)
            found.append(Box(type: type, content: at + 8 ..< at + size))
            at += size
        }
        return found
    }

    /// Zeroes a full box's duration field: `v0`/`v1` are its offset into the payload for version 0
    /// (32-bit) and version 1 (64-bit).
    private static func zeroDuration(_ data: inout Data, _ box: Box, v0: Int, v1: Int) -> Int {
        guard !box.content.isEmpty else { return 0 }
        let isV1 = data[data.startIndex + box.content.lowerBound] == 1
        let offset = box.content.lowerBound + (isV1 ? v1 : v0)
        let width = isV1 ? 8 : 4
        guard offset + width <= box.content.upperBound else { return 0 }
        data.resetBytes(in: data.startIndex + offset ..< data.startIndex + offset + width)
        return 1
    }

    static func uint32(_ data: Data, _ at: Int) -> UInt32 {
        data[data.startIndex + at ..< data.startIndex + at + 4].reduce(0) { $0 << 8 | UInt32($1) }
    }
}
