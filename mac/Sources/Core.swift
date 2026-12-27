import Foundation

/// One finger. x and y are 0...1 with the origin at the bottom-left of the trackpad.
struct Touch { var id: Int64; var x: Double; var y: Double }

enum Zone: String, CaseIterable { case top, left, right, bottom, middle }
enum Behaviour { case slider, steps, buttons(Int), off }

protocol PadOutput: AnyObject {
    func sliderBegan(_ zone: Zone)
    func sliderMoved(_ zone: Zone, delta: Double)
    func step(_ zone: Zone, _ direction: Int)
    func hover(_ zone: Zone, _ index: Int?)
    func fire(_ zone: Zone, _ index: Int)
    func ended()
}

/// Turns raw touches into actions. No macOS calls in here, so it can be tested on its own.
final class PadController {
    static let sideWidth = 0.12, stripHeight = 0.18

    weak var output: PadOutput?
    var layout: [Zone: Behaviour] = [:]
    var edgeSize = 1.0, sensitivity = 1.0
    private(set) var active = false
    private(set) var zone: Zone?
    /// True while a finger is working an edge; the cursor is held still only then.
    var capturing: Bool { zone != nil && zone != .middle }

    private var currentID: Int64?
    private var start = 0.0, anchor = 0.0, last = 0.0
    private var stepped = false
    private var hovered: Int?
    private var present = Set<Int64>()
    private var ignored = Set<Int64>()   // fingers that were down before they could count

    private func isOn(_ z: Zone) -> Bool { if case .off = layout[z] ?? .off { return false }; return true }

    func zone(x: Double, y: Double) -> Zone {
        let w = Self.sideWidth * edgeSize, h = Self.stripHeight * edgeSize
        // The sides run the full height; top and bottom fit between them, as in the picture.
        if x < w, isOn(.left) { return .left }
        if x > 1 - w, isOn(.right) { return .right }
        if y > 1 - h, isOn(.top) { return .top }
        if y < h, isOn(.bottom) { return .bottom }
        return .middle
    }

    func setActive(_ on: Bool) {
        guard on != active else { return }
        active = on
        ignored = present
        cancel()
    }

    func update(_ touches: [Touch]) {
        present = Set(touches.map(\.id))
        guard active else { return }
        ignored.formIntersection(present)
        if let id = currentID {
            if let t = touches.first(where: { $0.id == id }) { move(t) } else { lift() }
        } else if let t = touches.first(where: { !ignored.contains($0.id) }) {
            begin(t)
        }
        // Extra fingers never take over when the first one lifts.
        for id in present where id != currentID { ignored.insert(id) }
    }

    /// Position along the edge, and how far the finger has strayed from it.
    private func along(_ t: Touch, _ z: Zone) -> Double { z == .left || z == .right ? t.y : t.x }
    private func away(_ t: Touch, _ z: Zone) -> Double {
        switch z { case .left: return t.x; case .right: return 1 - t.x; case .top: return 1 - t.y; default: return t.y }
    }

    private func begin(_ t: Touch) {
        let z = zone(x: t.x, y: t.y)
        currentID = t.id; zone = z
        start = along(t, z); anchor = start; last = start; stepped = false
        switch layout[z] ?? .off {
        case .slider: output?.sliderBegan(z)
        case .buttons(let n): setHover(t, z, n)
        default: break
        }
    }

    private func move(_ t: Touch) {
        guard let z = zone else { return }
        last = along(t, z)
        switch layout[z] ?? .off {
        case .slider: output?.sliderMoved(z, delta: (last - start) * 1.25 * sensitivity)
        case .buttons(let n): setHover(t, z, n)
        case .steps:
            let size = 0.08 / sensitivity
            while abs(last - anchor) >= size {
                let dir = last > anchor ? 1 : -1
                anchor += Double(dir) * size
                stepped = true
                output?.step(z, dir)
            }
        case .off: break
        }
    }

    private func setHover(_ t: Touch, _ z: Zone, _ n: Int) {
        // Buttons on the sides read top to bottom. Sliding well away from the edge cancels.
        let w = Self.sideWidth * edgeSize
        let p = z == .left || z == .right ? 1 - t.y : (t.x - w) / (1 - 2 * w)
        let i: Int? = n == 0 || away(t, z) > 0.4 ? nil : min(n - 1, max(0, Int(p * Double(n))))
        if i != hovered { hovered = i; output?.hover(z, i) }
    }

    private func lift() {
        let z = zone, h = hovered, tapped = !stepped, p = last
        cancel()
        guard let z = z else { return }
        switch layout[z] ?? .off {
        case .buttons: if let h = h { output?.fire(z, h) }
        case .steps: if tapped { output?.step(z, p < 0.5 ? -1 : 1) }
        default: break
        }
    }

    private func cancel() {
        let had = currentID != nil
        currentID = nil; zone = nil; hovered = nil
        if had { output?.ended() }
    }
}

/// Decides from the modifier flags whether the chosen key is being held by itself.
struct TriggerState {
    static let choices: [(id: String, name: String, group: UInt64, side: UInt64)] = [
        ("command", "Either ⌘ Command", 0x100000, 0), ("rightCommand", "Right ⌘ Command", 0x100000, 0x10), ("leftCommand", "Left ⌘ Command", 0x100000, 0x08),
        ("option", "Either ⌥ Option", 0x80000, 0), ("rightOption", "Right ⌥ Option", 0x80000, 0x40), ("leftOption", "Left ⌥ Option", 0x80000, 0x20),
        ("control", "Either ⌃ Control", 0x40000, 0), ("fn", "fn / Globe", 0x800000, 0)]
    static func choice(_ id: String) -> (id: String, name: String, group: UInt64, side: UInt64) { choices.first { $0.id == id } ?? choices[0] }

    var trigger: String
    init(trigger: String = "command") { self.trigger = trigger }
    private(set) var held = false
    private var spoiled = false   // another key was pressed, so this is a normal shortcut
    var active: Bool { held && !spoiled }

    mutating func flags(_ f: UInt64) {
        let c = Self.choice(trigger)
        let groups = f & 0x9E0000   // shift, control, option, command, fn
        held = f & c.group != 0 && (c.side == 0 || f & c.side != 0)
        if !held { spoiled = false } else if groups != c.group { spoiled = true }
    }
    mutating func otherKey() { if held { spoiled = true } }
}
