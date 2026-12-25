import Foundation
import VideoToolbox
import CoreMedia
import CoreVideo

@_silgen_name("CMTagCollectionCreate")
func CMTagCollectionCreate(_ allocator: CFAllocator?, _ tags: UnsafeRawPointer?, _ tagCount: Int, _ out: UnsafeMutablePointer<OpaquePointer?>) -> OSStatus

@_silgen_name("CMTaggedBufferGroupCreate")
func CMTaggedBufferGroupCreate(_ allocator: CFAllocator?, _ cols: CFArray, _ bufs: CFArray, _ out: UnsafeMutablePointer<OpaquePointer?>) -> OSStatus

@_silgen_name("VTCompressionSessionEncodeMultiImageFrameWithOutputHandler")
func VTCompressionSessionEncodeMultiImageFrameWithOutputHandler(_ session: VTCompressionSession, _ group: OpaquePointer, _ pts: UnsafePointer<CMTime>, _ dur: UnsafePointer<CMTime>, _ props: CFDictionary?, _ flags: UnsafeMutablePointer<VTEncodeInfoFlags>?, _ handler: @escaping @convention(block) (OSStatus, VTEncodeInfoFlags, CMSampleBuffer?) -> Void) -> OSStatus

struct CMTagLite {
    var category: UInt32
    var dataType: UInt32
    var value: UInt64
}

final class VTProbe {
    static var leakedSessions: [VTCompressionSession] = []

    static func run(log: @escaping (String) -> Void) {
        log("=== VT probe ===")

        // 1) encoder list
        var list: CFArray?
        let st0 = VTCopyVideoEncoderList(nil, &list)
        log("VTCopyVideoEncoderList status=\(st0)")
        if let arr = list as? [NSDictionary] {
            for (i, d) in arr.enumerated() where i < 12 {
                log("  [\(i)] \(d)")
            }
        }

        // 2) supported property dictionary for HEVC
        var props: CFDictionary?
        var encID: CFString?
        let st1 = VTCopySupportedPropertyDictionaryForEncoder(
            width: 320, height: 240, codecType: kCMVideoCodecType_HEVC,
            encoderSpecification: nil, encoderIDOut: &encID, supportedPropertiesOut: &props)
        log("SupportedPropertyDict status=\(st1) encoderID=\(encID.map { $0 as String } ?? "-")")
        if let p = props as? [String: Any] {
            log("  props count=\(p.count)")
            for k in p.keys.sorted() { log("    prop: \(k)") }
        }

        // 3) create session (hardware HEVC)
        var spec: CFDictionary?
        if #available(iOS 17.4, *) {
            spec = [kVTVideoEncoderSpecification_EnableHardwareAcceleratedVideoEncoder as String: true] as CFDictionary
        }
        var session: VTCompressionSession?
        let st2 = VTCompressionSessionCreate(
            allocator: kCFAllocatorDefault, width: 320, height: 240,
            codecType: kCMVideoCodecType_HEVC, encoderSpecification: spec,
            imageBufferAttributes: nil, compressedDataAllocator: nil,
            outputCallback: nil, refcon: nil, compressionSessionOut: &session)
        log("VTCompressionSessionCreate status=\(st2)")
        guard st2 == 0, let sess = session else { log("session create failed"); return }

        let stR = VTSessionSetProperty(sess, key: kVTCompressionPropertyKey_RealTime, value: kCFBooleanTrue)
        log("set RealTime status=\(stR)")
        let stB = VTSessionSetProperty(sess, key: kVTCompressionPropertyKey_AllowFrameReordering, value: kCFBooleanFalse)
        log("set AllowFrameReordering=false status=\(stB)")

