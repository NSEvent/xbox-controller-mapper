import Foundation
import IOKit.hid

// Read-only HID++ 2.0 probe for Logitech MX Master 3 / 3S. Sends only "get"
// requests (feature lookup, control info, current DPI / wheel modes); never
// diverts or changes device state. Opens the device shared, not seized.
// Usage: swift Scripts/probe-mx-master.swift [--listen seconds]
let listenSeconds = CommandLine.arguments.firstIndex(of: "--listen")
    .flatMap { CommandLine.arguments.dropFirst($0 + 1).first }
    .flatMap(Double.init) ?? 0

final class Probe {
    let device: IOHIDDevice
    let deviceIndex: UInt8
    var buffer = [UInt8](repeating: 0, count: 64)
    var responses: [[UInt8]] = []

    init(device: IOHIDDevice, deviceIndex: UInt8) {
        self.device = device
        self.deviceIndex = deviceIndex
    }

    func request(feature: UInt8, function: UInt8, params: [UInt8] = []) -> [UInt8]? {
        var report = [UInt8](repeating: 0, count: 20)
        report[0] = 0x11
        report[1] = deviceIndex
        report[2] = feature
        report[3] = (function << 4) | 0x0A
        for (offset, byte) in params.prefix(16).enumerated() { report[4 + offset] = byte }
        responses.removeAll()
        let result = report.withUnsafeBufferPointer {
            IOHIDDeviceSetReport(device, kIOHIDReportTypeOutput, 0x11, $0.baseAddress!, 20)
        }
        guard result == kIOReturnSuccess else {
            print(String(format: "  setReport failed 0x%08X", result))
            return nil
        }
        let deadline = Date().addingTimeInterval(1)
        while Date() < deadline {
            CFRunLoopRunInMode(.defaultMode, 0.02, true)
            if let match = responses.first(where: {
                $0.count >= 4 && ($0[2] == feature || $0[2] == 0xFF) && ($0[3] & 0x0F) == 0x0A
            }) {
                if match[2] == 0xFF {
                    print(String(format: "  HID++ error 0x%02X", match.count > 5 ? match[5] : 0))
                    return nil
                }
                return Array(match.dropFirst(4))
            }
        }
        print("  timeout")
        return nil
    }

    func featureIndex(_ id: UInt16) -> UInt8? {
        guard let reply = request(feature: 0, function: 0, params: [UInt8(id >> 8), UInt8(id & 0xFF)]),
              reply[0] != 0 else { return nil }
        return reply[0]
    }
}

func hex(_ bytes: ArraySlice<UInt8>) -> String { bytes.map { String(format: "%02x", $0) }.joined(separator: " ") }
func u16(_ b: [UInt8], _ i: Int) -> Int { Int(b[i]) << 8 | Int(b[i + 1]) }

let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
IOHIDManagerSetDeviceMatching(manager, [kIOHIDVendorIDKey as String: 0x046D] as CFDictionary)
IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetCurrent(), CFRunLoopMode.defaultMode.rawValue)
IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone))

