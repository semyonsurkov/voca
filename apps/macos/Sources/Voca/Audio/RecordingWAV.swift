import Foundation

extension RecordingResult {
    static func wavData(from samples: [Float], sampleRate: Int = AudioFormat.sampleRate) -> Data {
        var pcm = [Int16]()
        pcm.reserveCapacity(samples.count)
        for s in samples { pcm.append(Int16(max(-1, min(1, s)) * 32767)) }
        let dataSize = pcm.count * 2

        var header = Data()
        header.reserveCapacity(44)
        func put32(_ v: UInt32) {
            var x = v.littleEndian
            withUnsafeBytes(of: &x) { header.append(contentsOf: $0) }
        }
        func put16(_ v: UInt16) {
            var x = v.littleEndian
            withUnsafeBytes(of: &x) { header.append(contentsOf: $0) }
        }
        header.append(Data("RIFF".utf8))
        put32(UInt32(36 + dataSize))
        header.append(Data("WAVE".utf8))
        header.append(Data("fmt ".utf8))
        put32(16)
        put16(1)
        put16(1)
        put32(UInt32(sampleRate))
        put32(UInt32(sampleRate * 2))
        put16(2)
        put16(16)
        header.append(Data("data".utf8))
        put32(UInt32(dataSize))

        var out = header
        pcm.withUnsafeBytes { out.append(contentsOf: $0) }
        return out
    }

}
