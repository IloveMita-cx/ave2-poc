import Foundation
import AVFoundation
import AudioToolbox

enum AudioProbe {
    static func le16(_ v: Int) -> [UInt8] { [UInt8(v & 0xFF), UInt8((v >> 8) & 0xFF)] }
    static func le32(_ v: Int) -> [UInt8] { (0..<4).map { UInt8((v >> (8 * $0)) & 0xFF) } }

    static func validExtra() -> [UInt8] {
        var e: [UInt8] = []
        e += le16(500)
        e += le16(7)
        let coefs: [Int16] = [256, 0, 256, -256, 0, 0, 192, 64, 240, 0, 460, -208, 392, -232]
        for c in coefs { e += le16(Int(c)) }
        return e
    }

    static func makeWav(extra: [UInt8], blockAlign: Int = 256, dataBytes: Int = 512, avgBytesPerSec: Int = 4096) -> Data {
        var d: [UInt8] = []
        func four(_ s: String) { d += Array(s.utf8) }
        let fmtSize = 18 + extra.count
        let total = 4 + (8 + fmtSize) + (8 + 4) + (8 + dataBytes)
        four("RIFF"); d += le32(total); four("WAVE")
        four("fmt "); d += le32(fmtSize)
        d += le16(0x0002); d += le16(1); d += le32(8000)
        d += le32(avgBytesPerSec); d += le16(blockAlign); d += le16(4)
        d += le16(extra.count); d += extra
        four("fact"); d += le32(4); d += le32(500)
        four("data"); d += le32(dataBytes); d += [UInt8](repeating: 0, count: dataBytes)
        return Data(d)
    }

    static func fourcc(_ v: UInt32) -> String {
        let b = [UInt8((v >> 24) & 0xFF), UInt8((v >> 16) & 0xFF), UInt8((v >> 8) & 0xFF), UInt8(v & 0xFF)]
        return String(bytes: b, encoding: .isoLatin1) ?? "?"
    }

    static func dump(_ a: AudioStreamBasicDescription) -> String {
        "rate=\(a.mSampleRate) fmt=\(fourcc(a.mFormatID)) flags=\(a.mFormatFlags) Bpp=\(a.mBytesPerPacket) Fpp=\(a.mFramesPerPacket) Bpf=\(a.mBytesPerFrame) ch=\(a.mChannelsPerFrame) bits=\(a.mBitsPerChannel)"
    }

    static func run(log: @escaping (String) -> Void) {
        log("=== AudioProbe v22 (ASBD dump) ===")
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let full = validExtra()
        let sizes = Array(0...40)
        for n in sizes {
            let data = makeWav(extra: Array(full.prefix(n)))
            let url = dir.appendingPathComponent("c_\(n).wav")
            try? data.write(to: url)

            var afRef: ExtAudioFileRef?
            let st = ExtAudioFileOpenURL(url as CFURL, &afRef)
            var line = "n=\(n) open=\(st)"
            if st == 0, let af = afRef {
                var ff = AudioStreamBasicDescription()
                var sz = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
                _ = ExtAudioFileGetProperty(af, kExtAudioFileProperty_FileDataFormat, &sz, &ff)
                line += " file: " + dump(ff)
                var asbd = AudioStreamBasicDescription(
                    mSampleRate: 8000, mFormatID: kAudioFormatLinearPCM,
                    mFormatFlags: kAudioFormatFlagIsSignedInteger | kAudioFormatFlagIsPacked,
                    mBytesPerPacket: 2, mFramesPerPacket: 1, mBytesPerFrame: 2,
                    mChannelsPerFrame: 1, mBitsPerChannel: 16, mReserved: 0)
                let st2 = ExtAudioFileSetProperty(af, kExtAudioFileProperty_ClientDataFormat,
                                                  UInt32(MemoryLayout<AudioStreamBasicDescription>.size), &asbd)
                if st2 == 0 {
                    let frames: UInt32 = 128
                    var abl = AudioBufferList.allocate(maximumBuffers: 1)
                    let p = UnsafeMutableRawPointer.allocate(byteCount: Int(frames) * 2, alignment: 1)
                    abl[0] = AudioBuffer(mNumberChannels: 1, mDataByteSize: frames * 2, mData: p)
                    var num: UInt32 = frames
                    let st3 = ExtAudioFileRead(af, &num, abl.unsafeMutablePointer)
                    line += " read=\(st3)/\(num)"
                    p.deallocate()
                    free(abl.unsafeMutablePointer)
                } else {
                    line += " setClient=\(st2)"
                }
                ExtAudioFileDispose(af)
            }
            log(line)
        }
        log("=== AudioProbe v22 done ===")
    }
}
