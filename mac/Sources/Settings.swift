import AppKit
import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers

enum Page: Hashable { case edge(Zone), general, about }

/// Everything the settings window shows. Changing `config` saves it and applies it straight away.
final class Store: ObservableObject {
    @Published var config: Config { didSet { if config != oldValue { changed() } } }
    @Published var page: Page? = .edge(.top) { didSet { explaining = false; pickingIcon = nil } }
    @Published var results: [TestResult] = []
    @Published var pickingIcon: Int?      // which row's icon picker is open
    @Published var explaining = false     // the permission explanation is open
    @Published var allowed = false
    @Published var trackpad = false
    @Published var keyHeld = false
    @Published var finger: CGPoint?
    @Published var lit: Zone?
    @Published var recording: String?     // which shortcut field is listening
    @Published var problem: String?
    @Published var atLogin = SMAppService.mainApp.status == .enabled
    var onChange: ((Config) -> Void)?
    private var monitor: Any?

    init(_ c: Config) { config = c }

    private func changed() {
        do { try config.save(); problem = nil } catch { problem = "Couldn't save: \(error.localizedDescription)" }
        onChange?(config)
    }
    func record(_ field: String, _ done: @escaping (String) -> Void) {
        stopRecording()
        recording = field
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
            if let c = Keys.combo(e) { done("key:" + c) } else { NSSound.beep() }
            self?.stopRecording()
            return nil
        }
    }
    func stopRecording() {
        if let m = monitor { NSEvent.removeMonitor(m) }
        monitor = nil; recording = nil
    }
    func setAtLogin(_ on: Bool) {
        do { if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }; problem = nil }
        catch { problem = "Couldn't change Open at Login: \(error.localizedDescription)" }
        atLogin = SMAppService.mainApp.status == .enabled
    }
    static func pickApp() -> String? {
        let p = NSOpenPanel()
        p.directoryURL = URL(fileURLWithPath: "/Applications"); p.allowedContentTypes = [.application]; p.prompt = "Choose"
        return p.runModal() == .OK ? p.url?.path : nil
    }
    static func askURL(_ current: String) -> String? {
        let a = NSAlert(), f = NSTextField(frame: NSRect(x: 0, y: 0, width: 280, height: 24))
        f.stringValue = current.hasPrefix("url:") ? String(current.dropFirst(4)) : "https://"
        a.messageText = "Website to open"; a.accessoryView = f; a.addButton(withTitle: "Save"); a.addButton(withTitle: "Cancel")
        a.window.initialFirstResponder = f
        guard a.runModal() == .alertFirstButtonReturn else { return nil }
        let t = f.stringValue.trimmingCharacters(in: .whitespaces)
        guard let u = URL(string: t.contains("://") ? t : "https://" + t), ["http", "https"].contains(u.scheme ?? ""), u.host != nil else { NSSound.beep(); return nil }
        return u.absoluteString
    }
}

/// A menu that picks any action: built-in, app, website or keyboard shortcut.
struct ActionMenu: View {
    @ObservedObject var store: Store
    let field: String
    let action: String
    let set: (String) -> Void
    var body: some View {
        if store.recording == field {
            Button("Press a shortcut…") { store.stopRecording() }.prominentButton()
        } else {
            Menu {
                Button("Open App…") { if let p = Store.pickApp() { set("app:" + p) } }
                Button("Open Website…") { if let u = Store.askURL(action) { set("url:" + u) } }
                Button("Keyboard Shortcut…") { store.record(field, set) }
                Divider()
                ForEach(Action.simple, id: \.id) { a in Button(a.name) { set(a.id) } }
            } label: { Text(Action.name(action)).lineLimit(1) }
        }
    }
}

struct TestResult: Identifiable { let id = UUID(); let name: String; let ok: Bool; let detail: String }

struct SettingsView: View {
    @ObservedObject var store: Store
    var openPrivacy: () -> Void
    var runTest: () -> Void

    static let icons = ["star.fill", "heart.fill", "bolt.fill", "globe", "note.text", "envelope.fill", "message.fill", "calendar", "folder.fill", "terminal.fill",
                        "music.note", "camera.viewfinder", "photo.fill", "video.fill", "mic.fill", "speaker.slash.fill", "playpause.fill", "forward.end.fill",
                        "backward.end.fill", "menubar.dock.rectangle", "rectangle.3.group", "magnifyingglass", "gearshape.fill", "lock.fill", "paintbrush.fill", "hammer.fill"]

