# DeskPilot

**macOS 的菜单栏效率工具。** 将鼠标增强、访达右键菜单、全局快捷键、显示器控制、窗口置顶、系统监控和小米蓝牙遥控器整合到一个原生应用中。

[![macOS 构建与测试](https://github.com/xqcache/DeskPilot/actions/workflows/macos.yml/badge.svg)](https://github.com/xqcache/DeskPilot/actions/workflows/macos.yml) · [MIT 许可证](LICENSE) · [查看完整界面图册](Media/Native-0.6.5/README.md)

**[下载最新版本](https://github.com/xqcache/DeskPilot/releases/latest)** · macOS 14+ · Apple 芯片 / Intel

<p align="center">
  <a href="Media/Native-0.6.5/Quick-overview-dark.webp"><img src="Media/Native-0.6.5/Quick-overview-dark.webp" width="753" alt="DeskPilot 菜单栏快捷面板和处理器详情"></a>
</p>

## 主要功能

| 功能 | 说明 |
| --- | --- |
| 鼠标增强 | 按鼠标及应用配置按键映射、八方向手势、平滑滚动、滚轮缩放、蓝牙电量 |
| 访达增强 | 右键新建 TXT / Markdown / DOCX，在终端或 VS Code 打开目录，自定义菜单，批量设置默认应用 |
| 全局快捷键 | 启动应用、模拟按键、执行 Shell 命令与 AppleScript |
| 菜单栏监控 | CPU、GPU、内存、磁盘、温度、上下行网速及进程排行、系统功率和蓝牙电量 |
| 用电统计 | 本地记录用电趋势，支持统一电价和峰谷电价，估算用电费用 |
| 窗口置顶 | 实时窗口镜像、横竖屏切换、大小和位置调整、默认不透明、可调透明度及鼠标穿透 |
| 显示器控制 | 软件调光，兼容支持 DDC/CI 的显示器硬件亮度与音量控制 |
| 小米蓝牙遥控器 | RC001 / RC003 按键映射、自动重连、虚拟麦克风与按住说话 |

默认使用 [Magic Lamp 神奇效果](FEATURES.md)。主卡片从菜单栏图标向下展开，详情卡片从对应仪表向左展开。关闭时两张卡片同时沿原路径收回。

## 界面预览

| 鼠标手势 | 访达增强 |
| --- | --- |
| [![鼠标手势](Media/Native-0.6.5/thumbs/鼠标手势-dark.webp)](Media/Native-0.6.5/鼠标手势-dark.webp) | [![访达增强](Media/Native-0.6.5/thumbs/访达增强.webp)](Media/Native-0.6.5/访达增强.webp) |

| 用电统计 | 遥控器与语音输入 |
| --- | --- |
| [![用电统计](Media/Native-0.6.5/thumbs/用电统计.webp)](Media/Native-0.6.5/用电统计.webp) | [![遥控器语音输入](Media/Native-0.6.5/thumbs/Remote-2-dark.webp)](Media/Native-0.6.5/Remote-2-dark.webp) |

[浏览完整原生界面图册（浅色 / 深色）](Media/Native-0.6.5/README.md)。截图使用演示数据。

## 安装与使用

1. 在 [GitHub Releases](https://github.com/xqcache/DeskPilot/releases/latest) 下载通用 DMG，将 DeskPilot 拖入「应用程序」。
2. 启动后，在权限管理页面按需授予辅助功能、输入监控、蓝牙或屏幕录制权限；启用访达功能时需要开启访达扩展。
3. 点击菜单栏的 **D** 打开快捷面板，选择并启用所需功能。默认快捷键为 ⌃⌥⌘T（终端）和 ⌃⌘E（访达）。
4. 鼠标手势使用中键或侧键触发，移动后松开执行，Esc 取消；默认紧急暂停快捷键为 ⌃⌥⌘Esc。

GitHub Actions 构建的软件使用临时签名，未经 Apple 公证，macOS 可能阻止打开。建议核验 Release 附带的 SHA-256 校验文件。

点击菜单栏网速可查看下载和上传进程排行，仅在详情打开时采样。代理和 VPN 转发流量单列，排行可能与网卡总速率不同。

置顶窗口的红色和黄色按钮分别请求原应用关闭和最小化窗口。只想取消置顶时，点击大头针即可。

### 遥控器语音输入

在系统蓝牙设置中配对遥控器，再到 DeskPilot 的遥控器设备管理中连接。选择虚拟麦克风，让微信输入法等兼容应用使用同一设备及按住说话快捷键（默认 fn）。DeskPilot 在本机解码并传递音频，不保存录音；语音转文字由所选输入法负责。

如没有可用的虚拟麦克风，可选装 DMG 内 `Optional/DeskPilotMic.pkg`，安装需管理员授权并重启，卸载使用同目录的 `Uninstall-DeskPilotMic.pkg`。驱动安装包未公证。其他遥控器型号及固件的兼容性需要实际验证。

## 从源码构建

需要 macOS 14+、Swift 5.10+、macOS SDK、CMake 3.24+ 和 Ninja。

首次构建 Release 需要 Xcode 的 Metal 工具链，可用 `xcodebuild -downloadComponent MetalToolchain` 安装。构建脚本会在 `build/metal/` 缓存菜单栏神奇效果的着色器。工具链不可用时，只有源码、部署目标和缓存校验都匹配才会复用。没有可用的着色器时，Release 会停止打包，Debug 可用简化动画。

```sh
git clone https://github.com/xqcache/DeskPilot.git
cd DeskPilot
brew install cmake ninja

# 首次本机构建配置签名，已有签名配置请跳过
./configure-signing.sh

cmake --preset release
cmake --build --preset release
cmake --build --preset release --target check
cmake --build --preset release --target dmg
```

打包结果位于 `build/release/`。亦可使用 `debug` 预设或 `./build.sh` 单独构建应用。本机签名身份仅用于开发，请勿提交或共享私钥、P12 备份等信息。

## 隐私与许可

用电、鼠标及遥控器统计默认关闭，启用后仅在本机保存。窗口置顶使用实时镜像，不录制视频。请仅执行可信脚本、恢复可信备份。

DeskPilot 自有代码采用 [MIT 许可证](LICENSE)。第三方改编代码及参考项目的许可与说明见 [项目致谢](Resources/Notices/Sources.txt)、[MonitorControl 许可](Resources/Notices/MonitorControl.txt) 和 [ScrollToZoom 许可](Resources/Notices/ScrollToZoom.txt)。第三方图标及商标归各自权利人所有。
