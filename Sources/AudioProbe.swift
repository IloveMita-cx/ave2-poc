import Foundation
import AVFoundation
import AudioToolbox

enum AudioProbe {
    static func le16(_ v: Int) -> [UInt8] { [UInt8(v & 0xFF), UInt8((v >> 8) & 0xFF)] }
    static func le32(_ v: Int) -> [UInt8] { (0..<4).map { UInt8((v >> (8 * $0)) & 0xFF) } }

    // valid MS ADPCM extra (32 bytes): wSamplesPerBlock, wNumCoef, 7 coef pairs
    static func validExtra() -> [UInt8] {
        var e: [UInt8] = []
        e += le16(500)      // wSamplesPerBlock (nBlockAlign=256)
        e += le16(7)        // wNumCoef
        let coefs: [Int16] = [256, 0, 512, -256, 0, 0, 192, 64, 240, 0, 460, -208, 392, -232]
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
        d += le16(0x0002)          // MS ADPCM
        d += le16(1)               // channels
        d += le32(8000)            // samples/sec
        d += le32(avgBytesPerSec)  // avg bytes/sec
        d += le16(blockAlign)      // block align
        d += le16(4)               // bits per sample
        d += le16(extra.count)     // cbSize
        d += extra
        four("fact"); d += le32(4); d += le32(500)
        four("data"); d += le32(dataBytes)
        d += [UInt8](repeating: 0, count: dataBytes)
        return Data(d)
    }

    static func run(log: @escaping (String) -> Void) {
        log("=== AudioProbe v21 (valid MS ADPCM) ===")
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let full = validExtra()
        let sizes = [0, 2, 4, 10, 16, 24, 27, 28, 29, 30, 31, 32]
        for n in sizes {
            let extra = Array(full.prefix(n))
            let data = makeWav(extra: extra)
            let url = dir.appendingPathComponent("b_\(n).wav")
            try? data.write(to: url)

            var afRef: ExtAudioFileRef?
            let st = ExtAudioFileOpenURL(url as CFURL, &afRef)
            log("n=\(n) OpenURL st=\(st)")
            if st == 0, let af = afRef {
                var asbd = AudioStreamBasicDescription(
                    mSampleRate: 8000, mFormatID: kAudioFormatLinearPCM,
                    mFormatFlags: kAudioFormatFlagIsSignedInteger | kAudioFormatFlagIsPacked,
                    mBytesPerPacket: 2, mFramesPerPacket: 1, mBytesPerFrame: 2,
                    mChannelsPerFrame: 1, mBitsPerChannel: 16, mReserved: 0)
                let st2 = ExtAudioFileSetProperty(af, kExtAudioFileProperty_ClientDataFormat,
                                                  UInt32(MemoryLayout<AudioStreamBasicDescription>.size), &asbd)
                log("n=\(n) setClientFormat st=\(st2)")
                if st2 == 0 {
                    let frames: UInt32 = 128
                    var abl = AudioBufferList.allocate(maximumBuffers: 1)
                    let p = UnsafeMutableRawPointer.allocate(byteCount: Int(frames) * 2, alignment: 1)
                    abl[0] = AudioBuffer(mNumberChannels: 1, mDataByteSize: frames * 2, mData: p)
                    var num: UInt32 = frames
                    let st3 = ExtAudioFileRead(af, &num, abl.unsafeMutablePointer)
                    log("n=\(n) Read st=\(st3) frames=\(num)")
                    p.deallocate()
                    free(abl.unsafeMutablePointer)
                }
                ExtAudioFileDispose(af)
            }
            do {
                let f = try AVAudioFile(forReading: url)
                log("n=\(n) AVAudioFile ok ch=\(f.fileFormat.channelCount) sr=\(f.fileFormat.sampleRate)")
            } catch {
                log("n=\(n) AVAudioFile err")
            }
        }
        log("=== AudioProbe v21 done ===")
    }
}
