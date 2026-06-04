import SwiftUI

// MARK: - 菜单栏下拉视图
struct MenuBarView: View {
    @ObservedObject var bluetoothManager: BluetoothManager
    @ObservedObject var lockService: AutoLockService

    @State private var showDevicePicker = false

    var body: some View {
        // 状态概览
        VStack(alignment: .leading, spacing: 4) {
            statusSection
            Divider()
            actionSection
            Divider()
            controlSection
        }
    }

    // MARK: 状态区域
    private var statusSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            // 标题行（禁用交互）
            HStack {
                Image(systemName: "lock.shield")
                    .foregroundStyle(.tint)
                Text("MyLocker")
                    .font(.headline)
                Spacer()
            }
            .padding(.horizontal, 8)
            .padding(.top, 4)

            // 蓝牙状态
            HStack(spacing: 6) {
                Circle()
                    .fill(bluetoothManager.isBluetoothAvailable ? Color.green : Color.red)
                    .frame(width: 8, height: 8)
                Text(bluetoothManager.isBluetoothAvailable ? "蓝牙已就绪" : "蓝牙不可用")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 8)

            // 设备信息
            if let name = bluetoothManager.deviceName {
                HStack(spacing: 6) {
                    Image(systemName: "iphone")
                        .font(.caption)
                    Text(name)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .padding(.horizontal, 8)
            }

            // 信号强度
            if let rssi = bluetoothManager.filteredRSSI {
                HStack(spacing: 6) {
                    Image(systemName: signalIcon(rssi))
                        .font(.caption)
                    Text(String(format: "RSSI: %.0f dBm", rssi))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()

                    // 显示信号强度柱
                    SignalBars(rssi: rssi)
                }
                .padding(.horizontal, 8)
            }

            // 连接状态（连接时由 RSSI + 设备名体现）
            if case .connected = bluetoothManager.connectionState {} else {
                HStack(spacing: 6) {
                    Image(systemName: stateIcon)
                        .font(.caption)
                        .foregroundStyle(stateColor)
                    Text(stateText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .padding(.horizontal, 8)
            }

            // 锁屏统计
            if lockService.lockCount > 0 {
                HStack(spacing: 6) {
                    Image(systemName: "clock")
                        .font(.caption)
                    Text("本次已自动锁屏 \(lockService.lockCount) 次")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .padding(.horizontal, 8)
            }

            // 锁屏原因
            if let reason = lockService.lastLockReason {
                HStack(spacing: 6) {
                    Image(systemName: "info.circle")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(reason)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Spacer()
                }
                .padding(.horizontal, 8)
                .padding(.bottom, 4)
            }
        }
        .padding(.vertical, 4)
    }

    // MARK: 操作区域
    private var actionSection: some View {
        VStack(spacing: 0) {
            // 选择设备
            Button {
                showDevicePicker.toggle()
            } label: {
                Label(
                    bluetoothManager.selectedDeviceID != nil
                        ? "切换设备…"
                        : "选择 iPhone…",
                    systemImage: "iphone.and.arrow.forward"
                )
            }
            .popover(isPresented: $showDevicePicker) {
                DevicePickerView(bluetoothManager: bluetoothManager)
            }

            // 手动锁屏
            Button {
                lockService.lock()
            } label: {
                Label("立即锁屏", systemImage: "lock.fill")
            }
            .disabled(lockService.state == .locked)
        }
    }

    // MARK: 控制区域
    private var controlSection: some View {
        VStack(spacing: 0) {
            // 暂停/恢复
            Button {
                lockService.togglePause()
            } label: {
                Label(
                    lockService.isPaused ? "恢复自动锁屏" : "暂停自动锁屏",
                    systemImage: lockService.isPaused ? "play.fill" : "pause.fill"
                )
            }

            SettingsLink {
                Label("设置…", systemImage: "gearshape")
            }
            .keyboardShortcut(",", modifiers: .command)

            // 退出
            Button {
                NSApplication.shared.terminate(nil)
            } label: {
                Label("退出", systemImage: "xmark")
            }
            .keyboardShortcut("q", modifiers: .command)
        }
    }

    // MARK: Helpers
    private var stateIcon: String {
        switch bluetoothManager.connectionState {
        case .disconnected: return "circle.slash"
        case .searching: return "magnifyingglass"
        case .connecting: return "circle.dotted"
        case .connected: return "checkmark.circle"
        case .warning: return "exclamationmark.triangle"
        case .signalLost: return "xmark.circle"
        }
    }

    private var stateColor: Color {
        switch bluetoothManager.connectionState {
        case .disconnected: return .gray
        case .searching: return .blue
        case .connecting: return .blue
        case .connected: return .green
        case .warning: return .orange
        case .signalLost: return .red
        }
    }

    private var stateText: String {
        switch bluetoothManager.connectionState {
        case .disconnected:
            return bluetoothManager.isBluetoothAvailable ? "未选择设备" : "蓝牙未开启"
        case .searching: return "正在搜索设备…"
        case .connecting: return "连接中…"
        case .connected: return "设备在附近"
        case .warning: return "信号减弱中…"
        case .signalLost: return "设备已离开"
        }
    }

    private func signalIcon(_ rssi: Double) -> String {
        if rssi > -60 { return "wifi" }
        if rssi > -75 { return "wifi" }
        if rssi > -85 { return "wifi" }
        return "wifi.slash"
    }
}

// MARK: - 信号强度可视化指示条
struct SignalBars: View {
    let rssi: Double

    var body: some View {
        HStack(spacing: 2) {
            ForEach(0..<4) { i in
                RoundedRectangle(cornerRadius: 1)
                    .fill(barColor(for: i))
                    .frame(width: 4, height: CGFloat(4 + i * 4))
            }
        }
    }

    private func barColor(for index: Int) -> Color {
        let threshold: Double
        switch index {
        case 0: threshold = -90
        case 1: threshold = -80
        case 2: threshold = -70
        case 3: threshold = -55
        default: return .gray.opacity(0.3)
        }
        return rssi > threshold ? Color.green : Color.gray.opacity(0.3)
    }
}

// MARK: - 设备选择弹出
struct DevicePickerView: View {
    @ObservedObject var bluetoothManager: BluetoothManager
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("选择你的 iPhone")
                .font(.headline)
                .padding(.bottom, 4)

            if bluetoothManager.discoveredDevices.isEmpty {
                HStack {
                    ProgressView()
                        .scaleEffect(0.8)
                    Text("正在扫描附近的蓝牙设备…")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 8)
            } else {
                List(bluetoothManager.discoveredDevices) { device in
                    Button {
                        bluetoothManager.selectDevice(device.id)
                        dismiss()
                    } label: {
                        HStack {
                            Image(systemName: "iphone")
                                .foregroundStyle(.tint)
                            VStack(alignment: .leading) {
                                Text(device.name)
                                    .font(.body)
                                Text(String(format: "RSSI: %.0f dBm", device.rssi))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if device.id == bluetoothManager.selectedDeviceID {
                                Image(systemName: "checkmark")
                                    .foregroundStyle(.tint)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                    .buttonStyle(.plain)
                }
                .frame(minHeight: 100, maxHeight: 250)
            }

            Divider()

            if bluetoothManager.selectedDeviceID != nil {
                Button("取消选择设备", role: .destructive) {
                    bluetoothManager.clearSelectedDevice()
                    dismiss()
                }
                .font(.caption)
            }

            Button("关闭") {
                dismiss()
            }
            .font(.caption)
        }
        .padding()
        .frame(width: 300)
    }
}
