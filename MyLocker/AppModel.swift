import Foundation
import Combine

// MARK: - 应用级模型：负责连接蓝牙管理器与锁屏服务
@MainActor
final class AppModel: ObservableObject {
    let bluetoothManager: BluetoothManager
    let lockService: AutoLockService

    private var cancellables = Set<AnyCancellable>()

    init() {
        let lockService = AutoLockService()

        // 先创建 BluetoothManager，因为它的 init 会启动 BLE
        let bluetoothManager = BluetoothManager()

        // 连接回调
        bluetoothManager.onTriggerLock = { [weak lockService] in
            Task { @MainActor in
                lockService?.lock()
            }
        }

        self.bluetoothManager = bluetoothManager
        self.lockService = lockService
    }
}
