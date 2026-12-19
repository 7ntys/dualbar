import Combine
import Foundation
import GameController
import IOBluetooth
import SwiftUI

/// Tracks the connected controller and its battery, and drives the lightbar.
@MainActor
final class PadController: ObservableObject {
    @Published private(set) var controller: GCController?
    @Published private(set) var batteryLevel: Float?
    @Published private(set) var batteryState: GCDeviceBattery.State = .unknown

    @Published var hue: Double {
        didSet { applyLight(); UserDefaults.standard.set(hue, forKey: "hue") }
    }
    @Published var brightness: Double {
        didSet { applyLight(); UserDefaults.standard.set(brightness, forKey: "brightness") }
    }

    var isConnected: Bool { controller != nil }
    /// Only a Bluetooth controller can be turned off from the Mac.
    var canTurnOff: Bool { !hid.bluetoothAddresses.isEmpty }
    var isCharging: Bool { batteryState == .charging }
    var batteryPercent: Int? { batteryLevel.map { Int(($0 * 100).rounded()) } }
    var name: String {
        guard let controller else { return "DualSense" }
        switch controller.extendedGamepad {
        case is GCDualSenseGamepad: return "DualSense"
        case is GCDualShockGamepad: return "DualShock 4"
        default: return controller.vendorName ?? String(localized: "Controller")
        }
    }

    /// The color actually sent to the lightbar.
    var lightColor: Color { Color(hue: hue, saturation: 1, brightness: brightness) }

    private var cancellables = Set<AnyCancellable>()
    private let hid = LightbarHID()

    init() {
        let d = UserDefaults.standard
        hue = d.object(forKey: "hue") as? Double ?? 0.62
        brightness = d.object(forKey: "brightness") as? Double ?? 0.8

        GCController.shouldMonitorBackgroundEvents = true
        hid.onChange = { [weak self] in self?.objectWillChange.send() }

        let nc = NotificationCenter.default
        Publishers.Merge(
            nc.publisher(for: .GCControllerDidConnect),
            nc.publisher(for: .GCControllerDidDisconnect)
        )
        .receive(on: RunLoop.main)
        .sink { [weak self] _ in self?.refreshController() }
        .store(in: &cancellables)

        // Battery level isn't observable: poll it.
        Timer.publish(every: 15, on: .main, in: .common)
            .autoconnect()
            .sink { [weak self] _ in self?.refreshBattery() }
            .store(in: &cancellables)

        GCController.startWirelessControllerDiscovery()
        refreshController()
        applyLight()
    }

    func refreshController() {
        let all = GCController.controllers()
        let pad = all.first { $0.extendedGamepad is GCDualSenseGamepad }
            ?? all.first { $0.extendedGamepad is GCDualShockGamepad }
            ?? all.first { $0.light != nil }
        let changed = pad !== controller
        controller = pad
        refreshBattery()
        if changed { applyLight() }
    }

    /// Dropping the Bluetooth link makes the controller power itself off.
    func turnOff() {
        for address in hid.bluetoothAddresses {
            IOBluetoothDevice(addressString: address)?.closeConnection()
        }
    }

    func refreshBattery() {
        batteryLevel = controller?.battery?.batteryLevel
        batteryState = controller?.battery?.batteryState ?? .unknown
    }

    private func applyLight() {
        let c = NSColor(hue: hue, saturation: 1, brightness: brightness, alpha: 1)
        func byte(_ v: CGFloat) -> UInt8 { UInt8((min(max(v, 0), 1) * 255).rounded()) }
        hid.setLight(red: byte(c.redComponent), green: byte(c.greenComponent), blue: byte(c.blueComponent))
    }
}
