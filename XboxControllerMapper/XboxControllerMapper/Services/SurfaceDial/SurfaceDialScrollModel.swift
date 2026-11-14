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
	/// At fine resolution, speed comes from the 1° ticks over this window
	/// rather than from gaps between detents, so a flick of only 15–40°
	/// (1–4 detents, as captured) is measured from its first detent.
	static let speedWindow: Double = 0.06
	/// Measured flicks spin from 120°/s. Captured flicks leave the hand at
	/// 150–350°/s; brisk turns that settle to a stop end near 100°/s.
	static let fineFastRate: Double = 12
	/// Ticks arrive every ~15 ms while turning; this long without one means
	/// the hand let go, and the glide takes the speed it left at.
	static let releaseInterval: Double = 0.045

	private(set) var rate: Double = 0
	/// Signed glide velocity in pixels per second, applied once detents stop.
	private(set) var velocity: Double = 0
	/// Signed pixels of recent detents still easing in.
	private(set) var pending: Double = 0
	private var direction = 0
	private var lastDetentTime: Double?
	private var lastFrameTime: Double?
	/// Fine ticks (in detents) over the last `speedWindow`.
	private var recentMotion: [(time: Double, detents: Double)] = []
	private var motionSign = 0
	private var lastMotionTime: Double?
	private var released = false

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
		}
		if let measured = measuredRate(endingAt: time) {
			rate = measured
		} else if Int(sign) == self.direction, let last = lastDetentTime {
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
		released = false

		guard let gain = gain(at: rate) else {
			velocity = 0
			return sign * Self.stepPixels + flushPending()
		}
		let impulse = sign * Self.stepPixels * gain
		pending += impulse * (1 - Self.immediateShare)
		velocity = sign * rate * Self.stepPixels * gain
		if lastFrameTime == nil { lastFrameTime = time }
		return impulse * Self.immediateShare
	}

	/// Fine-resolution motion: every report's raw ticks, before they add up
	/// to detents. Only measures speed; detents still do the scrolling.
	mutating func motion(ticks: Int, ticksPerDetent: Int, at time: Double) {
		guard ticks != 0 else { return }
		let sign = ticks > 0 ? 1 : -1
		if sign != motionSign {
			recentMotion.removeAll()
			motionSign = sign
		}
		recentMotion.removeAll { $0.time <= time - Self.speedWindow }
		recentMotion.append((time, Double(abs(ticks)) / Double(max(ticksPerDetent, 1))))
		lastMotionTime = time
		released = false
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
		// Hold the glide while the Dial keeps turning; coast once it stops.
		if velocity != 0, let lastMotionTime, !released, time - lastMotionTime > Self.releaseInterval {
			// Let go: glide at the speed the hand left at, or not at all if
			// the turn was already settling to a stop.
			released = true
			let releaseRate = measuredRate(endingAt: lastMotionTime) ?? 0
			if let gain = gain(at: releaseRate) {
				velocity = Double(direction) * releaseRate * Self.stepPixels * gain
			} else {
				velocity = 0
			}
		}
		let expectedInterval = rate > 0 ? 1 / rate : Self.rateResetInterval
		let stopped = lastMotionTime.map { released && time - $0 > Self.releaseInterval }
			?? lastDetentTime.map { time - $0 > expectedInterval * 1.5 } ?? false
		if velocity != 0, stopped {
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
		recentMotion.removeAll()
		motionSign = 0
		lastMotionTime = nil
		released = false
	}

	/// Detents/s over the fine ticks just before `time`, if the Dial is
	/// reporting them.
	private func measuredRate(endingAt time: Double) -> Double? {
		guard let lastMotionTime, time - lastMotionTime <= Self.speedWindow else { return nil }
		let detents = recentMotion.filter { $0.time > time - Self.speedWindow && $0.time <= time }
			.reduce(0) { $0 + $1.detents }
		return detents / Self.speedWindow
	}

	/// Distance multiplier for a spin at `rate`, or nil for a plain step.
	private func gain(at rate: Double) -> Double? {
		let threshold = lastMotionTime == nil ? Self.fastRate : Self.fineFastRate
		guard rate >= threshold else { return nil }
		return min(1 + Self.accelerationPerRate * (rate - threshold), Self.maxGain)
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
