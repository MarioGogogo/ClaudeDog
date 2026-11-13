import AppKit
import SwiftUI

/// 全局应用图标加载器（同时用于 Dock 应用图标与 App 内部 UI 展示）
enum AppLogoProvider {
    static let nsImage: NSImage? = {
        if let url = Bundle.module.url(forResource: "Logo", withExtension: "png"),
           let img = NSImage(contentsOf: url) {
            return img
        }
        if let url = Bundle.main.url(forResource: "Logo", withExtension: "png"),
           let img = NSImage(contentsOf: url) {
            return img
        }
        let fallbackPath = "/Users/lovewcc/Documents/Me/SwiftUI/ClaudeDog/Logo.png"
        if FileManager.default.fileExists(atPath: fallbackPath),
           let img = NSImage(contentsOfFile: fallbackPath) {
            return img
        }
        return nil
    }()

    @ViewBuilder
    static func logoImage(size: CGFloat) -> some View {
        if let nsImage {
            Image(nsImage: nsImage)
                .resizable()
                .interpolation(.high)
                .antialiased(true)
                .scaledToFit()
                .frame(width: size, height: size)
        } else {
            Image(systemName: "shield.lefthalf.filled")
                .resizable()
                .scaledToFit()
                .frame(width: size * 0.7, height: size * 0.7)
        }
    }
}

@main
struct ClaudeDogApp: App {
    @StateObject private var appState = AppState()

    init() {
        // 确保作为桌面 GUI 应用运行时显示在屏幕前端并支持激活窗口
        NSApplication.shared.setActivationPolicy(.regular)
        // 启动时立即将 Dock 与应用切换器图标替换为专属柴犬守卫 Logo
        if let icon = AppLogoProvider.nsImage {
            NSApplication.shared.applicationIconImage = icon
        }
    }

    var body: some Scene {
        WindowGroup("Claude 通道守卫") {
            MainDashboardView(appState: appState)
                .preferredColorScheme(appState.config.isLightTheme ? .light : .dark)
                .onAppear {
                    if let icon = AppLogoProvider.nsImage {
                        NSApplication.shared.applicationIconImage = icon
                    }
                    NSApplication.shared.activate(ignoringOtherApps: true)
                }
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentSize)

        // 状态栏常驻守卫图标 (MenuBarExtra)
        MenuBarExtra {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    AppLogoProvider.logoImage(size: 22)
                    Text("Claude 住宅通道守卫")
                        .font(.headline)
                }
                Text("状态: \(menuBarStatusTitle)")
                if let probe = appState.lastProbeResult {
                    Text("实测: \(IPMasker.format(probe.ip, masked: appState.config.maskIPInUI)) · \(probe.regionDisplayName) (\(probe.latencyMs)ms)")
                }
                Divider()
                Button("检测并确认进入") {
                    appState.checkChannelAndEnter(autoEnterOnSuccess: true)
                }
                Button("打开防泄漏隔离浏览器 (claude.ai)") {
                    appState.openIsolatedBrowserWindow()
                }
                Button("模拟 IP 漂移熔断演练") {
                    appState.simulateIPDriftDrill()
                }
                Button("断开通道") {
                    appState.disconnectChannel()
                }
                Button(appState.config.isLightTheme ? "切换至经典暗色主题 🌙" : "切换至青春亮色主题 ☀️") {
                    appState.config.isLightTheme.toggle()
                }
                Divider()
                Button("紧急强杀 Claude 全进程 (SIGKILL)") {
                    appState.triggerKillSwitch(reason: "用户手动触发紧急熔断")
                }
                Divider()
                Button("退出 ClaudeDog") {
                    NSApplication.shared.terminate(nil)
                }
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: menuBarIconName)
                Text(menuBarBadgeText)
            }
        }
    }

    private var menuBarIconName: String {
        switch appState.state {
        case .active:
            return "checkmark.shield.fill"
        case .ready:
            return "shield.lefthalf.filled"
        case .checking:
            return "arrow.triangle.2.circlepath.circle"
        case .tripped:
            return "exclamationmark.shield.fill"
        case .idle:
            return "shield.slash"
        }
    }

    private var menuBarBadgeText: String {
        switch appState.state {
        case .active:
            return "已进入"
        case .ready:
            return "就绪"
        case .checking:
            return "检测中"
        case .tripped:
            return "已熔断"
        case .idle:
            return "未进入"
        }
    }

    private var menuBarStatusTitle: String {
        switch appState.state {
        case .active:
            return "🟢 已进入 (高频心跳监测中)"
        case .ready:
            return "🟢 检查通过 (待确认进入)"
        case .checking:
            return "🟡 正在校验通道..."
        case .tripped(let report):
            return "🔴 已熔断: \(report.reason)"
        case .idle:
            return "⚪️ 未连接"
        }
    }
}
