import Foundation
import IOKit.hid

/// Drives the lightbar by writing HID output reports straight to the controller
/// (same layout as the Linux hid-playstation driver). Supports DualSense and DualShock 4.
final class LightbarHID {
    private static let sonyVendorID = 0x054C
    private static let dualSenseIDs: Set<Int> = [0x0CE6 /* DualSense */, 0x0DF2 /* DualSense Edge */]
    private static let dualShock4IDs: Set<Int> = [0x05C4 /* DS4 v1 */, 0x09CC /* DS4 v2 */, 0x0BA0 /* DS4 USB dongle */]

    private let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
    private var devices: [IOHIDDevice] = []
    private var needsSetup = Set<ObjectIdentifier>()
    private var sequence: UInt8 = 0
    private var lastColor: (UInt8, UInt8, UInt8)?

    init() {
        let matching = (Self.dualSenseIDs.union(Self.dualShock4IDs)).map {
            [kIOHIDVendorIDKey: Self.sonyVendorID, kIOHIDProductIDKey: $0] as CFDictionary
        }
        IOHIDManagerSetDeviceMatchingMultiple(manager, matching as CFArray)

        let context = Unmanaged.passUnretained(self).toOpaque()
        IOHIDManagerRegisterDeviceMatchingCallback(manager, { ctx, _, _, device in
            Unmanaged<LightbarHID>.fromOpaque(ctx!).takeUnretainedValue().added(device)
        }, context)
        IOHIDManagerRegisterDeviceRemovalCallback(manager, { ctx, _, _, device in
            Unmanaged<LightbarHID>.fromOpaque(ctx!).takeUnretainedValue().removed(device)
        }, context)

        IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
        IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone))
    }

    var isConnected: Bool { !devices.isEmpty }

    /// Called whenever a controller appears or disappears.
    var onChange: (() -> Void)?

    /// Bluetooth addresses of the connected controllers (the HID serial number is the MAC address).
    var bluetoothAddresses: [String] {
        devices.compactMap { device in
            guard (IOHIDDeviceGetProperty(device, kIOHIDTransportKey as CFString) as? String) == "Bluetooth"
            else { return nil }
            return IOHIDDeviceGetProperty(device, kIOHIDSerialNumberKey as CFString) as? String
        }
    }

    /// Lightbar color, 0–255 per channel.
    func setLight(red: UInt8, green: UInt8, blue: UInt8) {
        lastColor = (red, green, blue)
        devices.forEach(send)
    }

    // MARK: - Appareils

    private func added(_ device: IOHIDDevice) {
        guard !devices.contains(where: { $0 === device }) else { return }
        devices.append(device)
        needsSetup.insert(ObjectIdentifier(device))
        onChange?()
        // Let the controller finish its connection animation before writing.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            guard let self, self.devices.contains(where: { $0 === device }) else { return }
            self.send(to: device)
        }
    }

    private func removed(_ device: IOHIDDevice) {
        devices.removeAll { $0 === device }
        needsSetup.remove(ObjectIdentifier(device))
        onChange?()
    }

    // MARK: - Output reports

    private func send(to device: IOHIDDevice) {
        guard let (r, g, b) = lastColor else { return }
        let id = ObjectIdentifier(device)
        let productID = IOHIDDeviceGetProperty(device, kIOHIDProductIDKey as CFString) as? Int ?? 0
        let bluetooth = (IOHIDDeviceGetProperty(device, kIOHIDTransportKey as CFString) as? String) == "Bluetooth"

        let report = Self.dualShock4IDs.contains(productID)
            ? dualShock4Report(r, g, b, bluetooth: bluetooth)
            : dualSenseReport(r, g, b, bluetooth: bluetooth, setup: needsSetup.contains(id))

        let result = IOHIDDeviceSetReport(device, kIOHIDReportTypeOutput, CFIndex(report[0]), report, report.count)
        if result == kIOReturnSuccess {
            needsSetup.remove(id)
        } else {
            NSLog("DualBar: failed to send HID report (0x%08x)", result)
        }
    }

    private func dualSenseReport(_ r: UInt8, _ g: UInt8, _ b: UInt8, bluetooth: Bool, setup: Bool) -> [UInt8] {
        // Common part (47 bytes).
        var common = [UInt8](repeating: 0, count: 47)
        common[1] = 0x04                       // valid_flag1: lightbar control
        if setup {
            common[38] = 0x02                  // valid_flag2: lightbar_setup is valid
            common[41] = 0x02                  // lightbar_setup: end the blue pulse animation
        }
        common[44] = r
        common[45] = g
        common[46] = b

        var report: [UInt8]
        if bluetooth {
            report = [UInt8](repeating: 0, count: 78)
            report[0] = 0x31
            report[1] = sequence << 4
            report[2] = 0x10
            report.replaceSubrange(3..<50, with: common)
            sequence = (sequence + 1) & 0x0F
            Self.appendCRC(&report)
        } else {
            report = [UInt8](repeating: 0, count: 63)
            report[0] = 0x02
            report.replaceSubrange(1..<48, with: common)
        }
        return report
    }

    private func dualShock4Report(_ r: UInt8, _ g: UInt8, _ b: UInt8, bluetooth: Bool) -> [UInt8] {
        // Common part (10 bytes): flags, motors, RGB, blink.
        var common = [UInt8](repeating: 0, count: 10)
        common[0] = 0x02                       // valid_flag0: lightbar
        common[5] = r
        common[6] = g
        common[7] = b

        var report: [UInt8]
        if bluetooth {
            report = [UInt8](repeating: 0, count: 78)
            report[0] = 0x11
            report[1] = 0xC4                   // HID + CRC32, 4 ms poll interval
            report.replaceSubrange(3..<13, with: common)
            Self.appendCRC(&report)
        } else {
            report = [UInt8](repeating: 0, count: 32)
            report[0] = 0x05
            report.replaceSubrange(1..<11, with: common)
        }
        return report
    }

    /// Bluetooth reports end with a CRC32 of 0xA2 (HID output header) + the report.
    private static func appendCRC(_ report: inout [UInt8]) {
        let n = report.count - 4
        let crc = crc32([0xA2] + report[0..<n])
        for i in 0..<4 { report[n + i] = UInt8((crc >> (8 * UInt32(i))) & 0xFF) }
    }

    private static let crcTable: [UInt32] = (0..<256).map { i in
        var c = UInt32(i)
        for _ in 0..<8 { c = c & 1 != 0 ? 0xEDB8_8320 ^ (c >> 1) : c >> 1 }
        return c
    }

    private static func crc32<S: Sequence>(_ bytes: S) -> UInt32 where S.Element == UInt8 {
        ~bytes.reduce(0xFFFF_FFFF) { crcTable[Int(($0 ^ UInt32($1)) & 0xFF)] ^ ($0 >> 8) }
    }
}
