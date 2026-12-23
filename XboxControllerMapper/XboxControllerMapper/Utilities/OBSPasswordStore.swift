import Foundation

/// Moves OBS passwords between the Keychain and the reference saved in config.json.
///
/// The models hold only the password, so a reference whose password couldn't be
/// read (locked Keychain, access denied after an update) is remembered here and
/// written back. Otherwise the next save of anything in the config would drop it.
nonisolated enum OBSPasswordStore {
	private struct Entry {
		var reference: String
		/// A command for this URL was loaded without its password. Stays set for
		/// the session: re-entering the password in one command must not make
		/// another one for the same URL lose its reference. The cost is that a
		/// password cleared in that session comes back.
		var isUnreadable: Bool
	}

	private static let lock = NSLock()
	private nonisolated(unsafe) static var entries: [String: Entry] = [:]

	/// The password for a value read from the config. Plaintext from old
	/// versions is returned as is and moves to the Keychain on the next save.
	static func password(forStored stored: String?, url: String) -> String? {
		guard let stored, KeychainService.isKeychainReference(stored) else { return stored }
		let password = KeychainService.retrievePassword(key: stored)
		lock.withLock {
			let known = entries[url]
			entries[url] = Entry(
				reference: password == nil ? known?.reference ?? stored : stored,
				isUnreadable: password == nil || known?.isUnreadable == true
			)
		}
		return password
	}

	/// Stores the password and returns the reference to save, never the password.
	static func reference(forSaving password: String?, url: String) -> String? {
		guard let password, !password.isEmpty else {
			return lock.withLock { entries[url].flatMap { $0.isUnreadable ? $0.reference : nil } }
		}
		let key = KeychainService.stableKey(for: "obs-websocket:\(url)")
		guard KeychainService.storePassword(password, key: key) != nil else {
			NSLog("[OBSPasswordStore] Keychain store failed; the password is not written to the config")
			return lock.withLock { entries[url]?.reference }
		}
		lock.withLock {
			entries[url] = Entry(reference: key, isUnreadable: entries[url]?.isUnreadable == true)
		}
		return key
	}

	/// The password to connect with. Tries the Keychain again if it couldn't be
	/// read when the config was loaded.
	static func passwordForConnecting(_ password: String?, url: String) -> String? {
		if let password, !password.isEmpty { return password }
		guard let reference = reference(forSaving: nil, url: url) else { return nil }
		return KeychainService.retrievePassword(key: reference)
	}
}
