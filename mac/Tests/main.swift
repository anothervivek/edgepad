final class Log: PadOutput {
    var e: [String] = []
    func sliderBegan(_ z: Zone) { e.append("began \(z)") }
    func sliderMoved(_ z: Zone, delta: Double) { e.append("\(z) " + String(Int((delta * 100).rounded()))) }
    func step(_ z: Zone, _ d: Int) { e.append("step \(d)") }
    func hover(_ z: Zone, _ i: Int?) { e.append("hover " + (i.map(String.init) ?? "-")) }
    func fire(_ z: Zone, _ i: Int) { e.append("fire \(z) \(i)") }
    func ended() { e.append("end") }
}
var failed = 0
func expect(_ name: String, _ ok: Bool, _ detail: String = "") { if !ok { failed += 1 }; print(ok ? "ok   " : "FAIL ", name, ok ? "" : detail) }
func check(_ name: String, _ want: [String], _ layout: [Zone: Behaviour] = [.left: .slider, .right: .slider, .top: .buttons(5), .bottom: .steps], _ run: (PadController) -> Void) {
    let c = PadController(), l = Log(); c.output = l; c.layout = layout; run(c)
    expect(name, l.e == want, "got \(l.e) want \(want)")
}
func t(_ x: Double, _ y: Double, _ id: Int64 = 1) -> Touch { Touch(id: id, x: x, y: y) }
check("inactive does nothing", []) { $0.update([t(0.95, 0.5)]); $0.update([]) }
check("right edge slides", ["began right", "right 25", "end"]) { $0.setActive(true); $0.update([t(0.95, 0.4)]); $0.update([t(0.95, 0.6)]); $0.update([]) }
check("slider keeps zone when finger drifts", ["began left", "left -25"]) { $0.setActive(true); $0.update([t(0.05, 0.5)]); $0.update([t(0.5, 0.3)]) }
check("sensitivity doubles", ["began left", "left 50"]) { $0.sensitivity = 2; $0.setActive(true); $0.update([t(0.05, 0.3)]); $0.update([t(0.05, 0.5)]) }
check("top fires on lift", ["hover 1", "hover 2", "end", "fire top 2"]) { $0.setActive(true); $0.update([t(0.3, 0.95)]); $0.update([t(0.5, 0.95)]); $0.update([]) }
check("top cancelled by sliding away", ["hover 1", "hover -", "end"]) { $0.setActive(true); $0.update([t(0.3, 0.95)]); $0.update([t(0.3, 0.3)]); $0.update([]) }
check("key release cancels", ["hover 1", "end"]) { $0.setActive(true); $0.update([t(0.3, 0.95)]); $0.setActive(false); $0.update([]) }
check("bottom slide steps", ["step 1", "step 1", "step -1", "end"]) { $0.setActive(true); $0.update([t(0.4, 0.05)]); $0.update([t(0.57, 0.05)]); $0.update([t(0.47, 0.05)]); $0.update([]) }
check("bottom tap steps", ["end", "step -1"]) { $0.setActive(true); $0.update([t(0.2, 0.05)]); $0.update([]) }
check("finger already down is ignored", ["began right"]) { $0.update([t(0.95, 0.5)]); $0.setActive(true); $0.update([t(0.95, 0.6)]); $0.update([]); $0.update([t(0.95, 0.5, 2)]) }
check("second finger never takes over", ["began right", "end"]) { $0.setActive(true); $0.update([t(0.95, 0.5)]); $0.update([t(0.05, 0.5, 2)]); $0.update([t(0.05, 0.6, 2)]) }
check("buttons on a side read top to bottom", ["hover 0", "hover 1", "end", "fire left 1"], [.left: .buttons(2)]) { $0.setActive(true); $0.update([t(0.05, 0.9)]); $0.update([t(0.05, 0.1)]); $0.update([]) }
check("slider along the top", ["began top", "top 25"], [.top: .slider]) { $0.setActive(true); $0.update([t(0.4, 0.95)]); $0.update([t(0.6, 0.95)]) }
check("corners belong to the sides", ["began right"]) { $0.setActive(true); $0.update([t(0.95, 0.95)]) }
check("top buttons fill the space between the sides", ["hover 0", "end", "fire top 0", "hover 4", "end", "fire top 4"]) { $0.setActive(true); $0.update([t(0.13, 0.95)]); $0.update([]); $0.update([t(0.87, 0.95)]); $0.update([]) }
check("empty button list is safe", ["end"], [.top: .buttons(0)]) { $0.setActive(true); $0.update([t(0.4, 0.95)]); $0.update([]) }
do {
    let c = PadController(); c.layout = [.right: .slider]; c.setActive(true)
    c.update([t(0.05, 0.95)]); expect("an edge set to nothing leaves the cursor free", !c.capturing); c.update([])
    c.update([t(0.95, 0.95)]); expect("corner goes to the edge that is on", c.capturing && c.zone == .right)
}
let L: UInt64 = 0x100008, R: UInt64 = 0x100010
var k = TriggerState()
k.flags(L); expect("left command works by default", k.active)
k.flags(0); k.flags(R); expect("right command works by default", k.active)
k.otherKey(); expect("shortcut cancels", !k.active)
k.flags(R); expect("still cancelled until release", !k.active)
k.flags(0); k.flags(R); expect("works again after release", k.active)
k.flags(R | 0x20002); expect("command + shift is a shortcut", !k.active)
k = TriggerState(trigger: "rightCommand"); k.flags(L); expect("right-only ignores left", !k.active); k.flags(L | R); expect("right-only sees right", k.active)
print(failed == 0 ? "all passed" : "\(failed) failed")
if failed > 0 { fatalError() }
