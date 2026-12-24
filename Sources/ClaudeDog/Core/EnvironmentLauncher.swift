import AppKit
import Foundation

/// 负责拉起隔离浏览器（独立 User Data Dir + 强制代理 + 防 DNS 泄漏）及 Claude 桌面端
final class EnvironmentLauncher {
    private var isolatedBrowserProcess: Process?

    /// 启动单个指定的受保护桌面端（注入代理环境变量）
    @discardableResult
    func launchSingleApp(_ targetApp: MonitoredApp, config: GuardConfig, effectiveProxyPort: Int) -> String {
        let appPath = targetApp.appBundlePath
        guard FileManager.default.fileExists(atPath: appPath) else {
            return "未检测到 \(appPath)"
        }

        let scheme = config.proxyProtocol == .socks5 ? "socks5h" : "http"
        let proxyURL = "\(scheme)://\(config.proxyHost):\(effectiveProxyPort)"

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        process.arguments = ["-a", appPath]
        var env = ProcessInfo.processInfo.environment
        env["HTTPS_PROXY"] = proxyURL
        env["HTTP_PROXY"] = proxyURL
        env["ALL_PROXY"] = proxyURL
        process.environment = env
        try? process.run()
        return "已放行/拉起 \(targetApp.shortName)"
    }

    /// 启动目标环境（根据配置启动 Claude.app 或独立隔离浏览器）
    func launchProtectedEnvironment(config: GuardConfig, effectiveProxyPort: Int) -> String {
        var actions: [String] = []

        // 1. 启动已启用的受保护桌面端（注入代理环境变量）
        if config.launchTargetMode == .claudeDesktopAndBrowser || config.launchTargetMode == .claudeDesktopOnly {
            let scheme = config.proxyProtocol == .socks5 ? "socks5h" : "http"
            let proxyURL = "\(scheme)://\(config.proxyHost):\(effectiveProxyPort)"
            var launchedApps: [String] = []

            for targetApp in config.activeMonitoredApps {
                let appPath = targetApp.appBundlePath
                if FileManager.default.fileExists(atPath: appPath) {
                    let process = Process()
                    process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
                    process.arguments = ["-a", appPath]
                    var env = ProcessInfo.processInfo.environment
                    env["HTTPS_PROXY"] = proxyURL
                    env["HTTP_PROXY"] = proxyURL
                    env["ALL_PROXY"] = proxyURL
                    process.environment = env
                    try? process.run()
                    launchedApps.append(targetApp.shortName)
                }
            }

            if !launchedApps.isEmpty {
                actions.append("已放行/拉起 \(launchedApps.joined(separator: "、"))")
            } else if config.launchTargetMode == .claudeDesktopOnly {
                actions.append("守护已就绪（未检测到已选桌面端，可随时启动）")
            }
        }

        // 2. 启动独立隔离 Chrome/Edge/Brave 实例（强制指定代理 + 防 DNS 泄漏）
        if config.launchTargetMode == .isolatedBrowserOnly ||
           (config.launchTargetMode == .claudeDesktopAndBrowser && !FileManager.default.fileExists(atPath: "/Applications/Claude.app")) {
            if let resultMsg = launchIsolatedBrowser(config: config, effectiveProxyPort: effectiveProxyPort) {
                actions.append(resultMsg)
            }
        }

        if actions.isEmpty {
            return "专用住宅通道已锁定，持续守护中"
        }
        return actions.joined(separator: " · ")
    }

    /// 显式拉起一个隔离代理浏览器窗口（带独立 Profile 与远程 DNS 强制解析）
    @discardableResult
    func launchIsolatedBrowser(config: GuardConfig, effectiveProxyPort: Int) -> String? {
        let candidateBrowsers = [
            "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome",
            "/Applications/Brave Browser.app/Contents/MacOS/Brave Browser",
            "/Applications/Microsoft Edge.app/Contents/MacOS/Microsoft Edge",
            "/Applications/Chromium.app/Contents/MacOS/Chromium"
        ]

        guard let browserBinary = candidateBrowsers.first(where: { FileManager.default.fileExists(atPath: $0) }) else {
            // 若未安装 Chromium 内核浏览器，回退为默认浏览器打开目标地址
            if let url = URL(string: config.targetURL) {
                NSWorkspace.shared.open(url)
                return "已打开 \(config.targetURL)"
            }
            return nil
        }

        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let profileDir = appSupport.appendingPathComponent("ClaudeDog/IsolatedChromeProfile", isDirectory: true)
        try? FileManager.default.createDirectory(at: profileDir, withIntermediateDirectories: true)

        let scheme = config.proxyProtocol == .socks5 ? "socks5" : "http"
        let proxyServerArg = "--proxy-server=\(scheme)://\(config.proxyHost):\(effectiveProxyPort)"
        // 强制远程 DNS 解析，彻底防止本地运营商 DNS 抢答泄漏
        let dnsRuleArg = "--host-resolver-rules=MAP * ~NOTFOUND , EXCLUDE 127.0.0.1 , EXCLUDE \(config.proxyHost)"
        let userDataArg = "--user-data-dir=\(profileDir.path)"

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: browserBinary)
        proc.arguments = [
            proxyServerArg,
            dnsRuleArg,
            userDataArg,
            "--no-first-run",
            "--no-default-browser-check",
            "--new-window",
            config.targetURL
        ]

        do {
            try proc.run()
            self.isolatedBrowserProcess = proc
            return "已拉起防泄漏隔离浏览器 (\(scheme)://\(config.proxyHost):\(effectiveProxyPort))"
        } catch {
            return "启动隔离浏览器失败: \(error.localizedDescription)"
        }
    }

    /// 终止隔离浏览器会话（熔断时调用）
    func terminateIsolatedBrowserImmediately() {
        if let proc = isolatedBrowserProcess, proc.isRunning {
            kill(proc.processIdentifier, SIGKILL)
        }
        isolatedBrowserProcess = nil

        // 同时清理使用 ClaudeDog/IsolatedChromeProfile 的残留浏览器进程
        let pkillTask = Process()
        pkillTask.executableURL = URL(fileURLWithPath: "/usr/bin/pkill")
        pkillTask.arguments = ["-9", "-f", "ClaudeDog/IsolatedChromeProfile"]
        try? pkillTask.run()
    }
}
