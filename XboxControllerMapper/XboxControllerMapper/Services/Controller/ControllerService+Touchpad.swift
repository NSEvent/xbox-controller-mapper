import Foundation
import GameController
import os.log

// MARK: - Touchpad Handling

@MainActor
extension ControllerService {

    /// Pure decision function for whether a touchpad press should fire a region-click
    /// callback. Extracted so the policy is unit-testable without driving the
    /// GameController-backed `pressedChangedHandler` closure.
    ///
    /// The guards, in order:
    /// 1. Two-finger clicks never fire region callbacks (those go through the
    ///    dedicated two-finger handler).
    /// 2. (0, 0) position means no finger has ever touched the pad — there's no
    ///    sensible quadrant to fire, so fall through to the base touchpad click.
    /// 3. If `requireActiveTouch` is on (default), the finger must be on the pad
    ///    at click time. This prevents the stale-position misfire where a click
    ///    after the finger lifts off would re-use the last known position. With
    ///    the setting off, the last position is used regardless (legacy behavior).
    nonisolated static func shouldFireRegionClick(
        willBeTwoFingerClick: Bool,
        clickPosition: CGPoint,
        isCurrentlyTouching: Bool,
        requireActiveTouch: Bool
    ) -> Bool {
        guard !willBeTwoFingerClick else { return false }
        guard clickPosition != .zero else { return false }
        return isCurrentlyTouching || !requireActiveTouch
    }

    /// Region actions should classify from the latest live finger position
    /// when possible, but GameController can zero one axis during tap/click
    /// release while the other axis still carries the real position. Because
    /// x/y == 0 is also the quadrant boundary, repair zeroed axes from the
    /// touch-start sample so left/bottom taps don't collapse into the
    /// inclusive right/top side.
    nonisolated static func preferredTouchpadRegionPosition(
        currentPosition: CGPoint,
        touchStartPosition: CGPoint
    ) -> CGPoint {
        let epsilon: CGFloat = 0.001
        let x = abs(currentPosition.x) <= epsilon && abs(touchStartPosition.x) > epsilon
            ? touchStartPosition.x
            : currentPosition.x
        let y = abs(currentPosition.y) <= epsilon && abs(touchStartPosition.y) > epsilon
            ? touchStartPosition.y
            : currentPosition.y
        return CGPoint(x: x, y: y)
    }

    // MARK: - Shared Touchpad Setup (DualSense / DualShock)

    /// Configures touchpad handlers shared by DualSense and DualShock controllers.
    func setupTouchpadHandlers(
		for controller: GCController,
        primary: GCControllerDirectionPad,
        secondary: GCControllerDirectionPad,
        button: GCControllerButtonInput
    ) {
        // Avoid system gesture delays on touchpad input
        primary.preferredSystemGestureState = .alwaysReceive
        secondary.preferredSystemGestureState = .alwaysReceive
        button.preferredSystemGestureState = .alwaysReceive

        // Touchpad button (click)
        //
        // Mode-aware dispatch:
        // - Two-finger click → always `.touchpadTwoFingerButton` regardless of
        //   mode (no quadrant analog).
        // - Single-finger click in `.wholePad` mode → `.touchpadButton`.
        // - Single-finger click in `.quadrants` mode → the appropriate
        //   `.touchpadRegion*Click` button. `.touchpadButton` is NOT fired in
        //   this mode; instead, MappingEngine's chord/sequence matching
        //   treats any region-click event as an alias for `.touchpadButton`,
        //   so existing chords and sequences keep working without firing a
        //   second individual action.
        // We track the active quadrant across press → release so the same
        // button receives both events even if the user's finger drifts.
		button.pressedChangedHandler = { [weak self, weak controller] _, _, pressed in
			guard let controller else { return }
			self?.routeGameControllerTouchpadInput(from: controller, meaningful: pressed) { service in
				service.updateTouchpadClick(pressed: pressed)
			}
        }

        // Touchpad primary finger position (for mouse control)
		primary.valueChangedHandler = { [weak self, weak controller] _, xValue, yValue in
			guard let controller else { return }
			let meaningful = hypotf(xValue, yValue) >= 0.03
			self?.routeGameControllerTouchpadInput(from: controller, meaningful: meaningful) { service in
				service.updateTouchpad(x: xValue, y: yValue)
			}
        }

        // Touchpad secondary finger position (for gestures)
		secondary.valueChangedHandler = { [weak self, weak controller] _, xValue, yValue in
			guard let controller else { return }
			let meaningful = hypotf(xValue, yValue) >= 0.03
			self?.routeGameControllerTouchpadInput(from: controller, meaningful: meaningful) { service in
				service.updateTouchpadSecondary(x: xValue, y: yValue)
			}
        }
    }

    nonisolated func updateTouchpadClick(pressed: Bool) {
		reconcileDualSenseSecondaryTouch()
        let isTwoFingerClick = armTouchpadClick(pressed: pressed)

        if pressed {
            storage.lock.lock()
            let willBeTwoFingerClick = storage.touchpadTwoFingerClickArmed
            let clickPosition = storage.touchpadPosition
            let touchStartPosition = storage.touchpadTouchStartPosition
            let isCurrentlyTouching = storage.isTouchpadTouching
            let requireActiveTouch = storage.requireActiveTouchForRegionClick
			let mode = storage.isAppleTVRemote ? TouchpadInputMode.wholePad : storage.touchpadInputMode
            storage.lock.unlock()
            let regionPosition = ControllerService.preferredTouchpadRegionPosition(
                currentPosition: clickPosition,
                touchStartPosition: touchStartPosition
            )

            if willBeTwoFingerClick {
                controllerQueue.async { self.handleButton(.touchpadTwoFingerButton, pressed: true) }
                return
            }

            switch mode {
            case .wholePad:
                storage.lock.withLock { storage.activeTouchpadClickButton = .touchpadButton }
                controllerQueue.async { self.handleButton(.touchpadButton, pressed: true) }
            case .quadrants:
                let canDispatch = ControllerService.shouldFireRegionClick(
                    willBeTwoFingerClick: false,
                    clickPosition: regionPosition,
                    isCurrentlyTouching: isCurrentlyTouching,
                    requireActiveTouch: requireActiveTouch
                )
                guard canDispatch,
                      let regionButton = ControllerButton.from(
                          region: TouchpadRegion.from(position: regionPosition),
                          trigger: .click
                      ) else {
                    return
                }
                storage.lock.lock()
                storage.activeTouchpadClickButton = regionButton
                storage.lock.unlock()
                controllerQueue.async { self.handleButton(regionButton, pressed: true) }
            }
        } else {
            if isTwoFingerClick {
                controllerQueue.async { self.handleButton(.touchpadTwoFingerButton, pressed: false) }
                return
            }

            // Release whatever the press dispatched. The input mode can change
            // mid-click (a profile switch), so it must not be re-read here.
            let pressedButton = storage.lock.withLock { () -> ControllerButton? in
                defer { storage.activeTouchpadClickButton = nil }
                return storage.activeTouchpadClickButton
            }
            if let pressedButton {
                controllerQueue.async { self.handleButton(pressedButton, pressed: false) }
            }
        }
    }

