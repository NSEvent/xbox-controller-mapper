import AppKit

/// Puts text on the clipboard for a synthetic Cmd+V and later puts the user's
/// clipboard back. Pastes can overlap (a second quick-text fires before the
/// first one's restore), so the snapshot is taken once per burst: snapshotting
/// on every paste would save the previous snippet as "the user's clipboard".
/// The restore runs when the last outstanding paste ends, and only if nothing
/// else wrote to the clipboard after our last write.
///
/// Every paste feature (on-screen keyboard, Type Text mappings, script
/// `paste()`) goes through `shared`, so a paste from one feature inside
/// another's restore window can't save that feature's snippet as the user's
/// clipboard. Thread-safe.
nonisolated final class ClipboardRestoreSession: @unchecked Sendable {
	static let shared = ClipboardRestoreSession()

	private let pasteboard: NSPasteboard
	private let lock = NSLock()
	/// Held from a paste's clipboard write through its Cmd+V, so a paste on
	/// another queue can't replace the text before it is pasted.
	private let pasteLock = NSLock()
	private var outstandingPastes = 0
	private var snapshot: [NSPasteboardItem]?
	private var lastWrittenChangeCount: Int?

	init(pasteboard: NSPasteboard = .general) {
		self.pasteboard = pasteboard
	}

	/// Writes `text`, waits for the pasteboard server to propagate it, runs
	/// `postPaste` (the synthetic Cmd+V), and restores the user's clipboard
	/// `restoreAfter` seconds later without blocking the caller for it.
	func paste(
		_ text: String,
		propagationDelay: TimeInterval = 0.05,
		restoreAfter: TimeInterval = 0.3,
		postPaste: () -> Void
	) {
		pasteLock.lock()
		beginPaste(text)
		Thread.sleep(forTimeInterval: propagationDelay)
		postPaste()
		pasteLock.unlock()
		DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + restoreAfter) { [self] in
			endPaste()
		}
	}

	/// Writes `text` for pasting. Pair every call with `endPaste()`.
	func beginPaste(_ text: String) {
		lock.lock()
		defer { lock.unlock() }
		// First paste of a burst, or someone copied something mid-burst: that
		// content is what the user expects back.
		if outstandingPastes == 0 || pasteboard.changeCount != lastWrittenChangeCount {
			snapshot = (pasteboard.pasteboardItems ?? []).map { original in
				let copy = NSPasteboardItem()
				for type in original.types {
					if let data = original.data(forType: type) { copy.setData(data, forType: type) }
				}
				return copy
			}
		}
		outstandingPastes += 1
		pasteboard.clearContents()
		pasteboard.setString(text, forType: .string)
		lastWrittenChangeCount = pasteboard.changeCount
	}

	/// Call once the target app has had time to consume the paste.
	func endPaste() {
		lock.lock()
		defer { lock.unlock() }
		guard outstandingPastes > 0 else { return }
		outstandingPastes -= 1
		guard outstandingPastes == 0 else { return }
		defer {
			snapshot = nil
			lastWrittenChangeCount = nil
		}
		guard pasteboard.changeCount == lastWrittenChangeCount, let snapshot else { return }
		pasteboard.clearContents()
		if !snapshot.isEmpty { pasteboard.writeObjects(snapshot) }
	}
}
