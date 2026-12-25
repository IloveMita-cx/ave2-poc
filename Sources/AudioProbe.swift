import Foundation
import AudioToolbox

enum AudioProbe {
    static func be32(_ v: UInt32) -> [UInt8] {
        [UInt8((v >> 24) & 0xFF), UInt8((v >> 16) & 0xFF), UInt8((v >> 8) & 0xFF), UInt8(v & 0xFF)]
    }

    static func run(log: @escaping (String) -> Void) {
        log("=== AudioProbe v23 (AudioConverter cookie atom) ===")
        let fmtID: UInt32 = 0x6D730002
        let outASBD = AudioStreamBasicDescription(
            mSampleRate: 8000, mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kAudioFormatFlagIsSignedInteger | kAudioFormatFlagIsPacked,
            mBytesPerPacket: 2, mFramesPerPacket: 1, mBytesPerFrame: 2,
            mChannelsPerFrame: 1, mBitsPerChannel: 16, mReserved: 0)
        for n in [8, 10, 12, 16, 20, 24, 28, 30, 32] {
            var cookie = be32(UInt32(n)) + [0x6D, 0x73, 0x00, 0x02]
            while cookie.count < n { cookie.append(0) }
            let inASBD = AudioStreamBasicDescription(
                mSampleRate: 8000, mFormatID: fmtID, mFormatFlags: 0,
                mBytesPerPacket: 256, mFramesPerPacket: 500, mBytesPerFrame: 0,
                mChannelsPerFrame: 1, mBitsPerChannel: 4, mReserved: 0)
            var conv: AudioConverterRef?
            var inA = inASBD
            var outA = outASBD
            let st = AudioConverterNew(&inA, &outA, &conv)
            var line = "n=\(n) ConverterNew=\(st)"
            if st == 0, let c = conv {
                var bytes = cookie
                let st2 = bytes.withUnsafeMutableBytes { p in
                    AudioConverterSetProperty(c, kAudioConverterDecompressionMagicCookie,
                                              UInt32(n), p.baseAddress!)
                }
                line += " setCookie=\(st2)"
                var maxOut: UInt32 = 0
                var sz = UInt32(4)
                let st3 = AudioConverterGetProperty(c, kAudioConverterPropertyMaximumOutputPacketSize, &sz, &maxOut)
                line += " maxOutPkt=\(maxOut)(st=\(st3))"
                AudioConverterDispose(c)
            }
            log(line)
        }
        log("=== AudioProbe v23 done ===")
    }
}