    var body: some View {
        NavigationSplitView {
            List(selection: $store.page) {
                Section("Edges") {
                    ForEach([Zone.top, .left, .right, .bottom], id: \.self) { z in
                        Label {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(z.rawValue.capitalized)
                                Text(edgeSummary(store.config[z]).name).font(.caption).foregroundStyle(.secondary)
                            }
                        } icon: { Image(systemName: edgeSummary(store.config[z]).icon).foregroundStyle(edgeColor(z)) }
                        .padding(.vertical, 3).tag(Page.edge(z))
                    }
                }
                Section {
                    Label("General", systemImage: "gearshape").tag(Page.general)
                    Label("About", systemImage: "info.circle").tag(Page.about)
                }
            }
            .navigationSplitViewColumnWidth(210)
        } detail: {
            VStack(spacing: 0) {
                if store.page != .about { hero }
                if store.page == .about {
                    AboutView()
                } else if case .edge(let z)? = store.page {
                    ScrollView { EdgeEditor(store: store, zone: z, openPrivacy: openPrivacy).padding(.horizontal, 20).padding(.top, 18).padding(.bottom, 20) }
                        .modifier(SoftTop())
                } else {
                    Form { general }.formStyle(.grouped).modifier(SoftTop())
                }
            }
            .navigationTitle("EdgePad")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Label(store.keyHeld ? "Key held" : "Hold \(TriggerState.choice(store.config.trigger).name.replacingOccurrences(of: "Either ", with: ""))",
                          systemImage: store.keyHeld ? "checkmark.circle.fill" : "keyboard")
                        .labelStyle(.titleAndIcon).foregroundStyle(store.keyHeld ? Color.green : .primary).padding(.horizontal, 8)
                }
            }
        }.frame(width: 860, height: 740)
    }

    private var hero: some View {
        let picked: Zone? = { if case .edge(let z)? = store.page { return z }; return nil }()
        return PadMap(config: store.config, size: CGSize(width: 400, height: 226), lit: store.lit ?? picked, finger: store.finger, clear: true) {
            store.stopRecording(); store.page = .edge($0)
        }
        .foregroundStyle(.white).shadow(color: .black.opacity(0.25), radius: 2)
        .environment(\.colorScheme, .dark)
        .frame(maxWidth: .infinity).frame(height: 256)
        .background(Aurora())
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .padding(.horizontal, 20).padding(.top, 8)
    }

    @ViewBuilder private var general: some View {
        if let p = store.problem { Label(p, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red) }
        Section {
            Picker("Key to hold", selection: $store.config.trigger) { ForEach(TriggerState.choices, id: \.id) { Text($0.name).tag($0.id) } }
            Slider(value: $store.config.edgeSize, in: 0.6...1.4) { Text("Edge size") } minimumValueLabel: { Text("Thin") } maximumValueLabel: { Text("Wide") }
            Slider(value: $store.config.sensitivity, in: 0.5...2) { Text("Sensitivity") } minimumValueLabel: { Text("Slow") } maximumValueLabel: { Text("Fast") }
            Toggle("Open at login", isOn: Binding(get: { store.atLogin }, set: { store.setAtLogin($0) }))
        }
        Section {
            LabeledContent("Trackpad", value: store.trackpad ? "Finger seen" : "Touch it to check")
            LabeledContent("Test the edges, volume and brightness") { Button("Run Test", action: runTest) }
            ForEach(store.results) { r in
                Label { LabeledContent(r.name, value: r.detail) } icon: { Image(systemName: r.ok ? "checkmark.circle.fill" : "xmark.circle.fill").foregroundStyle(r.ok ? .green : .red) }
            }
        }
        Section {
            Button("Reset to Defaults…", role: .destructive) {
                let a = NSAlert(); a.messageText = "Reset every edge and button?"; a.informativeText = "Your current setup will be replaced."
                a.addButton(withTitle: "Reset"); a.addButton(withTitle: "Cancel")
                if a.runModal() == .alertFirstButtonReturn { store.stopRecording(); store.config = Config() }
            }
        }
    }
}

enum Info {
    static let site = "https://anothervivek.com", email = "hello@anothervivek.com"
    static let repo = "https://github.com/anothervivek/edgepad"
    static var version: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "" }
    static var feedback: String { "mailto:\(email)?subject=EdgePad%20\(version)%20feedback" }
}

