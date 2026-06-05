import Foundation
import Combine
import AppKit
import CoreGraphics

// MARK: - 锁屏服务
@MainActor
final class AutoLockService: ObservableObject {
    enum State: Equatable {
        case monitoring     // 正常监控中
        case locked         // 已锁屏
        case paused         // 用户暂停自动锁屏
    }

    @Published var state: State = .monitoring
    @Published var lastLockReason: String?
    @Published var lastLockTime: Date?
    @Published var isPaused: Bool = false
    @Published var lockCount: Int = 0

    /// 锁屏冷却时间（秒），防止频繁锁/解锁
    private let lockCooldown: TimeInterval = 15
    private var lastLockTimestamp: Date = .distantPast
    private var isExecutingLock = false

    // MARK: - 公开方法
    func lock() {
        guard !isExecutingLock else { return }
        guard !isPaused else { return }
        let now = Date()
        guard now.timeIntervalSince(lastLockTimestamp) > lockCooldown else { return }

        // 如果系统层级的屏幕已经锁定了（无论是本 App 锁的还是用户手动锁的），
        // 就不再重复执行锁屏命令，也不计入 lockCount。
        guard !isScreenCurrentlyLocked() else { return }

        isExecutingLock = true
        lastLockTimestamp = now
        lastLockTime = now
        lockCount += 1
        lastLockReason = "iPhone 信号丢失（超出范围）"

        executeLockCommand()
        state = .locked

        isExecutingLock = false
    }


    /// 通过 CoreGraphics 会话信息判断屏幕是否已锁定（登录窗口激活状态）
    private func isScreenCurrentlyLocked() -> Bool {
        guard let sessionInfo = CGSessionCopyCurrentDictionary() as NSDictionary? else { return false }
        return sessionInfo["CGSSessionScreenIsLocked"] as? Bool ?? false
    }

    func togglePause() {
        isPaused.toggle()
        state = isPaused ? .paused : .monitoring
    }

    func reset() {
        state = .monitoring
        lastLockReason = nil
    }

    // MARK: - 锁屏实现
    private func executeLockCommand() {
        // 方法 1: 休眠显示器（最简单可靠）
        let task1 = Process()
        task1.launchPath = "/usr/bin/env"
        task1.arguments = ["pmset", "displaysleepnow"]
        try? task1.run()

        // 方法 2: 备选 — 启动屏幕保护（需要先开启"立即要求密码"）
        // 作为补充，确保屏幕保护也启动
        let task2 = Process()
        task2.launchPath = "/usr/bin/open"
        task2.arguments = ["-a", "ScreenSaverEngine"]
        try? task2.run()
    }
}
