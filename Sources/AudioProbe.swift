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
}