    /// Computes a two-finger gesture using the shared center point.
    /// Requires storage.lock to be held by the caller.
    nonisolated func computeTwoFingerGestureLocked(secondaryFresh: Bool) -> TouchpadGesture? {
        guard storage.isTouchpadTouching, storage.isTouchpadSecondaryTouching, secondaryFresh else {
            storage.touchpadGestureHasCenter = false
            return nil
        }

        let distance = hypot(
            storage.touchpadPosition.x - storage.touchpadSecondaryPosition.x,
            storage.touchpadPosition.y - storage.touchpadSecondaryPosition.y
        )
        guard Double(distance) > Config.touchpadTwoFingerMinDistance else {
            storage.touchpadGestureHasCenter = false
            return nil
        }

        let currentCenter = CGPoint(
            x: (storage.touchpadPosition.x + storage.touchpadSecondaryPosition.x) * 0.5,
            y: (storage.touchpadPosition.y + storage.touchpadSecondaryPosition.y) * 0.5
        )
        let currentDistance = Double(distance)
        let primaryDelta = CGPoint(
            x: storage.touchpadPosition.x - storage.touchpadPreviousPosition.x,
            y: storage.touchpadPosition.y - storage.touchpadPreviousPosition.y
        )
        let secondaryDelta = CGPoint(
            x: storage.touchpadSecondaryPosition.x - storage.touchpadSecondaryPreviousPosition.x,
            y: storage.touchpadSecondaryPosition.y - storage.touchpadSecondaryPreviousPosition.y
        )

        if !storage.touchpadGestureHasCenter {
            storage.touchpadGestureHasCenter = true
            storage.touchpadGesturePreviousCenter = currentCenter
            storage.touchpadGesturePreviousDistance = currentDistance
            return TouchpadGesture(
                centerDelta: .zero,
                distanceDelta: 0,
                isPrimaryTouching: storage.isTouchpadTouching,
                isSecondaryTouching: storage.isTouchpadSecondaryTouching,
                primaryDelta: primaryDelta,
                secondaryDelta: secondaryDelta
            )
        }

        let centerDelta = CGPoint(
            x: (primaryDelta.x + secondaryDelta.x) * 0.5,
            y: (primaryDelta.y + secondaryDelta.y) * 0.5
        )
        let previousPrimary = CGPoint(
            x: storage.touchpadPosition.x - primaryDelta.x,
            y: storage.touchpadPosition.y - primaryDelta.y
        )
        let previousSecondary = CGPoint(
            x: storage.touchpadSecondaryPosition.x - secondaryDelta.x,
            y: storage.touchpadSecondaryPosition.y - secondaryDelta.y
        )
        let previousDistance = hypot(
            previousPrimary.x - previousSecondary.x,
            previousPrimary.y - previousSecondary.y
        )
        let distanceDelta = currentDistance - previousDistance

        storage.touchpadGesturePreviousCenter = currentCenter
        storage.touchpadGesturePreviousDistance = currentDistance
        storage.touchpadTwoFingerGestureDistance += hypot(Double(centerDelta.x), Double(centerDelta.y))
        storage.touchpadTwoFingerPinchDistance += abs(distanceDelta)

        return TouchpadGesture(
            centerDelta: centerDelta,
            distanceDelta: distanceDelta,
            isPrimaryTouching: storage.isTouchpadTouching,
            isSecondaryTouching: storage.isTouchpadSecondaryTouching,
            primaryDelta: primaryDelta,
            secondaryDelta: secondaryDelta
        )
    }

    /// Requires storage.lock to be held by the caller.
    private nonisolated func shouldTreatAsTwoPadSteamGestureLocked(
        primaryDelta: CGPoint,
        secondaryDelta: CGPoint,
        secondaryFresh: Bool
    ) -> Bool {
        guard storage.isSteamController,
              storage.isTouchpadTouching,
              storage.isTouchpadSecondaryTouching,
              secondaryFresh else {
            return false
        }

        let primaryMotion = hypot(Double(primaryDelta.x), Double(primaryDelta.y))
        let secondaryMotion = hypot(Double(secondaryDelta.x), Double(secondaryDelta.y))
        let threshold = Config.steamTouchpadTwoPadGestureMovementDeadzone
        let now = CFAbsoluteTimeGetCurrent()
        let primaryUpdatedRecently = (now - storage.touchpadLastUpdate) < Config.touchpadSecondaryStaleInterval
        let secondaryUpdatedRecently = (now - storage.touchpadSecondaryLastUpdate) < Config.touchpadSecondaryStaleInterval
        let bothPadsRecentlyUpdated = primaryUpdatedRecently && secondaryUpdatedRecently
        let bothPadsMoving = bothPadsRecentlyUpdated && primaryMotion > threshold && secondaryMotion > threshold
        if bothPadsMoving {
            storage.steamTwoPadGestureActiveUntil = now + Config.steamTouchpadTwoPadGestureContinuationInterval
			storage.steamTwoPadGestureWasActive = true
			return true
		}

		return bothPadsRecentlyUpdated && now < storage.steamTwoPadGestureActiveUntil
	}

	/// Requires storage.lock to be held by the caller.
		private nonisolated func shouldSendSteamTwoPadGestureEndLocked() -> Bool {
			guard storage.isSteamController, storage.steamTwoPadGestureWasActive else {
				return false
			}
			storage.steamTwoPadGestureWasActive = false
			storage.steamTwoPadGestureActiveUntil = 0
			return true
	    }

