# DeskPilot

[English](README.md) · **简体中文**

**DeskPilot 是一款原生 macOS 菜单栏工具。** 点击菜单栏的 **D**，就能点选窗口置顶、拖动滑块调亮度，或查看哪些进程正在使用 CPU、GPU 和网络。常用模块可以拖到首屏。

[![macOS 构建与测试](https://github.com/xqcache/DeskPilot/actions/workflows/macos.yml/badge.svg)](https://github.com/xqcache/DeskPilot/actions/workflows/macos.yml) · [MIT 许可证](LICENSE) · [查看完整界面图册](Media/Native-0.7.0/zh-Hans/README.md)

**[下载最新版本](https://github.com/xqcache/DeskPilot/releases/latest)** · macOS 14+ · Apple 芯片 / Intel

<p align="center">
  <a href="Media/Native-0.7.0/zh-Hans/Quick-overview-dark.webp"><img src="Media/Native-0.7.0/zh-Hans/Quick-overview-dark.webp" width="753" alt="DeskPilot 菜单栏快捷面板和处理器详情"></a>
</p>

## 主要功能

| 功能 | 说明 |
| --- | --- |
| 鼠标增强 | 按鼠标及应用配置按键映射、八方向手势、平滑滚动、滚轮缩放、蓝牙电量 |
| 访达增强 | 右键复制文件或文件夹路径，新建 TXT / Markdown / DOCX，在终端或 VS Code 打开目录，自定义菜单，批量设置默认应用 |
| 全局快捷键 | 启动应用、模拟按键、执行 Shell 命令与 AppleScript |
| 快捷面板 | 顶部常驻四个仪表和八个快捷开关，下方模块可拖动排序。蓝牙电量可独立显示在面板或菜单栏 |
| 菜单栏监控 | 最近 60 秒趋势、CPU / GPU / 内存和网速进程排行、系统功率、内外置硬盘温度与健康状态 |
| 用电统计 | 本地记录用电趋势，支持统一电价和峰谷电价，估算用电费用 |
| 窗口置顶 | 实时窗口镜像、横竖屏切换、大小和位置调整、默认不透明、可调透明度及鼠标穿透 |
| 显示器控制 | 软件调光，兼容支持 DDC/CI 的显示器硬件亮度与音量控制 |
| 小米蓝牙遥控器 | RC001 / RC003 按键映射、自动重连、虚拟麦克风与按住说话 |

默认使用 [Magic Lamp 神奇效果](FEATURES.md)。主卡片从菜单栏图标向下展开，详情卡片从对应仪表向左展开。关闭时两张卡片同时沿原路径收回。

## 界面预览

| 拖动模块，调整首屏 | GPU 高占用进程 | 内置和外置硬盘 |
| --- | --- | --- |
| [![模块排序](Media/Native-0.7.0/zh-Hans/thumbs/Quick-order-dark.webp)](Media/Native-0.7.0/zh-Hans/Quick-order-dark.webp) | [![GPU 核心、温度与进程排行](Media/Native-0.7.0/zh-Hans/thumbs/Quick-gpu.webp)](Media/Native-0.7.0/zh-Hans/Quick-gpu.webp) | [![硬盘温度和健康状态](Media/Native-0.7.0/zh-Hans/thumbs/Quick-disk-dark.webp)](Media/Native-0.7.0/zh-Hans/Quick-disk-dark.webp) |

| 鼠标手势 | 访达增强 |
| --- | --- |
| [![鼠标手势](Media/Native-0.7.0/zh-Hans/thumbs/鼠标手势-dark.webp)](Media/Native-0.7.0/zh-Hans/鼠标手势-dark.webp) | [![访达增强](Media/Native-0.7.0/zh-Hans/thumbs/访达增强.webp)](Media/Native-0.7.0/zh-Hans/访达增强.webp) |

| 用电统计 | 遥控器与语音输入 |
| --- | --- |
| [![用电统计](Media/Native-0.7.0/zh-Hans/thumbs/用电统计.webp)](Media/Native-0.7.0/zh-Hans/用电统计.webp) | [![遥控器语音输入](Media/Native-0.7.0/zh-Hans/thumbs/Remote-2-dark.webp)](Media/Native-0.7.0/zh-Hans/Remote-2-dark.webp) |

[浏览完整原生界面图册（浅色 / 深色）](Media/Native-0.7.0/zh-Hans/README.md)。截图使用演示数据。

## 切换语言

打开 **通用 → 语言**，选择「跟随系统语言」「简体中文」或 English。默认使用 macOS 首选语言列表中排在最前面的中文或英文。中文统一显示为简体中文，两者都没有时使用英文。

切换后，设置、菜单栏和快捷面板会使用所选语言。重新打开访达右键菜单即可查看新的内置动作名称。自定义名称、脚本和文件路径保持原样。macOS 提供的应用名称、文件类型及系统对话框仍可能使用系统语言。

[![语言和外观](Media/Native-0.7.0/zh-Hans/thumbs/通用.webp)](Media/Native-0.7.0/zh-Hans/通用.webp)

## 安装与使用

1. 在 [GitHub Releases](https://github.com/xqcache/DeskPilot/releases/latest) 下载通用 DMG，将 DeskPilot 拖入「应用程序」。
2. 启动后，在权限管理页面按需授予辅助功能、输入监控、蓝牙或屏幕录制权限；启用访达功能时需要开启访达扩展。
3. 点击菜单栏的 **D** 打开快捷面板，选择并启用所需功能。默认快捷键为 ⌃⌥⌘T（终端）和 ⌃⌘E（访达）。
4. 在「鼠标增强」的应用菜单中打开「运行中的应用程序」，选择 DeskPilot，即可单独设置它的平滑滚动、反向滚动和按键映射。未修改的选项沿用上级配置。
5. 鼠标手势使用中键或侧键触发，移动后松开执行，Esc 取消；默认紧急暂停快捷键为 ⌃⌥⌘Esc。

GitHub Actions 构建的软件使用临时签名，未经 Apple 公证，macOS 可能阻止打开。建议核验 Release 附带的 SHA-256 校验文件。

### 在访达中创建文件

访达右键菜单也覆盖已挂载的外置卷；接入、推出或重命名可见磁盘时自动刷新监听范围。实际文件操作仍遵循 macOS 的访问权限。独立的访达扩展宿主使用中性磁盘图标，不改变 DeskPilot 主程序图标；旧版本升级后可能需要在系统设置中重新启用一次访达扩展。

在「访达增强 → 右键菜单 → 创建文件」下点「添加文件类型」，可从 TXT、Markdown、DOCX、JSON、HTML、Swift、Python 和 Shell 中选择。「创建文件」分组默认使用单色文件夹加号，随访达的外观和选中状态变色。子菜单按格式显示适配浅色和深色外观的彩色图标。自选的系统图标和图片会保留，点「按文件类型」可恢复内置图标。

批量新建时，访达会显示已创建的文件。若部分目录失败，修复权限或重新挂载硬盘后，点「仅重试失败目录」，已成功的目录不会重复创建文件。

### 在访达中复制路径

在空白处右键选择「复制路径」可复制当前目录，右键点按文件或文件夹则复制所选项目的完整路径。默认的彩色剪贴板图标会随浅色和深色外观切换。若已自定义图标，可在编辑菜单项时点「内置图标」恢复。多选时每行一条。只有完整路径中含空格时才加英文双引号，例如 <code>"/Users/demo/My Files/说明.md"</code>。默认在空白处、文件、文件夹和多选菜单中显示（已保存的个人设置不覆盖），可在「访达增强」中调整显示位置、改名或关闭。删除后可通过「添加菜单项 → 动作类型 → 复制路径」重新添加。

### 自定义快捷面板

从菜单栏或用快捷键打开面板时，「跟随前台」显示打开前的应用。DeskPilot 设置窗口在最前面，或直接点设置页右上角的「快捷面板」时，显示 DeskPilot。点击应用名，可在「运行中的应用程序」里手动选择 DeskPilot 或其他应用。点「跟随前台」恢复自动选择。

在「通用 → 外观」选择「浅色」或「深色」，设置窗口、快捷面板和指标详情会同步切换。选择「跟随系统」时，三者随 macOS 外观变化。浅色快捷面板和详情卡片采用微透的白色磨砂背景，轻微模糊背后的窗口。面板上的「深色模式」仅临时切换本次面板外观，下次打开仍使用「通用」中的设置。

在「快捷面板 → 模块排序」拖动模块或点击上下箭头，点「完成」保存。默认将「窗口置顶」放在快捷开关下方，可直接点「点选窗口」。拖动「更多控制」分界线可调整常驻范围，分界线下方的模块默认收起。顶部监控和快捷开关保持原位。

置顶窗口的红色和黄色按钮分别请求原应用关闭和最小化窗口。只想取消置顶时，点击大头针即可。

在「快捷面板 → 蓝牙设备 → 选择设备」勾选要查看电量的设备。新设备默认只在快捷面板显示。在「菜单栏增强 → 蓝牙设备电量」可分别勾选「菜单栏」和「快捷面板」，原有设备保留之前的显示位置。

### 暂停与备份

- 「概览 → 暂停全部」临时暂停输入处理、访达操作和监控采样。「恢复全部」按当前设置启用各模块。在暂停状态退出，下次启动仍会保留各模块原有开关。
- 「通用 → 配置备份」包含快捷键、访达规则、模块设置、界面语言、快捷面板排序和自定义扩展名。使用统计留在本机。脚本或工作目录离线时，恢复前会列出受影响的规则。恢复后这些规则保持停用，核对路径后可重新启用。
- 如果配置读取失败，DeskPilot 会保护相应的原始数据。请在「通用」中恢复可信备份。损坏配置的原始副本保存在 `~/Library/Application Support/DeskPilot/Recovery/`。

### 查看资源占用

点击快捷面板的 CPU 或 GPU 仪表，可查看实时温度、近 60 秒平均温度、近 60 秒最高温度，以及 CPU 逻辑核心数或 GPU 核心数。在「变化趋势」中切换「使用率」和「温度」，下方的进程排行保持显示。多块显卡时，核心数取自当前使用率最高的显卡。驱动未提供核心数时显示「—」。温度传感器暂时无法读取时会自动重试。

实时温度取当前各传感器的平均值，也是主仪表和温度曲线显示的读数。60 秒平均值按已有的有效采样计算，最高值取这段时间内最热的单个传感器读数。无需开启菜单栏温度显示，打开面板时会临时补采缺少的温度，关闭后停止补采。

在「快捷面板 → 磁盘 → 选择硬盘」勾选内置或外置硬盘，可查看温度、容量和 SMART 健康状态。磁盘仪表显示所选硬盘中的最高温度。在「菜单栏增强 → 硬盘温度」可为每块盘单独开启菜单栏显示。默认不选中硬盘，选中后每 30 秒刷新，系统睡眠期间暂停。

读取硬盘温度和 SMART 健康状态需要本机已安装 smartmontools（可用 `brew install smartmontools` 安装）。部分 USB 硬盘盒无法透传 SMART 数据，无温度读数时显示「—」。

点击 GPU 仪表可在趋势图下方查看高占用进程，默认显示前 5 项，最多展开 10 项。仅在 GPU 详情打开时采样，按显卡驱动上报的进程累计运行时间增量估算占用。部分驱动或进程不提供数据，并行任务的时间可能重叠，因此排行百分比之和可能与整机使用率不同。切回详情时可复用最近 5 秒内的结果，关闭面板后清空。

点击菜单栏网速可查看下载和上传进程排行，仅在详情打开时采样。首次采样约需一秒，同一次打开快捷面板期间切回网速详情时可先显示最近 5 秒内的结果，面板关闭后清空。代理和 VPN 转发流量单列，排行可能与网卡总速率不同。若本机代理的连接明细超时，或进程有流量却缺少可用的连接明细，面板会改用外网进程汇总并标注统计范围，此时本机代理流量显示在代理进程下。

### 遥控器语音输入

在系统蓝牙设置中配对遥控器，再到 DeskPilot 的遥控器设备管理中连接。选择虚拟麦克风，让微信输入法等兼容应用使用同一设备及按住说话快捷键（默认 fn）。DeskPilot 在本机解码并传递音频，不保存录音；语音转文字由所选输入法负责。

如没有可用的虚拟麦克风，可选装 DMG 内 `Optional/DeskPilotMic.pkg`，安装需管理员授权并重启，卸载使用同目录的 `Uninstall-DeskPilotMic.pkg`。驱动安装包未公证。其他遥控器型号及固件的兼容性需要实际验证。

在[「遥控器 → 使用统计」](Media/Native-0.7.0/zh-Hans/Remote-4.webp)开启「记录遥控器使用统计」后，才会记录按键次数和语音时长。该开关默认关闭，关闭后保留已有历史。等待双击、长按或连发时切换应用或窗口，原窗口的延迟快捷键会取消。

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

在已登录图形桌面且支持 Metal 的 Mac 上，运行 `DESKPILOT_WINDOW_TEST=1 cmake --build --preset release --target check` 可执行 5 项窗口测试，包含主卡片和详情卡片神奇效果的中段轮廓检查。Release 构建会单列窗口测试结果。GitHub 托管的 Intel 虚拟机无法加载 Metal 着色器，自动模式会注明原因并跳过这组测试。严格模式仍要求 5 项全部通过。发布前会从 [ReleaseNotes](ReleaseNotes/) 读取对应版本的说明，并核对应用与驱动版本。

## 隐私与许可

用电、鼠标及遥控器统计默认关闭，启用后仅在本机保存。窗口置顶使用实时镜像，不录制视频。请仅执行可信脚本、恢复可信备份。

DeskPilot 自有代码采用 [MIT 许可证](LICENSE)。第三方改编代码及参考项目的许可与说明见 [项目致谢](Resources/Notices/Sources.txt)、[MonitorControl 许可](Resources/Notices/MonitorControl.txt) 和 [ScrollToZoom 许可](Resources/Notices/ScrollToZoom.txt)。第三方图标及商标归各自权利人所有。
