import AppKit
import Foundation
import Darwin

/// 强杀与进程拦截记录
struct KillSwitchReport: Equatable {
    let timestamp: Date
    let reason: String
    let killedProcesses: [String]
}

/// 负责 Claude 桌面端与 CLI 的毫秒级 SIGKILL 强杀 + 未进入通道前启动拦截
final class KillSwitchEngine {
    private var launchObserver: NSObjectProtocol?

    /// 当拦截到用户在未就绪状态手动打开 Claude 时回调
    var onBlockedUnauthorizedLaunch: ((String) -> Void)?

    /// 检查当前是否有受保护的桌面端进程正在运行
    static func runningMonitoredProcesses(for apps: [MonitoredApp] = MonitoredApp.allCases) -> [(pid: pid_t, name: String)] {
        var result: [(pid: pid_t, name: String)] = []
        for app in NSWorkspace.shared.runningApplications {
            let bundleID = app.bundleIdentifier ?? ""
            let name = app.localizedName ?? ""
            if apps.contains(where: { $0.matches(bundleID: bundleID, localizedName: name) }) {
                result.append((pid: app.processIdentifier, name: "\(name) (PID: \(app.processIdentifier))"))
            }
        }
        return result
    }

    /// 兼容旧调用：检查当前是否有 Claude 桌面端进程正在运行
    static func runningClaudeProcesses() -> [(pid: pid_t, name: String)] {
        runningMonitoredProcesses(for: [.claude])
    }

    /// 零延迟发送 SIGKILL (9) 强制终止所有受保护的桌面端、Helper 及可选 CLI 进程
    @discardableResult
    static func killImmediately(
        apps: [MonitoredApp] = MonitoredApp.allCases,
        includeCLI: Bool,
        reason: String
    ) -> KillSwitchReport {
        var killedList: [String] = []
        let myPID = ProcessInfo.processInfo.processIdentifier

        // 1. 遍历 NSWorkspace 直接发送 Darwin SIGKILL 信号（不弹确认框、0.1秒内强杀）
        for app in NSWorkspace.shared.runningApplications {
            let pid = app.processIdentifier
            guard pid != myPID else { continue }

            let bundleID = app.bundleIdentifier ?? ""
            let name = app.localizedName ?? ""

            if apps.contains(where: { $0.matches(bundleID: bundleID, localizedName: name) }) {
                kill(pid, SIGKILL)
                killedList.append("\(name)[\(pid)]")
            }
        }

        // 2. 兜底使用 pkill -9 清理可能残留的 Helper (Renderer / GPU / MCP 子进程)
        for targetApp in apps {
            let pkillDesktop = Process()
            pkillDesktop.executableURL = URL(fileURLWithPath: "/usr/bin/pkill")
            pkillDesktop.arguments = ["-9", "-f", targetApp.pkillPattern]
            try? pkillDesktop.run()
            pkillDesktop.waitUntilExit()
        }

        // 3. 如开启 CLI 联动强杀，同时清理终端 claude CLI 进程
        if includeCLI && apps.contains(.claude) {
            let pkillCLI = Process()
            pkillCLI.executableURL = URL(fileURLWithPath: "/usr/bin/pkill")
            pkillCLI.arguments = ["-9", "-x", "claude"]
            try? pkillCLI.run()
            pkillCLI.waitUntilExit()
            killedList.append("claude-cli")
        }

        return KillSwitchReport(
            timestamp: Date(),
            reason: reason,
            killedProcesses: killedList.isEmpty ? ["无活跃受保护进程（已完成通道锁定）"] : killedList
        )
    }

    /// 兼容旧调用
    @discardableResult
    static func killClaudeImmediately(includeCLI: Bool, reason: String) -> KillSwitchReport {
        killImmediately(apps: [.claude], includeCLI: includeCLI, reason: reason)
    }

    /// 启动 NSWorkspace 进程启动监听：在未进入安全通道前，拦截用户手动点击打开受保护桌面端
    func startLaunchInterceptor(
        monitoredApps: @escaping () -> [MonitoredApp] = { MonitoredApp.allCases },
        shouldBlock: @escaping () -> Bool
    ) {
        stopLaunchInterceptor()

        launchObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didLaunchApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard shouldBlock(),
                  let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else {
                return
            }
            let bundleID = app.bundleIdentifier ?? ""
            let name = app.localizedName ?? ""
            let activeApps = monitoredApps()
            if let matched = activeApps.first(where: { $0.matches(bundleID: bundleID, localizedName: name) }) {
                kill(app.processIdentifier, SIGKILL)
                self?.onBlockedUnauthorizedLaunch?("已拦截未验证启动 (\(matched.shortName))：请先在通道守卫中完成住宅 IP 校验并点击「确认进入」。")
            }
        }
    }

    func stopLaunchInterceptor() {
        if let observer = launchObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
            launchObserver = nil
        }
    }
}
