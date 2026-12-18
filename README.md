# Snow Window

> *Create ideas, anytime, anywhere.*

**Snow Window** 是一款轻量、隐私优先的远程桌面与窗口操控工具：用 iPhone 随身接管 Mac 上的全局屏幕或指定窗口（如 Codex、Antigravity 等 AI 助手），支持触控板、全透明液态玻璃键盘、中文安全输入与全屏横屏工作台，同时保留网页版作为备用入口。

---

## 核心特性

- **原生 SwiftUI iOS 客户端（Apple Liquid Glass）**
  - 适配 iOS 26+ 原生 `.glassEffect` 液态玻璃（低版本自动优雅降级），搭配 35×35 八芒像素飘雪背景与入场动画。
  - **三种操控模式**：全透明水晶玻璃多点触控板（单指移动/轻点/双击、双指右键与平滑滚动、按住拖拽锁）、全透明液态玻璃虚拟 Mac 键盘（含 `⌘` / `⇧` / 方向键 / 快捷键）、直接轻点屏幕模式。
  - **中文输入法防护**：基于 `UITextView` 监测 `markedTextRange`，选词确认绝不误发送，换行与发送严格分离；键盘弹出时远程画面保持可见。
  - **整屏横屏沉浸模式**：一键切换全屏横屏，按需呼出悬浮液态玻璃触控板与输入条。
- **轻量原生 macOS 主机端**
  - 基于 `ScreenCaptureKit` 与 `Network.framework`，优先支持「整个屏幕（全局操控）」并支持单窗口精准共享。
  - 「唤起」自动点亮黑屏/息屏显示器并置顶目标窗口；按住鼠标断线 2.5 秒自动释放按键。
  - 内置一次性票据链校验（切窗失效、防重放、写操作超时绝不自动重试），默认不保存截图与输入记录，仅限本机回环或 Tailscale / 局域网私有网络访问。
- **向后兼容的备用网页端**
  - `Web/` 提供零安装手机网页入口，与原生 iOS 端共用同一主机协议。

---

## 项目结构

```text
Snow-Window/
├── Sources/              # macOS 主机端源码（Swift / SwiftUI / ScreenCaptureKit）
├── Web/                  # 备用移动端网页原型（HTML / CSS / JS）
├── iOS/                  # 原生 iOS 客户端 Xcode 工程（Snow Window）
│   └── YuanChuang.xcodeproj
├── Tests/                # 演示主机、网页端与协议 2 自动化回归测试
├── build.command         # 本地构建 macOS App 脚本
└── Info.plist
```

---

## 快速体验（本地模拟演示）

无需授予录屏或辅助功能权限即可在模拟器上体验完整界面与交互：

```bash
# 1. 启动仅含模拟桌面的演示主机
bash Tests/demo-host.sh /tmp/snow-window-demo --single

# 2. 用 Xcode 打开 iOS 工程并在模拟器运行
open iOS/YuanChuang.xcodeproj
```

演示主机生成的本地连接链接位于 `/tmp/snow-window-demo/link`，复制到 iOS 模拟器中点击 **连接 → 粘贴 → 连接** 即可进入工作台。

### 运行自动化测试

```bash
# 协议 2 回归测试（鉴权、只读、票据链、切窗失效、拖拽断线自动释放、停止共享）
d=$(mktemp -d)
(bash Tests/demo-host.sh "$d" >/dev/null 2>&1 &)
node Tests/proto.cjs "$d"
```

---

## 规划路线

- [x] macOS 主机端（整屏全局 / 单窗口共享、协议 2、二维码配对）
- [x] 原生 iOS 客户端（Snow Window · Apple Liquid Glass · 像素飘雪 · 透明触控板与键盘 · 全屏横屏）
- [ ] 自有中继服务器与端到端加密通道
- [ ] Codex / Antigravity 官方 Hooks 任务提醒与锁屏 Web Push
- [ ] Windows 主机端支持
