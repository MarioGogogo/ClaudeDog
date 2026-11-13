<div align="center">
  <img src="docs/images/Logo.png" width="148" alt="ClaudeDog Logo" />
  <h1>ClaudeDog · Claude 住宅通道守卫</h1>
  <p>
    <strong>专为守护高价值 Claude 静态住宅出口 IP 而生的原生桌面防泄漏守卫与毫秒级熔断器 (Kill-Switch)</strong>
  </p>
  <p>
    <img src="https://img.shields.io/badge/Platform-macOS%2013%2B%20%7C%20Windows%20(Planned)-575CFA?style=flat-square" alt="Platform" />
    <img src="https://img.shields.io/badge/Swift-5.9%20%2B%20SwiftUI-FA5780?style=flat-square" alt="SwiftUI" />
    <img src="https://img.shields.io/badge/Memory-~30MB%20Native-08AD73?style=flat-square" alt="Memory" />
    <img src="https://img.shields.io/badge/Kill--Switch-%3C0.1s%20SIGKILL-EB2E57?style=flat-square" alt="Kill-Switch" />
  </p>
</div>

---

## ✨ 为什么需要 ClaudeDog？

在使用 **Claude Desktop (`Claude.app`)**、**Claude Code CLI (`claude`)** 或网页端时，Anthropic 的风控系统对 **出口 IP 纯净度与归属地一致性** 要求极为苛刻：
- **切节点 / 梯子闪断导致直连泄漏**：代理软件（v2ray / Xray / Clash / sing-box）一旦误触「清除系统代理」、TUN 虚拟网卡掉线或节点负载均衡跳变，客户端会在毫秒间使用本地宽带 IP 或机房 IP 发出请求，直接导致账号被封禁。
- **未开代理误启动客户端**：日常办公忘记先切住宅专线就随手点开 `Claude.app`，瞬间暴露真实网络环境。
- **本地 DNS 抢答泄漏**：普通浏览器分流规则不严密时，DNS 解析或 WebRTC 可能绕过 SOCKS5 隧道。

**ClaudeDog** 就像一只守在通道大门前的柴犬卫兵：**先验明正身（核对预设住宅 IP），再放行进入；一旦通道出现任何风吹草动，0.1 秒内无条件强杀全部 Claude 进程，彻底杜绝直连发包。**

---

## 📸 界面预览 (Screenshots)

<table>
  <tr>
    <td align="center" width="50%">
      <img src="docs/images/claudedog01.png" width="380" alt="ClaudeDog 主界面 - 青春亮色主题" />
      <br />
      <sub><b>主控看板（默认青春多巴胺亮色主题 · 支持一键切换暗色）</b></sub>
    </td>
    <td align="center" width="50%">
      <img src="docs/images/claude02.png" width="420" alt="ClaudeDog 通道守卫与双重锁死配置" />
      <br />
      <sub><b>双重锁死与毫秒级熔断策略配置面板</b></sub>
    </td>
  </tr>
</table>

---

## 🛡️ 核心特性

### 1. 目标住宅出口硬锁定 (Residential IP Hard-Lock)
- 支持绑定唯一指定的 **静态住宅出口 IP** 与归属地标签，支持一键探测并自动填入当前代理实测出口。
- 主界面内置隐私打码开关（如 `198.***.***.208`），录屏或截图分享时自动保护敏感住宅 IP。

### 2. 0.1 秒零容忍熔断强杀 (Sub-100ms Kill-Switch)
- **三重实时哨兵**：
  1. **高频出口 IP 心跳核验**：即使停留在「检查通过 (`Ready`)」待命阶段或「已进入 (`Active`)」阶段，后台均持续核验出口 IP，一旦发现 IP 漂移**零容忍第 1 次立即熔断**。
  2. **系统代理防清除监控**：1 秒内感知 v2ray 从「自动配置系统代理」切回「清除系统代理」，瞬间触发强杀。
  3. **TUN 虚拟网卡 (`utunX`) 离线锁死**：强制要求虚拟网卡在线，网卡消失零延迟熔断。
- **全进程树连根拔起**：触发熔断或点击「断开通道」时，直接通过系统底层 `SIGKILL` 瞬间终止 `Claude.app`、`Claude Helper` 渲染/GPU 子进程、隔离浏览器以及终端 `claude` Code CLI 任务。
- **未进入前启动拦截**：在未进入安全通道前，若用户误双击打开 `Claude.app`，守卫会在窗口展现前自动拦截秒杀并标红告警。

### 3. 100% 隐形无痕探针（零接触 `claude.ai`）
- **绝不触发 Cloudflare WAF 风控**：所有心跳探针严格轮询中立公共边缘节点（`1.1.1.1/cdn-cgi/trace`、`www.cloudflare.com/cdn-cgi/trace`、`one.one.one.one/cdn-cgi/trace`），**0 次请求 `claude.ai` 或 `anthropic.com`**，绝不消耗住宅 IP 信誉分。
- **随机微抖动 (Jitter)**：心跳周期自动叠加 `-0.5s ~ +0.8s` 随机时间抖动，消除固定频率机器请求特征。

### 4. 实时出口请求地址监测日志抽屉
- 底部内置可自由拖拽拉伸高度的实时流量监测窗，自动抓取 `Claude` 桌面端与 `claude` CLI 的活跃外联 TCP 目标地址与实际出口 IP。
- 智能识别 `[Anthropic]`、`[claude.ai]`、`[TUN隧道]`、`[本地代理]` 流量标签，并过滤掉守卫自身探针日志，保持界面干净直观。

