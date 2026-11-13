import Foundation
import IOKit.hid

// Exact-device HID capture for the Microsoft Surface Dial (BLE 0x045E:0x091B).
// Usage: swift Scripts/probe-surface-dial.swift [seconds] [--exclusive]
// Default shared capture leaves the Dial's native macOS behavior intact.
let duration = Double(CommandLine.arguments.dropFirst().first ?? "60") ?? 60
let options = CommandLine.arguments.contains("--exclusive")
    ? IOOptionBits(kIOHIDOptionsTypeSeizeDevice) : IOOptionBits(kIOHIDOptionsTypeNone)
let started = Date()
func emit(_ fields: [String: Any]) {
    var record = fields
    record["seconds"] = (Date().timeIntervalSince(started) * 1000).rounded() / 1000
    guard let data = try? JSONSerialization.data(withJSONObject: record, options: [.sortedKeys]) else { return }
    FileHandle.standardOutput.write(data)
    FileHandle.standardOutput.write(Data([10]))
}

let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
IOHIDManagerSetDeviceMatching(manager, [
    kIOHIDVendorIDKey as String: 0x045E,
    kIOHIDProductIDKey as String: 0x091B,
] as CFDictionary)
IOHIDManagerRegisterDeviceMatchingCallback(manager, { _, result, _, device in
    var fields: [String: Any] = ["event": "connected", "result": result]
    for key in [kIOHIDProductKey, kIOHIDManufacturerKey, kIOHIDTransportKey, kIOHIDVendorIDKey,
                kIOHIDProductIDKey, kIOHIDVersionNumberKey, kIOHIDPrimaryUsagePageKey,
                kIOHIDPrimaryUsageKey, kIOHIDMaxInputReportSizeKey, kIOHIDMaxOutputReportSizeKey,
                kIOHIDMaxFeatureReportSizeKey] {
        if let value = IOHIDDeviceGetProperty(device, key as CFString) { fields[key] = value }
    }
    if let descriptor = IOHIDDeviceGetProperty(device, kIOHIDReportDescriptorKey as CFString) as? Data {
        fields["descriptor"] = descriptor.map { String(format: "%02x", $0) }.joined()
    }
    if let elements = IOHIDDeviceCopyMatchingElements(device, nil, 0) as? [IOHIDElement] {
        fields["elements"] = elements.map { element -> String in
            String(format: "type=%d page=0x%04X usage=0x%04X report=%d size=%d count=%d min=%d max=%d",
                   IOHIDElementGetType(element).rawValue, IOHIDElementGetUsagePage(element),
                   IOHIDElementGetUsage(element), IOHIDElementGetReportID(element),
                   IOHIDElementGetReportSize(element), IOHIDElementGetReportCount(element),
                   IOHIDElementGetLogicalMin(element), IOHIDElementGetLogicalMax(element))
        }
    }
    emit(fields)
}, nil)
IOHIDManagerRegisterDeviceRemovalCallback(manager, { _, result, _, _ in
    emit(["event": "disconnected", "result": result])
}, nil)
IOHIDManagerRegisterInputReportCallback(manager, { _, result, _, type, reportID, report, length in
    let bytes = Array(UnsafeBufferPointer(start: report, count: length))
    emit(["event": "report", "result": result, "type": type.rawValue, "reportID": reportID,
          "hex": bytes.map { String(format: "%02x", $0) }.joined(separator: " ")])
}, nil)
IOHIDManagerRegisterInputValueCallback(manager, { _, _, _, value in
    let element = IOHIDValueGetElement(value)
    emit(["event": "value", "page": String(format: "0x%04X", IOHIDElementGetUsagePage(element)),
          "usage": String(format: "0x%04X", IOHIDElementGetUsage(element)),
          "report": IOHIDElementGetReportID(element), "value": IOHIDValueGetIntegerValue(value)])
}, nil)
IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetCurrent(), CFRunLoopMode.defaultMode.rawValue)
let result = IOHIDManagerOpen(manager, options)
emit(["event": "open", "result": result, "exclusive": options != 0,
      "inputMonitoringAccess": IOHIDCheckAccess(kIOHIDRequestTypeListenEvent).rawValue])
guard result == kIOReturnSuccess else {
    NSLog("Surface Dial capture failed: 0x%08X", result)
    exit(1)
}
defer {
    IOHIDManagerUnscheduleFromRunLoop(manager, CFRunLoopGetCurrent(), CFRunLoopMode.defaultMode.rawValue)
    IOHIDManagerClose(manager, options)
}
NSLog("Surface Dial capture ready; bounded to %.0f seconds", duration)
RunLoop.current.run(until: Date().addingTimeInterval(min(max(duration, 1), 1800)))
emit(["event": "finished"])