struct AboutView: View {
    private func open(_ s: String) { if let u = URL(string: s) { NSWorkspace.shared.open(u) } }
    var body: some View {
        VStack(spacing: 0) {
            Spacer()
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 128, height: 128).accessibilityHidden(true)
            Text("EdgePad").font(.largeTitle.weight(.semibold)).padding(.top, 10)
            Text("Version \(Info.version)").foregroundStyle(.secondary).monospacedDigit().padding(.top, 2)
            HStack(spacing: 4) { Text("Made with ❤️ by"); Link("@anothervivek", destination: URL(string: Info.site)!) }.padding(.top, 26)
            Text("Feedback and anything else").font(.callout).foregroundStyle(.secondary).padding(.top, 18)
            Link(Info.email, destination: URL(string: Info.feedback)!).padding(.top, 3)
            Link("anothervivek.com", destination: URL(string: Info.site)!).padding(.top, 3)
            HStack(spacing: 10) {
                Button("Send Feedback") { open(Info.feedback) }.prominentButton()
                Button("Check for Updates") { open(Info.repo + "/releases") }
                Button("GitHub") { open(Info.repo) }
            }.controlSize(.large).padding(.top, 26)
            Spacer()
            Text("© 2026 anothervivek").font(.caption).foregroundStyle(.tertiary).padding(.bottom, 18)
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Fades rows out as they scroll up to the picture, instead of slicing them off.
struct SoftTop: ViewModifier {
    func body(content: Content) -> some View {
        content.scrollContentBackground(.hidden).mask {
            VStack(spacing: 0) { LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: 18); Color.black }
        }
    }
}

struct Card<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        VStack(spacing: 0) { content }
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.quaternary.opacity(0.45)))
    }
}

struct EdgeEditor: View {
    @ObservedObject var store: Store
    let zone: Zone
    var openPrivacy: () -> Void
    private var edge: Edge { store.config[zone] }
    private var side: Bool { zone == .left || zone == .right }

