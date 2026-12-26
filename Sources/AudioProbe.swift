import Foundation
import AVFoundation
import AudioToolbox
import ImageIO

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

    static func bitField(_ b: [UInt8], _ startBit: Int, _ n: Int) -> Int {
        var v = 0
        for k in 0..<n {
            let idx = startBit + k
            let bit = (b[idx / 8] >> (7 - (idx % 8))) & 1
            v = (v << 1) | Int(bit)
        }
        return v
    }

    static func runHeaderFuzz(log: @escaping (String) -> Void) {
        log("=== AudioProbe v26 EAC3 header fuzz ===")
        guard let base = Data(base64Encoded: Eac3Data.baseMP4B64) else { return }
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let url = dir.appendingPathComponent("h.mp4")
        let bytes = [UInt8](base)
        var frames: [Int] = []
        var p = 0
        while p + 6 < bytes.count {
            if bytes[p] == 0x0B && bytes[p + 1] == 0x77 {
                frames.append(p)
                let frmsiz = bitField(bytes, p * 8 + 21, 11)
                let adv = (frmsiz + 1) * 2
                if adv <= 0 { break }
                p += adv
            } else {
                p += 1
            }
        }
        log("syncframes=\(frames.count)")
        var idx = 0
        for fscod in 0...2 {
            for nb in 0...3 {
                for ac in 0...7 {
                    var d = bytes
                    for f in frames {
                        let old = d[f + 4]
                        let lfe = old & 1
                        d[f + 4] = UInt8((fscod << 6) | (nb << 4) | (ac << 1)) | lfe
                    }
                    try? Data(d).write(to: url)
                    var line = "f=\(fscod) nb=\(nb) ac=\(ac)"
                    let asset = AVURLAsset(url: url)
                    if let track = asset.tracks(withMediaType: .audio).first {
                        do {
                            let reader = try AVAssetReader(asset: asset)
                            let out = AVAssetReaderTrackOutput(track: track, outputSettings: [AVFormatIDKey: kAudioFormatLinearPCM])
                            reader.add(out)
                            _ = reader.startReading()
                            var n = 0
                            while n < 500, let _ = out.copyNextSampleBuffer() { n += 1 }
                            line += " buffs=\(n) st=\(reader.status.rawValue)"
                        } catch {
                            line += " err"
                        }
                    } else {
                        line += " notrack"
                    }
                    log(line)
                    idx += 1
                }
            }
        }
        log("=== AudioProbe v26 done idx=\(idx) ===")
    }

    static func runMidstreamFuzz(log: @escaping (String) -> Void) {
        log("=== AudioProbe v27 EAC3 midstream header change ===")
        guard let base = Data(base64Encoded: Eac3Data.baseMP4B64) else { return }
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let url = dir.appendingPathComponent("m.mp4")
        let bytes = [UInt8](base)
        var frames: [Int] = []
        var p = 0
        while p + 6 < bytes.count {
            if bytes[p] == 0x0B && bytes[p + 1] == 0x77 {
                frames.append(p)
                let frmsiz = bitField(bytes, p * 8 + 21, 11)
                let adv = (frmsiz + 1) * 2
                if adv <= 0 { break }
                p += adv
            } else {
                p += 1
            }
        }
        log("syncframes=\(frames.count)")
        for cut in [1, 2, 4] {
            for fscod in 0...2 {
                for nb in 0...3 {
                    for ac in 0...7 {
                        if fscod == 1 && nb == 3 && ac == 2 { continue }
                        var d = bytes
                        for (i, f) in frames.enumerated() where i >= cut {
                            let old = d[f + 4]
                            let lfe = old & 1
                            d[f + 4] = UInt8((fscod << 6) | (nb << 4) | (ac << 1)) | lfe
                        }
                        try? Data(d).write(to: url)
                        var line = "cut=\(cut) f=\(fscod) nb=\(nb) ac=\(ac)"
                        let asset = AVURLAsset(url: url)
                        if let track = asset.tracks(withMediaType: .audio).first {
                            do {
                                let reader = try AVAssetReader(asset: asset)
                                let out = AVAssetReaderTrackOutput(track: track, outputSettings: [AVFormatIDKey: kAudioFormatLinearPCM])
                                reader.add(out)
                                _ = reader.startReading()
                                var n = 0
                                while n < 500, let _ = out.copyNextSampleBuffer() { n += 1 }
                                line += " buffs=\(n) st=\(reader.status.rawValue)"
                            } catch {
                                line += " err"
                            }
                        }
                        log(line)
                    }
                }
            }
        }
        log("=== AudioProbe v27 done ===")
    }

    static func run51Fuzz(log: @escaping (String) -> Void) {
        log("=== AudioProbe v28 EAC3 5.1 ===")
        guard let base = Data(base64Encoded: Eac3Data2.s51MP4B64) else { return }
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let url = dir.appendingPathComponent("q.mp4")
        let bytes = [UInt8](base)
        var frames: [Int] = []
        var p = 0
        while p + 6 < bytes.count {
            if bytes[p] == 0x0B && bytes[p + 1] == 0x77 {
                frames.append(p)
                let frmsiz = bitField(bytes, p * 8 + 21, 11)
                let adv = (frmsiz + 1) * 2
                if adv <= 0 { break }
                p += adv
            } else {
                p += 1
            }
        }
        log("syncframes=\(frames.count)")

        func tryDecode(_ d: [UInt8], _ tag: String) {
            try? Data(d).write(to: url)
            var line = tag
            let asset = AVURLAsset(url: url)
            if let track = asset.tracks(withMediaType: .audio).first {
                do {
                    let reader = try AVAssetReader(asset: asset)
                    let out = AVAssetReaderTrackOutput(track: track, outputSettings: [AVFormatIDKey: kAudioFormatLinearPCM])
                    reader.add(out)
                    _ = reader.startReading()
                    var n = 0
                    while n < 600, let _ = out.copyNextSampleBuffer() { n += 1 }
                    line += " buffs=\(n) st=\(reader.status.rawValue)"
                    if reader.status != .completed {
                        line += " err=\(String(describing: reader.error))"
                    }
                } catch { line += " err" }
            }
            log(line)
        }

        tryDecode(bytes, "orig")

        for fscod in 0...2 {
            for ac in 0...7 {
                for lfe in 0...1 {
                    var d = bytes
                    for f in frames {
                        d[f + 4] = UInt8((fscod << 6) | (3 << 4) | (ac << 1) | lfe)
                    }
                    tryDecode(d, "f=\(fscod) ac=\(ac) lfe=\(lfe)")
                }
            }
        }
        log("=== AudioProbe v28 done ===")
    }

    static func runLongFuzz(log: @escaping (String) -> Void) {
        log("=== AudioProbe v31 long fuzz 5.1 ===")
        guard let base = Data(base64Encoded: Eac3Data2.s51MP4B64) else { return }
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let url = dir.appendingPathComponent("l.mp4")
        var rng: UInt64 = 0x123456789ABCDEF
        func nxt() -> UInt64 {
            rng = rng &* 6364136223846793005 &+ 1442695040888963407
            return rng >> 33
        }
        let iters = 60000
        let lo = 52
        let hi = base.count - 800
        var okCount = 0
        for i in 0..<iters {
            autoreleasepool {
                var d = base
                let nm = 1 + Int(nxt() % 6)
                for _ in 0..<nm {
                    let o = lo + Int(nxt() % UInt64(hi - lo))
                    if nxt() & 1 == 0 {
                        d[o] = UInt8(truncatingIfNeeded: nxt())
                    } else {
                        d[o] ^= UInt8(1 << (nxt() % 8))
                    }
                }
                try? d.write(to: url)
                let asset = AVURLAsset(url: url)
                if let track = asset.tracks(withMediaType: .audio).first {
                    do {
                        let reader = try AVAssetReader(asset: asset)
                        let out = AVAssetReaderTrackOutput(track: track, outputSettings: [AVFormatIDKey: kAudioFormatLinearPCM])
                        reader.add(out)
                        _ = reader.startReading()
                        var n = 0
                        while n < 500, let _ = out.copyNextSampleBuffer() { n += 1 }
                        if reader.status == .completed && n > 0 { okCount += 1 }
                    } catch { }
                }
                if i % 200 == 0 {
                    log("i=\(i) ok=\(okCount)")
                }
            }
        }
        log("=== AudioProbe v31 done ok=\(okCount) ===")
    }

    static func runImageExif(log: @escaping (String) -> Void) {
        log("=== AudioProbe v32 ImageIO EXIF 0xA462 ===")
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let url = dir.appendingPathComponent("e.jpg")
        for (name, b64) in ExifData.variants {
            guard let d = Data(base64Encoded: b64) else { continue }
            try? d.write(to: url)
            var line = "name=\(name)"
            if let src = CGImageSourceCreateWithURL(url as CFURL, nil) {
                if let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [String: Any] {
                    line += " props=\(props.count)"
                } else {
                    line += " props=nil"
                }
                if let img = CGImageSourceCreateImageAtIndex(src, 0, nil) {
                    line += " img=\(img.width)x\(img.height)"
                } else {
                    line += " img=nil"
                }
            } else {
                line += " src=nil"
            }
            log(line)
        }
        log("=== AudioProbe v32 done ===")
    }

    static func runExifFuzz(log: @escaping (String) -> Void) {
        log("=== AudioProbe v33 ImageIO EXIF fuzz ===")
        guard let entry = ExifData.variants.first(where: { $0.0 == "z256" }),
              let base = Data(base64Encoded: entry.1) else { return }
        guard let r = base.range(of: Data([0x45, 0x78, 0x69, 0x66, 0, 0])) else {
            log("no Exif prefix"); return
        }
        let tiff = r.upperBound
        let countOff = tiff + 32
        let dataOff = tiff + 44
        log("tiff=\(tiff) countOff=\(countOff) dataOff=\(dataOff) len=\(base.count)")
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let url = dir.appendingPathComponent("ef.jpg")
        var rng: UInt64 = 0xDEADBEEFCAFE1234
        func nxt() -> UInt64 {
            rng = rng &* 6364136223846793005 &+ 1442695040888963407
            return rng >> 33
        }
        var ok = 0
        for i in 0..<30000 {
            autoreleasepool {
                var d = base
                let n = 58 + Int(nxt() % 199)
                d[countOff] = UInt8(n & 0xFF)
                d[countOff + 1] = 0
                d[countOff + 2] = 0
                d[countOff + 3] = 0
                for k in 0..<n {
                    d[dataOff + k] = UInt8(truncatingIfNeeded: nxt())
                }
                try? d.write(to: url)
                if let src = CGImageSourceCreateWithURL(url as CFURL, nil) {
                    if CGImageSourceCopyPropertiesAtIndex(src, 0, nil) != nil { ok += 1 }
                    let img = CGImageSourceCreateImageAtIndex(src, 0, nil)
                    if img != nil { ok += 1 }
                }
                if i % 500 == 0 { log("i=\(i) ok=\(ok)") }
            }
        }
        log("=== AudioProbe v33 done ok=\(ok) ===")
    }

    static func runExifStructFuzz(log: @escaping (String) -> Void) {
        log("=== AudioProbe v34 ImageIO EXIF struct fuzz ===")
        guard let entry = ExifData.variants.first(where: { $0.0 == "z256" }),
              let base = Data(base64Encoded: entry.1) else { return }
        guard let r = base.range(of: Data([0x45, 0x78, 0x69, 0x66, 0, 0])) else { return }
        let tiff = r.upperBound
        let countOff = tiff + 32
        let dataOff = tiff + 44
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let url = dir.appendingPathComponent("es.jpg")
        var rng: UInt64 = 0x1234ABCD5678EF90
        func nxt() -> UInt64 {
            rng = rng &* 6364136223846793005 &+ 1442695040888963407
            return rng >> 33
        }
        var ok = 0
        for i in 0..<30000 {
            autoreleasepool {
                var d = base
                let c = 1 + Int(nxt() % 24)
                let L = 60 + 8 * c
                d[countOff] = UInt8(L & 0xFF)
                d[countOff + 1] = UInt8((L >> 8) & 0xFF)
                d[countOff + 2] = 0
                d[countOff + 3] = 0
                for k in 0..<L {
                    d[dataOff + k] = UInt8(truncatingIfNeeded: nxt())
                }
                d[dataOff + 0x3A] = UInt8(c & 0xFF)
                d[dataOff + 0x3B] = 0
                try? d.write(to: url)
                if let src = CGImageSourceCreateWithURL(url as CFURL, nil) {
                    if CGImageSourceCopyPropertiesAtIndex(src, 0, nil) != nil { ok += 1 }
                    if CGImageSourceCreateImageAtIndex(src, 0, nil) != nil { ok += 1 }
                }
                if i % 500 == 0 { log("i=\(i) ok=\(ok)") }
            }
        }
        log("=== AudioProbe v34 done ok=\(ok) ===")
    }

    static func runExifMeta(log: @escaping (String) -> Void) {
        log("=== AudioProbe v35 CGImageMetadata composite ===")
        guard let entry = ExifData.variants.first(where: { $0.0 == "z256" }),
              let base = Data(base64Encoded: entry.1) else { return }
        guard let r = base.range(of: Data([0x45, 0x78, 0x69, 0x66, 0, 0])) else { return }
        let tiff = r.upperBound
        let countOff = tiff + 32
        let dataOff = tiff + 44
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let url = dir.appendingPathComponent("em.jpg")
        var d = base
        let c = 8
        let L = 60 + 8 * c
        d[countOff] = UInt8(L & 0xFF)
        d[countOff + 1] = UInt8((L >> 8) & 0xFF)
        for k in 0..<L { d[dataOff + k] = UInt8((k * 37) & 0xFF) }
        d[dataOff + 0x3A] = UInt8(c)
        d[dataOff + 0x3B] = 0
        try? d.write(to: url)
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { log("src nil"); return }
        if let md = CGImageSourceCopyMetadataAtIndex(src, 0, nil) {
            if let tags = CGImageMetadataCopyTags(md) as? [CGImageMetadataTag] {
                log("tags=\(tags.count)")
                for t in tags.prefix(60) {
                    log("  name=\(CGImageMetadataTagCopyName(t) as String? ?? "?") ns=\(CGImageMetadataTagCopyNamespace(t) as String? ?? "?")")
                }
            } else {
                log("tags=nil")
            }
        } else {
            log("metadata=nil")
        }
        log("=== AudioProbe v35 done ===")
    }

    static func runExifBranch2(log: @escaping (String) -> Void) {
        log("=== AudioProbe v36 EXIF branch2 ===")
        guard let entry = ExifData.variants.first(where: { $0.0 == "z256" }),
              let base = Data(base64Encoded: entry.1) else { return }
        guard let r = base.range(of: Data([0x45, 0x78, 0x69, 0x66, 0, 0])) else { return }
        let tiff = r.upperBound
        let countOff = tiff + 32
        let dataOff = tiff + 44
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let url = dir.appendingPathComponent("eb.jpg")
        var rng: UInt64 = 0xA5A5A5A5DEADBEEF
        func nxt() -> UInt64 {
            rng = rng &* 6364136223846793005 &+ 1442695040888963407
            return rng >> 33
        }
        var ok = 0
        for i in 0..<30000 {
            autoreleasepool {
                var d = base
                let zero38 = (i % 2 == 0)
                let c = Int(nxt() % 24)
                let L = zero38 ? 60 : 60 + 8 * c
                d[countOff] = UInt8(L & 0xFF)
                d[countOff + 1] = UInt8((L >> 8) & 0xFF)
                d[countOff + 2] = 0
                d[countOff + 3] = 0
                for k in 0..<L { d[dataOff + k] = UInt8(truncatingIfNeeded: nxt()) }
                if zero38 {
                    d[dataOff + 0x38] = 0
                    d[dataOff + 0x39] = 0
                    d[dataOff + 0x3A] = UInt8(c)
                    d[dataOff + 0x3B] = 0
                } else {
                    d[dataOff + 0x3A] = UInt8(c)
                    d[dataOff + 0x3B] = 0
                }
                try? d.write(to: url)
                if let src = CGImageSourceCreateWithURL(url as CFURL, nil) {
                    if CGImageSourceCopyMetadataAtIndex(src, 0, nil) != nil { ok += 1 }
                    if CGImageSourceCopyPropertiesAtIndex(src, 0, nil) != nil { ok += 1 }
                }
                if i % 500 == 0 { log("i=\(i) ok=\(ok)") }
            }
        }
        log("=== AudioProbe v36 done ok=\(ok) ===")
    }

    static func runExifOOB(log: @escaping (String) -> Void) {
        log("=== AudioProbe v37 EXIF 0xA462 offset/length OOB ===")
        guard let entry = ExifData.variants.first(where: { $0.0 == "z256" }),
              let base = Data(base64Encoded: entry.1) else { return }
        guard let r = base.range(of: Data([0x45, 0x78, 0x69, 0x66, 0, 0])) else { return }
        let tiff = r.upperBound
        let countOff = tiff + 32
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let url = dir.appendingPathComponent("eo.jpg")
        let offs: [UInt32] = [0x100, 0x1000, 0x10000, 0x100000, 0x1000000, 0x7FFFFFF0, 0xFFFFFFF0, 0xFFFFFFFF]
        let lens: [UInt32] = [58, 0x100, 0x1000, 0x10000, 0x7FFFFFF0, 0xFFFFFFF0]
        var idx = 0
        for o in offs {
            for l in lens {
                var d = base
                d[countOff] = UInt8(l & 0xFF)
                d[countOff + 1] = UInt8((l >> 8) & 0xFF)
                d[countOff + 2] = UInt8((l >> 16) & 0xFF)
                d[countOff + 3] = UInt8((l >> 24) & 0xFF)
                d[countOff + 4] = UInt8(o & 0xFF)
                d[countOff + 5] = UInt8((o >> 8) & 0xFF)
                d[countOff + 6] = UInt8((o >> 16) & 0xFF)
                d[countOff + 7] = UInt8((o >> 24) & 0xFF)
                try? d.write(to: url)
                var line = "i=\(idx) off=\(String(o, radix: 16)) len=\(String(l, radix: 16))"
                if let src = CGImageSourceCreateWithURL(url as CFURL, nil) {
                    if let md = CGImageSourceCopyMetadataAtIndex(src, 0, nil) {
                        line += " md ok"
                        if let tags = CGImageMetadataCopyTags(md) as? [CGImageMetadataTag] {
                            line += " tags=\(tags.count)"
                        }
                    } else {
                        line += " md nil"
                    }
                    if CGImageSourceCopyPropertiesAtIndex(src, 0, nil) != nil { line += " props ok" }
                    if CGImageSourceCreateImageAtIndex(src, 0, nil) != nil { line += " img ok" }
                }
                log(line)
                idx += 1
            }
        }
        log("=== AudioProbe v37 done idx=\(idx) ===")
    }

    static func runExifInspect(log: @escaping (String) -> Void) {
        log("=== AudioProbe v38 EXIF inspect ===")
        guard let entry = ExifData.variants.first(where: { $0.0 == "z256" }),
              let base = Data(base64Encoded: entry.1) else { return }
        guard let r = base.range(of: Data([0x45, 0x78, 0x69, 0x66, 0, 0])) else { return }
        let tiff = r.upperBound
        let countOff = tiff + 32
        let dataOff = tiff + 44
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let url = dir.appendingPathComponent("ei.jpg")
        var d = base
        let c = 8
        let L = 60 + 8 * c
        d[countOff] = UInt8(L & 0xFF)
        d[countOff + 1] = UInt8((L >> 8) & 0xFF)
        d[countOff + 2] = 0
        d[countOff + 3] = 0
        for k in 0..<L { d[dataOff + k] = UInt8((k * 37) & 0xFF) }
        d[dataOff + 0x3A] = UInt8(c)
        d[dataOff + 0x3B] = 0
        try? d.write(to: url)
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { log("src nil"); return }
        if let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [String: Any] {
            log("prop keys: \(props.keys.sorted())")
            for k in props.keys.sorted() {
                log("  \(k) = \(String(describing: props[k]).prefix(200))")
            }
        } else {
            log("props nil")
        }
        if let md = CGImageSourceCopyMetadataAtIndex(src, 0, nil) {
            if let tags = CGImageMetadataCopyTags(md) as? [CGImageMetadataTag] {
                log("tags=\(tags.count)")
                for t in tags.prefix(20) {
                    let nm = CGImageMetadataTagCopyName(t) as String? ?? "?"
                    let val = CGImageMetadataTagCopyValue(t)
                    log("  tag \(nm): \(String(describing: val).prefix(400))")
                }
            } else {
                log("tags nil")
            }
        } else {
            log("md nil")
        }
        log("=== AudioProbe v38 done ===")
    }

    static func runExifCross(log: @escaping (String) -> Void) {
        log("=== AudioProbe v39 EXIF cross-boundary ===")
        guard let entry = ExifData.variants.first(where: { $0.0 == "z256" }),
              let base = Data(base64Encoded: entry.1) else { return }
        guard let r = base.range(of: Data([0x45, 0x78, 0x69, 0x66, 0, 0])) else { return }
        let tiff = r.upperBound
        let countOff = tiff + 32
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let url = dir.appendingPathComponent("ex.jpg")
        let cases: [(Int, Int)] = [(280, 8), (295, 8), (300, 8), (310, 8), (330, 8), (360, 8), (40, 8)]
        for (off, c) in cases {
            var d = base
            let L = 60 + 8 * c
            let bpos = tiff + off
            for k in 0..<L where bpos + k < d.count {
                d[bpos + k] = UInt8((k * 37) & 0xFF)
            }
            if bpos + 0x3B < d.count {
                d[bpos + 0x3A] = UInt8(c)
                d[bpos + 0x3B] = 0
            }
            d[countOff] = UInt8(L & 0xFF)
            d[countOff + 1] = UInt8((L >> 8) & 0xFF)
            d[countOff + 2] = 0
            d[countOff + 3] = 0
            d[countOff + 4] = UInt8(off & 0xFF)
            d[countOff + 5] = UInt8((off >> 8) & 0xFF)
            d[countOff + 6] = 0
            d[countOff + 7] = 0
            try? d.write(to: url)
            var line = "off=\(off) c=\(c)"
            if let src = CGImageSourceCreateWithURL(url as CFURL, nil) {
                if let md = CGImageSourceCopyMetadataAtIndex(src, 0, nil),
                   let tags = CGImageMetadataCopyTags(md) as? [CGImageMetadataTag] {
                    line += " tags=\(tags.count)"
                    if let t = tags.first {
                        let val = CGImageMetadataTagCopyValue(t)
                        line += " val=\(String(describing: val).prefix(300))"
                    }
                } else {
                    line += " md nil"
                }
                if let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [String: Any],
                   let exif = props["{Exif}"] {
                    line += " exif=\(String(describing: exif).prefix(300))"
                }
            }
            log(line)
        }
        log("=== AudioProbe v39 done ===")
    }

    static func runExifOversize(log: @escaping (String) -> Void) {
        log("=== AudioProbe v40 EXIF oversize length ===")
        guard let entry = ExifData.variants.first(where: { $0.0 == "z256" }),
              let base = Data(base64Encoded: entry.1) else { return }
        guard let r = base.range(of: Data([0x45, 0x78, 0x69, 0x66, 0, 0])) else { return }
        let tiff = r.upperBound
        let countOff = tiff + 32
        let dataOff = tiff + 44
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let url = dir.appendingPathComponent("eo2.jpg")
        for c in [24, 32, 64, 128, 200, 400] {
            var d = base
            let L = 60 + 8 * c
            d[countOff] = UInt8(L & 0xFF)
            d[countOff + 1] = UInt8((L >> 8) & 0xFF)
            d[countOff + 2] = 0
            d[countOff + 3] = 0
            d[countOff + 4] = UInt8(dataOff & 0xFF)
            d[countOff + 5] = UInt8((dataOff >> 8) & 0xFF)
            d[countOff + 6] = 0
            d[countOff + 7] = 0
            if dataOff + 0x3B < d.count {
                d[dataOff + 0x3A] = UInt8(c & 0xFF)
                d[dataOff + 0x3B] = UInt8((c >> 8) & 0xFF)
            }
            try? d.write(to: url)
            var line = "c=\(c) L=\(L)"
            if let src = CGImageSourceCreateWithURL(url as CFURL, nil) {
                if let md = CGImageSourceCopyMetadataAtIndex(src, 0, nil),
                   let tags = CGImageMetadataCopyTags(md) as? [CGImageMetadataTag] {
                    line += " tags=\(tags.count)"
                    if let t = tags.first {
                        let val = CGImageMetadataTagCopyValue(t)
                        line += " val=\(String(describing: val).prefix(500))"
                    }
                } else {
                    line += " md nil"
                }
                if let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [String: Any],
                   let exif = props["{Exif}"] {
                    line += " exif=\(String(describing: exif).prefix(300))"
                }
            }
            log(line)
        }
        log("=== AudioProbe v40 done ===")
    }

    static func runExifCount(log: @escaping (String) -> Void) {
        log("=== AudioProbe v41 EXIF count check ===")
        guard let entry = ExifData.variants.first(where: { $0.0 == "z256" }),
              let base = Data(base64Encoded: entry.1) else { return }
        guard let r = base.range(of: Data([0x45, 0x78, 0x69, 0x66, 0, 0])) else { return }
        let tiff = r.upperBound
        let countOff = tiff + 32
        let dataOff = tiff + 44
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let url = dir.appendingPathComponent("ec.jpg")
        for c in [8, 24, 64] {
            var d = base
            let L = 60 + 8 * c
            d[countOff] = UInt8(L & 0xFF)
            d[countOff + 1] = UInt8((L >> 8) & 0xFF)
            d[countOff + 2] = 0
            d[countOff + 3] = 0
            d[countOff + 4] = UInt8(dataOff & 0xFF)
            d[countOff + 5] = UInt8((dataOff >> 8) & 0xFF)
            d[countOff + 6] = 0
            d[countOff + 7] = 0
            d[dataOff + 0x3A] = UInt8(c & 0xFF)
            d[dataOff + 0x3B] = UInt8((c >> 8) & 0xFF)
            try? d.write(to: url)
            if let src = CGImageSourceCreateWithURL(url as CFURL, nil),
               let md = CGImageSourceCopyMetadataAtIndex(src, 0, nil),
               let tags = CGImageMetadataCopyTags(md) as? [CGImageMetadataTag],
               let t = tags.first {
                let val = CGImageMetadataTagCopyValue(t)
                var line = "c=\(c) L=\(L)"
                if let arr = val as? [Any] {
                    line += " arrcount=\(arr.count)"
                    if arr.count > 8 {
                        let tail = arr.suffix(4).map { String(describing: $0).prefix(60) }
                        line += " tail=\(tail)"
                    }
                } else {
                    line += " valtype=\(type(of: val))"
                }
                log(line)
            } else {
                log("c=\(c) no tag")
            }
        }
        log("=== AudioProbe v41 done ===")
    }
}
