# ClaudeDog Windows 版本架构选型与移植指南 (Windows Porting Guide)

本指南旨在指导如何将 macOS 版 **ClaudeDog** 的全部防护逻辑、状态机、底层监控机制以及最新的「青春多巴胺亮色 / 经典暗色双主题 + 柴犬守卫 Logo」UI 1:1 移植到 **Windows (Win10 / Win11)** 平台。

---

## 1. Windows 底层架构深度对比与推荐：为什么 Rust 极度适合本项目？

对于 **ClaudeDog** 这种需要「**7×24 小时后台常驻 + 毫秒级进程强杀 (Kill-Switch) + 高频内核 TCP/网卡轮询 + 现代高颜值渐变毛玻璃 UI**」的系统安全工具，核心诉求有四个：
1. **零 GC 停顿的确定性响应**：当检测到住宅 IP 漂移或 TUN 掉线时，必须在 `< 10ms` 内完成 `TerminateProcess`，不能因为虚拟机垃圾回收 (GC Pause) 延迟哪怕 100ms 导致 Claude 发出直连包。
2. **极致的内存与体积控制**：常驻系统托盘时不占内存、不吃 CPU，单文件绿色分发，无需用户额外安装几百 MB 的运行时。
3. **原生 Win32 内核 API 零开销调用**：高频调用 `iphlpapi.dll` (`GetExtendedTcpTable`)、`advapi32.dll` (注册表监听)、`kernel32.dll` (进程树强杀)。
4. **年轻化多巴胺亮/暗双主题 UI 还原度**：支持丝滑的多层弥散光斑、渐变描边、毛玻璃卡片和呼吸灯动画。

### 四大主流架构横向评测

| 架构方案 | 推荐指数 | 内存占用 / 包体积 | 熔断响应速度 | UI 表现力 (亮色多巴胺渐变) | 综合评价 |
|---|---|---|---|---|---|
| **方案 A：Rust 后端 + Tauri v2 (或 Dioxus)** | ⭐⭐⭐⭐⭐ **(首推·颜值与性能双巅峰)** | 后台隐藏窗仅 **8~15 MB**（展开面板约 35~50 MB）<br>安装包仅 **3~5 MB** | **< 1 ms**（纯 Rust 独立系统守护线程，完全不受 UI 影响） | **天花板级**：CSS `backdrop-filter: blur()`、弥散光斑、渐变描边、亮/暗主题 CSS 变量切换比任何原生框架都丝滑 | **最佳平衡点**：底层守卫、SOCKS5 中继、TCP 扫描、进程强杀 100% 由纯 Rust 线程接管；前端利用 Win10/11 自带 WebView2 渲染高颜值界面 |
| **方案 B：纯 Rust 原生 GUI (`Slint` 或 `iced` / `egui`)** | ⭐⭐⭐⭐⭐ **(极致极客·极限低内存)** | 常驻仅 **12~25 MB**<br>单文件 EXE 仅 **4~8 MB**（零外部依赖） | **< 1 ms**（全栈纯 Rust 编译为机器码） | `Slint` 声明式语法极像 SwiftUI，支持渐变、圆角、阴影与亮暗主题；但复杂弥散光斑需手写着色器或贴图 | 如果你追求**像 macOS SwiftUI 一样纯原生单文件 EXE、连 WebView2 都不依赖**，**Rust + Slint** 是最强纯血方案 |
| **方案 C：C# (.NET 8) + WPF (WPF-UI)** | ⭐⭐⭐⭐ **(开发最快·传统稳健)** | 常驻约 **50~85 MB**<br>独立打包约 **65 MB**（依赖框架则 2 MB） | **2~15 ms**（受 CLR 调度影响，极端情况下有微小 GC 抖动） | 支持 `LinearGradientBrush`、`BlurEffect`、`ResourceDictionary` 主题切换，还原度高 | 适合熟悉 C# 的开发者快速出原型，但在极致内存体积与无 GC 确定性上不如 Rust |
| **方案 D：Electron / Node.js** | ⭐ **(不推荐)** | 常驻 **180~350 MB**<br>包体积 **150 MB+** | 较慢（JS 单线程事件循环易阻塞） | 极高 | 内存占用过大，且自身也是 Chromium 进程，容易与隔离浏览器混淆 |

