# ![Events 在 Mac 菜单栏中查看 Apple 日历的整月日程](docs/images/events-zh.webp)

<p align="center">
  <strong>macOS 27+</strong> · Swift 6.4 · SwiftUI · EventKit · 无第三方依赖
</p>
<p align="center">
  <a href="https://github.com/xuestrange/Events/releases/latest"><strong>下载 Mac 版</strong></a> ·
  <a href="#开始使用">开始使用</a> ·
  <a href="#菜单栏提醒">菜单栏提醒</a> ·
  <a href="#快捷键">快捷键</a> ·
  <a href="#开发与测试">开发与测试</a> ·
  <a href="README.md">English</a>
</p>

**Events** 把下一项日程放在 Mac 菜单栏的时钟旁。点一下日程图标，就能查看今天的安排、浏览整个月的日程，或找个空档添加新日程。点击日历以外的区域，日历就会收起。

## 给周四找个空档

周四已经有六项安排，还能挤出 90 分钟开一场工作坊吗？点击 4 月 15 日的「另有 1 项」，展开当天的时间轴。牙科复诊在 9:15 结束，下一场会议 14:00 才开始，上午还有空。

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/timeline-zh-dark.webp">
    <img width="48%" src="docs/images/timeline-zh.webp" alt="周四的时间轴，9:15 到 14:00 之间没有日程">
  </picture>
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/editor-zh-dark.webp">
    <img width="48%" src="docs/images/editor-zh.webp" alt="在时间条上选中 11:00 到 12:30，准备添加设计工作坊">
  </picture>
</p>

点击时间轴右上角的 **＋**，或选中日期后按 <kbd>⌘</kbd> <kbd>N</kbd>。在时间条上从 **11:00 拖到 12:30**，彩色标记会告诉你哪些时段已有安排。选好可写入的日历，点击「添加日程」，就能在 Apple 日历里看到这场工作坊。

- **浏览月份。** 用鼠标滚轮或触控板跨月、跨年浏览时，选中的日期保持不变。点击月份标题可跳到指定年月。每周从周一开始。全天日程用实色横条标记，定时日程显示起止时间，空间足够时也会显示地点。
- **打开会议链接。** 先选中日期，再点日程查看[详情](docs/images/links-zh.png)。标题、地点、网址和备注里的链接都可以直接点击。
- **微调时间。** 时间条以 15 分钟为一格。拖动两端的手柄可以调整起止时间，也可以在「开始」和「结束」中精确设置时间或添加跨夜日程。全天日程的结束日期包含当天。

> **草稿** · 填写标题、地点或备注后，点击编辑框外部即可暂存。选择「继续编辑草稿」可以找回最近一份草稿。草稿仅保存在内存中，退出应用后会丢失。点击「取消」会丢弃正在编辑的草稿。

## 开始使用

### 下载 Apple 芯片版

如果你的 Mac 搭载 Apple 芯片并运行 **macOS 27 或更高版本**，可以[下载 Events 1.5.3](https://github.com/xuestrange/Events/releases/download/v1.5.3/Events-1.5.3-macOS-arm64.zip)。解压后，将 `Events.app` 移到「应用程序」文件夹并打开。替换旧版本前，请先退出正在运行的 Events。

此版本采用本地临时签名，未经 Apple 公证，macOS 可能会阻止打开下载的应用。[发布页面](https://github.com/xuestrange/Events/releases/tag/v1.5.3)提供了 SHA-256 校验值。你也可以从源码在本机编译。

### 从源码构建

需要包含 **Swift 6.4** 和 **macOS 27 SDK** 的 Xcode。克隆仓库后运行构建脚本。如果 Events 正在运行，请先退出应用。

```sh
git clone https://github.com/xuestrange/Events.git
cd Events
bash build.sh
open dist/Events.app
```

构建脚本会生成一个带本地签名、在沙盒中运行的应用。重新构建后，macOS 可能会再次请求日历访问权限。

### 首次启动

1. 点击菜单栏中由三行圆点和横线组成的日程图标。Events 在菜单栏中运行，不占用程序坞。
2. 点击「允许访问日历」，并在系统提示中选择「完全访问」，以便读取和添加日程。之后可在「系统设置 → 隐私与安全性 → 日历」中修改权限。
3. 右键点击菜单栏图标，打开「设置 → 通用」。在这里可以选择要显示的日历、切换简体中文和英语，也可以开启「登录时自动启动」。若系统要求批准，点击「打开登录项…」即可前往系统设置。

## 菜单栏提醒

即使日历已收起，你也能在菜单栏看到类似 **Coffee with Maya · 10分钟后** 的提醒。默认提前一小时显示。日程开始后，Events 会自动查找下一项。提醒时间范围内没有日程时，菜单栏只显示日程图标。

打开[设置 → 菜单栏](docs/images/menu-bar-zh.png)，可以边调整边预览。

| 选项 | 可选设置 |
| --- | --- |
| 提前显示 | 15、30 分钟，或 1、2、4、8、24、36 小时 |
| 时间 | 倒计时或本地开始时间 |
| 日程标题 | 短、中、长或隐藏。选择隐藏后，鼠标悬停时也不会显示标题 |
| 显示下一项日程 | 关闭后只显示日程图标 |

提醒只显示已选日历中即将开始的定时日程。全天日程仍显示在月历中。每次从菜单栏打开 Events，日历都会回到今天。

## 日历权限与同步

Events 通过 [EventKit](Sources/Events/CalendarStore.swift) 与 Apple 日历共用系统日历数据。你可以查看订阅日历，并将新日程保存到有写入权限的日历。向已隐藏的日历添加日程后，该日历会重新显示。跨设备同步由对应的日历账户负责。

语言、日历显示偏好和菜单栏设置都保存在本机。开启菜单栏提醒后，即使月历已收起，Events 也会在日历内容变化时更新提醒。文中的截图使用虚构的示例日程。

## 快捷键

打开日历后，可使用以下快捷键。

| 按键 | 操作 | 按键 | 操作 |
| --- | --- | --- | --- |
| <kbd>⌘N</kbd> | 新建日程 | <kbd>⌘T</kbd> | 回到今天 |
| <kbd>⌘↩</kbd> | 添加日程 | <kbd>⌘←</kbd> / <kbd>⌘→</kbd> | 上个月 / 下个月 |
| <kbd>⇧⌘D</kbd> | 继续编辑草稿 | <kbd>⌘R</kbd> | 刷新日历 |
| <kbd>⌘,</kbd> | 打开设置 | <kbd>⌘Q</kbd> | 退出 Events |

## 开发与测试

用 Xcode 打开 [Package.swift](Package.swift)。[StatusController](Sources/Events/StatusController.swift) 管理 AppKit 菜单栏图标和弹出面板。[AgendaModel](Sources/Events/AgendaModel.swift) 负责日程加载、筛选、草稿和下一项日程的选择。[MonthView](Sources/Events/MonthView.swift) 和 [EventEditor](Sources/Events/EventEditor.swift) 分别实现 SwiftUI 月历和日程编辑界面。

```sh
bash build.sh test
bash Tools/check-popover.sh
```

第二条命令需要在 macOS 图形桌面中运行。测试会临时创建一个菜单栏图标，使用示例日历和模拟登录服务，并将预览图写入 `dist/Previews/`。测试不会读写个人日历，也不会更改系统登录项。