	nonisolated static func appleTVRemoteCircularScrollAngleDelta(
		previous: CGPoint,
		current: CGPoint
	) -> CGFloat? {
		guard appleTVRemoteCircularScrollPositionIsOuterRing(previous),
		      appleTVRemoteCircularScrollPositionIsOuterRing(current) else { return nil }
		let previousRadius = hypot(previous.x, previous.y)
		let currentRadius = hypot(current.x, current.y)

		let angleDelta = shortestAngleDelta(
			from: atan2(previous.y, previous.x),
			to: atan2(current.y, current.x)
		)
		let absoluteAngleDelta = abs(angleDelta)
		guard absoluteAngleDelta >= CGFloat(Config.appleTVRemoteCircularScrollMinAngleDelta) else {
			return nil
		}

		let averageRadius = (previousRadius + currentRadius) * 0.5
		let tangentialTravel = absoluteAngleDelta * averageRadius
		let radialTravel = abs(currentRadius - previousRadius)
		guard tangentialTravel >= CGFloat(Config.appleTVRemoteCircularScrollMinTangentialTravel),
		      tangentialTravel >= radialTravel * CGFloat(Config.appleTVRemoteCircularScrollTangentialDominanceRatio) else {
			return nil
		}

		return angleDelta
	}

	nonisolated static func appleTVRemoteCircularScrollPositionIsOuterRing(_ position: CGPoint) -> Bool {
		hypot(position.x, position.y) >= CGFloat(Config.appleTVRemoteCircularScrollMinRadius)
	}

	    private nonisolated func inactiveTouchpadGesture(
        primaryTouching: Bool,
        secondaryTouching: Bool
    ) -> TouchpadGesture {
        TouchpadGesture(
            centerDelta: .zero,
            distanceDelta: 0,
            isPrimaryTouching: primaryTouching,
            isSecondaryTouching: secondaryTouching
        )
    }

    // MARK: - Primary Touchpad Handler

    /// Handles primary touchpad finger input. This is a state machine with three main states:
    /// 1. Touch Start: Initialize position tracking and start long tap timer
    /// 2. Touch Continue: Calculate deltas, detect gestures, handle tap cooldowns
    /// 3. Touch End: Detect taps, cleanup state, fire callbacks
    nonisolated func updateTouchpad(x: Float, y: Float) {
        updateTouchpad(x: x, y: y, isTouchingOverride: nil)
    }

    nonisolated func updateTouchpad(x: Float, y: Float, isTouching: Bool) {
        updateTouchpad(x: x, y: y, isTouchingOverride: isTouching)
    }