### 💡 最终架构建议
- **首选推荐：【Rust 核心守护引擎 + Tauri v2 轻量前端】** 或 **【纯 Rust + Slint 原生 GUI】**。
- **架构分层设计（核心精髓）**：
  - 将 **状态机、高频心跳探针 (`reqwest` + `tokio`)、SOCKS5 本地中继 (`tokio::net::TcpListener`)、Win32 进程秒杀与 TCP 扫描 (`windows-sys` crate)** 全部放在 **Rust 独立高优后台线程** 中运行。
  - 即使窗口最小化到系统托盘（甚至完全销毁 UI 窗口释放显存），Rust 守护内核依然以 **< 10 MB 内存** 在后台以微秒级精度运行！

---

## 2. UI/UX 视觉规范跨平台对齐清单（同步最新 macOS 版改动）

在移植 Windows 版界面时，请严格保持以下已验证的视觉与交互细节：

1. **默认青春亮色主题 + 经典暗色一键切换 (`isLightTheme`)**
   - **默认启动为亮色 (`true`)**，状态持久化保存在 `%APPDATA%\ClaudeDog\config.json`。
   - **亮色背景**：三色对角线渐变（`#E8F0FF` 晴空冰蓝 → `#FAE8FA` 樱花蜜桃粉 → `#E6FAF5` 薄荷苏打绿）叠加三枚高斯模糊柔光圆斑（电光蓝紫、珊瑚蜜桃粉、薄荷青）。
   - **切换入口**：主界面右上角工具栏胶囊按钮（`☀️ 亮色` / `🌙 暗色`）、设置弹窗顶部分段开关、系统托盘右键菜单。
2. **专属柴犬守卫图标 (`Logo.png`)**
   - 使用项目根目录的 `Logo.png` 转换为 Windows 多尺寸图标 `AppIcon.ico`（包含 `16x16`, `32x32`, `48x48`, `64x64`, `128x128`, `256x256`），用于 EXE 文件图标、任务栏图标、系统托盘图标。
   - **App 内部图标**：主面板顶部中央展示 `82×82` 的 `Logo.png`，背后叠加随通道状态变化的呼吸柔光圆环；设置窗口左上角展示 `38×38` 的 `Logo.png`。
3. **醒目红色警告字体规范 (`#EB2E57` 亮色 / `#FF6166` 暗色)**
   - 凡是处于 **已断开**（如 `已断开通道并关闭 Claude 窗口/进程与终端任务 (...)`）、**已熔断强杀**、**启动拦截**、**连接超时**、**IP 漂移** 状态时，主卡片内的状态横幅文字必须使用**高对比度醒目红色字体**，底部日志抽屉中的「主动断开」与「紧急熔断」记录也同步使用红字 + 淡红底色高亮。

---

## 3. macOS 与 Windows 关键系统 API 映射对照表

