import Foundation
import AVFoundation
import AudioToolbox

enum AudioProbe {
    static func makeWav(extra: [UInt8]) -> Data {
        var d = Data()
        func le16(_ v: Int) { d.append(UInt8(v & 0xFF)); d.append(UInt8((v >> 8) & 0xFF)) }
        func le32(_ v: Int) { for i in 0..<4 { d.append(UInt8((v >> (8 * i)) & 0xFF)) } }
        let fmtSize = 18 + extra.count
        d.append("RIFF".data(using: .ascii)!)
        le32(4 + 8 + fmtSize + 8 + 64)
        d.append("WAVE".data(using: .ascii)!)
        d.append("fmt ".data(using: .ascii)!)
        le32(fmtSize)
        le16(0x0002)              // WAVE_FORMAT_MS_ADPCM
        le16(1)                   // channels
        le32(8000)                // rate
        le32(4000)                // avg bytes/sec
        le16(256)                 // block align
        le16(4)                   // bits per sample
        le16(extra.count)         // cbSize
        d.append(contentsOf: extra)
        d.append("data".data(using: .ascii)!)
        le32(64)
        d.append(contentsOf: [UInt8](repeating: 0, count: 64))
        return d
    }

    static func run(log: @escaping (String) -> Void) {
        log("=== AudioProbe (MS ADPCM cookie) ===")
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let sizes = [0, 2, 4, 10, 16, 24, 27, 28, 29, 30, 32]
        for n in sizes {
            let extra = [UInt8](repeating: 0, count: n)
            let data = makeWav(extra: extra)
            let url = dir.appendingPathComponent("a_\(n).wav")
            try? data.write(to: url)

            var afRef: ExtAudioFileRef?
            let st = ExtAudioFileOpenURL(url as CFURL, &afRef)
            log("n=\(n) ExtAudioFileOpenURL st=\(st)")
            if st == 0, let af = afRef {
                var asbd = AudioStreamBasicDescription(
                    mSampleRate: 8000, mFormatID: kAudioFormatLinearPCM,
                    mFormatFlags: kAudioFormatFlagIsSignedInteger | kAudioFormatFlagIsPacked,
                    mBytesPerPacket: 2, mFramesPerPacket: 1, mBytesPerFrame: 2,
                    mChannelsPerFrame: 1, mBitsPerChannel: 16, mReserved: 0)
                let st2 = ExtAudioFileSetProperty(af, kExtAudioFileProperty_ClientDataFormat,
                                                  UInt32(MemoryLayout<AudioStreamBasicDescription>.size), &asbd)
                log("n=\(n) setClientFormat st=\(st2)")
                ExtAudioFileDispose(af)
            }

            do {
                let f = try AVAudioFile(forReading: url)
                log("n=\(n) AVAudioFile ok mFormatID=\(f.fileFormat.streamDescription.pointee.mFormatID) ch=\(f.fileFormat.channelCount)")
            } catch {
                log("n=\(n) AVAudioFile err=\(error.localizedDescription)")
            }
        }
        log("=== AudioProbe done ===")
    }
}
