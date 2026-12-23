import XCTest
@testable import ControllerKeys

/// OBS passwords live in the Keychain and config.json only holds a reference.
/// Both encoders (system command and macro step) must keep that promise.
final class OBSPasswordPersistenceTests: XCTestCase {
	private var originalBackend: KeychainService.Backend!
	private let secret = "correct horse"
	private let url = "ws://192.168.1.10:4455"

	override func setUp() {
		super.setUp()
		originalBackend = KeychainService.backend
		KeychainService.backend = .inMemory()
	}

	override func tearDown() {
		KeychainService.backend = originalBackend
		super.tearDown()
	}

	func testPasswordIsNeverWrittenToTheConfigEvenWhenTheKeychainFails() throws {
		for failing in [false, true] {
			if failing { KeychainService.backend.store = { _, _, _ in nil } }
			for json in [try encode(command(url)), try encode(step(url))] {
				XCTAssertFalse(json.contains(secret), "keychain failing=\(failing): \(json)")
				XCTAssertTrue(json.contains("StartRecord"), "the rest of the command must survive")
			}
		}
	}

	func testRepeatedSavesReuseOneKeychainItem() throws {
		var keys = Set<String>()
		let store = KeychainService.backend.store
		KeychainService.backend.store = { password, key, service in
			keys.insert(key)
			return store(password, key, service)
		}
		for _ in 0..<3 {
			_ = try encode(command(url))
			_ = try encode(step(url))
		}
		XCTAssertEqual(keys.count, 1, "each save must not leave another Keychain item behind")
	}

	/// Configs saved by 2.12.6 and earlier hold a key from a weaker hash. They
	/// must keep working and move to the new key on the next save.
	func testReferencesSavedByOlderVersionsStillLoad() throws {
		let oldKey = "2060a020-c0a0-0040-6020-e0804060a060"
		KeychainService.storePassword(secret, key: oldKey)
		let saved = try encode(try decode(configJSON(password: oldKey)))
		XCTAssertEqual(try password(in: saved), secret)
		XCTAssertFalse(saved.contains(oldKey))
	}

	func testLegacyPlaintextMovesToTheKeychainOnTheNextSave() throws {
		let saved = try encode(try decode(configJSON(password: secret)))
		XCTAssertFalse(saved.contains(secret))
		XCTAssertEqual(try password(in: saved), secret)
	}

	func testDifferentOBSHostsKeepDifferentPasswords() throws {
		let first = try encode(command("ws://192.168.1.10:4455", password: "first"))
		let second = try encode(command("ws://192.168.1.18:4455", password: "second"))
		XCTAssertEqual(try password(in: first), "first")
		XCTAssertEqual(try password(in: second), "second")
		let keys = Set((0..<256).map { KeychainService.stableKey(for: "obs-websocket:ws://192.168.1.\($0):4455") })
		XCTAssertEqual(keys.count, 256)
		XCTAssertTrue(keys.allSatisfy(KeychainService.isKeychainReference))
	}

	// MARK: - Keychain temporarily unavailable

	/// A locked Keychain, or access denied after an update, must not make the
	/// next save of the config forget the password.
	func testSavingWhileTheKeychainIsUnreadableKeepsTheReference() throws {
		let url = "ws://unreadable.local:4455"
		let commandJSON = try encode(command(url)), stepJSON = try encode(step(url))
		let (resavedCommand, resavedStep) = try withUnreadableKeychain {
			(try encode(try decode(commandJSON)),
			 try encode(try JSONDecoder().decode(MacroStep.self, from: Data(stepJSON.utf8))))
		}
		XCTAssertEqual(try password(in: resavedCommand), secret)
		XCTAssertEqual(try JSONDecoder().decode(MacroStep.self, from: Data(resavedStep.utf8)), step(url))
	}

	func testPasswordIsReadAgainWhenConnecting() throws {
		let url = "ws://retry.local:4455"
		let saved = try encode(command(url))
		let loaded = try withUnreadableKeychain { try decode(saved) }
		guard case .obsWebSocket(_, let password, _, _) = loaded else { return XCTFail("wrong command") }
		XCTAssertNil(password)
		XCTAssertEqual(OBSPasswordStore.passwordForConnecting(password, url: url), secret)
	}

	func testNewPasswordReplacesAnUnreadableOne() throws {
		let url = "ws://replace.local:4455"
		let saved = try encode(command(url))
		_ = try withUnreadableKeychain { try decode(saved) }
		XCTAssertEqual(try password(in: try encode(command(url, password: "new"))), "new")
	}

	func testFailedStoreKeepsTheReferenceItAlreadyHad() throws {
		let url = "ws://store-fails.local:4455"
		let loaded = try decode(try encode(command(url)))
		KeychainService.backend.store = { _, _, _ in nil }
		let resaved = try encode(loaded)
		XCTAssertFalse(resaved.contains(secret))
		XCTAssertEqual(try password(in: resaved), secret)
	}

	func testCommandsWithoutAPasswordNeverGainOne() throws {
		let url = "ws://open.local:4455"
		XCTAssertFalse(try encode(command(url, password: nil)).contains("password"))
		// Clearing a password that loaded normally removes it.
		_ = try decode(try encode(command(url)))
		XCTAssertFalse(try encode(command(url, password: nil)).contains("password"))
		XCTAssertNil(OBSPasswordStore.passwordForConnecting(nil, url: url))
	}

	// MARK: - Helpers

	private func withUnreadableKeychain<T>(_ body: () throws -> T) rethrows -> T {
		let retrieve = KeychainService.backend.retrieve
		KeychainService.backend.retrieve = { _, _ in nil }
		defer { KeychainService.backend.retrieve = retrieve }
		return try body()
	}

	private func configJSON(password: String) -> String {
		#"{"type":"obsWebSocket","url":"\#(url)","password":"\#(password)","requestType":"StartRecord"}"#
	}

	private func decode(_ json: String) throws -> SystemCommand {
		try JSONDecoder().decode(SystemCommand.self, from: Data(json.utf8))
	}

	private func command(_ url: String, password: String? = "correct horse") -> SystemCommand {
		.obsWebSocket(url: url, password: password, requestType: "StartRecord", requestData: nil)
	}

	private func step(_ url: String) -> MacroStep {
		.obsWebSocket(url: url, password: secret, requestType: "StartRecord", requestData: nil)
	}

	private func encode<T: Encodable>(_ value: T) throws -> String {
		let encoder = JSONEncoder()
		encoder.outputFormatting = .withoutEscapingSlashes
		return String(decoding: try encoder.encode(value), as: UTF8.self)
	}

	private func password(in json: String) throws -> String? {
		guard case .obsWebSocket(_, let password, _, _) = try decode(json) else { return nil }
		return password
	}
}
