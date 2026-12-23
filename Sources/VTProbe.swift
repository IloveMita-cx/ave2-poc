import Foundation
import VideoToolbox
import CoreMedia
import CoreVideo

final class VTProbe {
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
}
