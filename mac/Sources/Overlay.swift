import AppKit
import SwiftUI

func edgeColor(_ z: Zone) -> Color { switch z { case .top: return .orange; case .left: return .yellow; case .right: return .teal; default: return .green } }
func edgeSummary(_ e: Edge) -> (name: String, icon: String) {
    switch e.kind {
    case .volume: return ("Volume", "speaker.wave.2.fill")
    case .brightness: return ("Brightness", "sun.max.fill")
    case .steps: return StepPreset.match(e).map { ($0.name, $0.icon) } ?? ("Custom", "slider.horizontal.3")
    case .buttons: return ("Buttons", "square.grid.3x1.below.line.grid.1x2")
    case .off: return ("Nothing", "nosign")
    }
}

/// The picture of the trackpad, shared by the overlay and the settings window.
struct PadMap: View {
    var config: Config
    var size: CGSize
    var lit: Zone?
    var hovered: Int?
    var finger: CGPoint?
    var clear = false
    var onPick: ((Zone) -> Void)?

    private func rect(_ z: Zone) -> CGRect {
        let sw = size.width * PadController.sideWidth * config.edgeSize, sh = size.height * PadController.stripHeight * config.edgeSize
        switch z {
        case .top: return CGRect(x: sw, y: 0, width: size.width - 2 * sw, height: sh)
        case .left: return CGRect(x: 0, y: 0, width: sw, height: size.height)
        case .right: return CGRect(x: size.width - sw, y: 0, width: sw, height: size.height)
        default: return CGRect(x: sw, y: size.height - sh, width: size.width - 2 * sw, height: sh)
        }
    }


    @ViewBuilder private func content(_ z: Zone, _ e: Edge) -> some View {
        let side = z == .left || z == .right
        let info = edgeSummary(e)
        switch e.kind {
        case .buttons where e.buttons.isEmpty: Image(systemName: "plus")
        case .buttons:
            let stack = side ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(spacing: 0))
            stack {
                ForEach(Array(e.buttons.enumerated()), id: \.offset) { i, b in
                    // Icons only: names don't fit a strip this thin. They show in the readout and the list.
                    Image(systemName: b.icon).font(.system(size: 16, weight: .medium))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Capsule().fill(.white.opacity(lit == z && hovered == i ? 0.45 : 0)).padding(4))
                        .contentShape(Rectangle()).help(b.label)
                }
            }.padding(side ? .vertical : .horizontal, 8)
        case .steps:
            let stack = side ? AnyLayout(VStackLayout()) : AnyLayout(HStackLayout())
            stack {
                Image(systemName: side ? "chevron.up" : "chevron.left"); Spacer()
                Image(systemName: info.icon); Spacer()
                Image(systemName: side ? "chevron.down" : "chevron.right")
            }.padding(14)
        default: Image(systemName: info.icon).opacity(e.kind == .off ? 0.35 : 1)
        }
    }

    var body: some View {
        ZStack { GlassGroup { ZStack {
            ForEach([Zone.top, .left, .right, .bottom], id: \.self) { z in
                let r = rect(z), on = lit == z
                content(z, config[z])
                    .frame(width: r.width - 8, height: r.height - 8)
                    // Glass tint fades in windows that aren't in front, like the overlay, so the lit colour is drawn on top.
                    .background(Capsule().fill((clear ? Color.white : edgeColor(z)).opacity(on ? (clear ? 0.34 : 0.6) : 0)))
                    .glass(Capsule(), clear: clear)
                    .contentShape(Rectangle())
                    .onTapGesture { onPick?(z) }
                    .accessibilityLabel("\(z.rawValue) edge, \(edgeSummary(config[z]).name)")
                    .accessibilityAddTraits(.isButton)
                    .position(x: r.midX, y: r.midY)
            }
        } }
            if let f = finger {
                Circle().fill(.white).overlay(Circle().stroke(.black.opacity(0.25))).frame(width: 16, height: 16).shadow(color: .white, radius: 8)
                    .position(x: f.x * size.width, y: (1 - f.y) * size.height).allowsHitTesting(false)
            }
        }.frame(width: size.width, height: size.height)
            .animation(.smooth(duration: 0.2), value: lit)
    }
}

final class OverlayModel: ObservableObject {
    @Published var config = Config()
    @Published var zone: Zone?
    @Published var finger: CGPoint?
    @Published var hovered: Int?
    @Published var title = ""
    @Published var icon = ""
    @Published var level: Double?
}

/// Floats straight over the desktop: four glass strips and one glass readout.
struct OverlayView: View {
    @ObservedObject var m: OverlayModel
    var body: some View {
        ZStack {
            PadMap(config: m.config, size: CGSize(width: 460, height: 285), lit: m.zone, hovered: m.hovered, finger: m.finger)
            if !m.title.isEmpty {
                HStack(spacing: 12) {
                    Image(systemName: m.icon).font(.system(size: 17, weight: .semibold)).frame(width: 24)
                    if let v = m.level {
                        ZStack(alignment: .leading) {
                            Capsule().fill(.primary.opacity(0.2))
                            Capsule().fill(.primary).frame(width: max(6, 150 * v))
                        }.frame(width: 150, height: 6)
                        Text("\(Int((v * 100).rounded()))").font(.system(size: 15, weight: .semibold)).monospacedDigit().frame(width: 32, alignment: .trailing)
                    } else {
                        Text(m.title).font(.system(size: 15, weight: .semibold)).lineLimit(1)
                    }
                }
                .padding(.horizontal, 18).frame(height: 46).frame(maxWidth: 320).fixedSize()
                .glass(Capsule())
            }
        }.padding(24)   // room for the glass shadows
    }
}

final class Overlay {
    let model = OverlayModel()
    private let panel: NSPanel
    private var pending: DispatchWorkItem?

    var isVisible: Bool { panel.isVisible }

    init() {
        panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .statusBar
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        let view = NSHostingView(rootView: OverlayView(m: model))
        panel.contentView = view
        panel.setContentSize(view.fittingSize)
    }
    private func after(_ delay: Double, _ work: @escaping () -> Void) {
        pending?.cancel()
        let item = DispatchWorkItem(block: work); pending = item
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
    }
    /// The short wait keeps it from flashing on every ordinary shortcut.
    func show(after delay: Double) { after(delay) { [weak self] in self?.showNow() } }
    func showNow() {
        pending?.cancel()
        guard !panel.isVisible else { return }
        let mouse = NSEvent.mouseLocation
        guard let s = NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? NSScreen.main else { return }
        panel.setFrameOrigin(NSPoint(x: s.frame.midX - panel.frame.width / 2, y: s.visibleFrame.minY + 30))
        panel.orderFrontRegardless()
    }
    func hide() { after(0.15) { [weak self] in self?.panel.orderOut(nil) } }
}
