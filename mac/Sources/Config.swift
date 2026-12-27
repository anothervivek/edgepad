import Foundation

struct PadButton: Codable, Equatable {
    var label: String
    var icon: String     // SF Symbol name
    var action: String   // see Action
}

enum EdgeKind: String, Codable { case volume, brightness, steps, buttons, off }

struct Edge: Codable, Equatable {
    var kind: EdgeKind
    var back = "key:left", forward = "key:right"   // used by steps
    var buttons: [PadButton] = []                  // used by buttons

    var needsPermission: Bool {
        switch kind {
        case .steps: return Action.needsPermission(back) || Action.needsPermission(forward)
        case .buttons: return buttons.contains { Action.needsPermission($0.action) }
        default: return false
        }
    }
    var behaviour: Behaviour {
        switch kind {
        case .volume, .brightness: return .slider
        case .steps: return .steps
        case .buttons: return .buttons(buttons.count)
        case .off: return .off
        }
    }
}

/// Actions are stored as text: mute, playPause, nextTrack, prevTrack, showDesktop, missionControl,
/// app:<name or path>, url:<address>, key:<cmd+shift+3>
enum Action {
    static let simple: [(id: String, name: String, icon: String)] = [
        ("playPause", "Play / Pause", "playpause.fill"), ("nextTrack", "Next Track", "forward.end.fill"), ("prevTrack", "Previous Track", "backward.end.fill"),
        ("mute", "Mute", "speaker.slash.fill"), ("showDesktop", "Show Desktop", "menubar.dock.rectangle"), ("missionControl", "Mission Control", "rectangle.3.group")]

    /// Pressing keys for you is the one thing macOS wants extra permission for.
    static func needsPermission(_ a: String) -> Bool { a.hasPrefix("key:") || ["playPause", "nextTrack", "prevTrack"].contains(a) }

    static func name(_ a: String) -> String {
        if let s = simple.first(where: { $0.id == a }) { return s.name }
        if a.hasPrefix("app:") { return "Open " + ((String(a.dropFirst(4)) as NSString).lastPathComponent as NSString).deletingPathExtension }
        if a.hasPrefix("url:") { return "Open website" }
        if a.hasPrefix("key:") { return "Press " + Keys.pretty(String(a.dropFirst(4))) }
        return "Choose…"
    }
}

struct StepPreset {
    let name: String, icon: String, back: String, forward: String
    static let all = [
        StepPreset(name: "Skip Through Video", icon: "forward.fill", back: "key:left", forward: "key:right"),
        StepPreset(name: "Previous / Next Track", icon: "forward.end.fill", back: "prevTrack", forward: "nextTrack"),
        StepPreset(name: "Switch Tabs", icon: "square.on.square", back: "key:ctrl+shift+tab", forward: "key:ctrl+tab"),
        StepPreset(name: "Switch Desktops", icon: "rectangle.split.3x1", back: "key:ctrl+left", forward: "key:ctrl+right"),
        StepPreset(name: "Zoom", icon: "plus.magnifyingglass", back: "key:cmd+minus", forward: "key:cmd+equal"),
        StepPreset(name: "Undo / Redo", icon: "arrow.uturn.backward", back: "key:cmd+z", forward: "key:shift+cmd+z")]
    static func match(_ e: Edge) -> StepPreset? { all.first { $0.back == e.back && $0.forward == e.forward } }
}

struct Config: Codable, Equatable {
    var trigger = "command"
    var edgeSize = 1.0
    var sensitivity = 1.0
    var top = Edge(kind: .buttons, buttons: [
        PadButton(label: "Notes", icon: "note.text", action: "app:Notes"),
        PadButton(label: "Screenshot", icon: "camera.viewfinder", action: "key:shift+cmd+3"),
        PadButton(label: "Desktop", icon: "menubar.dock.rectangle", action: "showDesktop"),
        PadButton(label: "Play/Pause", icon: "playpause.fill", action: "playPause"),
        PadButton(label: "Mute", icon: "speaker.slash.fill", action: "mute")])
    var left = Edge(kind: .brightness)
    var right = Edge(kind: .volume)
    var bottom = Edge(kind: .steps)

    subscript(z: Zone) -> Edge {
        get { switch z { case .top: return top; case .left: return left; case .right: return right; case .bottom: return bottom; case .middle: return Edge(kind: .off) } }
        set { switch z { case .top: top = newValue; case .left: left = newValue; case .right: right = newValue; case .bottom: bottom = newValue; case .middle: break } }
    }

    static let url = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/EdgePad/config.json")

    static func load() throws -> Config {
        guard FileManager.default.fileExists(atPath: url.path) else { return Config() }
        let data = try Data(contentsOf: url)
        struct Old: Codable { var buttons: [PadButton] }   // the first version's file
        do { return try JSONDecoder().decode(Config.self, from: data) } catch {
            guard let old = try? JSONDecoder().decode(Old.self, from: data) else { throw error }
            var c = Config(); c.top.buttons = old.buttons; return c
        }
    }
    func save() throws {
        try FileManager.default.createDirectory(at: Self.url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let enc = JSONEncoder(); enc.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try enc.encode(self).write(to: Self.url, options: .atomic)
    }
}
