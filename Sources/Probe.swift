import Foundation
import Darwin

// IOKit typedefs (all mach_port_t)
typealias io_object_t = mach_port_t
typealias io_service_t = mach_port_t
typealias io_connect_t = mach_port_t
typealias io_iterator_t = mach_port_t
typealias io_registry_entry_t = mach_port_t

// ---- IOKit C API (declared via @_silgen_name; iOS Swift has no IOKit module) ----

@_silgen_name("IOServiceMatching")
func IOServiceMatching(_ name: UnsafePointer<CChar>) -> CFMutableDictionary?

@_silgen_name("IOServiceGetMatchingServices")
func IOServiceGetMatchingServices(_ masterPort: mach_port_t, _ matching: CFDictionary?, _ existing: UnsafeMutablePointer<io_iterator_t>) -> kern_return_t

@_silgen_name("IOIteratorNext")
func IOIteratorNext(_ iterator: io_iterator_t) -> io_object_t

@_silgen_name("IOObjectRelease")
func IOObjectRelease(_ object: io_object_t) -> kern_return_t

@_silgen_name("IOServiceOpen")
func IOServiceOpen(_ service: io_service_t, _ owningTask: task_port_t, _ type: UInt32, _ connection: UnsafeMutablePointer<io_connect_t>) -> kern_return_t

@_silgen_name("IOServiceClose")
func IOServiceClose(_ connect: io_connect_t) -> kern_return_t

@_silgen_name("IOConnectCallStructMethod")
func IOConnectCallStructMethod(_ connection: mach_port_t, _ selector: UInt32, _ inputStruct: UnsafeRawPointer?, _ inputStructCnt: Int, _ outputStruct: UnsafeMutableRawPointer?, _ outputStructCnt: UnsafeMutablePointer<Int>?) -> kern_return_t

@_silgen_name("IOObjectGetClass")
func IOObjectGetClass(_ object: io_object_t, _ className: UnsafeMutablePointer<CChar>?) -> kern_return_t

@_silgen_name("IORegistryEntryGetName")
func IORegistryEntryGetName(_ entry: io_registry_entry_t, _ name: UnsafeMutablePointer<CChar>?) -> kern_return_t

// ------------------------------------------------------------------------------

final class Probe: ObservableObject {
    @Published var logs: [String] = []

    func log(_ s: String) { logs.append(s) }

    private func className(_ obj: io_object_t) -> String {
        var buf = [CChar](repeating: 0, count: 128)
        IOObjectGetClass(obj, &buf)
        return String(cString: buf)
    }

    private func regName(_ obj: io_object_t) -> String {
        var buf = [CChar](repeating: 0, count: 128)
        IORegistryEntryGetName(obj, &buf)
        return String(cString: buf)
    }

    func run() {
        logs.removeAll()
        log("=== AVE2 probe ===")

        var iter: io_iterator_t = 0
        let krAll = IOServiceGetMatchingServices(0, nil, &iter)
        log(String(format: "all services: kr=0x%x", UInt32(bitPattern: krAll)))
        if krAll == KERN_SUCCESS {
            var n = 0
            var svc = IOIteratorNext(iter)
            while svc != 0 && n < 2000 {
                let cls = className(svc)
                let nm = regName(svc)
                if cls.contains("AVE") || nm.contains("ave") || nm.contains("AVE") {
                    log("svc name=\(nm) class=\(cls)")
                    probe(svc)
                }
                IOObjectRelease(svc)
                svc = IOIteratorNext(iter)
                n += 1
            }
            IOObjectRelease(iter)
        } else {
            for cls in ["AppleAVE2Driver", "AppleAVE2", "ave2"] {
                let m = IOServiceMatching(cls)
                var it2: io_iterator_t = 0
                let r = IOServiceGetMatchingServices(0, m, &it2)
                log("match \(cls): kr=0x\(String(UInt32(bitPattern: r), radix: 16))")
                if r == KERN_SUCCESS {
                    var s2 = IOIteratorNext(it2)
                    while s2 != 0 {
                        log("  svc name=\(regName(s2)) class=\(className(s2))")
                        probe(s2)
                        IOObjectRelease(s2)
                        s2 = IOIteratorNext(it2)
                    }
                    IOObjectRelease(it2)
                }
            }
        }
        log("=== done ===")
    }

    private func probe(_ svc: io_service_t) {
        for t in UInt32(1)...UInt32(5) {
            var conn: io_connect_t = 0
            let r = IOServiceOpen(svc, mach_task_self_, t, &conn)
            log(String(format: "  IOServiceOpen(type=%u) -> 0x%x", t, UInt32(bitPattern: r)))
            if r == KERN_SUCCESS {
                callSelectors(conn)
                IOServiceClose(conn)
                return
            }
        }
    }

    private func callSelectors(_ conn: io_connect_t) {
        let specs: [(UInt32, Int, Int)] = [
            (1, 0x768, 0x38), (2, 0x28, 0x20), (3, 0x38, 0x20),
            (4, 0x12c10, 0x20), (5, 0x12c20, 0x150),
            (6, 0x30, 0x20), (7, 0x30, 0x20), (8, 0x30, 0x20)
        ]
        for (sel, inSize, outSize) in specs {
            var input = [UInt8](repeating: 0, count: inSize)
            var output = [UInt8](repeating: 0, count: outSize)
            var outSizeVar = outSize
            let kr: kern_return_t = input.withUnsafeBytes { inRaw in
                output.withUnsafeMutableBytes { outRaw in
                    IOConnectCallStructMethod(conn, sel, inRaw.baseAddress, inSize, outRaw.baseAddress, &outSizeVar)
                }
            }
            log(String(format: "  sel %u (in=0x%x out=0x%x) -> 0x%x outSize=%d",
                       sel, inSize, outSize, UInt32(bitPattern: kr), outSizeVar))
        }
    }
}
