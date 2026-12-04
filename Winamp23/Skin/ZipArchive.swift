//
//  ZipArchive.swift
//  Winamp23
//
//  Minimal read-only ZIP reader. Winamp `.wsz` skins are plain ZIP archives,
//  and Foundation has no public API to read individual entries. This parses the
//  central directory and inflates each entry using Apple's `Compression`
//  framework, whose `COMPRESSION_ZLIB` codec decodes the raw DEFLATE (RFC 1951)
//  that ZIP stores.
//

import Foundation
import Compression

/// A read-only view over the entries of a ZIP archive held in memory.
struct ZipArchive {

    enum ZipError: Error {
        case notAZip
        case corrupt(String)
        case decompressionFailed(String)
    }

    /// Decompressed entry contents keyed by their archive path, with a
    /// case-insensitive lookup (skin filenames vary wildly in case).
    let entries: [String: Data]

    init(data: Data) throws {
        self.entries = try ZipArchive.parse(data)
    }

    /// Case-insensitive lookup by entry name. Matches on the trailing path
    /// component as well, since skins sometimes nest files in a folder.
    func data(named name: String) -> Data? {
        let lower = name.lowercased()
        if let exact = entries.first(where: { $0.key.lowercased() == lower }) {
            return exact.value
        }
        return entries.first(where: { entry in
            (entry.key as NSString).lastPathComponent.lowercased() == lower
        })?.value
    }

    // MARK: - Parsing

    private static let eocdSignature: UInt32 = 0x0605_4b50
    private static let centralDirSignature: UInt32 = 0x0201_4b50
    private static let localHeaderSignature: UInt32 = 0x0403_4b50

    private static func parse(_ data: Data) throws -> [String: Data] {
        let bytes = [UInt8](data)
        let count = bytes.count
        guard count >= 22 else { throw ZipError.notAZip }

        // Locate the End Of Central Directory record by scanning backwards.
        // The record is 22 bytes plus an optional trailing comment (<= 65535).
        var eocd = -1
        let minPos = max(0, count - 22 - 0xFFFF)
        var i = count - 22
        while i >= minPos {
            if readU32(bytes, i) == eocdSignature {
                eocd = i
                break
            }
            i -= 1
        }
        guard eocd >= 0 else { throw ZipError.notAZip }

        let entryCount = Int(readU16(bytes, eocd + 10))
        let cdOffset = Int(readU32(bytes, eocd + 16))
        guard cdOffset <= count else { throw ZipError.corrupt("central directory offset out of range") }

        var result: [String: Data] = [:]
        var p = cdOffset
        for _ in 0..<entryCount {
            guard p + 46 <= count, readU32(bytes, p) == centralDirSignature else {
                throw ZipError.corrupt("bad central directory header")
            }
            let method = readU16(bytes, p + 10)
            let compressedSize = Int(readU32(bytes, p + 20))
            let uncompressedSize = Int(readU32(bytes, p + 24))
            let nameLen = Int(readU16(bytes, p + 28))
            let extraLen = Int(readU16(bytes, p + 30))
            let commentLen = Int(readU16(bytes, p + 32))
            let localOffset = Int(readU32(bytes, p + 42))

            let nameData = Data(bytes[(p + 46)..<(p + 46 + nameLen)])
            let name = String(decoding: nameData, as: UTF8.self)

            // Skip directory entries.
            if !name.hasSuffix("/") {
                let contents = try extract(bytes, localOffset: localOffset,
                                           method: method,
                                           compressedSize: compressedSize,
                                           uncompressedSize: uncompressedSize)
                result[name] = contents
            }

            p += 46 + nameLen + extraLen + commentLen
        }
        return result
    }

    /// Reads the local file header (whose extra-field length may differ from the
    /// central directory's) to find the data offset, then decompresses.
    private static func extract(_ bytes: [UInt8], localOffset: Int, method: UInt16,
                                compressedSize: Int, uncompressedSize: Int) throws -> Data {
        guard localOffset + 30 <= bytes.count,
              readU32(bytes, localOffset) == localHeaderSignature else {
            throw ZipError.corrupt("bad local file header")
        }
        let nameLen = Int(readU16(bytes, localOffset + 26))
        let extraLen = Int(readU16(bytes, localOffset + 28))
        let dataStart = localOffset + 30 + nameLen + extraLen
        guard dataStart + compressedSize <= bytes.count else {
            throw ZipError.corrupt("entry data out of range")
        }
        let compressed = Data(bytes[dataStart..<(dataStart + compressedSize)])

        switch method {
        case 0: // Stored
            return compressed
        case 8: // DEFLATE
            return try inflate(compressed, expectedSize: uncompressedSize)
        default:
            throw ZipError.decompressionFailed("unsupported compression method \(method)")
        }
    }

    private static func inflate(_ data: Data, expectedSize: Int) throws -> Data {
        // Allocate for the known uncompressed size (with a floor for empty files).
        let capacity = max(expectedSize, 1)
        let dst = UnsafeMutablePointer<UInt8>.allocate(capacity: capacity)
        defer { dst.deallocate() }

        let written = data.withUnsafeBytes { raw -> Int in
            guard let src = raw.bindMemory(to: UInt8.self).baseAddress else { return 0 }
            return compression_decode_buffer(dst, capacity, src, data.count, nil, COMPRESSION_ZLIB)
        }
        guard written == expectedSize || (expectedSize == 0 && written == 0) else {
            throw ZipError.decompressionFailed("inflate produced \(written) of \(expectedSize) bytes")
        }
        return Data(bytes: dst, count: written)
    }

    // MARK: - Little-endian readers

    private static func readU16(_ b: [UInt8], _ i: Int) -> UInt16 {
        UInt16(b[i]) | (UInt16(b[i + 1]) << 8)
    }

    private static func readU32(_ b: [UInt8], _ i: Int) -> UInt32 {
        UInt32(b[i]) | (UInt32(b[i + 1]) << 8) | (UInt32(b[i + 2]) << 16) | (UInt32(b[i + 3]) << 24)
    }
}