    private nonisolated func updateTouchpad(x: Float, y: Float, isTouchingOverride: Bool?) {
        defer { logTouchpadDebugIfNeeded(source: "primary") }
		reconcileDualSenseSecondaryTouch()
        storage.lock.lock()

        // MARK: Initial Setup
        let newPosition = CGPoint(x: CGFloat(x), y: CGFloat(y))
        let wasTouching = storage.isTouchpadTouching
        let wasTwoFinger = storage.isTouchpadTouching && storage.isTouchpadSecondaryTouching
        let now = CFAbsoluteTimeGetCurrent()
        let secondaryFresh = (now - storage.touchpadSecondaryLastTouchTime) < Config.touchpadSecondaryStaleInterval
        // Secondary finger block is handled by secondaryFresh checks below.

        // MARK: Sentinel-based Touch Detection
        // Detect if finger is on touchpad (non-zero position indicates touch)
        // GCControllerDirectionPad returns 0,0 when no finger is present
        var isTouching = isTouchingOverride ?? (abs(x) > 0.001 || abs(y) > 0.001)
        if isTouchingOverride == nil, !storage.touchpadHasSeenTouch, isTouching {
            if let sentinel = storage.touchpadIdleSentinel {
                let isNearSentinel = abs(newPosition.x - sentinel.x) <= TouchpadIdleSentinelConfig.activationThreshold &&
                    abs(newPosition.y - sentinel.y) <= TouchpadIdleSentinelConfig.activationThreshold
                if isNearSentinel {
                    isTouching = false
                } else {
                    storage.touchpadHasSeenTouch = true
                    storage.touchpadIdleSentinel = nil
                }
            } else {
                storage.touchpadIdleSentinel = newPosition
                isTouching = false
            }
        } else if isTouchingOverride != nil, isTouching {
            storage.touchpadHasSeenTouch = true
            storage.touchpadIdleSentinel = nil
        }
        if isTouching {
            storage.touchpadHasSeenTouch = true
        }

        if isTouching {
            storage.touchpadLastUpdate = now
            if wasTouching {
                if storage.touchpadClickArmed {
                    let distance = Double(hypot(
                        newPosition.x - storage.touchpadClickStartPosition.x,
                        newPosition.y - storage.touchpadClickStartPosition.y
                    ))
                    let clickMovementThreshold = storage.isSteamController
                        ? Config.steamTouchpadClickMovementThreshold
                        : Config.touchpadClickMovementThreshold
                    if distance < clickMovementThreshold {
                        storage.touchpadPosition = newPosition
                        storage.touchpadPreviousPosition = newPosition
                        storage.pendingTouchpadDelta = nil
                        storage.lock.unlock()
                        return
                    }

                    storage.touchpadClickArmed = false
                    storage.touchpadPosition = newPosition
                    storage.touchpadPreviousPosition = newPosition
                    storage.pendingTouchpadDelta = nil
                    storage.lock.unlock()
                    return
                }

                let preSettlePrimaryDelta = CGPoint(
                    x: newPosition.x - storage.touchpadPosition.x,
                    y: newPosition.y - storage.touchpadPosition.y
                )
                let preSettleSecondaryDelta = CGPoint(
                    x: storage.touchpadSecondaryPosition.x - storage.touchpadSecondaryPreviousPosition.x,
                    y: storage.touchpadSecondaryPosition.y - storage.touchpadSecondaryPreviousPosition.y
                )
                let preSettleSteamTwoPadGesture = shouldTreatAsTwoPadSteamGestureLocked(
                    primaryDelta: preSettlePrimaryDelta,
                    secondaryDelta: preSettleSecondaryDelta,
                    secondaryFresh: secondaryFresh
                )
                let shouldHandleAsPreSettleGesture = secondaryFresh && (!storage.isSteamController || preSettleSteamTwoPadGesture)

                // The post-tap cooldown only guards a stationary second tap. Once the
                // finger travels past click jitter it is a drag, so hand it back to the
                // cursor instead of freezing the whole touch until lift.
                if storage.touchpadMovementBlocked && !shouldHandleAsPreSettleGesture {
                    storage.touchpadFramesSinceTouch += 1
                    if storage.touchpadFramesSinceTouch <= 2 {
                        storage.touchpadTouchStartPosition = newPosition
                    } else {
                        let distanceFromStart = Double(hypot(
                            newPosition.x - storage.touchpadTouchStartPosition.x,
                            newPosition.y - storage.touchpadTouchStartPosition.y
                        ))
                        let clickMovementThreshold = storage.isSteamController
                            ? Config.steamTouchpadClickMovementThreshold
                            : Config.touchpadClickMovementThreshold
                        if distanceFromStart >= clickMovementThreshold {
                            storage.touchpadMovementBlocked = false
                        }
                    }
                }

                if storage.touchpadMovementBlocked || shouldHandleAsPreSettleGesture {
                    storage.pendingTouchpadDelta = nil
                    if shouldHandleAsPreSettleGesture {
                        storage.touchpadPreviousPosition = storage.touchpadPosition
                    } else {
                        storage.touchpadPreviousPosition = newPosition
                    }
                    storage.touchpadPosition = newPosition
                    let gesture = shouldHandleAsPreSettleGesture ? computeTwoFingerGestureLocked(secondaryFresh: secondaryFresh) : nil
                    storage.lock.unlock()

                    if let gesture {
                        emitInputEvent(.touchpadGesture(gesture))
                    }
                    return
                }

                // Increment frame counter
                storage.touchpadFramesSinceTouch += 1

                // Skip first 2 frames after touch to let position settle
                // This prevents spurious movement when finger first contacts touchpad
                // Update touchStartPosition so the settle check uses the stable position
                // (the initial touch position from hardware can be noisy/incorrect)
                // NOTE: Do NOT update touchpadTouchStartTime - keep counting from original touch
                if storage.touchpadFramesSinceTouch <= 2 {
                    storage.touchpadPosition = newPosition
                    storage.touchpadPreviousPosition = newPosition
                    storage.touchpadTouchStartPosition = newPosition
                    storage.lock.unlock()
                    return
                }

                // Touch settle: suppress movement for short taps/holds where finger is stationary
                // Only allow movement after settle time OR finger has moved significantly from start
                let timeSinceTouchStart = now - storage.touchpadTouchStartTime
                let distanceFromStart = Double(hypot(
                    newPosition.x - storage.touchpadTouchStartPosition.x,
                    newPosition.y - storage.touchpadTouchStartPosition.y
                ))
                let inSettlePeriod = timeSinceTouchStart < Config.touchpadTouchSettleInterval
                let clickMovementThreshold = storage.isSteamController
                    ? Config.steamTouchpadClickMovementThreshold
                    : Config.touchpadClickMovementThreshold
                let belowMovementThreshold = distanceFromStart < clickMovementThreshold

                if inSettlePeriod && belowMovementThreshold {
                    // Still settling - update position but don't generate movement
                    storage.touchpadPosition = newPosition
                    storage.touchpadPreviousPosition = newPosition
                    storage.pendingTouchpadDelta = nil
                    storage.lock.unlock()
                    return
                }

                // Finger still touching - calculate delta
                let delta = CGPoint(
                    x: newPosition.x - storage.touchpadPosition.x,
                    y: newPosition.y - storage.touchpadPosition.y
                )

                // Detect sudden large jumps which indicate:
                // 1. Finger lift (touchpad sends edge position before resetting)
                // 2. Position wrap/reset during long drags
                // Ignore deltas larger than threshold (normal finger movement is much smaller)
                let jumpThreshold: CGFloat = 0.3
                let isJump = abs(delta.x) > jumpThreshold || abs(delta.y) > jumpThreshold

                if isJump {
					// Active ring scroll keeps ownership through center brushes until finger lift.
					let keepsCircularScrollOwnership = storage.isAppleTVRemote && storage.appleTVRemoteCircularScrollActive
					// Treat non-scroll jumps as new touches - reset position, don't apply delta.
                    storage.touchpadPosition = newPosition
                    storage.touchpadPreviousPosition = newPosition
                    storage.pendingTouchpadDelta = nil
					if !keepsCircularScrollOwnership {
						storage.appleTVRemoteCircularScrollActive = false
						storage.appleTVRemoteCircularScrollStartedInOuterRing = storage.isAppleTVRemote &&
							storage.appleTVRemoteCircularScrollEnabled &&
							Self.appleTVRemoteCircularScrollPositionIsOuterRing(newPosition)
					}
                    storage.lock.unlock()
                    return
                }

                storage.touchpadPreviousPosition = storage.touchpadPosition
                storage.touchpadPosition = newPosition

                // Track max distance from start for tap detection
                let currentDistance = Double(hypot(
                    newPosition.x - storage.touchpadTouchStartPosition.x,
                    newPosition.y - storage.touchpadTouchStartPosition.y
                ))
                if currentDistance > storage.touchpadMaxDistanceFromStart {
                    storage.touchpadMaxDistanceFromStart = currentDistance
                    // Cancel long tap timer if finger moved too much (uses tighter threshold)
                    if currentDistance >= Config.touchpadLongTapMaxMovement {
                        storage.touchpadLongTapTimer?.cancel()
                        storage.touchpadLongTapTimer = nil
                    }
                }

					let circularScrollAllowed = storage.isAppleTVRemote && storage.appleTVRemoteCircularScrollEnabled
					if !circularScrollAllowed {
						storage.appleTVRemoteCircularScrollActive = false
						storage.appleTVRemoteCircularScrollStartedInOuterRing = false
					}
					let circularScrollAngleDelta = circularScrollAllowed && storage.appleTVRemoteCircularScrollStartedInOuterRing
						? Self.appleTVRemoteCircularScrollAngleDelta(
							previous: storage.touchpadPreviousPosition,
							current: storage.touchpadPosition
						)
						: nil
					if circularScrollAngleDelta != nil {
						storage.appleTVRemoteCircularScrollActive = true
					}
					let circularScrollActive = circularScrollAngleDelta != nil || storage.appleTVRemoteCircularScrollActive

				// Apply the PREVIOUS pending delta (if any), then store current as pending.
				// This 1-frame delay filters out artifacts right before finger lift.
				let previousPending = circularScrollActive ? nil : storage.pendingTouchpadDelta
				// Store current delta as pending for next frame unless ring scrolling owns this motion.
				if circularScrollActive {
					storage.pendingTouchpadDelta = nil
				} else if abs(delta.x) > 0.001 || abs(delta.y) > 0.001 {
					storage.pendingTouchpadDelta = delta
				} else {
					storage.pendingTouchpadDelta = nil
				}

                let primaryDeltaForGesture = CGPoint(
                    x: storage.touchpadPosition.x - storage.touchpadPreviousPosition.x,
                    y: storage.touchpadPosition.y - storage.touchpadPreviousPosition.y
                )
                let secondaryDeltaForGesture = CGPoint(
                    x: storage.touchpadSecondaryPosition.x - storage.touchpadSecondaryPreviousPosition.x,
                    y: storage.touchpadSecondaryPosition.y - storage.touchpadSecondaryPreviousPosition.y
                )
                let steamTwoPadGesture = shouldTreatAsTwoPadSteamGestureLocked(
                    primaryDelta: primaryDeltaForGesture,
                    secondaryDelta: secondaryDeltaForGesture,
                    secondaryFresh: secondaryFresh
                )
                let shouldHandleAsGesture = secondaryFresh && (!storage.isSteamController || steamTwoPadGesture)
                let gesture = computeTwoFingerGestureLocked(secondaryFresh: secondaryFresh)

				let isSecondaryTouching = storage.isTouchpadSecondaryTouching
				let shouldAllowSinglePadMovement = !circularScrollActive && (!isSecondaryTouching || (storage.isSteamController && !shouldHandleAsGesture))
				let shouldSendInactiveGesture = isSecondaryTouching && !shouldHandleAsGesture && shouldSendSteamTwoPadGestureEndLocked()
				let inactiveGesture = shouldSendInactiveGesture
                    ? inactiveTouchpadGesture(primaryTouching: true, secondaryTouching: false)
                    : nil
                storage.lock.unlock()

				if let gesture, shouldHandleAsGesture {
					emitInputEvent(.touchpadGesture(gesture))
					if let circularScrollAngleDelta {
						emitInputEvent(.appleTVRemoteCircularScroll(circularScrollAngleDelta))
					}
				} else {
					if let inactiveGesture {
						emitInputEvent(.touchpadGesture(inactiveGesture))
					}
					if let circularScrollAngleDelta {
						emitInputEvent(.appleTVRemoteCircularScroll(circularScrollAngleDelta))
					}
					if let pending = previousPending, shouldAllowSinglePadMovement {
						emitInputEvent(.touchpadMoved(pending))
					}
				}
            } else {
                // Finger just touched - initialize position, no delta yet
                storage.touchpadPosition = newPosition
                storage.touchpadPreviousPosition = newPosition
                storage.isTouchpadTouching = true
                storage.touchpadLastUpdate = now
                storage.touchpadGestureHasCenter = false
                storage.touchpadGesturePreviousCenter = .zero
                storage.touchpadGesturePreviousDistance = 0
                storage.touchpadFramesSinceTouch = 0
                storage.pendingTouchpadDelta = nil
				storage.touchpadTouchStartTime = now
				storage.touchpadTouchStartPosition = newPosition
				storage.touchpadMaxDistanceFromStart = 0
				storage.appleTVRemoteCircularScrollActive = false
				storage.appleTVRemoteCircularScrollStartedInOuterRing = storage.isAppleTVRemote &&
					storage.appleTVRemoteCircularScrollEnabled &&
					Self.appleTVRemoteCircularScrollPositionIsOuterRing(newPosition)
				// Check if secondary is already touching (for two-finger tap detection)
                let secondaryFresh = (now - storage.touchpadSecondaryLastTouchTime) < Config.touchpadSecondaryStaleInterval
                storage.touchpadWasTwoFingerDuringTouch = secondaryFresh
                storage.touchpadTwoFingerGestureDistance = 0  // Reset for new touch session
                storage.touchpadTwoFingerPinchDistance = 0
                // Block movement if this touch starts within cooldown of a previous tap
                // This prevents double-tap from causing mouse movement between taps
                if (now - storage.touchpadLastTapTime) < Config.touchpadTapCooldown {
                    storage.touchpadMovementBlocked = true
                }
                if storage.touchpadClickArmed {
                    storage.touchpadClickStartPosition = newPosition
                }
                // Cancel any existing long tap timer and reset state
                storage.touchpadLongTapTimer?.cancel()
                storage.touchpadLongTapTimer = nil
                storage.touchpadLongTapFired = false

                // Start long tap timer
                let shouldStartLongTapTimer = storage.onInputEvent != nil
                if shouldStartLongTapTimer {
                    let workItem = DispatchWorkItem { [weak self] in
                        guard let self = self else { return }
                        self.storage.lock.lock()
                        // Only fire if finger hasn't moved too much
                        let distance = self.storage.touchpadMaxDistanceFromStart
                        let stillTouching = self.storage.isTouchpadTouching
                        let isTwoFinger = self.storage.touchpadWasTwoFingerDuringTouch
                        if stillTouching && distance < Config.touchpadLongTapMaxMovement {
                            self.storage.touchpadLongTapFired = true
                            self.storage.lock.unlock()
                            self.controllerQueue.async {
                                self.emitInputEvent(isTwoFinger ? .touchpadTwoFingerLongTap : .touchpadLongTap)
                            }
                        } else {
                            self.storage.lock.unlock()
                        }
                    }
                    storage.touchpadLongTapTimer = workItem
                    controllerQueue.asyncAfter(deadline: .now() + Config.touchpadLongTapThreshold, execute: workItem)
                }
                storage.lock.unlock()
            }
        } else {
            // Finger lifted - discard any pending delta (it was likely lift artifact)
            // Cancel long tap timer
            storage.touchpadLongTapTimer?.cancel()
            storage.touchpadLongTapTimer = nil
            storage.touchpadGestureHasCenter = false
            storage.touchpadGesturePreviousCenter = .zero
            storage.touchpadGesturePreviousDistance = 0
            storage.steamTwoPadGestureActiveUntil = 0
			storage.steamTwoPadGestureWasActive = false
            let longTapFired = storage.touchpadLongTapFired

            // Check for tap: short touch duration with minimal movement
            // Use maxDistanceFromStart instead of final position (which may be corrupted by lift artifacts)
            let touchDuration = now - storage.touchpadTouchStartTime
            let touchDistance = storage.touchpadMaxDistanceFromStart
            let wasTwoFingerDuringTouch = storage.touchpadWasTwoFingerDuringTouch
            let clickFiredDuringTouch = storage.touchpadClickFiredDuringTouch
            let isSteamController = storage.isSteamController

            // Single-finger tap: short duration, minimal movement, NOT a two-finger gesture,
            // long tap not fired, and no physical click during this touch.
            //
            // Mode-aware dispatch parallels the click path. In `.wholePad`
            // mode the global `.touchpadTap` fires. In `.quadrants` mode the
            // per-quadrant region tap callback fires (which dispatches to
            // `.touchpadRegion*Touch`). Aliasing in MappingEngine maps a
            // region touch back to `.touchpadTap` for chord/sequence matching.
            let isSingleTap = wasTouching &&
                !wasTwoFingerDuringTouch &&
                !longTapFired &&
                !clickFiredDuringTouch &&
                touchDuration < Config.touchpadTapMaxDuration &&
                touchDistance < Config.touchpadTapMaxMovement
            let isAppleTVRemote = storage.isAppleTVRemote
            let mode = isAppleTVRemote ? TouchpadInputMode.wholePad : storage.touchpadInputMode
            let shouldEmitTap = isSingleTap && mode == .wholePad && !isSteamController

            let tapRegion: TouchpadRegion?
            if isSingleTap && mode == .quadrants && !isSteamController && !isAppleTVRemote {
                let regionPosition = ControllerService.preferredTouchpadRegionPosition(
                    currentPosition: storage.touchpadPosition,
                    touchStartPosition: storage.touchpadTouchStartPosition
                )
                tapRegion = TouchpadRegion.from(position: regionPosition)
            } else {
                tapRegion = nil
            }

            // Two-finger tap: both fingers had short duration and minimal movement, long tap not fired,
            // and no physical click during this touch
            // Secondary finger uses more lenient threshold due to touchpad noise
            // Also check that there wasn't significant gesture (scroll/pinch) movement
            let secondaryTouchDuration = now - storage.touchpadSecondaryTouchStartTime
            let secondaryTouchDistance = storage.touchpadSecondaryMaxDistanceFromStart
            let gestureDistance = storage.touchpadTwoFingerGestureDistance
            let pinchDistance = storage.touchpadTwoFingerPinchDistance
            // Gated on wasTouching like the single tap: Apple TV remote reports
            // keep re-entering this branch with no primary finger after a lift.
            let isTwoFingerTap = wasTouching &&
                wasTwoFingerDuringTouch &&
                !longTapFired &&
                !clickFiredDuringTouch &&
                touchDuration < Config.touchpadTapMaxDuration &&
                touchDistance < Config.touchpadTapMaxMovement &&
                secondaryTouchDuration < Config.touchpadTapMaxDuration &&
                secondaryTouchDistance < Config.touchpadTwoFingerTapMaxMovement &&
                gestureDistance < Config.touchpadTwoFingerTapMaxGestureDistance &&
                pinchDistance < Config.touchpadTwoFingerTapMaxPinchDistance
            let shouldEmitTwoFingerTap = isTwoFingerTap && !isSteamController

            if isSingleTap || isTwoFingerTap {
                storage.touchpadLastTapTime = now
            }

            storage.isTouchpadTouching = false
            storage.touchpadPosition = .zero
            storage.touchpadPreviousPosition = .zero
            storage.touchpadLastUpdate = 0
            storage.touchpadFramesSinceTouch = 0
            storage.pendingTouchpadDelta = nil
            storage.touchpadClickArmed = false
            storage.touchpadClickFiredDuringTouch = false
            storage.touchpadMovementBlocked = false
            storage.touchpadLongTapFired = false
            storage.touchpadWasTwoFingerDuringTouch = false
            storage.appleTVRemoteCircularScrollActive = false
            storage.appleTVRemoteCircularScrollStartedInOuterRing = false
            let isSecondaryTouching = (now - storage.touchpadSecondaryLastTouchTime) < Config.touchpadSecondaryStaleInterval
            let isTwoFinger = storage.isTouchpadTouching && isSecondaryTouching
            storage.lock.unlock()

            // Fire tap callback if it was a tap (not if long tap was fired)
            if shouldEmitTap {
                emitInputEvent(.touchpadTap)
            }
            if let tapRegion {
                emitInputEvent(.touchpadRegionTap(tapRegion))
            }
            if shouldEmitTwoFingerTap {
                emitInputEvent(.touchpadTwoFingerTap)
            }

            if wasTwoFinger && !isTwoFinger {
                emitInputEvent(.touchpadGesture(TouchpadGesture(
                    centerDelta: .zero,
                    distanceDelta: 0,
                    isPrimaryTouching: false,
                    isSecondaryTouching: isSecondaryTouching
                )))
            }
        }
    }

