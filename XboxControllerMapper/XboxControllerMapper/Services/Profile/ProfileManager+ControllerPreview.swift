import Combine

extension ProfileManager {
	/// The profile's Buttons selection is canonical for all mapping editors.
	/// Own this subscription at app lifetime, not window lifetime.
	func bindControllerPreview(to controller: ControllerService) {
		let savedPreview = activeProfile.flatMap { profile in
			profile.pinnedControllerPreviewLayout == nil ? profile.controllerPreviewLayout : nil
		}
		controllerPreviewSelection = controller.latestPreviewLayout ?? savedPreview
		controllerPreviewSubscription = controller.previewActivity.sink { [weak self] layout in
			self?.followControllerPreview(layout)
		}
		if let layout = controllerPreviewSelection { followControllerPreview(layout) }
	}

	private func followControllerPreview(_ layout: ControllerPreviewLayout) {
		if controllerPreviewSelection != layout { controllerPreviewSelection = layout }
		guard activeProfile?.pinnedControllerPreviewLayout == nil else { return }
		setControllerPreviewLayout(layout)
	}
}
