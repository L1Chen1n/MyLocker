import SwiftUI

@main
struct MyLockerApp: App {
    @StateObject private var appModel = AppModel()

    private var bluetoothManager: BluetoothManager { appModel.bluetoothManager }
    private var lockService: AutoLockService { appModel.lockService }

    var body: some Scene {
        MenuBarExtra {
            MenuBarView(
                bluetoothManager: appModel.bluetoothManager,
                lockService: appModel.lockService
            )
        } label: {
            Image(systemName: statusIconName)
        }
        .menuBarExtraStyle(.menu)

        Settings {
            SettingsView(
                bluetoothManager: appModel.bluetoothManager,
                lockService: appModel.lockService
            )
        }
    }

    /// 菜单栏图标
    private var statusIconName: String {
        if lockService.isPaused {
            return "lock.slash"
        }
        if lockService.state == .locked {
            return "lock.shield.fill"
        }
        switch bluetoothManager.connectionState {
        case .disconnected, .searching:
            return "antenna.radiowaves.left.and.right"
        case .connecting, .connected:
            return "lock.open"
        case .warning:
            return "exclamationmark.triangle.fill"
        case .signalLost:
            return "lock.shield.fill"
        }
    }
}