| 功能模块 | macOS 实现 (`Swift`) | Windows 对应实现 (`Rust windows-sys` / `C# PInvoke`) | 底层 Win32 API / 机制 |
|---|---|---|---|
| **1. 毫秒级强杀** | Darwin `kill(pid, SIGKILL)` + `pkill -9` | 遍历进程快照或 `CreateToolhelp32Snapshot` 零延迟强杀 | `OpenProcess(PROCESS_TERMINATE)` + `TerminateProcess(hProcess, 1)` + 兜底 `taskkill /F /T /IM Claude.exe` |
| **2. 未授权启动拦截** | `NSWorkspace.didLaunchApplicationNotification` | WMI 事件订阅 或 500ms 轻量进程快照轮询 | `CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0)`（仅需 0.2ms，无需管理员权限即可拦截当前用户进程） |
| **3. 系统代理开关监控** | `CFNetworkCopySystemProxySettings()` | 注册表读取 + `RegNotifyChangeKeyValue` 事件触发 | `HKCU\Software\Microsoft\Windows\CurrentVersion\Internet Settings` 下的 `ProxyEnable` 与 `ProxyServer` |
| **4. TUN 虚拟网卡监控** | `getifaddrs()` 匹配 `utun*` | IP Helper API `GetAdaptersAddresses` | 识别 `wintun` / `sing-box` / `Mihomo` / `TAP-Windows` 虚拟适配器及其 IPv4 |
| **5. 进程外联流量抓取** | `lsof -a -iTCP -sTCP:ESTABLISHED -c Claude` | Win32 `iphlpapi.dll` -> `GetExtendedTcpTable` | `GetExtendedTcpTable(..., AF_INET, TCP_TABLE_OWNER_PID_ALL)`，耗时 `< 1ms`，零子进程开销 |
| **6. 隔离 Chromium 沙箱** | 启动 Chrome 注入 `--proxy-server` 与 `--host-resolver-rules` | 启动 `chrome.exe` / `msedge.exe` 注入相同参数 | `--proxy-server="socks5://127.0.0.1:PORT"` + `--host-resolver-rules="MAP * ~NOTFOUND , EXCLUDE 127.0.0.1"` |
| **7. 凭据安全存储** | macOS Keychain (`SecItemAdd`) | Windows Credential Manager / DPAPI | `CredWriteW` / `CredReadW` (`wincred.h`) 或 `CryptProtectData` |

---

## 4. Rust 核心子系统实现范例 (推荐方案)

在 `Cargo.toml` 中引入官方精简绑定库：
```toml
[dependencies]
tokio = { version = "1", features = ["full"] }
reqwest = { version = "0.12", features = ["socks", "json"] }
windows-sys = { version = "0.59", features = [
    "Win32_Foundation",
    "Win32_System_Threading",
    "Win32_System_Diagnostics_ToolHelp",
    "Win32_NetworkManagement_IpHelper",
    "Win32_NetworkManagement_Ndis",
    "Win32_Networking_WinSock",
    "Win32_System_Registry",
] }
serde = { version = "1", features = ["derive"] }
serde_json = "1"
```

### 4.1 毫秒级强杀 Claude 全家桶进程 (`kill_switch.rs`)

使用 Win32 原生 `CreateToolhelp32Snapshot` + `TerminateProcess`，**执行耗时 < 0.8 毫秒**，比启动外部 `taskkill.exe` 快 50 倍以上：

```rust
use std::ffi::CStr;
use windows_sys::Win32::Foundation::CloseHandle;
use windows_sys::Win32::System::Diagnostics::ToolHelp::{
    CreateToolhelp32Snapshot, Process32First, Process32Next, PROCESSENTRY32, TH32CS_SNAPPROCESS,
};
use windows_sys::Win32::System::Threading::{OpenProcess, TerminateProcess, PROCESS_TERMINATE};

pub fn kill_claude_immediately(include_cli: bool) -> Vec<String> {
    let mut killed = Vec::new();
    unsafe {
        let snapshot = CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0);
        if snapshot == -1isize as _ {
            return killed;
        }

        let mut entry: PROCESSENTRY32 = std::mem::zeroed();
        entry.dwSize = std::mem::size_of::<PROCESSENTRY32>() as u32;

        if Process32First(snapshot, &mut entry) != 0 {
            loop {
                let exe_name = CStr::from_ptr(entry.szExeFile.as_ptr() as *const i8)
                    .to_string_lossy()
                    .to_string();
                let lower = exe_name.to_ascii_lowercase();

                let is_target = lower == "claude.exe"
                    || lower.starts_with("claude ")
                    || (include_cli && lower == "claude-code.exe");

                if is_target {
                    let h_proc = OpenProcess(PROCESS_TERMINATE, 0, entry.th32ProcessID);
                    if !h_proc.is_null() {
                        if TerminateProcess(h_proc, 9) != 0 {
                            killed.push(format!("{}[{}]", exe_name, entry.th32ProcessID));
                        }
                        CloseHandle(h_proc);
                    }
                }

                if Process32Next(snapshot, &mut entry) == 0 {
                    break;
                }
            }
        }
        CloseHandle(snapshot);
    }
    killed
}
```

