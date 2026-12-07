import Foundation
import Compression

/// Lightweight pure-Swift reader & writer for `.nvr` (ZIP) game archives using Apple Compression framework.
final class NvrArchive {
    struct Entry {
        let name: String
        let compressionMethod: UInt16
        let compressedSize: Int
        let uncompressedSize: Int
        let localHeaderOffset: Int
    }

    private let data: Data
    private(set) var entriesByPath: [String: Entry] = [:]

    init?(url: URL) {
        guard let d = try? Data(contentsOf: url, options: [.mappedIfSafe]) else { return nil }
        self.data = d
        guard parseCentralDirectory() else { return nil }
    }

    func readData(path: String) -> Data? {
        let clean = path.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "\\", with: "/")
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard let e = entriesByPath[clean] ?? entriesByPath.first(where: { $0.key.caseInsensitiveCompare(clean) == .orderedSame })?.value else {
            return nil
        }
        let off = e.localHeaderOffset
        guard off + 30 <= data.count else { return nil }
        let sig = readUInt32(at: off)
        guard sig == 0x04034b50 else { return nil }
        let nameLen = Int(readUInt16(at: off + 26))
        let extraLen = Int(readUInt16(at: off + 28))
        let payloadStart = off + 30 + nameLen + extraLen
        let payloadEnd = payloadStart + e.compressedSize
        guard payloadStart >= 0, payloadEnd <= data.count else { return nil }

        let compressedSlice = data.subdata(in: payloadStart..<payloadEnd)
        if e.compressionMethod == 0 {
            return compressedSlice
        } else if e.compressionMethod == 8 {
            return inflateRawDeflate(compressedSlice, expectedSize: e.uncompressedSize)
        }
        return nil
    }

    func readText(path: String) -> String? {
        guard let d = readData(path: path) else { return nil }
        return String(data: d, encoding: .utf8)
    }

    private func inflateRawDeflate(_ src: Data, expectedSize: Int) -> Data? {
        let outCap = max(expectedSize, src.count * 4, 4096)
        var out = Data(count: outCap)
        let decodedCount = src.withUnsafeBytes { srcPtr -> Int in
            guard let baseSrc = srcPtr.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return 0 }
            return out.withUnsafeMutableBytes { dstPtr in
                guard let baseDst = dstPtr.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return 0 }
                return compression_decode_buffer(baseDst, outCap, baseSrc, src.count, nil, COMPRESSION_ZLIB)
            }
        }
        guard decodedCount > 0 else { return nil }
        out.count = decodedCount
        return out
    }

    private func parseCentralDirectory() -> Bool {
        let minScan = max(0, data.count - 65560)
        var eocdOffset = -1
        if data.count >= 22 {
            for i in stride(from: data.count - 22, through: minScan, by: -1) {
                if data[i] == 0x50 && data[i+1] == 0x4b && data[i+2] == 0x05 && data[i+3] == 0x06 {
                    eocdOffset = i
                    break
                }
            }
        }
        guard eocdOffset >= 0 else { return false }
        let cdCount = Int(readUInt16(at: eocdOffset + 10))
        let cdOffset = Int(readUInt32(at: eocdOffset + 16))
        guard cdOffset >= 0, cdOffset < data.count else { return false }

        var ptr = cdOffset
        for _ in 0..<cdCount {
            guard ptr + 46 <= data.count else { break }
            let sig = readUInt32(at: ptr)
            guard sig == 0x02014b50 else { break }
            let method = readUInt16(at: ptr + 10)
            let compSz = Int(readUInt32(at: ptr + 20))
            let uncompSz = Int(readUInt32(at: ptr + 24))
            let nameLen = Int(readUInt16(at: ptr + 28))
            let extraLen = Int(readUInt16(at: ptr + 30))
            let commentLen = Int(readUInt16(at: ptr + 32))
            let localOff = Int(readUInt32(at: ptr + 42))
            let nameStart = ptr + 46
            guard nameStart + nameLen <= data.count else { break }
            let nameData = data.subdata(in: nameStart..<(nameStart + nameLen))
            if let name = String(data: nameData, encoding: .utf8)?.replacingOccurrences(of: "\\", with: "/") {
                let clean = name.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
                entriesByPath[clean] = Entry(
                    name: clean,
                    compressionMethod: method,
                    compressedSize: compSz,
                    uncompressedSize: uncompSz,
                    localHeaderOffset: localOff
                )
            }
            ptr = nameStart + nameLen + extraLen + commentLen
        }
        return !entriesByPath.isEmpty
    }

    private func readUInt16(at offset: Int) -> UInt16 {
        UInt16(data[offset]) | (UInt16(data[offset + 1]) << 8)
    }

    private func readUInt32(at offset: Int) -> UInt32 {
        UInt32(data[offset])
            | (UInt32(data[offset + 1]) << 8)
            | (UInt32(data[offset + 2]) << 16)
            | (UInt32(data[offset + 3]) << 24)
    }
}

