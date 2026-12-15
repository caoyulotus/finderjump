# Changelog

All notable changes to FinderJump are documented here.
Format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/);
versions follow [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [0.2.2] — 2026-12-15

- 修复新版 macOS「设备控制和数据访问」列表中 FinderJump 图标被缩小并套上浅色底板的问题。
- Apple 芯片和 Intel 安装包都包含编译后的 Icon Composer 资源，并为较旧系统保留 `.icns` 图标。菜单栏仍使用原版箭头。

## [0.2.0] — 2026-12-15

中文分支首个公开发布候选，汇总此前在本机测试的 0.1.x 改动。

### 新增

- 简体中文菜单、快捷键设置、首次启动指南和权限提示。
- 文件对话框旁的 Finder 路径浮窗，支持鼠标点击跳转，并保持原对话框焦点。
- 浮窗按路径长度伸缩并右对齐，跳转按钮优先采用前台应用的强调色。
- 菜单栏新增「显示跳转浮窗」开关，立即生效并保存偏好。
- 新增「门径」应用图标，保留上游的菜单栏箭头。为 Apple 芯片和 Intel 分别打包 DMG，附 SHA-256 清单。

### 优化

- 缩短跳转流程中的轮询间隔，减少固定等待。
- 直接设置路径失败时，剪贴板备用方式复用当前「前往文件夹」窗口。

## [0.1.0] — 2026-07-26

First release.

### Added

- Global hotkey (default **⌃G**) that points a frontmost Open or Save dialog at
  the folder shown in the frontmost Finder window.
- Panel detection via the focused window's `AXIdentifier` (`open-panel` /
  `save-panel`), which works whether the panel is a sheet or a standalone
  window, and in Electron apps.
- Two navigation strategies: setting the "Go to Folder" text field's `AXValue`
  directly (default, leaves the clipboard alone), with a pasteboard round trip
  as a fallback.
- Folder resolution falls back from Finder's front window to the enclosing
  folder of the selection, then to `~/Desktop`.
- Silent no-op with keystroke re-posting when no file dialog is present, so the
  shortcut keeps its normal behaviour everywhere else.
- Menu bar item with live permission status, hotkey display and a recorder for
  changing it, Launch at Login, and links to both privacy settings panes.
- First-launch setup guide explaining the Accessibility and Automation grants.
- **Follow Finder Automatically** (opt-in): re-navigates an open dialog when
  Finder moved to a different folder while you were away from it.
- **Hide Menu Bar Icon** (opt-in), with a prompt to restore or quit when the app
  is launched again.