### 4.2 实时抓取 Claude 进程外联 TCP 目标地址 (`traffic_monitor.rs`)

直接调用 `iphlpapi.dll` 的 `GetExtendedTcpTable`，无需起任何命令行窗口，零闪烁、零 CPU 占用：

```rust
use std::collections::HashSet;
use std::net::Ipv4Addr;
use windows_sys::Win32::NetworkManagement::IpHelper::{
    GetExtendedTcpTable, MIB_TCPROW_OWNER_PID, MIB_TCPTABLE_OWNER_PID, TCP_TABLE_OWNER_PID_ALL,
    MIB_TCP_STATE_ESTAB, MIB_TCP_STATE_SYN_SENT,
};
use windows_sys::Win32::Networking::WinSock::AF_INET;

pub struct TcpConnectionEntry {
    pub pid: u32,
    pub remote_ip: Ipv4Addr,
    pub remote_port: u16,
}

pub fn scan_claude_tcp_connections(claude_pids: &HashSet<u32>) -> Vec<TcpConnectionEntry> {
    let mut results = Vec::new();
    if claude_pids.is_empty() {
        return results;
    }

    unsafe {
        let mut size: u32 = 0;
        GetExtendedTcpTable(
            std::ptr::null_mut(),
            &mut size,
            0,
            AF_INET as u32,
            TCP_TABLE_OWNER_PID_ALL,
            0,
        );
        if size == 0 {
            return results;
        }

        let mut buffer = vec![0u8; size as usize];
        let ret = GetExtendedTcpTable(
            buffer.as_mut_ptr() as *mut _,
            &mut size,
            0,
            AF_INET as u32,
            TCP_TABLE_OWNER_PID_ALL,
            0,
        );

        if ret == 0 {
            let table = &*(buffer.as_ptr() as *const MIB_TCPTABLE_OWNER_PID);
            let count = table.dwNumEntries as usize;
            let rows_ptr = table.table.as_ptr();
            let rows = std::slice::from_raw_parts(rows_ptr, count);

            for row in rows {
                if (row.dwState == MIB_TCP_STATE_ESTAB as u32
                    || row.dwState == MIB_TCP_STATE_SYN_SENT as u32)
                    && claude_pids.contains(&row.dwOwningPid)
                {
                    let ip = Ipv4Addr::from(u32::from_be(row.dwRemoteAddr));
                    let port = u16::from_be(row.dwRemotePort as u16);
                    results.push(TcpConnectionEntry {
                        pid: row.dwOwningPid,
                        remote_ip: ip,
                        remote_port: port,
                    });
                }
            }
        }
    }
    results
}
```

### 4.3 Windows 系统代理注册表毫秒级检测 (`proxy_watcher.rs`)

检测 v2rayN / Clash / sing-box 是否从「系统代理」切回「清除系统代理」：

```rust
use windows_sys::Win32::System::Registry::{
    RegCloseKey, RegOpenKeyExW, RegQueryValueExW, HKEY, HKEY_CURRENT_USER, KEY_READ,
};

pub fn is_windows_system_proxy_enabled() -> bool {
    let subkey: Vec<u16> = "Software\\Microsoft\\Windows\\CurrentVersion\\Internet Settings\0"
        .encode_utf16()
        .collect();
    let val_name: Vec<u16> = "ProxyEnable\0".encode_utf16().collect();

    unsafe {
        let mut hkey: HKEY = std::ptr::null_mut();
        if RegOpenKeyExW(HKEY_CURRENT_USER, subkey.as_ptr(), 0, KEY_READ, &mut hkey) != 0 {
            return false;
        }
        let mut data: u32 = 0;
        let mut size = std::mem::size_of::<u32>() as u32;
        let status = RegQueryValueExW(
            hkey,
            val_name.as_ptr(),
            std::ptr::null_mut(),
            std::ptr::null_mut(),
            &mut data as *mut u32 as *mut u8,
            &mut size,
        );
        RegCloseKey(hkey);
        status == 0 && data == 1
    }
}
```

