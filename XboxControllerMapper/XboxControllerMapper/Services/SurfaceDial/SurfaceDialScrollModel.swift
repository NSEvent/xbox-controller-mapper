import Foundation

/// Turns Surface Dial detents into scrolling that feels like a good wheel:
/// a slow turn moves one discrete step per detent, while a fast spin scrolls
/// smoothly with acceleration and keeps gliding (with friction) after the
/// Dial stops.
///
/// Latency comes first: every detent moves the page in the same instant it
/// arrives. On a spin only half the step is posted at once and the rest
/// eases in over a few frames, so 20+ reports/s still look smooth.
///
/// Pure and clock-driven so it can be tested; `SurfaceDialHIDSession` posts
/// what it returns. Positive pixels move the page down (clockwise default).
nonisolated struct SurfaceDialScrollModel {
	/// Pixels per detent for slow, deliberate turns.
	static let stepPixels: Double = 32
	/// Detents per second where a turn becomes a spin. Ordinary turning, even
	/// brisk, stays below this and moves exactly one step per detent; only a
	/// flick (~20+ detents/s, one report per ~45 ms over BLE) accelerates.
	static let fastRate: Double = 18
	/// Extra distance per detent/s above `fastRate`, capped at `maxGain`.
	static let accelerationPerRate: Double = 0.25
	static let maxGain: Double = 4
	/// Share of a spinning detent posted the instant it arrives.
	static let immediateShare: Double = 0.5
	/// Time constant for easing in the rest of a spinning detent.
	static let easeTimeConstant: Double = 0.015
	/// Glide decay time constant once the Dial stops: velocity falls to ~37%
	/// after this long.
	static let glideTimeConstant: Double = 0.30
	/// Below this the glide stops.
	static let stopVelocity: Double = 40
	/// A pause longer than this starts a fresh, slow turn.
	static let rateResetInterval: Double = 0.25

	private(set) var rate: Double = 0
	/// Signed glide velocity in pixels per second, applied once detents stop.
	private(set) var velocity: Double = 0
	/// Signed pixels of recent detents still easing in.
	private(set) var pending: Double = 0
	private var direction = 0
	private var lastDetentTime: Double?
	private var lastFrameTime: Double?

	var isGliding: Bool { velocity != 0 || pending != 0 }

	/// One detent; `direction` is +1 (page down) or -1. Returns pixels to
	/// post immediately.
	mutating func detent(direction: Int, at time: Double) -> Double {
		let sign = direction >= 0 ? 1.0 : -1.0
		if Int(sign) != self.direction, isGliding {
			// Turning back against a glide catches it: everything stops and
			// this detent is spent on the catch, so the page doesn't lurch the
			// other way. Further detents scroll normally from a standstill.
			reset()
			self.direction = Int(sign)
			lastDetentTime = time
			return 0
		}
		if Int(sign) != self.direction {
			// Reversing stops all motion outright, like grabbing a wheel.
			velocity = 0
			pending = 0
			rate = 0
		} else if let last = lastDetentTime {
			let interval = time - last
			if interval > Self.rateResetInterval {
				rate = 0
			} else {
				let instantaneous = 1 / max(interval, 0.005)
				rate = rate == 0 ? instantaneous : (rate + instantaneous) / 2
			}
		}
		self.direction = Int(sign)
		lastDetentTime = time

		guard rate >= Self.fastRate else {
			velocity = 0
			return sign * Self.stepPixels + flushPending()
		}
		let gain = min(1 + Self.accelerationPerRate * (rate - Self.fastRate), Self.maxGain)
		let impulse = sign * Self.stepPixels * gain
		pending += impulse * (1 - Self.immediateShare)
		velocity = sign * rate * Self.stepPixels * gain
		if lastFrameTime == nil { lastFrameTime = time }
		return impulse * Self.immediateShare
	}

	/// One display-rate frame: eases in pending detents and, once the Dial
	/// has stopped, glides. Returns pixels to post now.
	mutating func frame(at time: Double) -> Double {
		guard isGliding, let last = lastFrameTime else {
			lastFrameTime = nil
			return 0
		}
		let dt = min(max(time - last, 0), 0.05)
		lastFrameTime = time

		var pixels = 0.0
		if pending != 0 {
			let eased = pending * (1 - exp(-dt / Self.easeTimeConstant))
			pending -= eased
			pixels += eased
			if abs(pending) < 0.5 {
				pixels += pending
				pending = 0
			}
		}
		// Hold the glide while detents keep arriving; coast once they stop.
		let expectedInterval = rate > 0 ? 1 / rate : Self.rateResetInterval
		if velocity != 0, let lastDetentTime, time - lastDetentTime > expectedInterval * 1.5 {
			pixels += velocity * dt
			velocity *= exp(-dt / Self.glideTimeConstant)
			if abs(velocity) < Self.stopVelocity { velocity = 0 }
		}
		if !isGliding { lastFrameTime = nil }
		return pixels
	}

	/// Stops all motion (disconnect / stop).
	mutating func reset() {
		velocity = 0
		pending = 0
		rate = 0
		direction = 0
		lastDetentTime = nil
		lastFrameTime = nil
	}

	/// A slow step after a spin lands any still-easing distance at once.
	private mutating func flushPending() -> Double {
		defer {
			pending = 0
			lastFrameTime = nil
		}
		return pending
	}
}
