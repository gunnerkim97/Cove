import AppKit

/// A short back-and-forth while holding a drag. No keyboard monitor or event tap.
/// Samples only drag coordinates and mouse-up events, and keeps no history after release.
struct ShakeGesture {
    private var origin: CGPoint?
    private var extreme = 0.0
    private var horizontal = true
    private var direction = 0.0
    private var lastTime = 0.0
    private var started = 0.0
    private var reversals = 0
    private var fired = false

    mutating func end() { self = ShakeGesture() }

    mutating func push(_ point: CGPoint, time: TimeInterval) -> Bool {
        guard !fired else { return false }
        if origin == nil || time - lastTime > 0.24 || time < lastTime || time - started > 0.95 {
            origin = point
            started = time
            direction = 0
            reversals = 0
        }
        lastTime = time
        guard let origin else { return false }
        let x = point.x-origin.x, y = point.y-origin.y
        if direction == 0 {
            horizontal = abs(x) >= abs(y)
            let delta = horizontal ? x : y
            guard abs(delta) >= 18 else { return false }
            direction = delta.sign == .minus ? -1 : 1
            extreme = delta
            return false
        }
        let axis = horizontal ? x : y
        let perpendicular = horizontal ? y : x
        if abs(axis) > 245 || abs(perpendicular) > 152 {
            self.origin = point; direction = 0; reversals = 0; started = time
            return false
        }
        if (axis - extreme)*direction > 0 {
            extreme = axis
        } else if (extreme-axis)*direction >= 29 {
            reversals += 1
            direction = -direction
            extreme = axis
            if reversals >= 3 && time - started >= 0.095 {
                fired = true
                return true
            }
        }
        return false
    }
}

final class SystemShake {
    private var monitor: Any?
    private var gesture = ShakeGesture()
    private var lastChange = Int.min
    init() {}
    func start(action: @escaping (NSPoint) -> Void) {
        stop()
        monitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDragged, .leftMouseUp]) { [weak self] event in
            guard let self else { return }
            if event.type == .leftMouseUp {
                self.gesture.end()
                return
            }
            // A drag pasteboard sequence change separates back-to-back drags if
            // another app consumed the last mouse-up. Never read its contents.
            let board = NSPasteboard(name: .drag)
            let sequence = board.changeCount
            if sequence != self.lastChange {
                self.lastChange = sequence
                self.gesture.end()
            }
            let point = NSEvent.mouseLocation
            if self.gesture.push(point, time: event.timestamp),
               !(board.types ?? []).isEmpty {
                action(point)
            }
        }
    }
    func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        gesture.end()
    }
    deinit { stop() }
}
