import Combine
import Foundation

/// Owns the MX Master's HID++ lifecycle, mirroring `FootPedalInputService`:
/// starts once Input Monitoring is granted and mapping is enabled, hands every
/// diverted control back to the mouse when mapping is disabled or the app
/// quits, and re-plans which controls to divert whenever the active profile
/// or the mouse settings change.
@MainActor
final class MXMasterInputService {
	private let controllerService: ControllerService
	private let mappingEngine: MappingEngine
	private let profileManager: ProfileManager
	private let hardwareMonitoringEnabled: Bool
	private var session: MXMasterHIDPPSession?
	private var clickTap: MXMasterClickTap?
	private var onButton: MXMasterHIDPPSession.ButtonHandler?
	private var hasBinding: MXMasterHIDPPSession.BindingQuery?
	private var mappingEnabled = true
	private var cancellables = Set<AnyCancellable>()

	init(
		controllerService: ControllerService,
		mappingEngine: MappingEngine,
		profileManager: ProfileManager,
		hardwareMonitoringEnabled: Bool = true
	) {
		self.controllerService = controllerService
		self.mappingEngine = mappingEngine
		self.profileManager = profileManager
		self.hardwareMonitoringEnabled = hardwareMonitoringEnabled && !AppRuntime.isRunningTests

		mappingEngine.$isEnabled
			.removeDuplicates()
			.receive(on: DispatchQueue.main)
			.sink { [weak self] enabled in self?.setMappingEnabled(enabled) }
			.store(in: &cancellables)

		profileManager.$activeProfile
			.map { profile in MXMasterDevicePlan(profile: profile, settings: .default) }
			.removeDuplicates()
			.receive(on: DispatchQueue.main)
			.sink { [weak self] _ in self?.pushPlan() }
			.store(in: &cancellables)

		NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)
			.map { _ in MXMasterSettings.load() }
			.removeDuplicates()
			.debounce(for: .milliseconds(150), scheduler: DispatchQueue.main)
			.sink { [weak self] _ in self?.pushPlan() }
			.store(in: &cancellables)
	}

	var currentPlan: MXMasterDevicePlan {
		MXMasterDevicePlan(profile: profileManager.activeProfile, settings: .load())
	}

	/// Talking HID++ needs Input Monitoring; callers re-invoke this when the
	/// permission is granted. Idempotent.
	func startIfPermitted() {
		guard hardwareMonitoringEnabled,
			  mappingEnabled,
			  session == nil,
			  SystemPermission.inputMonitoringGranted else { return }

		let controllerService = controllerService
		let mappingEngine = mappingEngine
		let onButton: MXMasterHIDPPSession.ButtonHandler = { button, pressed in
			controllerService.handleMXMasterInput(button: button, pressed: pressed)
		}
		let hasBinding: MXMasterHIDPPSession.BindingQuery = { button in
			mappingEngine.hasEffectiveBinding(for: button)
		}
		let plan = currentPlan
		self.onButton = onButton
		self.hasBinding = hasBinding
		startClickTapIfPermitted()
		let session = MXMasterHIDPPSession(
			plan: plan,
			onButton: onButton,
			hasBinding: hasBinding,
			onConnectionChanged: { connected in
				DispatchQueue.main.async {
					MainActor.assumeIsolated {
						controllerService.setMXMasterConnected(connected)
					}
				}
			}
		)
		self.session = session
		session.start()
	}

	/// Swallowing clicks needs Accessibility; without it they stay native.
	/// Called again when Accessibility is granted. Idempotent.
	func startClickTapIfPermitted() {
		guard clickTap == nil, let onButton, let hasBinding,
			  SystemPermission.accessibilityGranted else { return }
		let clickTap = MXMasterClickTap(plan: currentPlan, onButton: onButton, hasBinding: hasBinding)
		self.clickTap = clickTap
		clickTap.start()
	}

	/// Releases held controls and returns every control and wheel to native
	/// behavior. Safe to call repeatedly.
	func stop() {
		clickTap?.stop()
		clickTap = nil
		onButton = nil
		hasBinding = nil
		guard let session else { return }
		self.session = nil
		session.stop()
		controllerService.setMXMasterConnected(false)
	}

	private func pushPlan() {
		let plan = currentPlan
		session?.update(plan: plan)
		clickTap?.update(plan: plan)
	}

	private func setMappingEnabled(_ enabled: Bool) {
		mappingEnabled = enabled
		if enabled {
			startIfPermitted()
		} else {
			stop()
		}
	}
}