---

## 5. C# (.NET 8 + WPF) 备选实现代码范例

如果你更倾向于使用 C# 快速开发，以下是对应的 C# 核心模块实现：

### 5.1 毫秒级强杀 (`KillSwitchEngine.cs`)
```csharp
using System.Diagnostics;

public static class KillSwitchEngine
{
    public static List<string> KillClaudeImmediately(bool includeCLI)
    {
        var killed = new List<string>();
        foreach (var proc in Process.GetProcessesByName("Claude"))
        {
            try
            {
                killed.Add($"Claude[{proc.Id}]");
                proc.Kill(entireProcessTree: true);
            }
            catch { }
        }
        if (includeCLI)
        {
            foreach (var proc in Process.GetProcessesByName("claude"))
            {
                try
                {
                    killed.Add($"claude-cli[{proc.Id}]");
                    proc.Kill(entireProcessTree: true);
                }
                catch { }
            }
        }
        return killed;
    }
}
```

### 5.2 隔离 Chromium 沙箱拉起 (`EnvironmentLauncher.cs`)
```csharp
using System.Diagnostics;
using System.IO;

public static class EnvironmentLauncher
{
    private static readonly string[] BrowserCandidates = [
        @"C:\Program Files\Google\Chrome\Application\chrome.exe",
        @"C:\Program Files (x86)\Google\Chrome\Application\chrome.exe",
        @"C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe",
        @"C:\Program Files\BraveSoftware\Brave-Browser\Application\brave.exe"
    ];

    public static void LaunchIsolatedBrowser(string proxyHost, int proxyPort, string targetUrl)
    {
        string? binary = BrowserCandidates.FirstOrDefault(File.Exists);
        if (binary == null) return;

        string appData = Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData);
        string profileDir = Path.Combine(appData, "ClaudeDog", "IsolatedProfile");
        Directory.CreateDirectory(profileDir);

        var args = string.Join(" ", [
            $"--proxy-server=\"socks5://{proxyHost}:{proxyPort}\"",
            $"--host-resolver-rules=\"MAP * ~NOTFOUND , EXCLUDE 127.0.0.1 , EXCLUDE {proxyHost}\"",
            $"--user-data-dir=\"{profileDir}\"",
            "--no-first-run",
            "--no-default-browser-check",
            "--new-window",
            $"\"{targetUrl}\""
        ]);

        Process.Start(new ProcessStartInfo(binary, args) { UseShellExecute = true });
    }
}
```

---

## 6. Windows 移植核心避坑指南 (Gotchas)

1. **进程树残留问题**
   - Windows 上的 Claude Desktop 基于 Electron，包含主进程、GPU 进程、Renderer 进程以及本地 MCP Server 子进程。强杀时务必匹配所有 `Claude.exe` 进程或终止整棵进程树，避免子进程继续保持存活 socket。
2. **禁止探针调用外部命令行 (`curl.exe` / `netstat.exe`)**
   - 在 Windows 上如果每隔几秒调用一次命令行工具，不仅容易出现黑框闪烁（哪怕设置了 `CREATE_NO_WINDOW` 也有进程创建开销），还会被安全软件误报。务必使用原生内存 API（`GetExtendedTcpTable` + Rust `reqwest` / C# `SocketsHttpHandler`）。
3. **探针中立性准则保持不变**
   - Windows 版同样**严禁将探针指向 `claude.ai` 或 `anthropic.com`**，继续轮询 Cloudflare 公共诊断接口（`1.1.1.1/cdn-cgi/trace`、`www.cloudflare.com/cdn-cgi/trace`、`one.one.one.one/cdn-cgi/trace`）。
