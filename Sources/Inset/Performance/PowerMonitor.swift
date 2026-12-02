import AppKit
import Combine
import IOKit.ps
import InsetCore

/// Tracks battery / low-power / thermal state through system notifications
/// (no polling) and decides how fast decorative animation may run.
@MainActor
final class PowerMonitor: ObservableObject {
    static let shared = PowerMonitor()

    @Published private(set) var onBattery = false
    @Published private(set) var lowPower = false
    @Published private(set) var thermalPressure = false

    private var runLoopSource: CFRunLoopSource?

    private init() {
        refresh()
        NotificationCenter.default.addObserver(forName: ProcessInfo.thermalStateDidChangeNotification, object: nil,
                                               queue: .main) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
        NotificationCenter.default.addObserver(forName: Notification.Name.NSProcessInfoPowerStateDidChange, object: nil,
                                               queue: .main) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
        let context = Unmanaged.passUnretained(self).toOpaque()
        if let source = IOPSNotificationCreateRunLoopSource(insetPowerSourceChanged, context)?.takeRetainedValue() {
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .defaultMode)
            runLoopSource = source
        }
    }

    func refresh() {
        let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue()
        var type: String?
        if let info, let unmanaged = IOPSGetProvidingPowerSourceType(info) {
            type = unmanaged.takeUnretainedValue() as String
        }
        let battery = type == kIOPSBatteryPowerValue
        if battery != onBattery { onBattery = battery }
        let low = ProcessInfo.processInfo.isLowPowerModeEnabled
        if low != lowPower { lowPower = low }
        let thermal = ProcessInfo.processInfo.thermalState == .serious || ProcessInfo.processInfo.thermalState == .critical
        if thermal != thermalPressure { thermalPressure = thermal }
    }

    func framesPerSecond(for settings: PerformanceSettings) -> Int {
        settings.framesPerSecond(onBattery: onBattery, lowPower: lowPower, thermalPressure: thermalPressure)
    }
}

/// IOKit callback (a plain C function, outside any actor).
private func insetPowerSourceChanged(_ context: UnsafeMutableRawPointer?) {
    Task { @MainActor in PowerMonitor.shared.refresh() }
}