    nonisolated func updateTouchpadSecondary(x: Float, y: Float) {
        updateTouchpadSecondary(x: x, y: y, isTouchingOverride: nil)
    }

    nonisolated func updateTouchpadSecondary(x: Float, y: Float, isTouching: Bool) {
        updateTouchpadSecondary(x: x, y: y, isTouchingOverride: isTouching)
    }

    private nonisolated func updateTouchpadSecondary(x: Float, y: Float, isTouchingOverride: Bool?) {
        defer { logTouchpadDebugIfNeeded(source: "secondary") }
        storage.lock.lock()

        let newPosition = CGPoint(x: CGFloat(x), y: CGFloat(y))
        let wasTouching = storage.isTouchpadSecondaryTouching
        let wasTwoFinger = storage.isTouchpadTouching && storage.isTouchpadSecondaryTouching
        let now = CFAbsoluteTimeGetCurrent()

        // Detect if finger is on touchpad (non-zero position indicates touch)
        var isTouching = isTouchingOverride ?? (abs(x) > 0.001 || abs(y) > 0.001)
        if isTouchingOverride == nil, !storage.touchpadSecondaryHasSeenTouch, isTouching {
            if let sentinel = storage.touchpadSecondaryIdleSentinel {
                let isNearSentinel = abs(newPosition.x - sentinel.x) <= TouchpadIdleSentinelConfig.activationThreshold &&
                    abs(newPosition.y - sentinel.y) <= TouchpadIdleSentinelConfig.activationThreshold
                if isNearSentinel {
                    isTouching = false
                } else {
                    storage.touchpadSecondaryHasSeenTouch = true
                    storage.touchpadSecondaryIdleSentinel = nil
                }
            } else {
                storage.touchpadSecondaryIdleSentinel = newPosition
                isTouching = false
            }
        }
        if isTouching {
            storage.touchpadSecondaryHasSeenTouch = true
        }

        if isTouching {
            if wasTouching {
                storage.touchpadSecondaryFramesSinceTouch += 1
                storage.touchpadSecondaryLastUpdate = now
                storage.touchpadSecondaryLastTouchTime = now

				if storage.isSteamController && storage.steamLeftTouchpadClickArmed {
					let distance = Double(hypot(
						newPosition.x - storage.steamLeftTouchpadClickStartPosition.x,
						newPosition.y - storage.steamLeftTouchpadClickStartPosition.y
					))
					if distance < Config.steamTouchpadClickMovementThreshold {
						storage.touchpadSecondaryPosition = newPosition
						storage.touchpadSecondaryPreviousPosition = newPosition
						storage.lock.unlock()
						return
					}

					storage.steamLeftTouchpadClickArmed = false
					storage.steamLeftTouchpadClickStartPosition = .zero
					storage.touchpadSecondaryPosition = newPosition
					storage.touchpadSecondaryPreviousPosition = newPosition
					storage.lock.unlock()
					return
				}

                // Skip first 2 frames after touch to let position settle
                if storage.touchpadSecondaryFramesSinceTouch <= 2 {
                    storage.touchpadSecondaryPosition = newPosition
                    storage.touchpadSecondaryPreviousPosition = newPosition
                    storage.lock.unlock()
                    return
                }

                let delta = CGPoint(
                    x: newPosition.x - storage.touchpadSecondaryPosition.x,
                    y: newPosition.y - storage.touchpadSecondaryPosition.y
                )

                let jumpThreshold: CGFloat = 0.3
                let isJump = abs(delta.x) > jumpThreshold || abs(delta.y) > jumpThreshold
                if isJump {
                    storage.touchpadSecondaryPosition = newPosition
                    storage.touchpadSecondaryPreviousPosition = newPosition
                    storage.lock.unlock()
                    return
                }

                storage.touchpadSecondaryPreviousPosition = storage.touchpadSecondaryPosition
                storage.touchpadSecondaryPosition = newPosition

                // Track max distance from start for two-finger tap detection
                let distanceFromStart = hypot(
                    Double(newPosition.x - storage.touchpadSecondaryTouchStartPosition.x),
                    Double(newPosition.y - storage.touchpadSecondaryTouchStartPosition.y)
                )
                storage.touchpadSecondaryMaxDistanceFromStart = max(storage.touchpadSecondaryMaxDistanceFromStart, distanceFromStart)
            } else {
                // Finger just touched - initialize position and tracking for two-finger tap
                storage.touchpadSecondaryPosition = newPosition
                storage.touchpadSecondaryPreviousPosition = newPosition
                storage.isTouchpadSecondaryTouching = true
                storage.touchpadGestureHasCenter = false
                storage.touchpadGesturePreviousCenter = .zero
                storage.touchpadGesturePreviousDistance = 0
                storage.touchpadSecondaryFramesSinceTouch = 0
                storage.touchpadSecondaryLastUpdate = now
                storage.touchpadSecondaryLastTouchTime = now
                storage.touchpadSecondaryTouchStartTime = now
                storage.touchpadSecondaryTouchStartPosition = newPosition
                storage.touchpadSecondaryMaxDistanceFromStart = 0
                let isPrimaryTouching = storage.isTouchpadTouching
                // Mark that two fingers touched during this primary touch session
                if isPrimaryTouching {
                    storage.touchpadWasTwoFingerDuringTouch = true
                }
                let shouldSendInitialGesture = isPrimaryTouching && !storage.isSteamController
                storage.lock.unlock()

                if shouldSendInitialGesture {
                    emitInputEvent(.touchpadGesture(TouchpadGesture(
                        centerDelta: .zero,
                        distanceDelta: 0,
                        isPrimaryTouching: true,
                        isSecondaryTouching: true
                    )))
                }
                return
            }

            let secondaryFresh = (now - storage.touchpadSecondaryLastTouchTime) < Config.touchpadSecondaryStaleInterval
            let primaryDeltaForGesture = CGPoint(
                x: storage.touchpadPosition.x - storage.touchpadPreviousPosition.x,
                y: storage.touchpadPosition.y - storage.touchpadPreviousPosition.y
            )
            let secondaryDeltaForGesture = CGPoint(
                x: storage.touchpadSecondaryPosition.x - storage.touchpadSecondaryPreviousPosition.x,
                y: storage.touchpadSecondaryPosition.y - storage.touchpadSecondaryPreviousPosition.y
            )
            let steamTwoPadGesture = shouldTreatAsTwoPadSteamGestureLocked(
                primaryDelta: primaryDeltaForGesture,
                secondaryDelta: secondaryDeltaForGesture,
                secondaryFresh: secondaryFresh
            )
            let shouldHandleAsGesture = secondaryFresh && (!storage.isSteamController || steamTwoPadGesture)
            let gesture = computeTwoFingerGestureLocked(secondaryFresh: secondaryFresh)
			let shouldSendInactiveGesture = storage.isTouchpadTouching && !shouldHandleAsGesture && shouldSendSteamTwoPadGestureEndLocked()
			let inactiveGesture = shouldSendInactiveGesture
                ? inactiveTouchpadGesture(primaryTouching: true, secondaryTouching: false)
                : nil
            let steamLeftTouchpadDelta = storage.isSteamController && !shouldHandleAsGesture
                ? secondaryDeltaForGesture
                : nil
            storage.lock.unlock()
            if let gesture, shouldHandleAsGesture {
                emitInputEvent(.touchpadGesture(gesture))
            } else {
                if let inactiveGesture {
                    emitInputEvent(.touchpadGesture(inactiveGesture))
                }
                if let steamLeftTouchpadDelta {
                    emitInputEvent(.steamLeftTouchpadMoved(steamLeftTouchpadDelta))
                }
            }
        } else {
            storage.isTouchpadSecondaryTouching = false
            storage.touchpadSecondaryPosition = .zero
            storage.touchpadSecondaryPreviousPosition = .zero
            storage.touchpadSecondaryFramesSinceTouch = 0
			storage.steamLeftTouchpadClickArmed = false
			storage.steamLeftTouchpadClickStartPosition = .zero
            storage.touchpadSecondaryLastUpdate = now
            storage.touchpadGestureHasCenter = false
            storage.touchpadGesturePreviousCenter = .zero
            storage.touchpadGesturePreviousDistance = 0
            storage.steamTwoPadGestureActiveUntil = 0
			storage.steamTwoPadGestureWasActive = false
            let isPrimaryTouching = storage.isTouchpadTouching
            let isTwoFinger = isPrimaryTouching && storage.isTouchpadSecondaryTouching
            storage.lock.unlock()

            if wasTwoFinger && !isTwoFinger {
                emitInputEvent(.touchpadGesture(TouchpadGesture(
                    centerDelta: .zero,
                    distanceDelta: 0,
                    isPrimaryTouching: isPrimaryTouching,
                    isSecondaryTouching: false
                )))
            } else if isPrimaryTouching {
                emitInputEvent(.touchpadGesture(TouchpadGesture(
                    centerDelta: .zero,
                    distanceDelta: 0,
                    isPrimaryTouching: true,
                    isSecondaryTouching: false
                )))
            }
        }
    }

