import CoreGraphics
import Foundation

struct TouchPoint {
    let id: Int32
    let x: Double   // normalized 0...1
    let y: Double
}

/// Posts the same magnify gesture a trackpad pinch produces, so every app
/// that supports pinch-to-zoom (Safari, Preview, Maps, Photos, ...) responds.
enum ZoomEvent {
    static let began: Int64 = 1, changed: Int64 = 2, ended: Int64 = 4

    static func make(magnification: Double, phase: Int64) -> CGEvent? {
        guard let e = CGEvent(source: nil),
              let gesture = CGEventType(rawValue: 29),          // NSEventTypeGesture
              let fHIDType = CGEventField(rawValue: 110),
              let fAmount = CGEventField(rawValue: 113),
              let fPhase = CGEventField(rawValue: 132) else { return nil }
        e.type = gesture
        e.setIntegerValueField(fHIDType, value: 8)              // kIOHIDEventTypeZoom
        e.setDoubleValueField(fAmount, value: magnification)
        e.setIntegerValueField(fPhase, value: phase)
        return e
    }

    static func post(magnification: Double, phase: Int64) {
        make(magnification: magnification, phase: phase)?.post(tap: .cgSessionEventTap)
    }
}

/// Turns raw two-finger touch frames into a pinch gesture.
///
/// Called on the multitouch thread for every frame; the scroll event tap on
/// the main thread asks it whether a scroll should be swallowed. All state is
/// guarded by `lock`.
final class PinchRecognizer {
    private enum State { case idle, tracking, pinching, rejected }

    // Tuning, in millimetres on the mouse surface.
    private let startThreshold = 2.5      // spread change needed to begin a pinch
    private let rejectTravel = 6.0        // fingers moved together this far => it's a scroll
    private let dominance = 1.5           // spread change must beat travel by this factor
    private let referenceSpread = 22.0    // spread change that doubles the zoom at 1x sensitivity

    private let lock = NSLock()
    private var state = State.idle
    private var ids: (Int32, Int32) = (0, 0)
    private var startSpread = 0.0
    private var startCenter = CGPoint.zero
    private var lastSpread = 0.0
    private var momentumBlockUntil = 0.0
    private var lastFrame = ProcessInfo.processInfo.systemUptime
    private var surfaces: [MTDeviceRef: (w: Double, h: Double)] = [:]

    private var _enabled = true
    private var _sensitivity = 1.0

    var enabled: Bool {
        get { lock.withLock { _enabled } }
        set { lock.withLock { _enabled = newValue; if !newValue { finish() } } }
    }
    var sensitivity: Double {
        get { lock.withLock { _sensitivity } }
        set { lock.withLock { _sensitivity = newValue } }
    }

    func setSurface(device: MTDeviceRef, widthMM: Double, heightMM: Double) {
        // Fall back to the Magic Mouse touch area if the device won't say.
        let ok = widthMM > 10 && heightMM > 10
        lock.withLock { surfaces[device] = ok ? (widthMM, heightMM) : (52, 90) }
    }

    func reset() { lock.withLock { finish(); surfaces.removeAll() } }

    /// Must hold `lock`.
    private func finish() {
        if state == .pinching {
            ZoomEvent.post(magnification: 0, phase: ZoomEvent.ended)
            // The fingers were also "scrolling" as far as macOS knows; don't
            // let that scroll coast after the pinch.
            momentumBlockUntil = ProcessInfo.processInfo.systemUptime + 1.5
            debugLog("pinch ended")
        }
        state = .idle
    }

    /// Seconds since the mouse last delivered a touch frame.
    var secondsSinceLastFrame: Double {
        lock.withLock { ProcessInfo.processInfo.systemUptime - lastFrame }
    }

    func process(device: MTDeviceRef, touches: [TouchPoint]) {
        lock.lock(); defer { lock.unlock() }
        lastFrame = ProcessInfo.processInfo.systemUptime
        guard _enabled, touches.count == 2 else { finish(); return }

        let surface = surfaces[device] ?? (52, 90)
        let a = touches[0].id < touches[1].id ? touches[0] : touches[1]
        let b = touches[0].id < touches[1].id ? touches[1] : touches[0]
        let ax = a.x * surface.w, ay = a.y * surface.h
        let bx = b.x * surface.w, by = b.y * surface.h
        let spread = hypot(bx - ax, by - ay)
        let center = CGPoint(x: (ax + bx) / 2, y: (ay + by) / 2)

        if state != .idle && (a.id, b.id) != ids { finish() }

        switch state {
        case .idle:
            ids = (a.id, b.id)
            startSpread = spread
            startCenter = center
            state = .tracking

        case .tracking:
            let change = abs(spread - startSpread)
            let travel = hypot(center.x - startCenter.x, center.y - startCenter.y)
            if change > startThreshold && change > travel * dominance {
                state = .pinching
                lastSpread = spread
                ZoomEvent.post(magnification: 0, phase: ZoomEvent.began)
                debugLog("pinch began (spread \(startSpread) -> \(spread) mm)")
            } else if travel > rejectTravel {
                state = .rejected     // a two-finger scroll/swipe; ignore until lift
            }

        case .pinching:
            let delta = (spread - lastSpread) / referenceSpread * _sensitivity
            lastSpread = spread
            if delta != 0 {
                ZoomEvent.post(magnification: delta, phase: ZoomEvent.changed)
            }

        case .rejected:
            break
        }
    }

    /// Scroll-wheel events the mouse generates while the fingers pinch (and
    /// the momentum that follows) would fight the zoom, so they are dropped.
    func shouldSwallowScroll(isMomentum: Bool) -> Bool {
        lock.lock(); defer { lock.unlock() }
        if state == .pinching { return true }
        if momentumBlockUntil > 0 {
            if isMomentum && ProcessInfo.processInfo.systemUptime < momentumBlockUntil {
                return true
            }
            momentumBlockUntil = 0    // a fresh scroll started; stop blocking
        }
        return false
    }
}
