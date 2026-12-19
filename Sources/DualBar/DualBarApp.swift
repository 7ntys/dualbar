import ServiceManagement
import SwiftUI

@main
struct DualBarApp: App {
    @StateObject private var pad = PadController()

    var body: some Scene {
        MenuBarExtra {
            PanelView().environmentObject(pad)
        } label: {
            MenuBarLabel(pad: pad)
        }
        .menuBarExtraStyle(.window)
    }
}

// MARK: - Menu bar

struct MenuBarLabel: View {
    @ObservedObject var pad: PadController

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: pad.isConnected ? "gamecontroller.fill" : "gamecontroller")
            if let pct = pad.batteryPercent {
                Text(Double(pct) / 100, format: .percent).monospacedDigit()
            }
        }
    }
}

// MARK: - Panel

struct PanelView: View {
    @EnvironmentObject private var pad: PadController

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
                .padding(.horizontal, 14)
                .padding(.top, 14)
                .padding(.bottom, 12)

            Divider().padding(.horizontal, 14)

            VStack(alignment: .leading, spacing: 14) {
                LabeledSlider(title: "Hue") {
                    GradientSlider(
                        value: $pad.hue,
                        colors: stride(from: 0.0, through: 1.0, by: 1.0 / 12).map {
                            Color(hue: $0, saturation: 1, brightness: 1)
                        },
                        knobColor: Color(hue: pad.hue, saturation: 1, brightness: 1)
                    )
                }
                LabeledSlider(title: "Brightness", detail: (pad.brightness).formatted(.percent.precision(.fractionLength(0)))) {
                    GradientSlider(
                        value: $pad.brightness,
                        colors: [
                            Color(hue: pad.hue, saturation: 1, brightness: 0),
                            Color(hue: pad.hue, saturation: 1, brightness: 1),
                        ],
                        knobColor: pad.lightColor
                    )
                }
            }
            .padding(14)
            .opacity(pad.isConnected ? 1 : 0.45)
            .animation(.easeOut(duration: 0.2), value: pad.isConnected)

            Divider().padding(.horizontal, 14)

            VStack(spacing: 0) {
                if pad.canTurnOff {
                    MenuRow(title: "Turn Off Controller", action: pad.turnOff) { EmptyView() }
                }
                LaunchAtLoginRow()
                MenuRow(title: "Quit DualBar", shortcut: "⌘Q") {
                    NSApp.terminate(nil)
                }
                .keyboardShortcut("q")
            }
            .padding(5)
        }
        .frame(width: 290)
        .onAppear { pad.refreshController() }
    }

    private var header: some View {
        HStack(spacing: 10) {
            ZStack {
                Circle()
                    .fill(pad.isConnected ? AnyShapeStyle(pad.lightColor) : AnyShapeStyle(.quaternary))
                Image(systemName: "gamecontroller.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(pad.isConnected && pad.brightness > 0.25 ? .white : .secondary)
            }
            .frame(width: 32, height: 32)
            .animation(.easeOut(duration: 0.15), value: pad.lightColor)

            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: pad.name).font(.system(size: 13, weight: .semibold))
                Text(verbatim: statusText).font(.system(size: 11)).foregroundStyle(.secondary)
            }

            Spacer()

            if let pct = pad.batteryPercent {
                HStack(spacing: 4) {
                    Text(Double(pct) / 100, format: .percent)
                        .font(.system(size: 12, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                    Image(systemName: batterySymbol(pct))
                        .font(.system(size: 15))
                        .symbolRenderingMode(.hierarchical)
                        .foregroundStyle(pct <= 15 && !pad.isCharging ? .red : .primary)
                }
            }
        }
    }

    private var statusText: String {
        guard pad.isConnected else { return String(localized: "Press the PS button") }
        switch pad.batteryState {
        case .charging: return String(localized: "Charging")
        case .full: return String(localized: "Charged")
        default: return String(localized: "Connected")
        }
    }

    private func batterySymbol(_ pct: Int) -> String {
        if pad.isCharging || pad.batteryState == .full { return "battery.100percent.bolt" }
        switch pct {
        case ..<13: return "battery.0percent"
        case ..<38: return "battery.25percent"
        case ..<63: return "battery.50percent"
        case ..<88: return "battery.75percent"
        default: return "battery.100percent"
        }
    }
}

// MARK: - Components

struct LabeledSlider<Content: View>: View {
    let title: LocalizedStringKey
    var detail: String?
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text(title).font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
                Spacer()
                if let detail {
                    Text(verbatim: detail).font(.system(size: 11)).monospacedDigit().foregroundStyle(.tertiary)
                }
            }
            content
        }
    }
}

/// Control Center–style slider: gradient track, knob filled with the current color.
struct GradientSlider: View {
    @Binding var value: Double
    let colors: [Color]
    let knobColor: Color
    var height: CGFloat = 20

    var body: some View {
        GeometryReader { geo in
            let travel = geo.size.width - height
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing))
                    .overlay(Capsule().strokeBorder(.primary.opacity(0.12), lineWidth: 0.5))

                Circle()
                    .fill(knobColor)
                    .overlay(Circle().strokeBorder(.white, lineWidth: 2.5))
                    .shadow(color: .black.opacity(0.3), radius: 1.5, y: 0.5)
                    .frame(width: height, height: height)
                    .offset(x: travel * value)
            }
            .contentShape(Capsule())
            .gesture(
                DragGesture(minimumDistance: 0).onChanged { g in
                    value = min(max((g.location.x - height / 2) / travel, 0), 1)
                }
            )
        }
        .frame(height: height)
    }
}

/// Clickable row that highlights on hover, like a native menu item.
struct MenuRow<Trailing: View>: View {
    let title: LocalizedStringKey
    var action: () -> Void
    @ViewBuilder var trailing: Trailing
    @StateObject private var hover = Box(false)

    var body: some View {
        Button(action: action) {
            HStack {
                Text(title)
                Spacer()
                trailing
            }
            .font(.system(size: 13))
            .padding(.horizontal, 9)
            .frame(height: 24)
            .contentShape(Rectangle())
            .background(
                RoundedRectangle(cornerRadius: 5)
                    .fill(hover.value ? Color.primary.opacity(0.1) : .clear)
            )
        }
        .buttonStyle(.plain)
        .onHover { hover.value = $0 }
    }
}

extension MenuRow where Trailing == Text {
    init(title: LocalizedStringKey, shortcut: String, action: @escaping () -> Void) {
        self.init(title: title, action: action) {
            Text(verbatim: shortcut).foregroundStyle(.tertiary)
        }
    }
}

struct LaunchAtLoginRow: View {
    @StateObject private var state = Box(SMAppService.mainApp.status == .enabled)
    private var enabled: Bool { state.value }

    var body: some View {
        MenuRow(title: "Open at Login", action: toggle) {
            if enabled {
                Image(systemName: "checkmark").font(.system(size: 11, weight: .semibold))
            }
        }
    }

    private func toggle() {
        do {
            if enabled { try SMAppService.mainApp.unregister() } else { try SMAppService.mainApp.register() }
        } catch {
            NSLog("DualBar: launch at login failed: \(error)")
        }
        state.value = SMAppService.mainApp.status == .enabled
    }
}

/// Tiny observable box: the Command Line Tools ship without SwiftUI's `@State` macro plugin.
final class Box<T>: ObservableObject {
    @Published var value: T
    init(_ value: T) { self.value = value }
}
