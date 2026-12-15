# FinderJump 中文版

<img src="Resources/FinderJump.svg" width="96" height="96" alt="FinderJump 应用图标">

FinderJump 是一个 macOS 菜单栏工具。打开或保存文件时，按 `Ctrl+G` 或点浮窗里的「跳转」，即可前往 Finder 最前窗口正在浏览的文件夹。

## 下载与安装

需要 macOS 14 或更新版本。可以在「关于本机」查看是 Apple 芯片还是 Intel 处理器。

| Mac 类型 | 安装包 |
| --- | --- |
| Apple M 系列芯片 | [下载 Apple 芯片版](https://github.com/caoyulotus/finderjump/releases/download/v0.2.2/FinderJump-0.2.2-Apple-Silicon.dmg) |
| Intel 处理器 | [下载 Intel 版](https://github.com/caoyulotus/finderjump/releases/download/v0.2.2/FinderJump-0.2.2-Intel.dmg) |

安装包与 SHA-256 校验清单见 [v0.2.2 发布页](https://github.com/caoyulotus/finderjump/releases/tag/v0.2.2)。打开对应的 DMG，把 **FinderJump.app** 拖到「应用程序」，然后启动。首次启动时按应用内的设置指南启用以下权限：

- **辅助功能**用于识别和操作系统文件对话框。不同 macOS 版本的设置项可能显示为「辅助功能」或「设备控制和数据访问」。
- **自动化 → Finder** 用于读取 Finder 当前窗口的目录。macOS 会在首次请求时弹出授权提示。

当前安装包使用临时签名，未经过 Apple 公证。若 macOS 阻止首次启动，核对下载来源和 SHA-256 后，可在「系统设置 → 隐私与安全」查看该应用的「仍要打开」选项。更换临时签名构建后，macOS 可能要求重新授予辅助功能权限。也可以从源码本地构建。

## 使用方法

- **快捷键跳转**。将 Finder 停在目标文件夹，在系统「打开／保存」对话框中按 `Ctrl+G`。可在菜单栏更改快捷键。
- **鼠标跳转**。浮窗显示 Finder 当前路径。点击「跳转」即可切换目录。浮窗在对话框边缘靠右显示，宽度随内容变化，路径过长时可悬停查看完整路径。
- **自动跟随**。在菜单栏打开「自动跟随 Finder」，保留文件对话框，切到 Finder 更换目录，再切回原应用。
- **控制浮窗**。在菜单栏取消勾选「显示跳转浮窗」可立即隐藏，选择会在下次启动时保留。快捷键和自动跟随各自独立。

项目支持标准 macOS 打开和保存对话框，应用自绘的文件选择界面可能无法识别。跳转通过系统「前往文件夹」完成，系统窗口可能短暂闪现。

## 与上游对比

| 功能 | 上游 FinderJump | 中文分支 |
| --- | --- | --- |
| `Ctrl+G`、自定义快捷键、自动跟随 | 支持 | 保留 |
| 语言 | 英文 | 简体中文菜单、设置指南和授权说明 |
| 按钮跳转 | 使用快捷键 | 可点浮窗按钮，浮窗不抢走对话框焦点 |
| 浮窗布局和开关 | 无 | 内容自适应、右对齐、菜单栏开关 |
| 按钮强调色 | 无 | 使用前台应用提供的强调色资源，必要时使用系统强调色 |
| 跳转流程 | 直接输入或剪贴板备用 | 减少固定等待，备用方式复用同一「前往文件夹」窗口 |
| 图标和构建 | 菜单栏符号，通用构建 | 采用 Icon Composer 修复新版 macOS 系统设置中的图标浅色底板，按芯片提供两个 DMG |

## 从源码构建

需要 macOS 14 或以上、Xcode 命令行工具和 Swift 5.9 或以上。

```sh
make run
make VERSION=0.2.2 dmg-split
```

`make run` 本地构建并启动应用。`make dmg-split` 在 `dist/` 生成 Apple 芯片版、Intel 版及校验清单。旧版和新版共用 FinderJump 的应用 ID，更新时请先退出正在运行的版本，再覆盖「应用程序」里的旧副本。

正式发布包通过 GitHub Actions 使用完整 Xcode 将 `Resources/FinderJump.icon` 编译为 `Assets.car`，并为旧系统保留 `.icns`。只有命令行工具时，本地构建会使用 `.icns`，无法生成系统设置图标修复所需的资源。

## 来源与许可

基于 Thayakorn Rakwetpakorn 的 [FinderJump](https://github.com/syncrodazt/finderjump) 修改，沿用 [MIT 许可证](LICENSE) 并保留原作者版权声明。[更新日志](CHANGELOG.md)
