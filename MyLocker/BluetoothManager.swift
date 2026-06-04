import Foundation
import CoreBluetooth
import Combine

// MARK: - 已发现设备
struct DiscoveredDevice: Identifiable, Equatable {
    let id: UUID
    let name: String
    var rssi: Double
    var lastSeen: Date

    static func == (lhs: DiscoveredDevice, rhs: DiscoveredDevice) -> Bool {
        lhs.id == rhs.id
    }
}

// MARK: - 设备连接状态
enum DeviceConnectionState: Equatable {
    case disconnected       // 未选择设备 / 蓝牙不可用
    case searching          // 正在扫描但未找到已保存设备
    case connecting         // 刚刚发现设备（初始状态）
    case connected(Double)  // 已连接，附带当前滤波后 RSSI
    case warning(Double)    // 信号弱，进入警戒区
    case signalLost         // 已连续 N 秒未收到广播
}

// MARK: - 蓝牙管理器
@MainActor
final class BluetoothManager: NSObject, ObservableObject {
    // MARK: Published State
    @Published var isBluetoothAvailable = false
    @Published var discoveredDevices: [DiscoveredDevice] = []
    @Published var selectedDeviceID: UUID? {
        didSet {
            if let id = selectedDeviceID {
                UserDefaults.standard.set(id.uuidString, forKey: Self.savedDeviceKey)
            } else {
                UserDefaults.standard.removeObject(forKey: Self.savedDeviceKey)
            }
        }
    }
    @Published var deviceName: String?
    @Published var connectionState: DeviceConnectionState = .disconnected
    @Published var rawRSSI: Double?
    @Published var filteredRSSI: Double?

    // MARK: 配置参数（可通过 UserDefaults 覆盖）
    @Published var lockThreshold: Double {
        didSet { UserDefaults.standard.set(lockThreshold, forKey: Self.lockThresholdKey) }
    }
    @Published var lockDelaySeconds: Double {
        didSet { UserDefaults.standard.set(lockDelaySeconds, forKey: Self.lockDelayKey) }
    }
    @Published var disconnectTimeoutSeconds: Double {
        didSet { UserDefaults.standard.set(disconnectTimeoutSeconds, forKey: Self.disconnectTimeoutKey) }
    }

    // MARK: 锁屏回调（由 AutoLockService 绑定）
    var onTriggerLock: (() -> Void)?

    // MARK: Private
    private var centralManager: CBCentralManager!
    private var rssiBuffer: [Double] = []
    private let bufferSize = 5
    private var warningTimerTask: Task<Void, Never>?
    /// 锁屏计时器是否正在倒计时（避免反复重置）
    private var isLockTimerPending = false
    private var disconnectCheckTask: Task<Void, Never>?
    private var lastRSSITimestamp: Date = .distantPast

    // MARK: UserDefaults Keys
    private static let savedDeviceKey = "SelectedDeviceIdentifier"
    private static let lockThresholdKey = "lockThreshold"
    private static let lockDelayKey = "lockDelaySeconds"
    private static let disconnectTimeoutKey = "disconnectTimeoutSeconds"

    // MARK: Init
    override init() {
        let defaults = UserDefaults.standard
        // 默认值（iPhone 方案阈值）
        self.lockThreshold = defaults.double(forKey: Self.lockThresholdKey).nonZero(or: -82)
        self.lockDelaySeconds = defaults.double(forKey: Self.lockDelayKey).nonZero(or: 5)
        self.disconnectTimeoutSeconds = defaults.double(forKey: Self.disconnectTimeoutKey).nonZero(or: 4)

        super.init()

        // 恢复已保存设备
        if let uuidStr = defaults.string(forKey: Self.savedDeviceKey),
           let uuid = UUID(uuidString: uuidStr) {
            selectedDeviceID = uuid
        }

        centralManager = CBCentralManager(delegate: self, queue: DispatchQueue.main)
    }

    deinit {
        centralManager?.stopScan()
        warningTimerTask?.cancel()
        disconnectCheckTask?.cancel()
    }

    // MARK: Public API
    func startScanning() {
        guard isBluetoothAvailable else { return }
        centralManager.scanForPeripherals(withServices: nil, options: [
            CBCentralManagerScanOptionAllowDuplicatesKey: true
        ])
    }

    func stopScanning() {
        centralManager.stopScan()
    }

    func selectDevice(_ id: UUID) {
        selectedDeviceID = id
        deviceName = discoveredDevices.first(where: { $0.id == id })?.name
        connectionState = .searching

        // 清除旧缓冲，重新开始
        rssiBuffer.removeAll()
        warningTimerTask?.cancel()
            isLockTimerPending = false
        disconnectCheckTask?.cancel()
        rawRSSI = nil
        filteredRSSI = nil
    }

    func clearSelectedDevice() {
        selectedDeviceID = nil
        deviceName = nil
        connectionState = .disconnected
        rssiBuffer.removeAll()
        warningTimerTask?.cancel()
        isLockTimerPending = false
        disconnectCheckTask?.cancel()
        rawRSSI = nil
        filteredRSSI = nil
    }

    func resetToDefaults() {
        lockThreshold = -82
        lockDelaySeconds = 5
        disconnectTimeoutSeconds = 4
    }

    /// 手动测试锁屏
    func testLockNow() {
        onTriggerLock?()
    }

