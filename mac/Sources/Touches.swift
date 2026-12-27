import Foundation

/// Raw finger positions from Apple's private MultitouchSupport framework.
final class TouchReader {
    static let shared = TouchReader()
    var onFrame: (([Touch]) -> Void)?
    private(set) var framesSeen = 0
    private(set) var deviceCount = 0

    private typealias Device = UnsafeMutableRawPointer
    private typealias Callback = @convention(c) (UnsafeMutableRawPointer?, UnsafeMutableRawPointer?, Int32, Double, Int32) -> Int32
    private typealias CreateList = @convention(c) () -> Unmanaged<CFArray>?
    private typealias Register = @convention(c) (Device, Callback) -> Void
    private typealias Start = @convention(c) (Device, Int32) -> Int32
    private typealias Stop = @convention(c) (Device) -> Int32

    private let lib = dlopen("/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport", RTLD_NOW)
    private var list: CFArray?
    private var devices: [Device] = []
    private var latest: [Int: [Touch]] = [:]

    private func symbol<T>(_ name: String, _ type: T.Type) -> T? {
        guard let lib = lib, let p = dlsym(lib, name) else { return nil }
        return unsafeBitCast(p, to: type)
    }

    // Runs on the framework's own thread: copy the data out, then hop to main.
    private static let callback: Callback = { device, data, count, _, _ in
        let key = device.map { Int(bitPattern: $0) } ?? 0
        var touches: [Touch] = []
        if let data = data, count > 0 {
            for i in 0..<Int(count) {
                let p = data + i * 96                                  // size of one contact record
                let state = p.load(fromByteOffset: 20, as: Int32.self)
                guard state == 4 || state == 5 else { continue }       // finger is on the glass
                let id = p.load(fromByteOffset: 16, as: Int32.self)
                touches.append(Touch(id: Int64(truncatingIfNeeded: key) &* 1000 &+ Int64(id),
                                     x: Double(p.load(fromByteOffset: 32, as: Float.self)),
                                     y: Double(p.load(fromByteOffset: 36, as: Float.self))))
            }
        }
        DispatchQueue.main.async { TouchReader.shared.receive(key, touches) }
        return 0
    }

    private func receive(_ key: Int, _ touches: [Touch]) {
        framesSeen += 1
        latest[key] = touches
        onFrame?(latest.values.flatMap { $0 })
    }

    @discardableResult func start() -> Bool {
        stop()
        guard let create = symbol("MTDeviceCreateList", CreateList.self),
              let register = symbol("MTRegisterContactFrameCallback", Register.self),
              let startDevice = symbol("MTDeviceStart", Start.self),
              let found = create()?.takeRetainedValue() else { return false }
        list = found
        for i in 0..<CFArrayGetCount(found) {
            let d = UnsafeMutableRawPointer(mutating: CFArrayGetValueAtIndex(found, i)!)
            register(d, Self.callback)
            _ = startDevice(d, 0)
            devices.append(d)
        }
        deviceCount = devices.count
        return !devices.isEmpty
    }

    func stop() {
        if let stopDevice = symbol("MTDeviceStop", Stop.self) { devices.forEach { _ = stopDevice($0) } }
        devices = []; latest = [:]; list = nil
        onFrame?([])
    }
}
