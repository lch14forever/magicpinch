import Foundation
import IOKit

// Thin runtime binding to Apple's private MultitouchSupport framework, which
// is the only way to see individual finger positions on a Magic Mouse.
// Symbols are resolved with dlsym so the app needs no private headers.

typealias MTDeviceRef = UnsafeMutableRawPointer
typealias MTContactCallback = @convention(c) (
    MTDeviceRef?, UnsafeMutableRawPointer?, Int32, Double, Int32
) -> Int32

enum MT {
    private static let handle = dlopen(
        "/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport",
        RTLD_NOW)

    private static func sym<T>(_ name: String, _: T.Type) -> T? {
        guard let handle, let p = dlsym(handle, name) else { return nil }
        return unsafeBitCast(p, to: T.self)
    }

    static let createList = sym("MTDeviceCreateList",
        (@convention(c) () -> Unmanaged<CFArray>?).self)
    static let registerCallback = sym("MTRegisterContactFrameCallback",
        (@convention(c) (MTDeviceRef, MTContactCallback) -> Void).self)
    static let unregisterCallback = sym("MTUnregisterContactFrameCallback",
        (@convention(c) (MTDeviceRef, MTContactCallback) -> Void).self)
    static let start = sym("MTDeviceStart",
        (@convention(c) (MTDeviceRef, Int32) -> Int32).self)
    static let stop = sym("MTDeviceStop",
        (@convention(c) (MTDeviceRef) -> Int32).self)
    static let isRunning = sym("MTDeviceIsRunning",
        (@convention(c) (MTDeviceRef) -> Bool).self)
    static let getService = sym("MTDeviceGetService",
        (@convention(c) (MTDeviceRef) -> io_service_t).self)
    static let isBuiltIn = sym("MTDeviceIsBuiltIn",
        (@convention(c) (MTDeviceRef) -> Bool).self)
    static let getFamilyID = sym("MTDeviceGetFamilyID",
        (@convention(c) (MTDeviceRef, UnsafeMutablePointer<Int32>) -> Int32).self)
    static let getDeviceID = sym("MTDeviceGetDeviceID",
        (@convention(c) (MTDeviceRef, UnsafeMutablePointer<UInt64>) -> Int32).self)
    static let getSurfaceDimensions = sym("MTDeviceGetSensorSurfaceDimensions",
        (@convention(c) (MTDeviceRef, UnsafeMutablePointer<Int32>, UnsafeMutablePointer<Int32>) -> Int32).self)

    static var available: Bool {
        createList != nil && registerCallback != nil && start != nil
    }

    // Layout of one touch record in a contact frame (96 bytes):
    //   0 frame:i32  8 timestamp:f64  16 identifier:i32  20 state:i32
    //  24 fingerID   28 handID        32 normalized x:f32  36 normalized y:f32 ...
    static let touchStride = 96
    static let offIdentifier = 16
    static let offState = 20
    static let offX = 32
    static let offY = 36
}

struct DeviceInfo {
    let ref: MTDeviceRef
    let id: UInt64
    /// Identifies this particular connection. The device ID survives a
    /// Bluetooth reconnect but the registry entry does not, so a changed key
    /// means the old device ref is dead and touch reporting must be restarted.
    let key: UInt64
    let family: Int32
    let builtIn: Bool
    let widthMM: Double
    let heightMM: Double

    init(ref: MTDeviceRef) {
        self.ref = ref
        var id: UInt64 = 0
        _ = MT.getDeviceID?(ref, &id)
        self.id = id
        var entry: UInt64 = 0
        if let service = MT.getService?(ref), service != 0 {
            IORegistryEntryGetRegistryEntryID(service, &entry)
        }
        key = entry != 0 ? entry : id
        var family: Int32 = -1
        _ = MT.getFamilyID?(ref, &family)
        self.family = family
        builtIn = MT.isBuiltIn?(ref) ?? false
        var w: Int32 = 0, h: Int32 = 0
        _ = MT.getSurfaceDimensions?(ref, &w, &h)   // hundredths of a millimetre
        widthMM = Double(w) / 100
        heightMM = Double(h) / 100
    }

    /// Magic Mouse 1 / 2 report family 112 / 113. As a fallback for newer
    /// models, an external device with a portrait touch surface is a mouse
    /// (every trackpad is landscape).
    var isMagicMouse: Bool {
        if builtIn { return false }
        if family == 112 || family == 113 { return true }
        return widthMM > 0 && heightMM > widthMM * 1.2
    }
}

/// Finds Magic Mice, starts touch reporting on them, and follows
/// connect / disconnect (the mouse drops off Bluetooth when it sleeps).
final class DeviceManager {
    private var running: [UInt64: DeviceInfo] = [:]
    private var heldList: CFArray?          // keeps the device refs alive
    private let callback: MTContactCallback
    var includeAllDevices = false           // testing aid: also use trackpads

    init(callback: @escaping MTContactCallback) { self.callback = callback }

    var connectedCount: Int { running.count }

    func allDevices() -> (CFArray, [DeviceInfo])? {
        guard let list = MT.createList?()?.takeRetainedValue() else { return nil }
        var infos: [DeviceInfo] = []
        for i in 0..<CFArrayGetCount(list) {
            guard let p = CFArrayGetValueAtIndex(list, i) else { continue }
            infos.append(DeviceInfo(ref: UnsafeMutableRawPointer(mutating: p)))
        }
        return (list, infos)
    }

    func rescan() {
        guard let (list, infos) = allDevices() else { return }
        let wanted = infos.filter { includeAllDevices || $0.isMagicMouse }
        if Set(wanted.map(\.key)) == Set(running.keys) { return }
        if !running.isEmpty { debugLog("device connection changed; re-attaching") }

        stopAll()
        for info in wanted {
            recognizer.setSurface(device: info.ref,
                                  widthMM: info.widthMM, heightMM: info.heightMM)
            MT.registerCallback?(info.ref, callback)
            _ = MT.start?(info.ref, 0)
            running[info.key] = info
            debugLog("started device id=\(info.id) family=\(info.family) "
                     + "surface=\(info.widthMM)x\(info.heightMM)mm")
        }
        heldList = list
    }

    /// Drops every device and attaches again from scratch.
    func restart() {
        stopAll()
        rescan()
    }

    func stopAll() {
        for info in running.values {
            MT.unregisterCallback?(info.ref, callback)
            if MT.isRunning?(info.ref) ?? false { _ = MT.stop?(info.ref) }
        }
        running.removeAll()
        heldList = nil
        recognizer.reset()
    }
}