let devices = (IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice>) ?? []
for device in devices {
    let name = IOHIDDeviceGetProperty(device, kIOHIDProductKey as CFString) as? String ?? "?"
    let pid = IOHIDDeviceGetProperty(device, kIOHIDProductIDKey as CFString) as? Int ?? 0
    let transport = IOHIDDeviceGetProperty(device, kIOHIDTransportKey as CFString) as? String ?? "?"
    let pairs = IOHIDDeviceGetProperty(device, kIOHIDDeviceUsagePairsKey as CFString) as? [[String: Int]] ?? []
    let hasHIDPP = pairs.contains { $0[kIOHIDDeviceUsagePageKey] == 0xFF43 || $0[kIOHIDDeviceUsagePageKey] == 0xFF00 }
    print(String(format: "%@ pid=0x%04X transport=%@ hid++=%@", name, pid, transport, hasHIDPP ? "yes" : "no"))
    guard hasHIDPP else { continue }

    // Direct BLE/BT devices answer on index 0xFF; receivers use 1...6.
    let probe = Probe(device: device, deviceIndex: transport.contains("Bluetooth") ? 0xFF : 0x01)
    let context = Unmanaged.passUnretained(probe).toOpaque()
    IOHIDDeviceRegisterInputReportCallback(device, &probe.buffer, probe.buffer.count, { context, _, _, _, _, report, length in
        let probe = Unmanaged<Probe>.fromOpaque(context!).takeUnretainedValue()
        let bytes = Array(UnsafeBufferPointer(start: report, count: length))
        if bytes.first == 0x11 || bytes.first == 0x10 {
            probe.responses.append(bytes)
            if listenSeconds > 0 { print("  in:", hex(bytes[...])) }
        }
    }, context)
    IOHIDDeviceScheduleWithRunLoop(device, CFRunLoopGetCurrent(), CFRunLoopMode.defaultMode.rawValue)

    guard let ping = probe.request(feature: 0, function: 1, params: [0, 0, 0x5A]) else { continue }
    print("  protocol \(ping[0]).\(ping[1])")

    let features: [(UInt16, String)] = [
        (0x0005, "DEVICE_NAME"), (0x1B04, "REPROG_CONTROLS_V4"), (0x2110, "SMART_SHIFT"),
        (0x2111, "SMART_SHIFT_ENHANCED"), (0x2121, "HIRES_WHEEL"), (0x2150, "THUMB_WHEEL"),
        (0x2201, "ADJUSTABLE_DPI"), (0x2202, "EXTENDED_DPI"), (0x1004, "UNIFIED_BATTERY"),
    ]
    var index: [UInt16: UInt8] = [:]
    for (id, label) in features {
        let found = probe.featureIndex(id)
        index[id] = found
        print(String(format: "  0x%04X %@ -> %@", id, label, found.map { String($0) } ?? "absent"))
    }

    if let reprog = index[0x1B04], let count = probe.request(feature: reprog, function: 0)?.first {
        print("  controls: \(count)")
        for i in 0..<count {
            guard let info = probe.request(feature: reprog, function: 1, params: [i]) else { continue }
            let cid = u16(info, 0)
            let reporting = probe.request(feature: reprog, function: 2, params: [info[0], info[1]])
            print(String(format: "    cid=0x%04X tid=0x%04X flags=0x%02X pos=%d group=%d gmask=0x%02X addl=0x%02X reporting=%@",
                         cid, u16(info, 2), info[4], info[5], info[6], info[7], info[8],
                         reporting.map { hex($0.prefix(6)) } ?? "?"))
        }
    }
    if let dpi = index[0x2201] {
        if let current = probe.request(feature: dpi, function: 2, params: [0]) {
            print("  dpi current=\(u16(current, 1)) default=\(u16(current, 3))")
        }
        if let list = probe.request(feature: dpi, function: 1, params: [0]) { print("  dpi list:", hex(list[...])) }
    }
    if let wheel = index[0x2121] {
        if let cap = probe.request(feature: wheel, function: 0) { print("  wheel capability:", hex(cap.prefix(4))) }
        if let mode = probe.request(feature: wheel, function: 1) { print(String(format: "  wheel mode=0x%02X", mode[0])) }
    }
    if let thumb = index[0x2150] {
        if let info = probe.request(feature: thumb, function: 0) { print("  thumb info:", hex(info.prefix(10))) }
        if let status = probe.request(feature: thumb, function: 1) { print("  thumb status:", hex(status.prefix(4))) }
    }
    if let shift = index[0x2111] ?? index[0x2110] {
        if let status = probe.request(feature: shift, function: index[0x2111] != nil ? 1 : 0) {
            print("  smartshift status:", hex(status.prefix(4)))
        }
    }
    if listenSeconds > 0 {
        print("  listening \(listenSeconds)s for unsolicited HID++ reports…")
        CFRunLoopRunInMode(.defaultMode, listenSeconds, false)
    }
}
