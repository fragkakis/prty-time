import Foundation
import IOKit.ps
import PRtyTimeCore

enum Power {
    /// What the Mac runs on now. Low Power Mode only counts on battery: it can
    /// be left on always, also on a Mac without one.
    static var state: PowerState {
        let info = IOPSCopyPowerSourcesInfo().takeRetainedValue()
        let source = IOPSGetProvidingPowerSourceType(info).takeUnretainedValue() as String
        guard source == kIOPSBatteryPowerValue else { return .pluggedIn }
        return ProcessInfo.processInfo.isLowPowerModeEnabled ? .lowPower : .battery
    }
}