        // 4) pixel buffer
        let attrs: [String: Any] = [kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any]()]
        var pbOpt: CVPixelBuffer?
        let st3 = CVPixelBufferCreate(kCFAllocatorDefault, 320, 240,
                                      kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
                                      attrs as CFDictionary, &pbOpt)
        log("CVPixelBufferCreate status=\(st3)")
        guard st3 == 0, let pb = pbOpt else { log("pb create failed"); return }

        CVPixelBufferLockBaseAddress(pb, [])
        if let base = CVPixelBufferGetBaseAddress(pb) {
            let h = CVPixelBufferGetHeight(pb)
            let bpr = CVPixelBufferGetBytesPerRow(pb)
            memset(base, 0x80, h * bpr)
        }
        CVPixelBufferUnlockBaseAddress(pb, [])

        // 5) encode one frame
        let sem = DispatchSemaphore(value: 0)
        var got = 0
        var cbStatus: OSStatus = 0
        var outBytes = 0
        let st4 = VTCompressionSessionEncodeFrame(
            sess, imageBuffer: pb,
            presentationTimeStamp: CMTime(value: 0, timescale: 30),
            duration: CMTime(value: 1, timescale: 30),
            frameProperties: nil, infoFlagsOut: nil) { status, _, sbuf in
                cbStatus = status
                if let sb = sbuf {
                    outBytes = CMSampleBufferGetTotalSampleSize(sb)
                }
                got += 1
                sem.signal()
            }
        log("EncodeFrame status=\(st4)")
        _ = sem.wait(timeout: .now() + 5)
        log("callback fired=\(got) cbStatus=\(cbStatus) outBytes=\(outBytes)")

        VTCompressionSessionCompleteFrames(sess, untilPresentationTimeStamp: .invalid)
        VTCompressionSessionInvalidate(sess)
        log("=== VT probe done ===")
    }

    // v3: temporal layers probe
    static func runTemporal(log: @escaping (String) -> Void) {
        log("=== VT temporal probe ===")

        var session: VTCompressionSession?
        let st0 = VTCompressionSessionCreate(
            allocator: kCFAllocatorDefault, width: 320, height: 240,
            codecType: kCMVideoCodecType_HEVC, encoderSpecification: nil,
            imageBufferAttributes: nil, compressedDataAllocator: nil,
            outputCallback: nil, refcon: nil, compressionSessionOut: &session)
        log("create status=\(st0)")
        guard st0 == 0, let sess = session else { log("session create failed"); return }

        let keyNum = "NumberOfTemporalLayers" as CFString
        for v in [2, 1, 3, 4] {
            let r = VTSessionSetProperty(sess, key: keyNum, value: NSNumber(value: v))
            log("set NumberOfTemporalLayers=\(v) -> \(r)")
            if r == 0 { break }
        }
        let stATC = VTSessionSetProperty(sess, key: kVTCompressionPropertyKey_AllowTemporalCompression, value: kCFBooleanTrue)
        log("set AllowTemporalCompression -> \(stATC)")
        let stRT = VTSessionSetProperty(sess, key: kVTCompressionPropertyKey_RealTime, value: kCFBooleanTrue)
        log("set RealTime -> \(stRT)")

        let attrs: [String: Any] = [kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any]()]
        var pbOpt: CVPixelBuffer?
        let st3 = CVPixelBufferCreate(kCFAllocatorDefault, 320, 240,
                                      kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
                                      attrs as CFDictionary, &pbOpt)
        log("CVPixelBufferCreate status=\(st3)")
        guard st3 == 0, let pb = pbOpt else { return }
        CVPixelBufferLockBaseAddress(pb, [])
        if let base = CVPixelBufferGetBaseAddress(pb) {
            let h = CVPixelBufferGetHeight(pb)
            let bpr = CVPixelBufferGetBytesPerRow(pb)
            memset(base, 0x80, h * bpr)
        }
        CVPixelBufferUnlockBaseAddress(pb, [])

        let sem = DispatchSemaphore(value: 0)
        var fired = 0
        var lastStatus: OSStatus = -1
        let total = 5
        for i in 0..<total {
            let stE = VTCompressionSessionEncodeFrame(
                sess, imageBuffer: pb,
                presentationTimeStamp: CMTime(value: Int64(i), timescale: 30),
                duration: CMTime(value: 1, timescale: 30),
                frameProperties: nil, infoFlagsOut: nil) { status, _, _ in
                    lastStatus = status
                    fired += 1
                    if fired >= total { sem.signal() }
                }
            log("frame \(i) EncodeFrame status=\(stE)")
            if stE != 0 { break }
        }
        _ = sem.wait(timeout: .now() + 8)
        log("frames fired=\(fired) lastStatus=\(lastStatus)")

        VTCompressionSessionCompleteFrames(sess, untilPresentationTimeStamp: .invalid)
        VTCompressionSessionInvalidate(sess)
        log("=== VT temporal probe done ===")
    }

    // v4: try per-frame property keys that might carry a temporal layer id
    static func runFrameProps(log: @escaping (String) -> Void) {
        log("=== VT frameProps probe ===")
        var session: VTCompressionSession?
        let st0 = VTCompressionSessionCreate(
            allocator: kCFAllocatorDefault, width: 320, height: 240,
            codecType: kCMVideoCodecType_HEVC, encoderSpecification: nil,
            imageBufferAttributes: nil, compressedDataAllocator: nil,
            outputCallback: nil, refcon: nil, compressionSessionOut: &session)
        log("create status=\(st0)")
        guard st0 == 0, let sess = session else { return }
        _ = VTSessionSetProperty(sess, key: "NumberOfTemporalLayers" as CFString, value: NSNumber(value: 2))
        _ = VTSessionSetProperty(sess, key: kVTCompressionPropertyKey_AllowTemporalCompression, value: kCFBooleanTrue)
        _ = VTSessionSetProperty(sess, key: kVTCompressionPropertyKey_RealTime, value: kCFBooleanTrue)

        let attrs: [String: Any] = [kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any]()]
        var pbOpt: CVPixelBuffer?
        guard CVPixelBufferCreate(kCFAllocatorDefault, 320, 240,
                                  kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
                                  attrs as CFDictionary, &pbOpt) == 0, let pb = pbOpt else { return }

        let keys = ["TemporalLayerID", "TemporalLayerId", "TemporalId", "LayerID", "LayerId"]
        var idx: Int64 = 0
        for k in keys {
            idx += 1
            let sem = DispatchSemaphore(value: 0)
            var cbStatus: OSStatus = -1
            let props = [k: NSNumber(value: 1)] as CFDictionary
            let stE = VTCompressionSessionEncodeFrame(
                sess, imageBuffer: pb,
                presentationTimeStamp: CMTime(value: idx, timescale: 30),
                duration: CMTime(value: 1, timescale: 30),
                frameProperties: props, infoFlagsOut: nil) { status, _, _ in
                    cbStatus = status
                    sem.signal()
                }
            _ = sem.wait(timeout: .now() + 3)
            log("frameProps[\(k)]=1 -> EncodeFrame \(stE) cbStatus=\(cbStatus)")
        }
        VTCompressionSessionCompleteFrames(sess, untilPresentationTimeStamp: .invalid)
        VTCompressionSessionInvalidate(sess)
        log("=== VT frameProps probe done ===")
    }

    // v5: edge combinations of NumberOfTemporalLayers x AllowTemporalCompression
    static func runEdge(log: @escaping (String) -> Void) {
        log("=== VT edge probe (v5) ===")

        let attrs: [String: Any] = [kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any]()]
        var pbOpt: CVPixelBuffer?
        guard CVPixelBufferCreate(kCFAllocatorDefault, 320, 240,
                                  kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
                                  attrs as CFDictionary, &pbOpt) == 0, let pb = pbOpt else {
            log("pb create failed"); return
        }
        CVPixelBufferLockBaseAddress(pb, [])
        if let base = CVPixelBufferGetBaseAddress(pb) {
            memset(base, 0x80, CVPixelBufferGetHeight(pb) * CVPixelBufferGetBytesPerRow(pb))
        }
        CVPixelBufferUnlockBaseAddress(pb, [])

        let combos: [(Int, Bool)] = [(2, true), (1, true), (0, true), (3, true), (4, true),
                                     (7, true), (1, false), (0, false)]
        for (n, atc) in combos {
            log("--- N=\(n) ATC=\(atc) ---")
            var session: VTCompressionSession?
            let st0 = VTCompressionSessionCreate(
                allocator: kCFAllocatorDefault, width: 320, height: 240,
                codecType: kCMVideoCodecType_HEVC, encoderSpecification: nil,
                imageBufferAttributes: nil, compressedDataAllocator: nil,
                outputCallback: nil, refcon: nil, compressionSessionOut: &session)
            log("create status=\(st0)")
            guard st0 == 0, let sess = session else { continue }

            let rN = VTSessionSetProperty(sess, key: "NumberOfTemporalLayers" as CFString, value: NSNumber(value: n))
            log("set N=\(n) -> \(rN)")
            let rA = VTSessionSetProperty(sess, key: kVTCompressionPropertyKey_AllowTemporalCompression,
                                          value: atc ? kCFBooleanTrue : kCFBooleanFalse)
            log("set ATC=\(atc) -> \(rA)")
            _ = VTSessionSetProperty(sess, key: kVTCompressionPropertyKey_RealTime, value: kCFBooleanTrue)

            var fired = 0
            var lastStatus: OSStatus = -1
            let total = 5
            for i in 0..<total {
                let sem = DispatchSemaphore(value: 0)
                let stE = VTCompressionSessionEncodeFrame(
                    sess, imageBuffer: pb,
                    presentationTimeStamp: CMTime(value: Int64(i), timescale: 30),
                    duration: CMTime(value: 1, timescale: 30),
                    frameProperties: nil, infoFlagsOut: nil) { status, _, _ in
                        lastStatus = status
                        fired += 1
                        sem.signal()
                    }
                _ = sem.wait(timeout: .now() + 1)
                if stE != 0 { log("frame \(i) EncodeFrame status=\(stE)"); break }
            }
            log("fired=\(fired)/\(total) lastStatus=\(lastStatus)")
            VTCompressionSessionCompleteFrames(sess, untilPresentationTimeStamp: .invalid)
            VTCompressionSessionInvalidate(sess)
            log("combo done")
        }
        log("=== VT edge probe done ===")
    }

    // v6: ATC without NumberOfTemporalLayers / TemporalIDNestingFlag combos
    static func runEdge2(log: @escaping (String) -> Void) {
        log("=== VT edge probe v6 ===")

        let attrs: [String: Any] = [kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any]()]
        var pbOpt: CVPixelBuffer?
        guard CVPixelBufferCreate(kCFAllocatorDefault, 320, 240,
                                  kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
                                  attrs as CFDictionary, &pbOpt) == 0, let pb = pbOpt else { return }

        let combos: [(Int?, Bool, Bool?)] = [
            (nil, true, nil),
            (2, true, true),
            (2, true, false),
            (nil, true, false),
            (2, false, true)
        ]
        for (nOpt, atc, nestOpt) in combos {
            let nStr = nOpt.map { String($0) } ?? "unset"
            let nestStr = nestOpt.map { String($0) } ?? "unset"
            log("--- N=\(nStr) ATC=\(atc) Nest=\(nestStr) ---")
            var session: VTCompressionSession?
            let st0 = VTCompressionSessionCreate(
                allocator: kCFAllocatorDefault, width: 320, height: 240,
                codecType: kCMVideoCodecType_HEVC, encoderSpecification: nil,
                imageBufferAttributes: nil, compressedDataAllocator: nil,
                outputCallback: nil, refcon: nil, compressionSessionOut: &session)
            log("create status=\(st0)")
            guard st0 == 0, let sess = session else { continue }
            if let n = nOpt {
                log("set N=\(n) -> \(VTSessionSetProperty(sess, key: "NumberOfTemporalLayers" as CFString, value: NSNumber(value: n)))")
            } else {
                log("N unset")
            }
            log("set ATC=\(atc) -> \(VTSessionSetProperty(sess, key: kVTCompressionPropertyKey_AllowTemporalCompression, value: atc ? kCFBooleanTrue : kCFBooleanFalse))")
            if let nest = nestOpt {
                log("set Nest=\(nest) -> \(VTSessionSetProperty(sess, key: "TemporalIDNestingFlag" as CFString, value: nest ? kCFBooleanTrue : kCFBooleanFalse))")
            }
            _ = VTSessionSetProperty(sess, key: kVTCompressionPropertyKey_RealTime, value: kCFBooleanTrue)

            var fired = 0
            var lastStatus: OSStatus = -1
            for i in 0..<5 {
                let sem = DispatchSemaphore(value: 0)
                let stE = VTCompressionSessionEncodeFrame(
                    sess, imageBuffer: pb,
                    presentationTimeStamp: CMTime(value: Int64(i), timescale: 30),
                    duration: CMTime(value: 1, timescale: 30),
                    frameProperties: nil, infoFlagsOut: nil) { status, _, _ in
                        lastStatus = status
                        fired += 1
                        sem.signal()
                    }
                _ = sem.wait(timeout: .now() + 1)
                if stE != 0 { log("frame \(i) EncodeFrame status=\(stE)"); break }
            }
            log("fired=\(fired)/5 lastStatus=\(lastStatus)")
            VTCompressionSessionCompleteFrames(sess, untilPresentationTimeStamp: .invalid)
            VTCompressionSessionInvalidate(sess)
            log("combo done")
        }
        log("=== VT edge probe v6 done ===")
    }

    // v7: VideoToolbox layer-id style properties (MV-HEVC / auxiliary layers)
    static func runLayerIDs(log: @escaping (String) -> Void) {
        log("=== VT layerIDs probe v9 ===")

        let attrs: [String: Any] = [kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any]()]
        var pbOpt: CVPixelBuffer?
        guard CVPixelBufferCreate(kCFAllocatorDefault, 320, 240,
                                  kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
                                  attrs as CFDictionary, &pbOpt) == 0, let pb = pbOpt else { return }

        let groups: [[(String, [Int])]] = [
            [("MVHEVCViewIDs", [0, 1]), ("MVHEVCLeftAndRightViewIDs", [0, 1])],
            [("MVHEVCViewIDs", [0, 1]), ("MVHEVCLeftAndRightViewIDs", [0, 1]), ("MVHEVCVideoLayerIDs", [0, 1])],
            [("MVHEVCVideoLayerIDs", [0, 15])],
            [("MVHEVCVideoLayerIDs", [0, 63])]
        ]
        for group in groups {
            let label = group.map { "\($0.0)=\($0.1)" }.joined(separator: " + ")
            log("--- \(label) ---")
            var session: VTCompressionSession?
            let st0 = VTCompressionSessionCreate(
                allocator: kCFAllocatorDefault, width: 320, height: 240,
                codecType: kCMVideoCodecType_HEVC, encoderSpecification: nil,
                imageBufferAttributes: nil, compressedDataAllocator: nil,
                outputCallback: nil, refcon: nil, compressionSessionOut: &session)
            log("create status=\(st0)")
            guard st0 == 0, let sess = session else { continue }
            Self.leakedSessions.append(sess)
            for (key, vals) in group {
                let arr = vals.map { NSNumber(value: $0) } as CFArray
                let r = VTSessionSetProperty(sess, key: key as CFString, value: arr)
                log("set \(key)=\(vals) -> \(r)")
            }

            var fired = 0
            var lastStatus: OSStatus = -1
            for i in 0..<3 {
                let sem = DispatchSemaphore(value: 0)
                let stE = VTCompressionSessionEncodeFrame(
                    sess, imageBuffer: pb,
                    presentationTimeStamp: CMTime(value: Int64(i), timescale: 30),
                    duration: CMTime(value: 1, timescale: 30),
                    frameProperties: nil, infoFlagsOut: nil) { status, _, _ in
                        lastStatus = status
                        fired += 1
                        sem.signal()
                    }
                _ = sem.wait(timeout: .now() + 1)
                if stE != 0 { log("frame \(i) EncodeFrame status=\(stE)"); break }
            }
            log("fired=\(fired)/3 lastStatus=\(lastStatus)")
            log("combo done (session abandoned, no CompleteFrames/Invalidate)")
        }
        log("=== VT layerIDs probe v7 done ===")
    }

    // v8: change NumberOfTemporalLayers after encoding has started
    static func runChangeN(log: @escaping (String) -> Void) {
        log("=== VT changeN probe v8 ===")
        let attrs: [String: Any] = [kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any]()]
        var pbOpt: CVPixelBuffer?
        guard CVPixelBufferCreate(kCFAllocatorDefault, 320, 240,
                                  kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
                                  attrs as CFDictionary, &pbOpt) == 0, let pb = pbOpt else { return }

        let combos: [(Int, Int)] = [(1, 4), (2, 7), (1, 2)]
        for (n0, n1) in combos {
            log("--- start N=\(n0) then N=\(n1) ---")
            var session: VTCompressionSession?
            let st0 = VTCompressionSessionCreate(
                allocator: kCFAllocatorDefault, width: 320, height: 240,
                codecType: kCMVideoCodecType_HEVC, encoderSpecification: nil,
                imageBufferAttributes: nil, compressedDataAllocator: nil,
                outputCallback: nil, refcon: nil, compressionSessionOut: &session)
            log("create status=\(st0)")
            guard st0 == 0, let sess = session else { continue }
            let krA = VTSessionSetProperty(sess, key: kVTCompressionPropertyKey_AllowTemporalCompression, value: kCFBooleanTrue)
            let krN0 = VTSessionSetProperty(sess, key: "NumberOfTemporalLayers" as CFString, value: NSNumber(value: n0))
            _ = VTSessionSetProperty(sess, key: kVTCompressionPropertyKey_RealTime, value: kCFBooleanTrue)
            log("set ATC=\(krA) N0=\(krN0)")

            var pts = 0
            func enc(_ count: Int, tag: String) {
                for _ in 0..<count {
                    let sem = DispatchSemaphore(value: 0)
                    let stE = VTCompressionSessionEncodeFrame(
                        sess, imageBuffer: pb,
                        presentationTimeStamp: CMTime(value: Int64(pts), timescale: 30),
                        duration: CMTime(value: 1, timescale: 30),
                        frameProperties: nil, infoFlagsOut: nil) { _, _, _ in sem.signal() }
                    pts += 1
                    _ = sem.wait(timeout: .now() + 1)
                    if stE != 0 { log("\(tag) EncodeFrame status=\(stE)"); break }
                }
                log("\(tag) done (pts now \(pts))")
            }

            enc(2, tag: "before")
            let krN1 = VTSessionSetProperty(sess, key: "NumberOfTemporalLayers" as CFString, value: NSNumber(value: n1))
            log("set N1=\(n1) -> \(krN1)")
            enc(6, tag: "after")
            VTCompressionSessionCompleteFrames(sess, untilPresentationTimeStamp: .invalid)
            VTCompressionSessionInvalidate(sess)
            log("combo done")
        }
        log("=== VT changeN probe v8 done ===")
    }

    // v12: per-frame temporal layer ID > NumberOfTemporalLayers
    static func runLayerProp(log: @escaping (String) -> Void) {
        log("=== VT temporal frame-prop probe v12 ===")
        var session: VTCompressionSession?
        let st0 = VTCompressionSessionCreate(
            allocator: kCFAllocatorDefault, width: 320, height: 240,
            codecType: kCMVideoCodecType_HEVC, encoderSpecification: nil,
            imageBufferAttributes: nil, compressedDataAllocator: nil,
            outputCallback: nil, refcon: nil, compressionSessionOut: &session)
        log("create status=\(st0)")
        guard st0 == 0, let sess = session else { return }
        Self.leakedSessions.append(sess)
        let rN = VTSessionSetProperty(sess, key: "NumberOfTemporalLayers" as CFString, value: NSNumber(value: 2))
        let rA = VTSessionSetProperty(sess, key: kVTCompressionPropertyKey_AllowTemporalCompression, value: kCFBooleanTrue)
        _ = VTSessionSetProperty(sess, key: kVTCompressionPropertyKey_RealTime, value: kCFBooleanTrue)
        log("set N=2 -> \(rN) ATC -> \(rA)")

        let attrs: [String: Any] = [kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any]()]
        var pbOpt: CVPixelBuffer?
        guard CVPixelBufferCreate(kCFAllocatorDefault, 320, 240,
                                  kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
                                  attrs as CFDictionary, &pbOpt) == 0, let pb = pbOpt else { return }

        let keys = ["TemporalLayerID", "TemporalLayerId", "TemporalId", "LayerID", "LayerId"]
        let vals = [0, 1, 2, 5, 7]
        var pts: Int64 = 0
        for k in keys {
            for v in vals {
                pts += 1
                let sem = DispatchSemaphore(value: 0)
                var cbStatus: OSStatus = -1
                let props = [k: NSNumber(value: v)] as CFDictionary
                let stE = VTCompressionSessionEncodeFrame(
                    sess, imageBuffer: pb,
                    presentationTimeStamp: CMTime(value: pts, timescale: 30),
                    duration: CMTime(value: 1, timescale: 30),
                    frameProperties: props, infoFlagsOut: nil) { status, _, _ in
                        cbStatus = status
                        sem.signal()
                    }
                _ = sem.wait(timeout: .now() + 1)
                log("\(k)=\(v) -> stE=\(stE) cb=\(cbStatus)")
            }
        }
        log("=== VT temporal frame-prop probe v12 done ===")
    }

    // v13: scan MVHEVCVideoLayerIDs second value
    static func runLayerIDScan(log: @escaping (String) -> Void) {
        log("=== VT layerID scan v13 ===")
        let attrs: [String: Any] = [kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any]()]
        var pbOpt: CVPixelBuffer?
        guard CVPixelBufferCreate(kCFAllocatorDefault, 320, 240,
                                  kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
                                  attrs as CFDictionary, &pbOpt) == 0, let pb = pbOpt else { return }

        for n in [3, 4, 7, 8, 16, 31, 32, 62] {
            log("--- MVHEVCVideoLayerIDs=[0,\(n)] ---")
            var session: VTCompressionSession?
            let st0 = VTCompressionSessionCreate(
                allocator: kCFAllocatorDefault, width: 320, height: 240,
                codecType: kCMVideoCodecType_HEVC, encoderSpecification: nil,
                imageBufferAttributes: nil, compressedDataAllocator: nil,
                outputCallback: nil, refcon: nil, compressionSessionOut: &session)
            log("create status=\(st0)")
            guard st0 == 0, let sess = session else { continue }
            Self.leakedSessions.append(sess)
            let arr = [0, n].map { NSNumber(value: $0) } as CFArray
            let r = VTSessionSetProperty(sess, key: "MVHEVCVideoLayerIDs" as CFString, value: arr)
            log("set -> \(r)")
            var fired = 0
            var lastStatus: OSStatus = -1
            for i in 0..<3 {
                let sem = DispatchSemaphore(value: 0)
                let stE = VTCompressionSessionEncodeFrame(
                    sess, imageBuffer: pb,
                    presentationTimeStamp: CMTime(value: Int64(i), timescale: 30),
                    duration: CMTime(value: 1, timescale: 30),
                    frameProperties: nil, infoFlagsOut: nil) { status, _, _ in
                        lastStatus = status
                        fired += 1
                        sem.signal()
                    }
                _ = sem.wait(timeout: .now() + 1)
                if stE != 0 { log("frame \(i) EncodeFrame status=\(stE)"); break }
            }
            log("fired=\(fired)/3 lastStatus=\(lastStatus)")
        }
        log("=== v13 done ===")
    }

    // v14: the real key from ave.videoencoder: frameProperties["TemporalID"] and CV attachment "VideoLayerID"
    static func runTemporalID(log: @escaping (String) -> Void) {
        log("=== VT TemporalID probe v14 ===")
        var session: VTCompressionSession?
        let st0 = VTCompressionSessionCreate(
            allocator: kCFAllocatorDefault, width: 320, height: 240,
            codecType: kCMVideoCodecType_HEVC, encoderSpecification: nil,
            imageBufferAttributes: nil, compressedDataAllocator: nil,
            outputCallback: nil, refcon: nil, compressionSessionOut: &session)
        log("create status=\(st0)")
        guard st0 == 0, let sess = session else { return }
        Self.leakedSessions.append(sess)
        let rN = VTSessionSetProperty(sess, key: "NumberOfTemporalLayers" as CFString, value: NSNumber(value: 2))
        let rA = VTSessionSetProperty(sess, key: kVTCompressionPropertyKey_AllowTemporalCompression, value: kCFBooleanTrue)
        _ = VTSessionSetProperty(sess, key: kVTCompressionPropertyKey_RealTime, value: kCFBooleanTrue)
        log("set N=2 -> \(rN) ATC -> \(rA)")

        let attrs: [String: Any] = [kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any]()]
        var pbOpt: CVPixelBuffer?
        guard CVPixelBufferCreate(kCFAllocatorDefault, 320, 240,
                                  kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
                                  attrs as CFDictionary, &pbOpt) == 0, let pb = pbOpt else { return }

        var pts: Int64 = 0
        for v in [0, 1, 2, 3, 5, 7] {
            pts += 1
            let sem = DispatchSemaphore(value: 0)
            var cbStatus: OSStatus = -1
            let props = ["TemporalID": NSNumber(value: v)] as CFDictionary
            let stE = VTCompressionSessionEncodeFrame(
                sess, imageBuffer: pb,
                presentationTimeStamp: CMTime(value: pts, timescale: 30),
                duration: CMTime(value: 1, timescale: 30),
                frameProperties: props, infoFlagsOut: nil) { status, _, _ in
                    cbStatus = status
                    sem.signal()
                }
            _ = sem.wait(timeout: .now() + 1)
            log("frameProps TemporalID=\(v) -> stE=\(stE) cb=\(cbStatus)")
        }

        for v in [0, 1, 2, 5, 7] {
            pts += 1
            CVBufferSetAttachment(pb, "VideoLayerID" as CFString, NSNumber(value: v), .shouldPropagate)
            let sem = DispatchSemaphore(value: 0)
            var cbStatus: OSStatus = -1
            let stE = VTCompressionSessionEncodeFrame(
                sess, imageBuffer: pb,
                presentationTimeStamp: CMTime(value: pts, timescale: 30),
                duration: CMTime(value: 1, timescale: 30),
                frameProperties: nil, infoFlagsOut: nil) { status, _, _ in
                    cbStatus = status
                    sem.signal()
                }
            _ = sem.wait(timeout: .now() + 1)
            log("attachment VideoLayerID=\(v) -> stE=\(stE) cb=\(cbStatus)")
        }
        log("=== v14 done ===")
    }

    // v15: frameProperties["SliceQP"] (number and array forms) -- plugin stores it at its +0x2c
    static func runSliceQP(log: @escaping (String) -> Void) {
        log("=== VT SliceQP probe v15 ===")
        var session: VTCompressionSession?
        let st0 = VTCompressionSessionCreate(
            allocator: kCFAllocatorDefault, width: 320, height: 240,
            codecType: kCMVideoCodecType_HEVC, encoderSpecification: nil,
            imageBufferAttributes: nil, compressedDataAllocator: nil,
            outputCallback: nil, refcon: nil, compressionSessionOut: &session)
        log("create status=\(st0)")
        guard st0 == 0, let sess = session else { return }
        Self.leakedSessions.append(sess)
        let rN = VTSessionSetProperty(sess, key: "NumberOfTemporalLayers" as CFString, value: NSNumber(value: 2))
        let rA = VTSessionSetProperty(sess, key: kVTCompressionPropertyKey_AllowTemporalCompression, value: kCFBooleanTrue)
        _ = VTSessionSetProperty(sess, key: kVTCompressionPropertyKey_RealTime, value: kCFBooleanTrue)
        log("set N=2 -> \(rN) ATC -> \(rA)")

        let attrs: [String: Any] = [kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any]()]
        var pbOpt: CVPixelBuffer?
        guard CVPixelBufferCreate(kCFAllocatorDefault, 320, 240,
                                  kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
                                  attrs as CFDictionary, &pbOpt) == 0, let pb = pbOpt else { return }

        var pts: Int64 = 0
        for v in [0, 1, 2, 3, 5, 7, 25, 51, 100] {
            pts += 1
            let sem = DispatchSemaphore(value: 0)
            var cbStatus: OSStatus = -1
            let props: [String: Any] = ["SliceQP": NSNumber(value: v)]
            let stE = VTCompressionSessionEncodeFrame(
                sess, imageBuffer: pb,
                presentationTimeStamp: CMTime(value: pts, timescale: 30),
                duration: CMTime(value: 1, timescale: 30),
                frameProperties: props as CFDictionary, infoFlagsOut: nil) { status, _, _ in
                    cbStatus = status
                    sem.signal()
                }
            _ = sem.wait(timeout: .now() + 1)
            log("SliceQP=\(v) -> stE=\(stE) cb=\(cbStatus)")
        }
        for v in [1, 2, 7, 51] {
            pts += 1
            let sem = DispatchSemaphore(value: 0)
            var cbStatus: OSStatus = -1
            let props: [String: Any] = ["SliceQP": [NSNumber(value: v)]]
            let stE = VTCompressionSessionEncodeFrame(
                sess, imageBuffer: pb,
                presentationTimeStamp: CMTime(value: pts, timescale: 30),
                duration: CMTime(value: 1, timescale: 30),
                frameProperties: props as CFDictionary, infoFlagsOut: nil) { status, _, _ in
                    cbStatus = status
                    sem.signal()
                }
            _ = sem.wait(timeout: .now() + 1)
            log("SliceQP=[\(v)] -> stE=\(stE) cb=\(cbStatus)")
        }
        log("=== v15 done ===")
    }

    // v16: MVHEVCVideoLayerIDs with more than 2 entries (loop index = layerID in plugin)
    static func runMVHEVCMulti(log: @escaping (String) -> Void) {
        log("=== v16 MVHEVC multi-layerIDs ===")
        let attrs: [String: Any] = [kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any]()]
        var pbOpt: CVPixelBuffer?
        guard CVPixelBufferCreate(kCFAllocatorDefault, 320, 240,
                                  kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
                                  attrs as CFDictionary, &pbOpt) == 0, let pb = pbOpt else { return }

        let combos: [(Int, [Int])] = [(1, [0, 1, 2]), (1, [0, 1, 2, 3, 4, 5]), (2, [0, 1, 2, 3]), (1, [0, 1, 2, 3])]
        for (n, ids) in combos {
            log("--- N=\(n) MVHEVCVideoLayerIDs=\(ids) ---")
            var session: VTCompressionSession?
            let st0 = VTCompressionSessionCreate(
                allocator: kCFAllocatorDefault, width: 320, height: 240,
                codecType: kCMVideoCodecType_HEVC, encoderSpecification: nil,
                imageBufferAttributes: nil, compressedDataAllocator: nil,
                outputCallback: nil, refcon: nil, compressionSessionOut: &session)
            log("create status=\(st0)")
            guard st0 == 0, let sess = session else { continue }
            Self.leakedSessions.append(sess)
            let arr = ids.map { NSNumber(value: $0) } as CFArray
            log("set MVHEVCVideoLayerIDs -> \(VTSessionSetProperty(sess, key: "MVHEVCVideoLayerIDs" as CFString, value: arr))")
            log("set N=\(n) -> \(VTSessionSetProperty(sess, key: "NumberOfTemporalLayers" as CFString, value: NSNumber(value: n)))")
            log("set ATC -> \(VTSessionSetProperty(sess, key: kVTCompressionPropertyKey_AllowTemporalCompression, value: kCFBooleanTrue))")
            _ = VTSessionSetProperty(sess, key: kVTCompressionPropertyKey_RealTime, value: kCFBooleanTrue)

            var fired = 0
            var lastStatus: OSStatus = -1
            for i in 0..<5 {
                let sem = DispatchSemaphore(value: 0)
                let stE = VTCompressionSessionEncodeFrame(
                    sess, imageBuffer: pb,
                    presentationTimeStamp: CMTime(value: Int64(i), timescale: 30),
                    duration: CMTime(value: 1, timescale: 30),
                    frameProperties: nil, infoFlagsOut: nil) { status, _, _ in
                        lastStatus = status
                        fired += 1
                        sem.signal()
                    }
                _ = sem.wait(timeout: .now() + 1)
                if stE != 0 { log("frame \(i) EncodeFrame status=\(stE)"); break }
            }
            log("fired=\(fired)/5 lastStatus=\(lastStatus)")
            log("combo done")
        }
        log("=== v16 done ===")
    }

    // v17: N=1 with 2-entry MVHEVCVideoLayerIDs (index 1 >= bound 1?)
    static func runMVHEVCN1(log: @escaping (String) -> Void) {
        log("=== v17 MVHEVC N=1 ===")
        let attrs: [String: Any] = [kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any]()]
        var pbOpt: CVPixelBuffer?
        guard CVPixelBufferCreate(kCFAllocatorDefault, 320, 240,
                                  kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
                                  attrs as CFDictionary, &pbOpt) == 0, let pb = pbOpt else { return }

        let combos: [(Int, [Int])] = [(1, [0, 1]), (2, [0, 1]), (1, [0]), (2, [0]), (7, [0, 1])]
        for (n, ids) in combos {
            log("--- N=\(n) IDs=\(ids) ---")
            var session: VTCompressionSession?
            let st0 = VTCompressionSessionCreate(
                allocator: kCFAllocatorDefault, width: 320, height: 240,
                codecType: kCMVideoCodecType_HEVC, encoderSpecification: nil,
                imageBufferAttributes: nil, compressedDataAllocator: nil,
                outputCallback: nil, refcon: nil, compressionSessionOut: &session)
            log("create status=\(st0)")
            guard st0 == 0, let sess = session else { continue }
            Self.leakedSessions.append(sess)
            let arr = ids.map { NSNumber(value: $0) } as CFArray
            log("set IDs -> \(VTSessionSetProperty(sess, key: "MVHEVCVideoLayerIDs" as CFString, value: arr))")
            log("set N=\(n) -> \(VTSessionSetProperty(sess, key: "NumberOfTemporalLayers" as CFString, value: NSNumber(value: n)))")
            log("set ATC -> \(VTSessionSetProperty(sess, key: kVTCompressionPropertyKey_AllowTemporalCompression, value: kCFBooleanTrue))")
            _ = VTSessionSetProperty(sess, key: kVTCompressionPropertyKey_RealTime, value: kCFBooleanTrue)

            var fired = 0
            var lastStatus: OSStatus = -1
            for i in 0..<5 {
                let sem = DispatchSemaphore(value: 0)
                let stE = VTCompressionSessionEncodeFrame(
                    sess, imageBuffer: pb,
                    presentationTimeStamp: CMTime(value: Int64(i), timescale: 30),
                    duration: CMTime(value: 1, timescale: 30),
                    frameProperties: nil, infoFlagsOut: nil) { status, _, _ in
                        lastStatus = status
                        fired += 1
                        sem.signal()
                    }
                _ = sem.wait(timeout: .now() + 1)
                if stE != 0 { log("frame \(i) EncodeFrame status=\(stE)"); break }
            }
            log("fired=\(fired)/5 lastStatus=\(lastStatus)")
            log("combo done")
        }
        log("=== v17 done ===")
    }

    // v18: MV-HEVC viewIDs + per-frame LeftRightID
    static func runMVHEVCViews(log: @escaping (String) -> Void) {
        log("=== v18 MVHEVC views ===")
        let attrs: [String: Any] = [kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any]()]
        var pbOpt: CVPixelBuffer?
        guard CVPixelBufferCreate(kCFAllocatorDefault, 320, 240,
                                  kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
                                  attrs as CFDictionary, &pbOpt) == 0, let pb = pbOpt else { return }

        for layout in 0..<2 {
            log("--- layout \(layout) ---")
            var session: VTCompressionSession?
            let st0 = VTCompressionSessionCreate(
                allocator: kCFAllocatorDefault, width: 320, height: 240,
                codecType: kCMVideoCodecType_HEVC, encoderSpecification: nil,
                imageBufferAttributes: nil, compressedDataAllocator: nil,
                outputCallback: nil, refcon: nil, compressionSessionOut: &session)
            log("create status=\(st0)")
            guard st0 == 0, let sess = session else { continue }
            Self.leakedSessions.append(sess)
            let arr01 = [NSNumber(value: 0), NSNumber(value: 1)] as CFArray
            log("set VideoLayerIDs -> \(VTSessionSetProperty(sess, key: "MVHEVCVideoLayerIDs" as CFString, value: arr01))")
            log("set ViewIDs -> \(VTSessionSetProperty(sess, key: "MVHEVCViewIDs" as CFString, value: arr01))")
            if layout == 1 {
                log("set LeftAndRightViewIDs -> \(VTSessionSetProperty(sess, key: "MVHEVCLeftAndRightViewIDs" as CFString, value: arr01))")
            }
            log("set N=1 -> \(VTSessionSetProperty(sess, key: "NumberOfTemporalLayers" as CFString, value: NSNumber(value: 1)))")
            log("set ATC -> \(VTSessionSetProperty(sess, key: kVTCompressionPropertyKey_AllowTemporalCompression, value: kCFBooleanTrue))")
            _ = VTSessionSetProperty(sess, key: kVTCompressionPropertyKey_RealTime, value: kCFBooleanTrue)

            var fired = 0
            var lastStatus: OSStatus = -1
            for i in 0..<8 {
                let sem = DispatchSemaphore(value: 0)
                let lr = i % 2
                let props: [String: Any] = ["LeftRightID": NSNumber(value: lr)]
                let stE = VTCompressionSessionEncodeFrame(
                    sess, imageBuffer: pb,
                    presentationTimeStamp: CMTime(value: Int64(i / 2), timescale: 30),
                    duration: CMTime(value: 1, timescale: 30),
                    frameProperties: props as CFDictionary, infoFlagsOut: nil) { status, _, _ in
                        lastStatus = status
                        fired += 1
                        sem.signal()
                    }
                _ = sem.wait(timeout: .now() + 1)
                if stE != 0 { log("frame \(i) LR=\(lr) EncodeFrame status=\(stE)"); break }
            }
            log("fired=\(fired)/8 lastStatus=\(lastStatus)")
            log("combo done")
        }
        log("=== v18 done ===")
    }

    // v19: multi-image encode with CMTaggedBufferGroup (enters ProcessMultiFrame)
    static func runMultiImage(log: @escaping (String) -> Void) {
        log("=== v19 MultiImage ===")
        var session: VTCompressionSession?
        let st0 = VTCompressionSessionCreate(
            allocator: kCFAllocatorDefault, width: 320, height: 240,
            codecType: kCMVideoCodecType_HEVC, encoderSpecification: nil,
            imageBufferAttributes: nil, compressedDataAllocator: nil,
            outputCallback: nil, refcon: nil, compressionSessionOut: &session)
        log("create status=\(st0)")
        guard st0 == 0, let sess = session else { return }
        Self.leakedSessions.append(sess)
        let arr = [0, 1].map { NSNumber(value: $0) } as CFArray
        log("set VideoLayerIDs -> \(VTSessionSetProperty(sess, key: "MVHEVCVideoLayerIDs" as CFString, value: arr))")
        log("set ViewIDs -> \(VTSessionSetProperty(sess, key: "MVHEVCViewIDs" as CFString, value: arr))")
        log("set LeftRightViewIDs -> \(VTSessionSetProperty(sess, key: "MVHEVCLeftAndRightViewIDs" as CFString, value: arr))")
        _ = VTSessionSetProperty(sess, key: kVTCompressionPropertyKey_RealTime, value: kCFBooleanTrue)

        let attrs: [String: Any] = [kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any]()]
        var pbOpt1: CVPixelBuffer?
        var pbOpt2: CVPixelBuffer?
        _ = CVPixelBufferCreate(kCFAllocatorDefault, 320, 240, kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, attrs as CFDictionary, &pbOpt1)
        _ = CVPixelBufferCreate(kCFAllocatorDefault, 320, 240, kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, attrs as CFDictionary, &pbOpt2)
        guard let pb1 = pbOpt1, let pb2 = pbOpt2 else { log("pb fail"); return }

        var col1: OpaquePointer?
        var col2: OpaquePointer?
        // StereoView tags: category 'eyes'(0x65796573), dataType Flags(7), value 1=left, 2=right
        var tagsL = [CMTagLite(category: 0x65796573, dataType: 7, value: 1)]
        var tagsR = [CMTagLite(category: 0x65796573, dataType: 7, value: 2)]
        let rc1 = tagsL.withUnsafeBufferPointer { buf in
            CMTagCollectionCreate(kCFAllocatorDefault, UnsafeRawPointer(buf.baseAddress), 1, &col1)
        }
        let rc2 = tagsR.withUnsafeBufferPointer { buf in
            CMTagCollectionCreate(kCFAllocatorDefault, UnsafeRawPointer(buf.baseAddress), 1, &col2)
        }
        log("tagCollectionCreate \(rc1) \(rc2)")
        guard let c1 = col1, let c2 = col2 else { return }

        let cols = CFArrayCreateMutable(kCFAllocatorDefault, 2, nil)!
        CFArrayAppendValue(cols, UnsafeRawPointer(c1))
        CFArrayAppendValue(cols, UnsafeRawPointer(c2))
        let bufs = CFArrayCreateMutable(kCFAllocatorDefault, 2, nil)!
        CFArrayAppendValue(bufs, Unmanaged.passUnretained(pb1).toOpaque())
        CFArrayAppendValue(bufs, Unmanaged.passUnretained(pb2).toOpaque())
        var group: OpaquePointer?
        let rg = CMTaggedBufferGroupCreate(kCFAllocatorDefault, cols, bufs, &group)
        log("groupCreate \(rg)")
        guard let g = group else { return }

        var fired = 0
        var lastStatus: OSStatus = -1
        for i in 0..<4 {
            let sem = DispatchSemaphore(value: 0)
            var pts = CMTime(value: Int64(i), timescale: 30)
            var dur = CMTime(value: 1, timescale: 30)
            let stE = VTCompressionSessionEncodeMultiImageFrameWithOutputHandler(
                sess, g, &pts, &dur, nil, nil) { status, _, _ in
                    lastStatus = status
                    fired += 1
                    sem.signal()
                }
            _ = sem.wait(timeout: .now() + 1)
            if stE != 0 { log("frame \(i) MultiImage status=\(stE)"); break }
        }
        log("fired=\(fired)/4 lastStatus=\(lastStatus)")
        log("=== v19 done ===")
    }
}
