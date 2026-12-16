import Foundation
import IOKit

/// Reads the Magic Mouse battery level from the I/O registry, where the
/// Bluetooth HID driver publishes it as "BatteryPercent".
enum MouseBattery {
    // Apple (vendor 76) Magic Mouse product IDs: original, 2, and USB-C.
    private static let appleVendorID = 76
    private static let mouseProductIDs: Set<Int> = [0x030D, 0x0269, 0x0323]

    /// Battery percentage of the connected Magic Mouse, or nil if none reports one.
    static func percent() -> Int? {
        var iterator: io_iterator_t = 0
        let matching = IOServiceMatching("AppleDeviceManagementHIDEventService")
        guard IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == KERN_SUCCESS
        else { return nil }
        defer { IOObjectRelease(iterator) }

        var result: Int?
        while case let service = IOIteratorNext(iterator), service != 0 {
            defer { IOObjectRelease(service) }
            func property(_ key: String) -> Any? {
                IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)?
                    .takeRetainedValue()
            }
            guard let percent = property("BatteryPercent") as? Int else { continue }
            let product = (property("Product") as? String) ?? ""
            let isAppleMouse = (property("VendorID") as? Int) == appleVendorID
                && mouseProductIDs.contains((property("ProductID") as? Int) ?? -1)
            if isAppleMouse || product.localizedCaseInsensitiveContains("mouse") {
                result = percent
            }
        }
        return result
    }

    /// SF Symbol matching the charge level.
    static func symbolName(for percent: Int) -> String {
        switch percent {
        case ..<13: return "battery.0"
        case ..<38: return "battery.25"
        case ..<63: return "battery.50"
        case ..<88: return "battery.75"
        default: return "battery.100"
        }
    }
}