    /// Cached result of the environment variable check (immutable after launch).
    private static let touchpadDebugEnvEnabled: Bool = ProcessInfo.processInfo.environment[Config.touchpadDebugEnvKey] == "1"
    /// Cached UserDefaults check (refreshed every 2 seconds to avoid per-callback IPC).
    private nonisolated(unsafe) static var touchpadDebugDefaultsEnabled: Bool = false
    private nonisolated(unsafe) static var touchpadDebugDefaultsCheckTime: CFAbsoluteTime = 0

    nonisolated func logTouchpadDebugIfNeeded(source: String) {
        if !Self.touchpadDebugEnvEnabled {
            let now = CFAbsoluteTimeGetCurrent()
            if now - Self.touchpadDebugDefaultsCheckTime > 2.0 {
                Self.touchpadDebugDefaultsCheckTime = now
                Self.touchpadDebugDefaultsEnabled = UserDefaults.standard.bool(forKey: Config.touchpadDebugLoggingKey)
            }
            guard Self.touchpadDebugDefaultsEnabled else { return }
        }

        storage.lock.lock()
        // Capture timestamp inside the lock so it is consistent with the stored last-log time.
        let now = CFAbsoluteTimeGetCurrent()
        if now - storage.touchpadDebugLastLogTime < Config.touchpadDebugLogInterval {
            storage.lock.unlock()
            return
        }
        storage.touchpadDebugLastLogTime = now

        let primary = storage.touchpadPosition
        let secondary = storage.touchpadSecondaryPosition
        let primaryTouching = storage.isTouchpadTouching
        let secondaryTouching = storage.isTouchpadSecondaryTouching
        let blocked = storage.touchpadMovementBlocked
		let isAppleTVRemote = storage.isAppleTVRemote
		let previousPrimary = storage.touchpadPreviousPosition
        let distance = hypot(primary.x - secondary.x, primary.y - secondary.y)
        let secondaryFresh = (now - storage.touchpadSecondaryLastTouchTime) < Config.touchpadSecondaryStaleInterval
        storage.lock.unlock()

		if isAppleTVRemote, primaryTouching {
			let radius = hypot(primary.x, primary.y)
			let angle = atan2(primary.y, primary.x)
			let previousRadius = hypot(previousPrimary.x, previousPrimary.y)
			let previousAngle = atan2(previousPrimary.y, previousPrimary.x)
			let angleDelta = Self.shortestAngleDelta(from: previousAngle, to: angle)
			Self.logTouchpadDebug(String(
				format: "[ControllerKeys] TP[AppleTV:%@] p=(%.3f,%.3f) prev=(%.3f,%.3f) r=%.3f prevR=%.3f angle=%.3f dAngle=%.3f touch=%d blocked=%d",
				source,
				primary.x,
				primary.y,
				previousPrimary.x,
				previousPrimary.y,
				radius,
				previousRadius,
				angle,
				angleDelta,
				primaryTouching ? 1 : 0,
				blocked ? 1 : 0
			))
			return
		}

		Self.logTouchpadDebug(String(
			format: "[ControllerKeys] TP[%@] p=(%.3f,%.3f) s=(%.3f,%.3f) touch=%d/%d blocked=%d dist=%.3f fresh=%d",
			source,
			primary.x, primary.y,
			secondary.x, secondary.y,
            primaryTouching ? 1 : 0,
            secondaryTouching ? 1 : 0,
			blocked ? 1 : 0,
			distance,
			secondaryFresh ? 1 : 0
		))
    }

