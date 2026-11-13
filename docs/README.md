<div align="center">
  <img src="images/Logo.png" width="120" alt="ClaudeDog Logo" />
  <h1>ClaudeDog 技术文档中心 (Documentation Index)</h1>
  <p>守护 Claude 专用住宅出口 IP · 毫秒级防泄漏熔断守卫</p>
</div>

---

## 📸 界面预览

<table>
  <tr>
    <td align="center" width="50%">
      <img src="images/claudedog01.png" width="360" alt="主界面 - 青春亮色主题" />
      <br />
      <sub><b>主控看板（默认青春亮色主题 · 支持一键切换暗色）</b></sub>
    </td>
    <td align="center" width="50%">
      <img src="images/claude02.png" width="400" alt="双重锁死与毫秒级熔断配置" />
      <br />
      <sub><b>通道守卫与双重锁死配置弹窗</b></sub>
    </td>
  </tr>
</table>

---

## 📚 核心文档导航

1. **[项目主 README (`../README.md`)](../README.md)**
   - 项目背景、核心特性概览、快速启动与打包说明、源码目录结构。

2. **[系统架构与核心技术规范 (`ARCHITECTURE_AND_SPEC.md`)](ARCHITECTURE_AND_SPEC.md)**
   - 项目核心定位与防封痛点
   - 核心状态机模型 (`Idle` -> `Checking` -> `Ready` -> `Active` -> `Tripped`)
   - **UI/UX 视觉与交互设计规范**：
     - 默认「青春多巴胺亮色主题」+「经典暗色主题」一键切换体系与完整色值对照表
     - 专属柴犬守卫图标 (`Logo.png` / `AppIcon.icns`) 全局品牌规范
     - 醒目高饱和红色警告字体规范（涵盖已断开、拦截、强杀、超时、漂移及底部断开日志）
     - 底部独立拖拽拉伸的实时出口流量日志抽屉
   - 探针隐形风控规避准则（零接触 `claude.ai`、随机抖动、多公共出口轮询、零缓存即用即毁）
   - 毫秒级强杀、系统代理与 TUN 监控设计
   - 模块源码职责与一键打包脚本 (`package_app.sh`) 索引

3. **[Windows 版本架构选型与移植指南 (`WINDOWS_PORTING_GUIDE.md`)](WINDOWS_PORTING_GUIDE.md)**
   - **Windows 底层架构深度对比与推荐**：
     - **Rust + Tauri v2** vs **纯 Rust + Slint / iced** vs **C# (.NET 8 + WPF)**
     - 为什么 Rust 的零 GC 停顿、`< 1ms` 确定性熔断与超低内存体积最契合本项目
   - UI/UX 跨平台视觉对齐清单（亮/暗双主题色值、`AppIcon.ico`、标红警告）
   - macOS vs Windows 系统底层 API 映射对照表
   - **Rust (`windows-sys`) 核心子系统完整实现代码**：
     - 0.8ms 原生进程快照强杀 (`CreateToolhelp32Snapshot` + `TerminateProcess`)
     - 内核态 TCP 连接表毫秒级扫描 (`GetExtendedTcpTable`)
     - 注册表系统代理开关实时检测 (`RegQueryValueExW`)
   - **C# (.NET 8) 备选核心实现代码** 与 Windows 移植避坑指南
