import Foundation
import AVFoundation
import AudioToolbox

enum AudioProbe {
    static func run(log: @escaping (String) -> Void) {
        log("=== AudioProbe v24 EAC3 (DDP dvlim) ===")
        guard let data = Data(base64Encoded: Eac3Data.baseMP4B64) else { log("b64 fail"); return }
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let url = dir.appendingPathComponent("base.mp4")
        try? data.write(to: url)
        log("wrote \(data.count) bytes")

        let asset = AVURLAsset(url: url)
        let tracks = asset.tracks(withMediaType: .audio)
        log("audio tracks=\(tracks.count)")
        guard let track = tracks.first else { log("no track"); return }
        log("formatDescriptions=\(track.formatDescriptions.count)")

        do {
            let reader = try AVAssetReader(asset: asset)
            let out = AVAssetReaderTrackOutput(track: track, outputSettings: [AVFormatIDKey: kAudioFormatLinearPCM])
            reader.add(out)
            let ok = reader.startReading()
            log("startReading=\(ok) status=\(reader.status.rawValue)")
            var n = 0
            var total = 0
            while n < 2000, let sb = out.copyNextSampleBuffer() {
                n += 1
                total += CMSampleBufferGetNumSamples(sb)
            }
            log("buffers=\(n) samples=\(total) status=\(reader.status.rawValue) err=\(String(describing: reader.error))")
        } catch {
            log("reader err \(error)")
        }
        log("=== AudioProbe v24 done ===")
    }

    static func runFuzz(log: @escaping (String) -> Void) {
        log("=== AudioProbe v25 EAC3 fuzz ===")
        guard let base = Data(base64Encoded: Eac3Data.baseMP4B64) else { return }
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let url = dir.appendingPathComponent("f.mp4")
        var rng: UInt64 = 0x9E3779B97F4A7C15
        func nxt() -> UInt64 {
            rng = rng &* 6364136223846793005 &+ 1442695040888963407
            return rng >> 33
        }
        let iters = 5000
        let lo = 52
        let hi = base.count - 800
        for i in 0..<iters {
            autoreleasepool {
                var d = base
                let nm = Int(nxt() % 3) + 1
                var offs: [Int] = []
                for _ in 0..<nm {
                    let o = lo + Int(nxt() % UInt64(hi - lo))
                    d[o] = UInt8(truncatingIfNeeded: nxt())
                    offs.append(o)
                }
                try? d.write(to: url)
                log("i=\(i) offs=\(offs)")
                let asset = AVURLAsset(url: url)
                if let track = asset.tracks(withMediaType: .audio).first {
                    do {
                        let reader = try AVAssetReader(asset: asset)
                        let out = AVAssetReaderTrackOutput(track: track, outputSettings: [AVFormatIDKey: kAudioFormatLinearPCM])
                        reader.add(out)
                        _ = reader.startReading()
                        var n = 0
                        while n < 500, let _ = out.copyNextSampleBuffer() { n += 1 }
                        if i % 20 == 0 { log("i=\(i) buffs=\(n) st=\(reader.status.rawValue)") }
                    } catch { }
                }
            }
        }
        log("=== AudioProbe v25 fuzz done ===")
    }
}
