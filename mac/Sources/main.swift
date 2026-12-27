import AppKit
import SwiftUI

final class App: NSObject, NSApplicationDelegate, NSMenuDelegate, NSWindowDelegate, PadOutput {
    private let pad = PadController()
    private let overlay = Overlay()
    private var store: Store!
    private var trigger = TriggerState()
    private var item: NSStatusItem!
    private var tap: CFMachPort?
    private var enabled = true
    private var frozenAt: CGPoint?
    private var swallowedButtons = Set<Int64>()
    private var baseLevel = 0.0
    private var window: NSWindow?
    private var testing = false

    func applicationDidFinishLaunching(_ n: Notification) {
        var problem: String?
        do { store = Store(try Config.load()) } catch {
            store = Store(Config()); problem = "Your settings file couldn't be read, so defaults are in use. Any change here replaces it."
        }
        store.problem = problem
        store.onChange = { [weak self] in self?.apply($0) }
        apply(store.config)
        pad.output = self

        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "rectangle.and.hand.point.up.left.filled", accessibilityDescription: "EdgePad")
        item.menu = NSMenu(); item.menu?.delegate = self
        installEditMenu()

        TouchReader.shared.onFrame = { [weak self] in if self?.testing == false { self?.touches($0) } }
        TouchReader.shared.start()
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.setActive(false)
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { TouchReader.shared.start() }
        }
        // The key's state can be read without any permission. The event tap below is only an upgrade.
        let poll = Timer(timeInterval: 0.04, repeats: true) { [weak self] _ in self?.pollKey() }
        poll.tolerance = 0.01
        RunLoop.main.add(poll, forMode: .common)
        if CommandLine.arguments.contains("--selftest") { DispatchQueue.main.asyncAfter(deadline: .now() + 2) { self.selfTest() } }
        Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] t in
            if self?.startTap() ?? true { t.invalidate() }
        }
        showWindow()
    }
    func applicationWillTerminate(_ n: Notification) { setActive(false) }

    private func apply(_ c: Config) {
        setActive(false)
        if trigger.trigger != c.trigger { trigger = TriggerState(trigger: c.trigger) }
        pad.layout = Dictionary(uniqueKeysWithValues: [Zone.top, .left, .right, .bottom].map { ($0, c[$0].behaviour) })
        pad.edgeSize = c.edgeSize; pad.sensitivity = c.sensitivity
        overlay.model.config = c
    }

    // MARK: Window and menu

    func applicationShouldHandleReopen(_ a: NSApplication, hasVisibleWindows: Bool) -> Bool { showWindow(); return false }
    @objc private func showWindow() {
        if window == nil {
            let host = NSHostingController(rootView: SettingsView(store: store, openPrivacy: { [weak self] in self?.openPrivacy() }, runTest: { [weak self] in self?.selfTest() }))
            host.sceneBridgingOptions = [.toolbars, .title]
            let w = NSWindow(contentViewController: host)
            w.styleMask = [.titled, .closable, .miniaturizable, .fullSizeContentView]; w.toolbarStyle = .unified; w.title = "EdgePad"; w.isReleasedWhenClosed = false
            w.delegate = self; w.center(); window = w
        }
        NSApp.setActivationPolicy(.regular)   // Dock icon while the window is open
        window?.makeKeyAndOrderFront(nil)
        DispatchQueue.main.async { self.window?.makeFirstResponder(nil) }   // don't start inside a text field
        NSApp.activate(ignoringOtherApps: true)
    }
    @objc private func showAbout() { store.page = .about; showWindow() }
    func windowWillClose(_ n: Notification) { store.stopRecording(); NSApp.setActivationPolicy(.accessory) }

    /// Gives text fields their usual copy and paste shortcuts.
    private func installEditMenu() {
        let main = NSMenu(), appItem = NSMenuItem(), editItem = NSMenuItem()
        appItem.submenu = NSMenu(); editItem.submenu = NSMenu(title: "Edit")
        add(appItem.submenu!, "About EdgePad", #selector(showAbout)); appItem.submenu!.addItem(.separator())
        appItem.submenu!.addItem(withTitle: "Quit EdgePad", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        for (t, s, k) in [("Cut", #selector(NSText.cut(_:)), "x"), ("Copy", #selector(NSText.copy(_:)), "c"), ("Paste", #selector(NSText.paste(_:)), "v"),
                          ("Select All", #selector(NSText.selectAll(_:)), "a")] { editItem.submenu!.addItem(withTitle: t, action: s, keyEquivalent: k) }
        main.addItem(appItem); main.addItem(editItem); NSApp.mainMenu = main
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let r = TouchReader.shared
        menu.addItem(withTitle: r.deviceCount == 0 ? "No trackpad found" : "Ready", action: nil, keyEquivalent: "")
        menu.addItem(.separator())
        add(menu, "Customise…", #selector(showWindow))
        add(menu, "Enabled", #selector(toggle)).state = enabled ? .on : .off
        menu.addItem(.separator())
        add(menu, "About EdgePad", #selector(showAbout))
        add(menu, "Quit EdgePad", #selector(quit))
    }
    @discardableResult private func add(_ m: NSMenu, _ title: String, _ s: Selector) -> NSMenuItem {
        let i = m.addItem(withTitle: title, action: s, keyEquivalent: ""); i.target = self; return i
    }
    @objc private func toggle() { enabled.toggle(); if !enabled { setActive(false) } }
    @objc private func quit() { NSApp.terminate(nil) }
    private func openPrivacy() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_Accessibility")!)
    }

    // MARK: Trigger key and cursor

    private func startTap() -> Bool {
        guard AXIsProcessTrusted() else { return false }
        let types: [CGEventType] = [.flagsChanged, .keyDown, .mouseMoved, .scrollWheel, .leftMouseDown, .leftMouseUp, .leftMouseDragged,
                                    .rightMouseDown, .rightMouseUp, .rightMouseDragged]
        let mask = types.reduce(CGEventMask(0)) { $0 | (1 << CGEventMask($1.rawValue)) }
        tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap, eventsOfInterest: mask,
                                callback: { _, type, event, ref in
            Unmanaged<App>.fromOpaque(ref!).takeUnretainedValue().handle(type, event) ? Unmanaged.passUnretained(event) : nil
        }, userInfo: Unmanaged.passUnretained(self).toOpaque())
        guard let tap = tap else { return false }
        CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, tap, 0), .commonModes)
        store.allowed = true
        return true
    }

    private var keysPressed: UInt32 = 0
    /// Used when there is no event tap: asks macOS which modifier keys are down right now.
    private func pollKey() {
        guard tap == nil, !testing else { return }
        let state = CGEventSourceStateID.combinedSessionState, choice = TriggerState.choice(trigger.trigger)
        var f = CGEventSource.flagsState(state).rawValue
        for (code, bit) in [(55, 0x08), (54, 0x10), (58, 0x20), (61, 0x40)] as [(CGKeyCode, UInt64)] where choice.side == bit && CGEventSource.keyState(state, key: code) { f |= bit }
        let count = CGEventSource.counterForEventType(state, eventType: .keyDown)
        trigger.flags(f)
        if count != keysPressed { trigger.otherKey() }   // ⌘C and friends stay normal shortcuts
        keysPressed = count
        setActive(enabled && trigger.active)
    }

    /// Returns false to swallow the event.
    private func handle(_ type: CGEventType, _ e: CGEvent) -> Bool {
        let ours = e.getIntegerValueField(.eventSourceUserData) == Keys.marker
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            setActive(false)
            if let tap = tap { CGEvent.tapEnable(tap: tap, enable: true) }
        case .flagsChanged:
            if !ours { trigger.flags(e.flags.rawValue); setActive(enabled && trigger.active) }
        case .keyDown:
            // ⌘C and friends stay normal shortcuts.
            if !ours { trigger.otherKey(); setActive(false) }
        case .leftMouseDown, .rightMouseDown:
            if pad.capturing { swallowedButtons.insert(e.getIntegerValueField(.mouseEventButtonNumber)); return false }
        case .leftMouseUp, .rightMouseUp:
            return swallowedButtons.remove(e.getIntegerValueField(.mouseEventButtonNumber)) == nil
        case .mouseMoved, .leftMouseDragged, .rightMouseDragged:
            if pad.capturing, let p = frozenAt { CGWarpMouseCursorPosition(p); return false }
        case .scrollWheel: return !pad.capturing
        default: break
        }
        return true
    }

    private func setActive(_ on: Bool) {
        if store.keyHeld != on { store.keyHeld = on }
        guard on != pad.active else { return }
        pad.setActive(on)
        syncCursor()
        if on { clear(); overlay.show(after: 0.2) } else { overlay.model.finger = nil; store.lit = nil; overlay.hide() }
    }

    /// Holds the cursor still only while a finger works an edge.
    private func syncCursor() {
        if pad.capturing, frozenAt == nil {
            frozenAt = CGEvent(source: nil)?.location
            CGAssociateMouseAndMouseCursorPosition(0)
            overlay.showNow()
        } else if !pad.capturing, frozenAt != nil {
            frozenAt = nil
            CGAssociateMouseAndMouseCursorPosition(1)
        }
    }

    private func touches(_ t: [Touch]) {
        pollKey()
        pad.update(t)
        syncCursor()
        if tap == nil, pad.capturing, let p = frozenAt { CGWarpMouseCursorPosition(p) }
        let finger = t.first.map { CGPoint(x: $0.x, y: $0.y) }
        if window?.isVisible == true {
            store.finger = finger
            if !store.trackpad, !t.isEmpty { store.trackpad = true }
        }
        guard pad.active else { return }
        overlay.model.finger = finger
        overlay.model.zone = pad.zone
        let lit = pad.capturing ? pad.zone : nil
        if store.lit != lit { store.lit = lit }
    }

    // MARK: Actions

    private func clear() { overlay.model.title = ""; overlay.model.level = nil; overlay.model.hovered = nil; overlay.model.zone = nil }
    private func say(_ title: String, _ icon: String, _ level: Double? = nil) {
        overlay.model.title = title; overlay.model.icon = icon; overlay.model.level = level
    }

    func sliderBegan(_ z: Zone) {
        let volume = store.config[z].kind == .volume
        let v = volume ? Volume.get() : Brightness.get()
        baseLevel = v ?? -1
        if v == nil { say(volume ? "This output has no volume control" : "Brightness not available", "exclamationmark.triangle"); return }
        sliderMoved(z, delta: 0)
    }
    func sliderMoved(_ z: Zone, delta: Double) {
        guard baseLevel >= 0 else { return }
        let volume = store.config[z].kind == .volume, v = min(1, max(0, baseLevel + delta)), info = edgeSummary(store.config[z])
        if delta != 0 { volume ? Volume.set(v) : Brightness.set(v) }
        say(info.name, info.icon, v)
    }
    func step(_ z: Zone, _ d: Int) {
        let e = store.config[z], a = d > 0 ? e.forward : e.back
        say(StepPreset.match(e)?.name ?? Action.name(a), d > 0 ? "chevron.right" : "chevron.left")
        run(a)
    }
    func hover(_ z: Zone, _ i: Int?) {
        overlay.model.hovered = i
        if let i = i { let b = store.config[z].buttons[i]; say(b.label, b.icon) } else { clear() }
    }
    func fire(_ z: Zone, _ i: Int) {
        guard store.config[z].buttons.indices.contains(i) else { return }
        let b = store.config[z].buttons[i]
        say(b.label, b.icon)
        run(b.action)
    }
    func ended() { overlay.model.hovered = nil; overlay.model.zone = nil }

    private func run(_ a: String) {
        if tap == nil, Action.needsPermission(a) { say("Needs permission, see EdgePad", "hand.raised.fill"); return }
        switch a {
        case "mute": Volume.setMuted(!Volume.isMuted()); say(Volume.isMuted() ? "Muted" : "Unmuted", "speaker.slash.fill")
        case "playPause": Keys.media(16)
        case "nextTrack": Keys.media(17)
        case "prevTrack": Keys.media(18)
        case "showDesktop": launch(["-a", "Mission Control", "--args", "1"])
        case "missionControl": launch(["-a", "Mission Control"])
        case _ where a.hasPrefix("app:"): launch(["-a", String(a.dropFirst(4))])
        case _ where a.hasPrefix("url:"): if let u = URL(string: String(a.dropFirst(4))) { NSWorkspace.shared.open(u) }
        case _ where a.hasPrefix("key:") && Keys.parse(String(a.dropFirst(4))) != nil: Keys.press(String(a.dropFirst(4)))
        default: say("Nothing chosen yet", "questionmark.circle")
        }
    }
    // MARK: Self-test

    /// Presses the real key and plays finger movements through the same path as the trackpad, then
    /// checks what actually changed on the Mac. Volume and brightness are put back afterwards.
    private func selfTest() {
        guard !testing else { return }
        testing = true; store.results = []
        let saved = store.config, volume = Volume.get(), light = Brightness.get(), muted = Volume.isMuted()
        var c = Config(); c.trigger = saved.trigger; apply(c)
        let choice = TriggerState.choice(saved.trigger)
        let realKey = tap != nil   // without permission EdgePad can't press keys, so that part is skipped
        func key(_ down: Bool) {
            guard realKey else { setActive(down); return }
            let codes: [String: CGKeyCode] = ["command": 55, "leftCommand": 55, "rightCommand": 54, "option": 58, "leftOption": 58, "rightOption": 61, "control": 59, "fn": 63]
            let e = CGEvent(keyboardEventSource: nil, virtualKey: codes[choice.id] ?? 55, keyDown: down)
            e?.type = .flagsChanged
            e?.flags = CGEventFlags(rawValue: down ? choice.group | choice.side : 0)
            e?.post(tap: .cghidEventTap)
        }
        func note(_ name: String, _ ok: Bool, _ detail: String) { store.results.append(TestResult(name: name, ok: ok, detail: detail)) }
        func percent(_ v: Double?) -> String { v.map { "\(Int(($0 * 100).rounded()))%" } ?? "unavailable" }
        func slide(_ x: Double, from start: Double?) {
            let up = (start ?? 0) < 0.5   // away from the nearer limit, so there is room to move
            for i in 0...8 { touches([Touch(id: 1, x: x, y: 0.5 + (up ? 0.01 : -0.01) * Double(i))]) }
        }
        let steps: [() -> Void] = [
            { key(true) },
            { [self] in if realKey { note("Key is seen", pad.active, pad.active ? "yes" : "no") } },
            { [self] in touches([]); slide(0.96, from: volume) },
            { [self] in let v = Volume.get(); note("Right edge moves volume", volume != nil && v != nil && abs(v! - volume!) > 0.03, "\(percent(volume)) to \(percent(v))")
                note("Overlay appears", overlay.isVisible, overlay.isVisible ? "yes" : "no"); touches([]) },
            { slide(0.04, from: light) },
            { [self] in let v = Brightness.get(); note("Left edge moves brightness", light != nil && v != nil && abs(v! - light!) > 0.03, "\(percent(light)) to \(percent(v))"); touches([]) },
            { [self] in touches([Touch(id: 2, x: 0.8, y: 0.95)]); touches([]) },
            { [self] in note("Top edge runs a button", Volume.isMuted() != muted, Volume.isMuted() != muted ? "mute switched" : "nothing happened"); Volume.setMuted(muted); key(false) },
            { [self] in note("Letting go returns to normal", !pad.active && !overlay.isVisible, pad.active ? "still held" : "yes") }]
        for (i, step) in steps.enumerated() { DispatchQueue.main.asyncAfter(deadline: .now() + 0.45 * Double(i), execute: step) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45 * Double(steps.count)) { [self] in
            if let v = volume { Volume.set(v) }; if let l = light { Brightness.set(l) }; Volume.setMuted(muted)
            apply(saved); testing = false
            if let i = CommandLine.arguments.firstIndex(of: "--selftest"), CommandLine.arguments.count > i + 1 {
                let text = store.results.map { "\($0.ok ? "PASS" : "FAIL")  \($0.name): \($0.detail)" }.joined(separator: "\n") + "\n"
                try? text.write(toFile: CommandLine.arguments[i + 1], atomically: true, encoding: .utf8)
            }
        }
    }

    private func launch(_ args: [String]) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/open"); p.arguments = args
        try? p.run()
    }
}

let app = NSApplication.shared
let delegate = App()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