	private nonisolated static func logTouchpadDebug(_ message: String) {
		os_log("%{public}@", type: .info, message)
	}

    private nonisolated static func shortestAngleDelta(from previous: CGFloat, to current: CGFloat) -> CGFloat {
		var delta = current - previous
		while delta > .pi {
			delta -= 2 * .pi
		}
		while delta < -.pi {
			delta += 2 * .pi
		}
		return delta
    }

    /// Arms/disarms touchpad click and detects two-finger clicks.
    /// Returns true if this is a two-finger click (on release), in which case the normal button handling should be suppressed.
    nonisolated func armTouchpadClick(pressed: Bool) -> Bool {
        storage.lock.lock()
        // Capture timestamp inside the lock so it is consistent with touchpadSecondaryLastTouchTime.
        let now = CFAbsoluteTimeGetCurrent()
        if pressed {
            storage.touchpadClickArmed = true
            storage.touchpadClickStartPosition = storage.touchpadPosition
            storage.touchpadClickFiredDuringTouch = true  // Suppress tap when touch ends
            storage.pendingTouchpadDelta = nil
            storage.touchpadFramesSinceTouch = 0

            // Check if two fingers are on the touchpad
            let isPrimaryTouching = storage.isTouchpadTouching
            let secondaryFresh = (now - storage.touchpadSecondaryLastTouchTime) < Config.touchpadSecondaryStaleInterval
            let isTwoFinger = isPrimaryTouching && secondaryFresh
            storage.touchpadTwoFingerClickArmed = isTwoFinger
            storage.lock.unlock()
            return false  // On press, don't suppress yet
        } else {
            storage.touchpadClickArmed = false
            let wasTwoFingerClick = storage.touchpadTwoFingerClickArmed
            storage.touchpadTwoFingerClickArmed = false
            storage.lock.unlock()
            return wasTwoFingerClick  // On release, return whether to suppress normal handling
        }
    }
}