### 5. 内置免密 SOCKS5 中继网关 & 防泄漏隔离浏览器
- **内置 `LocalRelayServer`**：若上游住宅 SOCKS5 代理需要用户名/密码鉴权（存储在系统加密 Keychain 中），自动在本地建立免密转发端口，完美解决 Chromium 不支持命令行带账密 SOCKS5 的痛点。
- **一键拉起防 DNS 泄漏隔离浏览器**：自动注入 `--proxy-server` 与 `--host-resolver-rules="MAP * ~NOTFOUND , EXCLUDE 127.0.0.1"`，强制所有域名解析走远端住宅隧道。

### 6. 青春亮色 / 经典暗色双主题 & 超低原生内存
- **双主题随心切换**：默认采用年轻活力的**青春多巴胺亮色主题**（弥散光斑 + 毛玻璃卡片 + 醒目绯红断开/熔断提示），支持在主界面右上角、设置弹窗或状态栏菜单一键切换**经典暗色主题**。
- **纯原生 Swift + SwiftUI 架构**：编译后核心体积仅 **1.5 MB**，常驻内存仅约 **25 ~ 45 MB**，日志环形定长裁剪，挂机 24 小时零内存膨胀。

---

## 🚀 快速开始 (macOS)

### 方式一：直接运行已打包的 `ClaudeDog.app`
项目根目录已内置打包好的 [ClaudeDog.app](ClaudeDog.app)，可直接双击运行，或拖入 `/Applications` 应用程序文件夹：
```bash
open ClaudeDog.app
```

### 方式二：从源码一键编译打包
确保已安装 Xcode Command Line Tools（macOS 13.0+），在项目根目录执行：
```bash
./package_app.sh
```
脚本将自动以 Release 优化模式编译、从 `Logo.png` 生成高清多尺寸 `AppIcon.icns`、组装 `ClaudeDog.app` 并完成本地签名。

---

## 📚 架构与跨平台移植文档

详细的系统状态机、UI/UX 色值规范以及 **Windows 版本（Rust / C#）底层架构选型与核心代码实现** 请参阅 [`docs/`](docs/README.md) 目录：

- 📘 **[系统架构与核心技术规范 (`docs/ARCHITECTURE_AND_SPEC.md`)](docs/ARCHITECTURE_AND_SPEC.md)**
  - 完整状态机流转图、探针反风控设计、双主题 Design Token 色值表、模块源码索引。
- 🪟 **[Windows 版本架构选型与移植指南 (`docs/WINDOWS_PORTING_GUIDE.md`)](docs/WINDOWS_PORTING_GUIDE.md)**
  - **Rust (`Tauri v2` / `Slint` + `windows-sys`)** vs **C# (`.NET 8 + WPF`)** 深度架构对比。
  - 完整提供基于 **Rust `windows-sys`** 的 `< 1ms` 进程快照强杀 (`TerminateProcess`)、内核态 TCP 连接表扫描 (`GetExtendedTcpTable`) 与注册表代理监听源码。

---

## 📂 项目目录结构

```text
ClaudeDog/
├── ClaudeDog.app/                           # 已打包签名的 macOS 原生应用包
├── Logo.png                                 # 专属柴犬守卫高清图标源文件
├── Package.swift                            # SwiftPM 包定义文件
├── package_app.sh                           # Release 一键编译、生成 icns 与打包脚本
├── Sources/ClaudeDog/
│   ├── App/
│   │   ├── ClaudeDogApp.swift               # 应用入口、Dock 图标绑定、MenuBarExtra 常驻栏
│   │   └── AppState.swift                   # 核心状态机、高频心跳调度、系统通知与强杀联动
│   ├── Core/
│   │   ├── ProxyTester.swift                # 多中立边缘节点轮询探针、IP 校验
│   │   ├── NetworkWatcher.swift             # utun 虚拟网卡扫描 & macOS 系统代理开关监听
│   │   ├── KillSwitchEngine.swift           # 毫秒级 SIGKILL 进程树强杀 & 未授权启动拦截器
│   │   ├── OutboundTrafficMonitor.swift     # Claude 活跃 TCP 外联地址嗅探器
│   │   ├── LocalRelayServer.swift           # 内置 SOCKS5 账密鉴权转换中继网关
│   │   ├── EnvironmentLauncher.swift        # 防 DNS 泄漏隔离浏览器与客户端启动器
│   │   └── V2RayRuleGenerator.swift         # v2ray / Xray 硬隔离路由规则生成器
│   ├── Models/
│   │   └── GuardConfig.swift                # 配置模型、亮/暗主题持久化与 IP 隐私打码工具
│   ├── Storage/
│   │   └── KeychainHelper.swift             # macOS Keychain 代理密码加密存储
│   ├── Views/
│   │   ├── MainDashboardView.swift          # 主界面看板（亮/暗双主题、呼吸灯 Logo、实时日志抽屉）
│   │   └── SettingsSheetView.swift          # 双重锁死配置弹窗与 v2ray 规则一键复制
│   └── Resources/
│       └── Logo.png                         # 内置应用图标资源
└── docs/
    ├── README.md                            # 文档导航索引
    ├── ARCHITECTURE_AND_SPEC.md             # 系统架构与 UI/UX 设计规范
    ├── WINDOWS_PORTING_GUIDE.md             # Windows 版 (Rust / C#) 移植开发指南
    └── images/                              # README 展示截图与品牌素材
        ├── Logo.png
        ├── claudedog01.png
        └── claude02.png
```