    // MARK: RSSI 处理
    private func processRSSI(_ rssi: Double) {
        rawRSSI = rssi
        lastRSSITimestamp = Date()
        let timestamp = Date()
        print("[MyLocker] RSSI: \(rssi)  filtered: \(filteredRSSI ?? -999)  time: \(timestamp)  lockThreshold: \(lockThreshold)  lockDelay: \(lockDelaySeconds)s  disconnectTimeout: \(disconnectTimeoutSeconds)s")

        // 移动平均滤波
        rssiBuffer.append(rssi)
        if rssiBuffer.count > bufferSize {
            rssiBuffer.removeFirst()
        }
        let avg = rssiBuffer.reduce(0, +) / Double(rssiBuffer.count)
        filteredRSSI = avg

        // 更新连接状态
        if avg < lockThreshold {
            // 信号弱：进入警戒
            connectionState = .warning(avg)
                startLockTimer()
        } else {
            // 信号正常
            connectionState = .connected(avg)
            warningTimerTask?.cancel()
        }

        // 重置断连检查
        startDisconnectCheck()
    }

    private func handleSignalLoss() {
        connectionState = .signalLost
        rawRSSI = nil
        // 直接触发锁屏
        onTriggerLock?()
    }

    private func startLockTimer() {
        guard !isLockTimerPending else { return }
        isLockTimerPending = true
        print("[MyLocker] ⚠️ 低于阈值，\(Int(lockDelaySeconds))s 后锁屏")
        warningTimerTask?.cancel()
        warningTimerTask = Task { [weak self] in
            guard let self else { return }
            let delay = UInt64(self.lockDelaySeconds * 1_000_000_000)
            try? await Task.sleep(nanoseconds: delay)
            guard !Task.isCancelled else {
                await MainActor.run { print("[MyLocker] ✅ 信号恢复，取消锁屏倒计时"); self.isLockTimerPending = false }
                return
            }
            // 再次检查 RSSI 是否仍低于阈值
            if let rssi = self.filteredRSSI, rssi < self.lockThreshold {
                await MainActor.run {
                    self.connectionState = .signalLost
                    print("[MyLocker] 🔒 触发锁屏")
                    self.onTriggerLock?()
                    self.isLockTimerPending = false
                }
            } else {
                await MainActor.run { self.isLockTimerPending = false }
            }
        }
    }


    private func startDisconnectCheck() {
        disconnectCheckTask?.cancel()
        disconnectCheckTask = Task { [weak self] in
            guard let self else { return }
            let delay = UInt64(self.disconnectTimeoutSeconds * 1_000_000_000)
            try? await Task.sleep(nanoseconds: delay)
            guard !Task.isCancelled else { return }
            let elapsed = Date().timeIntervalSince(self.lastRSSITimestamp)
            if elapsed >= self.disconnectTimeoutSeconds {
                // 如果最后一次 RSSI 还在阈值以上，再多等一倍时间确认是断开而非广播延迟
                if let rssi = self.filteredRSSI, rssi >= self.lockThreshold {
                    let extraDelay = UInt64(self.disconnectTimeoutSeconds * 1_000_000_000)
                    try? await Task.sleep(nanoseconds: extraDelay)
                    guard !Task.isCancelled else { return }
                    let elapsed2 = Date().timeIntervalSince(self.lastRSSITimestamp)
                    guard elapsed2 >= self.disconnectTimeoutSeconds * 2 else { return }
                }
                await MainActor.run {
                    print("[MyLocker] 📡 设备断开连接（无广播超过 \(Int(self.disconnectTimeoutSeconds))s）")
                    self.handleSignalLoss()
                }
            }
        }
    }
}

// MARK: - CBCentralManagerDelegate
extension BluetoothManager: CBCentralManagerDelegate {
    nonisolated func centralManagerDidUpdateState(_ central: CBCentralManager) {
        Task { @MainActor in
            isBluetoothAvailable = central.state == .poweredOn
            if isBluetoothAvailable {
                startScanning()
                if selectedDeviceID != nil {
                    connectionState = .searching
                }
            } else {
                connectionState = .disconnected
            }
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager,
                                     didDiscover peripheral: CBPeripheral,
                                     advertisementData: [String: Any],
                                     rssi RSSI: NSNumber) {
        let name = peripheral.name ?? advertisementData[CBAdvertisementDataLocalNameKey] as? String
        guard let deviceName = name, !deviceName.isEmpty else { return }

        Task { @MainActor in
            let now = Date()
            let device = DiscoveredDevice(
                id: peripheral.identifier,
                name: deviceName,
                rssi: RSSI.doubleValue,
                lastSeen: now
            )

            // 更新已发现设备列表
            if let idx = discoveredDevices.firstIndex(where: { $0.id == peripheral.identifier }) {
                discoveredDevices[idx] = device
            } else {
                discoveredDevices.append(device)
            }

            // 如果这是我们选中的设备，处理 RSSI
            if peripheral.identifier == selectedDeviceID {
                self.deviceName = deviceName
                processRSSI(RSSI.doubleValue)
            }
        }
    }
}

// MARK: - Helper
private extension Double {
    func nonZero(or defaultVal: Double) -> Double {
        self == 0 ? defaultVal : self
    }
}