    private var kindTag: Binding<String> {
        Binding(get: { edge.kind == .steps ? StepPreset.match(edge)?.name ?? "custom" : edge.kind.rawValue }, set: { tag in
            var e = edge
            if let k = EdgeKind(rawValue: tag), k != .steps { e.kind = k }
            else if let p = StepPreset.all.first(where: { $0.name == tag }) { e.kind = .steps; e.back = p.back; e.forward = p.forward }
            else { e.kind = .steps; e.back = ""; e.forward = "" }
            store.config[zone] = e
        })
    }
    // Looks the button up again each time, so a removed row can't be written to.
    private func update(_ i: Int, _ change: (inout PadButton) -> Void) {
        guard store.config[zone].buttons.indices.contains(i) else { return }
        change(&store.config[zone].buttons[i])
    }
    private var help: String {
        switch edge.kind {
        case .buttons: return "Slide to a button and lift to run it. Slide away to cancel."
        case .steps: return "Slide to repeat, or tap either end once."
        case .off: return "This edge stays part of the normal trackpad."
        default: return "Slide along the edge to change it."
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let p = store.problem { Label(p, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red) }
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(zone.rawValue.capitalized) edge").font(.title3.weight(.semibold))
                    Text(help).font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                Picker("What this edge does", selection: kindTag) {
                    Text("Volume").tag("volume"); Text("Screen Brightness").tag("brightness"); Text("Buttons").tag("buttons")
                    Divider()
                    ForEach(StepPreset.all, id: \.name) { Text($0.name).tag($0.name) }
                    Text("Custom Slide").tag("custom")
                    Divider()
                    Text("Nothing").tag("off")
                }.labelsHidden().fixedSize().controlSize(.large)
            }
            if edge.kind == .steps {
                Card {
                    slideRow(side ? "Slide down" : "Slide left", side ? "arrow.down" : "arrow.left", "back", edge.back) { store.config[zone].back = $0 }
                    Divider().padding(.leading, 52)
                    slideRow(side ? "Slide up" : "Slide right", side ? "arrow.up" : "arrow.right", "forward", edge.forward) { store.config[zone].forward = $0 }
                }
            }
            if edge.kind == .buttons {
                if !edge.buttons.isEmpty {
                    Card {
                        ForEach(Array(edge.buttons.enumerated()), id: \.offset) { i, b in
                            if i > 0 { Divider().padding(.leading, 52) }
                            row(i, b)
                        }
                    }
                }
                HStack {
                    Button { store.config[zone].buttons.append(PadButton(label: "New", icon: "star.fill", action: "")) } label: { Label("Add Button", systemImage: "plus") }
                        .disabled(edge.buttons.count >= 8)
                    Spacer()
                    Text("\(edge.buttons.count) of 8").font(.callout).foregroundStyle(.tertiary)
                }
            }
            if !store.allowed, edge.needsPermission { permission }
        }
    }

    private var permission: some View {
        HStack(spacing: 8) {
            Image(systemName: "hand.raised.fill").foregroundStyle(.orange)
            Text("Actions with this mark need extra permission.").font(.callout).foregroundStyle(.secondary)
            Button("Learn More") { store.pickingIcon = nil; store.explaining = true }.buttonStyle(.link).font(.callout)
                .popover(isPresented: $store.explaining, arrowEdge: .bottom) {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Letting EdgePad press keys").font(.headline)
                        Text("Shortcuts, video skipping and track controls press keys for you. macOS allows that only for apps added under Privacy & Security, in Accessibility. Newer versions call it System & App Protection Override.\n\nThat setting gives an app full control of your Mac, so add EdgePad only if you want these actions. Everything else works without it.")
                            .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        HStack {
                            Button("Open Setting", action: openPrivacy)
                            Button("Show EdgePad in Finder") { NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL]) }
                        }
                    }.padding(18).frame(width: 380)
                }
        }
    }
    @ViewBuilder private func mark(_ action: String) -> some View {
        if !store.allowed, Action.needsPermission(action) {
            Image(systemName: "hand.raised.fill").font(.caption).foregroundStyle(.orange).help("Needs extra permission").accessibilityLabel("Needs extra permission")
        }
    }
    private func tile(_ icon: String) -> some View {
        Image(systemName: icon).font(.system(size: 13, weight: .semibold)).foregroundStyle(edgeColor(zone))
            .frame(width: 28, height: 28).background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(edgeColor(zone).opacity(0.18)))
    }

    private func slideRow(_ title: String, _ icon: String, _ field: String, _ action: String, _ set: @escaping (String) -> Void) -> some View {
        HStack(spacing: 12) {
            tile(icon); Text(title); Spacer(); mark(action)
            ActionMenu(store: store, field: field, action: action, set: set).fixedSize()
        }.padding(.horizontal, 12).frame(height: 42)
    }

    private func row(_ i: Int, _ b: PadButton) -> some View {
        HStack(spacing: 12) {
            Button { store.explaining = false; store.pickingIcon = i } label: { tile(b.icon) }.buttonStyle(.plain).help("Change icon").accessibilityLabel("Change icon")
                .popover(isPresented: Binding(get: { store.pickingIcon == i }, set: { if !$0 { store.pickingIcon = nil } }), arrowEdge: .bottom) {
                    LazyVGrid(columns: Array(repeating: GridItem(.fixed(34), spacing: 6), count: 7), spacing: 6) {
                        ForEach(SettingsView.icons, id: \.self) { n in
                            Button { update(i) { $0.icon = n }; store.pickingIcon = nil } label: {
                                Image(systemName: n).frame(width: 34, height: 34).contentShape(Rectangle())
                                    .background(RoundedRectangle(cornerRadius: 8).fill(n == b.icon ? edgeColor(zone).opacity(0.35) : .clear))
                            }.buttonStyle(.plain).accessibilityLabel(n.replacingOccurrences(of: ".", with: " "))
                        }
                    }.padding(14)
                }
            TextField("Name", text: Binding(get: { edge.buttons.indices.contains(i) ? edge.buttons[i].label : "" }, set: { v in update(i) { $0.label = v } }))
                .labelsHidden().textFieldStyle(.plain)
            mark(b.action)
            ActionMenu(store: store, field: "\(zone.rawValue)\(i)", action: b.action) { a in
                update(i) { b in
                    b.action = a
                    if let s = Action.simple.first(where: { $0.id == a }) { b.icon = s.icon }
                    if b.label.isEmpty || b.label == "New" { b.label = Action.name(a).replacingOccurrences(of: "Open ", with: "").replacingOccurrences(of: "Press ", with: "") }
                }
            }.fixedSize()
            Menu {
                Button("Move Earlier") { store.config[zone].buttons.swapAt(i, i - 1) }.disabled(i == 0)
                Button("Move Later") { store.config[zone].buttons.swapAt(i, i + 1) }.disabled(i == edge.buttons.count - 1)
                Divider()
                Button("Remove", role: .destructive) { store.stopRecording(); store.config[zone].buttons.remove(at: i) }
            } label: { Image(systemName: "ellipsis") }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().accessibilityLabel("More for \(b.label)")
        }.padding(.horizontal, 12).frame(height: 42)
    }
}