enum NvrZipWriter {
    static func makeStoredZip(entries: [(String, Data)]) -> Data? {
        var out = Data()
        var cd = Data()
        var localOffsets: [UInt32] = []
        var crcs: [UInt32] = []

        for (name, payload) in entries {
            let nameBytes = Data(name.utf8)
            let crc = crc32(payload)
            crcs.append(crc)
            localOffsets.append(UInt32(out.count))

            out.appendLE32(0x04034b50)
            out.appendLE16(20)
            out.appendLE16(0)
            out.appendLE16(0) // stored
            out.appendLE16(0)
            out.appendLE16(0)
            out.appendLE32(crc)
            out.appendLE32(UInt32(payload.count))
            out.appendLE32(UInt32(payload.count))
            out.appendLE16(UInt16(nameBytes.count))
            out.appendLE16(0)
            out.append(nameBytes)
            out.append(payload)
        }

        let cdOffset = UInt32(out.count)
        for (idx, (name, payload)) in entries.enumerated() {
            let nameBytes = Data(name.utf8)
            cd.appendLE32(0x02014b50)
            cd.appendLE16(20)
            cd.appendLE16(20)
            cd.appendLE16(0)
            cd.appendLE16(0)
            cd.appendLE16(0)
            cd.appendLE16(0)
            cd.appendLE32(crcs[idx])
            cd.appendLE32(UInt32(payload.count))
            cd.appendLE32(UInt32(payload.count))
            cd.appendLE16(UInt16(nameBytes.count))
            cd.appendLE16(0)
            cd.appendLE16(0)
            cd.appendLE16(0)
            cd.appendLE16(0)
            cd.appendLE32(0)
            cd.appendLE32(localOffsets[idx])
            cd.append(nameBytes)
        }

        out.append(cd)
        out.appendLE32(0x06054b50)
        out.appendLE16(0)
        out.appendLE16(0)
        out.appendLE16(UInt16(entries.count))
        out.appendLE16(UInt16(entries.count))
        out.appendLE32(UInt32(cd.count))
        out.appendLE32(cdOffset)
        out.appendLE16(0)
        return out
    }

    private static func crc32(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFFFFFF
        for byte in data {
            crc ^= UInt32(byte)
            for _ in 0..<8 {
                let mask = (crc & 1) != 0 ? UInt32(0xEDB88320) : 0
                crc = (crc >> 1) ^ mask
            }
        }
        return crc ^ 0xFFFFFFFF
    }
}

private extension Data {
    mutating func appendLE16(_ v: UInt16) {
        append(UInt8(v & 0xFF))
        append(UInt8((v >> 8) & 0xFF))
    }
    mutating func appendLE32(_ v: UInt32) {
        append(UInt8(v & 0xFF))
        append(UInt8((v >> 8) & 0xFF))
        append(UInt8((v >> 16) & 0xFF))
        append(UInt8((v >> 24) & 0xFF))
    }
}
