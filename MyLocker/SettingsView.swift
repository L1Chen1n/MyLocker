import SwiftUI

// MARK: - 设置视图
struct SettingsView: View {
    @ObservedObject var bluetoothManager: BluetoothManager
    @ObservedObject var lockService: AutoLockService

    @State private var showDevicePicker = false

    var body: some View {
        TabView {
            deviceTab
                .tabItem {
                    Label("设备", systemImage: "iphone")
                }

            thresholdTab
                .tabItem {
                    Label("阈值", systemImage: "dial.medium")
                }

            aboutTab
                .tabItem {
                    Label("关于", systemImage: "info.circle")
                }
        }
        .frame(minWidth: 420, idealWidth: 420, maxWidth: 420, minHeight: 400, idealHeight: 400, maxHeight: 400)
        .padding()
    }

    // MARK: - 设备 Tab
    private var deviceTab: some View {
        Form {
            Section("已配对设备") {
                HStack {
                    if let name = bluetoothManager.deviceName {
                        Image(systemName: "iphone")
                            .foregroundStyle(.tint)
                        VStack(alignment: .leading) {
                            Text(name)
                                .font(.body)
                            if let rssi = bluetoothManager.filteredRSSI {
                                Text(String(format: "信号强度: %.0f dBm", rssi))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    } else {
                        Image(systemName: "iphone.slash")
                            .foregroundStyle(.secondary)
                        Text("未选择设备")
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("选择") {
                        showDevicePicker.toggle()
                    }
                    .popover(isPresented: $showDevicePicker) {
                        DevicePickerView(bluetoothManager: bluetoothManager)
                    }
                }
                .padding(.vertical, 4)
            }

            Section("状态") {
                HStack {
                    Text("蓝牙")
                    Spacer()
                    if bluetoothManager.isBluetoothAvailable {
                        Label("已启用", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                    } else {
                        Label("未启用", systemImage: "xmark.circle.fill")
                            .foregroundStyle(.red)
                    }
                }

                HStack {
                    Text("连接状态")
                    Spacer()
                    Text(connectionStatusText)
                        .foregroundStyle(.secondary)
                }

                HStack {
                    Text("自动锁屏")
                    Spacer()
                    Toggle("", isOn: Binding(
                        get: { !lockService.isPaused },
                        set: { if !$0 { lockService.togglePause() } else { lockService.togglePause() } }
                    ))
                    .toggleStyle(.switch)
                }

                HStack {
                    Text("累计自动锁屏")
                    Spacer()
                    Text("\(lockService.lockCount) 次")
                        .foregroundStyle(.secondary)
                }
            }

            Section {
                Button("立即锁屏测试") {
                    lockService.lock()
                }
                .disabled(lockService.state == .locked)

                Button("重置统计") {
                    lockService.lockCount = 0
                }
                .disabled(lockService.lockCount == 0)
            }
        }
        .formStyle(.grouped)
    }

    // MARK: - 阈值 Tab
    private var thresholdTab: some View {
        Form {
            Section("RSSI 阈值") {
                VStack(alignment: .leading) {
                    HStack {
                        Text("锁屏阈值")
                        Spacer()
                        Text(String(format: "%.0f dBm", bluetoothManager.lockThreshold))
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                    Slider(
                        value: $bluetoothManager.lockThreshold,
                        in: (-100)...(-60),
                        step: 1
                    )
                    Text("信号低于此值持续指定时间后锁屏")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

            }

            Section("时间延迟") {
                VStack(alignment: .leading) {
                    HStack {
                        Text("锁屏延迟")
                        Spacer()
                        Text(String(format: "%.0f 秒", bluetoothManager.lockDelaySeconds))
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                    Slider(value: $bluetoothManager.lockDelaySeconds, in: 1...30, step: 1)
                    Text("信号低于锁屏阈值后等待多久再锁屏")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }


                VStack(alignment: .leading) {
                    HStack {
                        Text("断连超时")
                        Spacer()
                        Text(String(format: "%.0f 秒", bluetoothManager.disconnectTimeoutSeconds))
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                    Slider(value: $bluetoothManager.disconnectTimeoutSeconds, in: 1...15, step: 1)
                    Text("未收到广播超过此时间视为断连，立即锁屏")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Section {
                Button("恢复默认值") {
                    bluetoothManager.resetToDefaults()
                }
            }
        }
        .formStyle(.grouped)
    }

    // MARK: - 关于 Tab
    private var aboutTab: some View {
        VStack(spacing: 12) {
            Spacer()
            Image(systemName: "lock.shield.fill")
                .font(.system(size: 48))
                .foregroundStyle(.tint)
            VStack(spacing: 4) {
                Text("MyLocker")
                    .font(.title)
                    .bold()
                Text("版本 1.0")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    // MARK: - Helper
    private var connectionStatusText: String {
        switch bluetoothManager.connectionState {
        case .disconnected: return "未连接"
        case .searching: return "搜索中…"
        case .connecting: return "连接中…"
        case .connected: return "已连接"
        case .warning: return "信号弱"
        case .signalLost: return "信号丢失"
        }
    }
}
