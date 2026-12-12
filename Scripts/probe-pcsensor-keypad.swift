import Foundation
import IOKit.hid
import IOKit.hidsystem

// Exact-device HID capture for the PCsensor MK321U 3-key keypad (3553:C011).
// Usage: swift Scripts/probe-pcsensor-keypad.swift [seconds] [--no-block]
// While running, the keypad's native keyboard output is disabled on its own
// HID services only (TN2450 UserKeyMapping → Keyboard Undefined) and restored
// on exit, so presses cannot type into the frontmost app.
let vendorID = 0x3553, productID = 0xC011
let duration = Double(CommandLine.arguments.dropFirst().first ?? "60") ?? 60
let blockNative = !CommandLine.arguments.contains("--no-block")
let started = Date()

func emit(_ fields: [String: Any]) {
	var record = fields
	record["t"] = (Date().timeIntervalSince(started) * 1000).rounded() / 1000
	guard let data = try? JSONSerialization.data(withJSONObject: record, options: [.sortedKeys]) else { return }
	FileHandle.standardOutput.write(data)
	FileHandle.standardOutput.write(Data([10]))
}

// MARK: Native key blocking (exact services only)

typealias Map = [[String: UInt64]]
let srcKey = "HIDKeyboardModifierMappingSrc", dstKey = "HIDKeyboardModifierMappingDst"
let client = IOHIDEventSystemClientCreateSimpleClient(kCFAllocatorDefault)
var leases: [(IOHIDServiceClient, Map)] = []

func restoreNative() {
	for (service, previous) in leases {
		let ok = IOHIDServiceClientSetProperty(service, "UserKeyMapping" as CFString, previous as CFArray)
		emit(["event": "restore", "ok": ok, "entries": previous.count])
	}
	leases.removeAll()
}

func blockNativeKeys() {
	let services = IOHIDEventSystemClientCopyServices(client) as? [IOHIDServiceClient] ?? []
	for service in services {
		guard (IOHIDServiceClientCopyProperty(service, "VendorID" as CFString) as? Int) == vendorID,
			  (IOHIDServiceClientCopyProperty(service, "ProductID" as CFString) as? Int) == productID,
			  IOHIDServiceClientConformsTo(service, 1, 6) != 0 else { continue }
		let previous = IOHIDServiceClientCopyProperty(service, "UserKeyMapping" as CFString) as? Map ?? []
		let sources = (0x04...0xE7).map { UInt64($0) | 0x700000000 }
		let blocked = previous.filter { !Set(sources).contains($0[srcKey] ?? 0) }
			+ sources.map { [srcKey: $0, dstKey: 0x700000000] }
		let ok = IOHIDServiceClientSetProperty(service, "UserKeyMapping" as CFString, blocked as CFArray)
		leases.append((service, previous))
		emit(["event": "block", "ok": ok, "previousEntries": previous.count])
	}
}

for sig in [SIGINT, SIGTERM, SIGHUP] {
	signal(sig) { _ in restoreNative(); exit(130) }
}

// MARK: Capture

let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
IOHIDManagerSetDeviceMatching(manager, [
	kIOHIDVendorIDKey as String: vendorID,
	kIOHIDProductIDKey as String: productID,
] as CFDictionary)

func usageLabel(_ device: IOHIDDevice) -> String {
	let page = IOHIDDeviceGetProperty(device, kIOHIDPrimaryUsagePageKey as CFString) as? Int ?? -1
	let usage = IOHIDDeviceGetProperty(device, kIOHIDPrimaryUsageKey as CFString) as? Int ?? -1
	let maxIn = IOHIDDeviceGetProperty(device, kIOHIDMaxInputReportSizeKey as CFString) as? Int ?? -1
	return "\(page)/\(usage)/in\(maxIn)"
}

var buffers: [UnsafeMutablePointer<UInt8>] = []
IOHIDManagerRegisterDeviceMatchingCallback(manager, { _, _, _, device in
	let label = usageLabel(device)
	var result = IOHIDDeviceOpen(device, IOOptionBits(kIOHIDOptionsTypeSeizeDevice))
	var mode = "exclusive"
	if result != kIOReturnSuccess {
		let seizeResult = result
		result = IOHIDDeviceOpen(device, IOOptionBits(kIOHIDOptionsTypeNone))
		mode = "shared(seize=\(String(format: "0x%08X", seizeResult)))"
	}
	emit(["event": "open", "iface": label, "mode": mode, "result": String(format: "0x%08X", result)])
	guard result == kIOReturnSuccess else { return }
	let size = max(64, IOHIDDeviceGetProperty(device, kIOHIDMaxInputReportSizeKey as CFString) as? Int ?? 64)
	let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: size)
	buffer.initialize(repeating: 0, count: size)
	buffers.append(buffer)
	let ctx = Unmanaged.passRetained(label as NSString).toOpaque()
	IOHIDDeviceRegisterInputReportCallback(device, buffer, size, { ctx, result, _, type, reportID, report, length in
		let label = Unmanaged<NSString>.fromOpaque(ctx!).takeUnretainedValue() as String
		let bytes = Array(UnsafeBufferPointer(start: report, count: length))
		emit(["event": "report", "iface": label, "id": reportID, "type": type.rawValue,
			  "hex": bytes.map { String(format: "%02x", $0) }.joined(separator: " ")])
	}, ctx)
	IOHIDDeviceScheduleWithRunLoop(device, CFRunLoopGetCurrent(), CFRunLoopMode.defaultMode.rawValue)
}, nil)
IOHIDManagerRegisterDeviceRemovalCallback(manager, { _, _, _, device in
	emit(["event": "disconnected", "iface": usageLabel(device)])
}, nil)
IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetCurrent(), CFRunLoopMode.defaultMode.rawValue)
emit(["event": "start", "inputMonitoring": IOHIDCheckAccess(kIOHIDRequestTypeListenEvent).rawValue, "block": blockNative])
if blockNative { blockNativeKeys() }
NSLog("PCsensor keypad capture ready; bounded to %.0f seconds", duration)
RunLoop.current.run(until: Date().addingTimeInterval(min(max(duration, 1), 3600)))
restoreNative()
emit(["event": "finished"])
