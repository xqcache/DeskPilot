# DeskPilot 0.6.5

DeskPilot 是一款原生 macOS 菜单栏工具，把全局快捷键、访达增强、鼠标增强、显示器控制、窗口置顶、小米遥控器和菜单栏监控放在同一个设置窗口里。功能模块和监控指标可以单独启用。

[![macOS 构建与测试](https://github.com/xqcache/DeskPilot/actions/workflows/macos.yml/badge.svg)](https://github.com/xqcache/DeskPilot/actions/workflows/macos.yml) · [MIT 许可证](LICENSE) · [界面设计稿](Media/Promo/DeskPilot-Review.pdf) · [原生界面截图](Media/Native-0.5.0)

[鼠标增强](#鼠标增强) · [菜单栏增强](#菜单栏增强) · [用电统计](#用电统计) · [功能图解](#功能图解) · [遥控器与语音输入](#遥控器与语音输入) · [默认应用示例](#默认应用示例) · [本机构建](#本机构建) · [使用说明](#启动和切换) · [完整图库](#完整图库)

[下载 v0.6.5 通用版 DMG 和校验文件](https://github.com/xqcache/DeskPilot/releases/tag/v0.6.5) · macOS 14 及以上，支持 Apple 芯片和 Intel。GitHub Actions 构建使用临时签名，未经 Apple 公证，系统可能阻止打开。

## 按使用场景查找功能

DeskPilot is an open-source macOS menu bar utility built with SwiftUI and AppKit. It supports per-app mouse profiles, Finder context menus, always-on-top windows, system monitoring, and push-to-talk dictation with a Xiaomi Bluetooth remote and WeType.

| 在 Mac 上想做什么？ | DeskPilot 功能与入口 | English keywords |
| --- | --- | --- |
| 用小米电视遥控器按住说话，松开后输入文字 | [遥控器与语音输入](#遥控器与语音输入) · 小米蓝牙遥控器 2 / 2 Pro（RC001、RC003）、虚拟麦克风、微信输入法转写、按键映射 | Xiaomi Bluetooth remote, WeType, push-to-talk, speech-to-text |
| 让罗技 MX Master 3S 侧键在 VS Code 中前进、后退 | [鼠标增强](#鼠标增强) · 按型号和应用改键、平滑滚动、滚轮缩放、鼠标手势 | Logitech HID++, mouse button remapping, smooth scrolling, scroll to zoom |
| 右键访达空白处新建文件，或在终端、VS Code 打开当前目录 | [访达菜单](#访达菜单) · 右键分组、新建 TXT / Markdown / DOCX、自动重命名 | Finder extension, context menu, new file, open in Terminal |
| 按文件后缀批量更换默认打开应用 | [默认打开方式](#默认打开方式) · 搜索后缀、按文件类型分组设置 | default apps, file associations |
| 把参考窗口固定在其他窗口上方 | [窗口置顶](#窗口与启动) · 点选窗口、实时镜像、调整大小、鼠标穿透 | always on top, pin window, click-through |
| 用全局快捷键启动应用或运行脚本 | [自定义动作](#自定义动作) · 录制组合键、执行 Shell 命令和 AppleScript | global hotkeys, app launcher, automation |
| 用键盘调节外接显示器的亮度和音量 | [显示器控制](#缩放与显示器) · 支持 DDC/CI 的硬件调节和软件调光 | external monitor control, DDC/CI, brightness |
| 在菜单栏看实时网速、CPU、GPU、内存、温度和外设电量 | [菜单栏增强](#菜单栏增强) · 上下行网速、系统盘剩余空间、[蓝牙设备电量](#蓝牙设备电量) | menu bar system monitor, network speed, Bluetooth battery |
| 估算 Mac 每天耗电量和电费 | [用电统计](#用电统计) · 系统功率、统一电价、峰谷电价、用电趋势 | power consumption, energy monitor, electricity cost |

## 鼠标增强

[查看鼠标增强宣传册](Media/Promo/DeskPilot-Mouse.pdf) · 18 个场景，含浅色和深色设计。下载后可用「预览」点击目录、页签和缩放开关。图中的硬件参数、统计读数为演示数据，下方图库保留了旧版独立页面。

在「功能 → 鼠标增强」中开启总开关，并允许辅助功能。设备识别需要输入监控。旧版应用例外和缩放规则会自动迁移。「滚动来缩放」可单独关闭，原有配置会保留。也可以在快捷面板进入鼠标增强，单独切换全局缩放。

- **设备与应用** 选择所有鼠标或具体型号，再选择应用。每个字段按「型号与应用 → 此应用的通用配置 → 型号默认 → 全局默认」查找。无法识别型号时使用通用规则。相同型号使用同一套配置。设备列表按 HID 接口的主用途识别鼠标，忽略键盘和媒体控制接口。通用 USB 接收器可能只提供接收器名称，请用「学习与检测」核对实际按键。
- **蓝牙鼠标电量** 「鼠标增强 → 设备管理」在已连接的蓝牙鼠标旁显示剩余电量。无需添加菜单栏监控。允许蓝牙访问后，页面每分钟刷新一次，也可点击「重新检测」。暂未读到电量时显示「—」。
- **滚动与缩放** 滚轮跟随指针所在窗口。缩放可使用捏合或键盘模拟。在「应用配置」点选某个应用的缩放行即可单独关闭。
- **按键映射** 可使用鼠标图或列表配置单击、双击、长按、修饰键和连发。侧键 3、4 的智能导航在 VS Code 中使用 [Mac 默认后退与前进键](https://code.visualstudio.com/shortcuts/keyboard-shortcuts-macos.pdf) ⌃− 和 ⌃⇧−，自行改键后可改为录制组合键。发送键盘动作前会激活并核对按下时指针所在的窗口，无法确认时跳过。
- **检测与手势** 在「学习与检测」查看实际收到的按键。按 Esc 结束。可选中键或侧键作为手势触发键，移动后松开执行，按 Esc 取消。主键默认受保护，默认紧急暂停为 ⌃⌥⌘Esc。
- **罗技设备** 根据 [HID++ 功能](https://github.com/Logitech/cpg-docs/blob/master/hidpp20/README.rst) 读取设备支持的选项。蓝牙、接收器和第三方驱动对专用按键的支持可能不同。只在硬件页主动允许后临时接管可用的特殊键。切换设备前请核对硬件参数，DPI 等参数会写入鼠标。
- **使用统计** 默认关闭，开启后在本机 SQLite 中按日累计按键、滚动、缩放及手势，按应用标识汇总按键次数。清空鼠标统计不影响用电和遥控器统计。

## 菜单栏增强

在「功能 → 菜单栏增强」中选择指标。十项内置指标默认关闭，另可按设备添加蓝牙电量。两者都独立于「暂停全部」。按住 ⌘ 拖动指标可排序，拖出菜单栏即可关闭。点击菜单栏的 D 形图标打开快捷面板。

快捷面板顶部的仪表显示 CPU、GPU、内存占用和系统盘剩余比例。四个仪表与菜单栏显示开关独立，未固定到菜单栏的指标只在面板打开时临时采样，关闭面板即清除对应的临时历史。点击指标可查看最近 60 秒的趋势、均值和峰值，窄屏可用返回按钮切换。CPU 和内存详情会按需显示高占用进程，进程名和读数仅供当前面板显示，不写入历史记录。进程 CPU 按单核 100% 计，内存显示常驻集大小。下方的模块按钮可直接开关，右击可进入相应设置。「防止休眠」仅在当前会话阻止系统自动休眠，关闭开关或退出应用即释放，不影响手动休眠。

预览区可切换「彩色仪表」「单色图标」「文字」。菜单栏图标默认使用彩色仪表，后续新增指标也遵循这一约定。已有配置保留原来的显示方式。全局文字模式以双行标签和读数显示内置指标，切回图标模式后恢复逐项选择。

预览区的**宽度**同时控制全部指标。默认「舒适」，读数从一位变成三位时，旁边的项目仍留在原位。

| 紧凑 | 舒适（默认） | 宽松 |
| --- | --- | --- |
| 随读数自动收放，宽度不超过「舒适」 | 单行指标使用 12 pt，双行网速使用 9 pt。双行网速预留四位数字，百分比按 100% 预留，功率预留至 999.9 W，其他项目按常用读数固定宽度 | 固定宽度，保留较大的两侧间距 |

表中宽度仅指内容区。「舒适」模式下，百分比和功率的图标或文字标签固定在左侧，数字和单位一起在预留区内居中。「紧凑」和「舒适」都会收窄系统留白，通常每侧分别保留 2 pt 和 3 pt。合并显示的上传和下载占一项。每项可以单独选「图标」或「文字」。「重置显示」恢复彩色仪表和舒适宽度，保留开关、单位及刷新间隔。

| 功能概览 | 菜单栏增强 |
| --- | --- |
| [![功能概览](Media/Guide/Thumbs/current/概览.webp)](Media/Native-0.5.0/概览.png) | [![菜单栏增强](Media/Guide/Thumbs/current/菜单栏增强-dark.webp)](Media/Native-0.5.0/菜单栏增强-dark.png) |

- **网速**按活跃物理网卡汇总，自动换算单位。上传和下载可合并为上下两行，也可拆开独立移动。双行模式下上下箭头左对齐，数值紧跟箭头，单位紧跟数值。低于 1 KB/s 的非零流量以 B/s 显示。
- **资源占用**显示整机 CPU、GPU 利用率和估算的内存占用。内存可以切换为已用 GB。系统盘显示当前启动卷的**剩余百分比**，点开可查看可用空间和总容量。
- **温度**可分别开启 CPU 和 GPU 摄氏温度。无法取得可靠数据时显示「—」。读取指标无需管理员权限。

- **系统总功率与实时电费**可分别显示。电费按当前功率和当前时段的单价折算为元/小时。功率不可用或尚未填价时，对应读数显示「—」。

点击内置指标可查看最近 60 秒的曲线、均值和峰值。默认每 2 秒刷新，也可选 1 秒或 5 秒。60 秒曲线只保存在内存中。所有指标和用电统计都关闭时，或系统休眠时，停止采样。截图使用演示数据，点击可放大。

### 蓝牙设备电量

在「菜单栏增强 → 蓝牙设备电量」点「＋ 添加设备」，从已连接且能读取电量的设备中选择。可以反复添加，数量不限，实际显示空间取决于 Mac 菜单栏。设备按标识区分，同型号可以分别添加。每台都能独立切换图标或文字、暂时隐藏或移除。

电量模块独立读取标准蓝牙电量服务和 macOS 提供的蓝牙设备信息，无需启用遥控器功能。约每分钟刷新一次，点击电量也会刷新。设备离线或暂无读数时显示「—」。耳机仅提供左右耳电量时，菜单栏显示较低值，点开可查看分耳和充电盒的可用读数。使用专有协议且未向系统提供电量的设备可能无法添加。

### 用电统计

[![用电统计预览](Media/Guide/Thumbs/current/用电统计-dark.webp)](Media/Native-0.5.0/用电统计-dark.png)

在「系统 → 用电统计」打开「记录用电与电费」后，才能查看今天、本周、本月和今年的用电量、平均与峰值功率、费用及日均费用。默认关闭，关闭后保留已有统计。只打开菜单栏实时指标不会记录用电历史。

用电趋势图支持切换用电量柱状图、电费折线图和平均功率折线图。今天按小时、本周和本月按天、今年按月展示。将鼠标移到图上查看该时段的读数。

「设置电价」默认使用统一电价，单价留空。峰谷电价支持每天一个可跨午夜的谷时区间，其余时间按峰时计价。未填价的时段只记录用电量，修改单价只影响之后的记录。日均费用按有计价记录的天数计算。用电量由 Mac 的有效功率采样估算，休眠和长时间缺失的读数不补算。

用电按小时汇总，遥控器按天汇总，两者分表保存在本机 `~/Library/Application Support/DeskPilot/statistics.sqlite3`。首次启动时自动迁移旧版遥控器统计，核对成功后清理旧记录。

| 上传和下载 | 系统盘剩余空间 |
| --- | --- |
| [![上传和下载](Media/Guide/Thumbs/current/Status-upload-download.webp)](Media/Native-0.5.0/Status-upload-download.png) | [![系统盘剩余空间](Media/Guide/Thumbs/current/Status-disk.webp)](Media/Native-0.5.0/Status-disk.png) |

## 功能图解

按 ⌃⌥⌘T 新开终端窗口，按 ⌃⌘E 新开访达窗口。其他常用操作可以放进快捷键、访达右键菜单或菜单栏的快捷面板。

点击静态预览可查看原始 PNG。下方按编号展示 27 张设计图，GIF 用示例数据模拟操作。旧图中的版本号、菜单和置顶外观可能与当前版本不同。

![在概览中暂停全部模块，再恢复原先的开关状态](Media/Guide/01-overview.gif)

| 01 · 概览 | 02 · 快捷键 |
| --- | --- |
| [![01-概览](Media/Guide/Thumbs/promo/01-概览.webp)](Media/Promo/PNG/01-概览.png) | [![02-快捷键](Media/Guide/Thumbs/promo/02-快捷键.webp)](Media/Promo/PNG/02-快捷键.png) |
| 查看各模块是否开启。想临时停用功能模块时点「暂停全部」，回来后点「恢复全部」。 | 为应用、Shell 命令、AppleScript 或内置动作录制组合键。可以让已运行的应用切到前台，或每次新开窗口。 |

<details>
<summary>▶ 把新建终端窗口的快捷键从 ⌃⌥⌘T 改为 ⌃⌥⌘K（GIF）</summary>

![把新建终端窗口的快捷键从 ⌃⌥⌘T 改为 ⌃⌥⌘K](Media/Guide/02-hotkeys.gif)

</details>

### 访达与鼠标

| 03 · 访达增强 | 04 · 鼠标与滚动 |
| --- | --- |
| [![03-访达增强](Media/Guide/Thumbs/promo/03-访达增强.webp)](Media/Promo/PNG/03-访达增强.png) | [![04-鼠标与滚动](Media/Guide/Thumbs/promo/04-鼠标与滚动.webp)](Media/Promo/PNG/04-鼠标与滚动.png) |
| 在空白处、文件或文件夹上右键，打开终端或 VS Code，也可以在「创建文件」分组中直接新建文档。 | 调节鼠标滚轮的方向、速度、每格距离和过渡时间，在右侧预览区试手感。 |

![右键创建 Markdown，直接输入新名称并保留 .md 后缀](Media/Guide/03-finder.gif)

单个新文件会在访达中自动定位。授予辅助功能权限后可直接改名，按回车确认，按 Esc 保留默认名称。想让 Markdown 文件始终用指定编辑器打开，可以设置[默认打开方式](#默认应用示例)。

<details>
<summary>▶ 调大滚轮每格距离，滚动右侧预览区比较效果（GIF）</summary>

![调大滚轮每格距离，滚动右侧预览区比较效果](Media/Guide/04-scroll.gif)

</details>

### 缩放与显示器

| 05 · 滚动来缩放 | 06 · 显示器 |
| --- | --- |
| [![05-滚动来缩放](Media/Guide/Thumbs/promo/05-滚动来缩放.webp)](Media/Promo/PNG/05-滚动来缩放.png) | [![06-显示器](Media/Guide/Thumbs/promo/06-显示器.webp)](Media/Promo/PNG/06-显示器.png) |
| 把指针移到图片或文档上，按住 Control 滚动即可缩放。触发键、方向和速度都可以调整。 | 分别调节每块屏幕的亮度。支持 DDC/CI 的显示器还可控制硬件亮度和音量，其他屏幕可用软件调光。 |

<details>
<summary>▶ 按住 Control 滚动，放大查看细节再缩回（GIF）</summary>

![按住 Control 滚动，放大查看细节再缩回](Media/Guide/05-zoom.gif)

</details>

<details>
<summary>▶ 拖动外接显示器的亮度和音量滑块（GIF）</summary>

![拖动外接显示器的亮度和音量滑块](Media/Guide/06-displays.gif)

</details>

### 窗口与启动

| 07 · 窗口置顶 | 08 · 通用 |
| --- | --- |
| [![07-窗口置顶](Media/Guide/Thumbs/promo/07-窗口置顶.webp)](Media/Promo/PNG/07-窗口置顶.png) | [![08-通用](Media/Guide/Thumbs/promo/08-通用.webp)](Media/Promo/PNG/08-通用.png) |
| 点「点选窗口」再点击目标窗口，或从列表选择。置顶后拖动四边或四角即可调整大小。 | 设置登录时启动和浅色、深色或跟随系统的外观，也可以导出或恢复 DeskPilot 自身的配置。 |

![点选窗口原尺寸置顶，移到边框后点击图钉取消置顶](Media/Guide/07-pin.gif)

想保留原窗口，请点图钉解除置顶。红色按钮会请求原应用关闭窗口，黄色按钮最小化，绿色按钮最大化或还原。

<details>
<summary>▶ 打开登录时启动并选择浅色外观（GIF）</summary>

![打开登录时启动并选择浅色外观](Media/Guide/08-startup.gif)

</details>

### 权限与版本

| 09 · 权限管理 | 10 · 关于 |
| --- | --- |
| [![09-权限管理](Media/Guide/Thumbs/promo/09-权限管理.webp)](Media/Promo/PNG/09-权限管理.png) | [![10-关于](Media/Guide/Thumbs/promo/10-关于.webp)](Media/Promo/PNG/10-关于.png) |
| 按需开启辅助功能、屏幕录制或访达扩展。找不到应用时，可将浮窗中的图标拖进系统权限列表。 | 查看版本号，点致谢项目名称前往上游仓库，或查看改编来源与第三方许可。 |

<details>
<summary>▶ 从权限浮窗拖入 DeskPilot 并在系统设置中打开开关（GIF）</summary>

![从权限浮窗拖入 DeskPilot 并在系统设置中打开开关](Media/Guide/09-permissions.gif)

</details>

### 按应用调整操作

| 11 · 滚动应用例外 | 12 · 按键映射 |
| --- | --- |
| [![11-滚动应用例外](Media/Guide/Thumbs/promo/11-滚动应用例外.webp)](Media/Promo/PNG/11-滚动应用例外.png) | [![12-按键映射](Media/Guide/Thumbs/promo/12-按键映射.webp)](Media/Promo/PNG/12-按键映射.png) |
| 为播放器等应用保留系统滚动，其他应用继续使用平滑滚动。 | 将鼠标侧键分配给前进、后退或切换平滑滚动。还可按住修饰键加速或切换滚动轴。 |

<details>
<summary>▶ 将侧键 3 从后退改为切换平滑滚动（GIF）</summary>

![将侧键 3 从后退改为切换平滑滚动](Media/Guide/10-buttons.gif)

</details>

| 13 · 缩放应用选项 | 14 · 缩放高级 |
| --- | --- |
| [![13-缩放应用选项](Media/Guide/Thumbs/promo/13-缩放应用选项.webp)](Media/Promo/PNG/13-缩放应用选项.png) | [![14-缩放高级](Media/Guide/Thumbs/promo/14-缩放高级.webp)](Media/Promo/PNG/14-缩放高级.png) |
| 浏览器可模拟捏合手势，编辑器可改用 ⌘ + / −。不需要缩放的应用可以单独停用。 | 选择是否接管触控板等连续滚动设备，以及松手后是否继续惯性缩放。 |

| 15 · 快捷面板 | 16 · 选择活动进程 |
| --- | --- |
| [![15-快捷面板](Media/Guide/Thumbs/promo/15-快捷面板.webp)](Media/Promo/PNG/15-快捷面板.png) | [![16-选择活动进程](Media/Guide/Thumbs/promo/16-选择活动进程.webp)](Media/Promo/PNG/16-选择活动进程.png) |
| 点击菜单栏的 D 形图标，直接调整当前应用的滚动方式、点选置顶窗口或调节屏幕亮度。 | 跟随前台应用，或从运行中的进程和访达中指定应用。已固定的应用不会随前台切换。 |

<details>
<summary>▶ 在快捷面板选择正在运行的终端，单独关闭平滑滚动（GIF）</summary>

![在快捷面板选择正在运行的终端，单独关闭平滑滚动](Media/Guide/11-panel.gif)

</details>

### 自定义动作

| 17 · 编辑应用快捷键 | 18 · 编辑Shell命令 |
| --- | --- |
| [![17-编辑应用快捷键](Media/Guide/Thumbs/promo/17-编辑应用快捷键.webp)](Media/Promo/PNG/17-编辑应用快捷键.png) | [![18-编辑Shell命令](Media/Guide/Thumbs/promo/18-编辑Shell命令.webp)](Media/Promo/PNG/18-编辑Shell命令.png) |
| 挑选目标应用，录制按键，再决定如何处理已打开的应用。 | 直接填入命令或选择脚本文件，指定工作目录，在后台或新终端执行。 |

<details>
<summary>▶ 编辑并保存一条打开项目目录的 Shell 快捷键（GIF）</summary>

![编辑并保存一条打开项目目录的 Shell 快捷键](Media/Guide/12-shell.gif)

</details>

| 19 · 编辑AppleScript | 20 · 创建文件 |
| --- | --- |
| [![19-编辑AppleScript](Media/Guide/Thumbs/promo/19-编辑AppleScript.webp)](Media/Promo/PNG/19-编辑AppleScript.png) | [![20-创建文件](Media/Guide/Thumbs/promo/20-创建文件.webp)](Media/Promo/PNG/20-创建文件.png) |
| 用 AppleScript 控制其他应用，比如用快捷键播放或暂停音乐。首次控制目标应用时，系统可能询问授权。 | 设定文件类型和默认名称，方便重复创建 TXT、Markdown 或 DOCX。遇到同名文件会自动追加序号。 |

<details>
<summary>▶ 为「创建 Markdown」设置默认文件名（GIF）</summary>

![为「创建 Markdown」设置默认文件名](Media/Guide/13-templates.gif)

</details>

| 21 · 菜单分组 | 22 · 访达脚本 |
| --- | --- |
| [![21-菜单分组](Media/Guide/Thumbs/promo/21-菜单分组.webp)](Media/Promo/PNG/21-菜单分组.png) | [![22-访达脚本](Media/Guide/Thumbs/promo/22-访达脚本.webp)](Media/Promo/PNG/22-访达脚本.png) |
| 把相关的右键操作放进二级菜单。解散分组时可以保留其中的动作。 | 选择把文件本身或所在目录传给脚本，先用「预览参数」核对多选时传入的路径。 |

| 23 · 权限拖动浮窗 | 24 · 快捷键行内操作 |
| --- | --- |
| [![23-权限拖动浮窗](Media/Guide/Thumbs/promo/23-权限拖动浮窗.webp)](Media/Promo/PNG/23-权限拖动浮窗.png) | [![24-快捷键行内操作](Media/Guide/Thumbs/promo/24-快捷键行内操作.webp)](Media/Promo/PNG/24-快捷键行内操作.png) |
| 先在系统设置中解锁，再点「悬浮显示」。拖放结束后浮窗自动收起。 | 点快捷键右侧的省略号即可编辑、复制或删除。相似的动作可以复制后再修改。 |

### 点选与取消置顶

下面三张图记录早期选窗流程。当前版会按源窗口的原始尺寸显示，实际交互可参考[上方的置顶动图](#窗口与启动)。

| 25 · 点选窗口 | 26 · 置顶镜像 | 27 · 点选取消置顶 |
| --- | --- | --- |
| [![25-点选窗口](Media/Guide/Thumbs/promo/25-点选窗口.webp)](Media/Promo/PNG/25-点选窗口.png) | [![26-置顶镜像](Media/Guide/Thumbs/promo/26-置顶镜像.webp)](Media/Promo/PNG/26-置顶镜像.png) | [![27-点选取消置顶](Media/Guide/Thumbs/promo/27-点选取消置顶.webp)](Media/Promo/PNG/27-点选取消置顶.png) |
| 进入选窗模式，点击蓝框中的目标窗口。 | 用实时镜像让参考内容保持可见。此图中的缩小副本为早期方案。 | 再次点选橙框中的窗口解除置顶，按 Esc 或右键退出选窗。 |

## 默认应用示例

在「访达增强 → 默认打开方式」中搜索后缀、文件类型或应用。更改会影响这台 Mac 上同类型的文件。

![筛选图片分组，核对后缀，选择 Preview 并设为默认](Media/Guide/14-defaults.gif)

| 按后缀浏览 | 筛选图片分组 |
| --- | --- |
| [![默认打开方式](Media/Guide/Thumbs/finder/默认打开方式.webp)](Media/Guide/默认打开方式.png) | [![图片分组](Media/Guide/Thumbs/finder/图片分组.webp)](Media/Guide/图片分组.png) |
| 点某一行的「更改」即可指定应用。 | .jpg 和 .jpeg 等同类后缀会合并显示。 |

| 更改单类文件 | 批量更改 | 添加自定义后缀 |
| --- | --- | --- |
| [![更改默认应用-dark](Media/Guide/Thumbs/finder/更改默认应用-dark.webp)](Media/Guide/更改默认应用-dark.png) | [![批量设置默认应用](Media/Guide/Thumbs/finder/批量设置默认应用.webp)](Media/Guide/批量设置默认应用.png) | [![添加后缀](Media/Guide/Thumbs/finder/添加后缀.webp)](Media/Guide/添加后缀.png) |
| 从推荐列表选应用，也可从访达选择。 | 点「整组更改」，取消勾选想保留现状的类型。 | 用空格或逗号分隔。已有后缀、别名和重复输入会自动跳过。 |

## 遥控器与语音输入

面向小米蓝牙遥控器 2 和 2 Pro（RC001 / RC003）。模块默认关闭。已在固件 2671 的小米蓝牙语音遥控器上验证按住说话、MiRemoteV 2ch 和微信输入法转写。其他型号和固件仍需实测。

开启「自动重连」后，DeskPilot 会等待上次连接成功的遥控器上线。按任意键唤醒即可自动接入。手动断开后，本次运行期间会暂停自动重连，直到手动连接或重新开启自动重连。

| 遥控器按键映射 | 语音输入 |
| --- | --- |
| [![遥控器按键映射](Media/Guide/Thumbs/current/Remote-1.webp)](Media/Native-0.5.0/Remote-1.png) | [![语音输入](Media/Guide/Thumbs/current/Remote-2-dark.webp)](Media/Native-0.5.0/Remote-2-dark.png) |

1. 在 macOS「系统设置 → 蓝牙」中配对。打开 DeskPilot「遥控器 → 设备管理」，添加并选择遥控器。首次使用请允许蓝牙、输入监控和辅助功能。可以保存多只设备，一次使用一只。型号为 RC003 的遥控器共用[银色矢量图](Resources/Artwork/XiaomiRemote-RC003.svg)，设备管理和按键映射均按型号显示。
2. 在「按键映射」的左上角点「＋」新建配置，或从配置菜单复制、重命名、删除和切换配置。新建从出厂按键开始，复制会保留这套配置的应用例外。之前的映射保留在「全局默认」中。也可在菜单栏快捷面板切换，重启后沿用上次选择。点击遥控器图上的按钮，或切换到列表编辑。方向和音量键支持持续连发，确认键对应回车，返回键默认对应 ⌫（Backspace），单击退格，双击清空当前可编辑输入框，默认不连发。为区分双击，单击在松开后默认等待 250 毫秒。可为任意键选择「系统控制 → 清空输入」，也可在「模拟按键」中录制键盘组合。清空输入跳过密码框以及未提供可写文本值的控件。单击、双击和长按可映射到键盘、系统控制、应用、脚本或内部动作。在「所有应用」中设置这套配置的通用按键，也可以从下拉菜单添加应用。进入「管理应用配置」后，点击左侧应用所在行的任意位置即可切换，未修改的按键继承这套配置的通用映射。按键测试只显示按键反馈，暂停映射并拦截匹配的系统按键，不计入使用统计。
3. 在「语音输入」中选择虚拟麦克风。在微信输入法中选择同一设备，并把两边的按住说话快捷键设为相同的键（默认 fn）。打开「语音诊断」查看数据接收与解码状态，再在文本框按住语音键测试识别。选择「纯麦克风」后仅传输音频，适合在其他应用中使用。
4. 「显示 DeskPilot 录音浮窗」在语音输入模式下默认关闭，纯麦克风模式单独记忆开关。点击「预览」可拖动浮窗并保存位置，双击复位。
5. 「高级设置」提供独占和兼容模式。系统拒绝独占时自动改用兼容模式，普通按键仍可能同时触发系统行为。兼容模式会拦截来自遥控器的原始语音键（F5 或 I）和连发，按语音设置发送快捷键。系统未提供设备来源时，按遥控器上报的按键和时间匹配。微信输入法重新注册监听器后，DeskPilot 会尝试自动恢复过滤顺序，无需断开蓝牙。
6. 「使用统计」按今天、本周（周一起）、今年和累计展示语音时长与次数。点选时间范围可查看各按键次数。音频按成功送入虚拟麦克风的采样数计时，包含按住时的停顿，整次计入开始当天。长按连发只算一次，按键测试和麦克风测试不计入。仅在本机保存每日汇总，不读取输入法生成的文字。

**按住语音键时微信输入法没有弹出？** 在「遥控器 → 语音输入 → 语音诊断」点「测试语音输入」，把光标放进测试框，再按住语音键。先看「音频接收」和「音频解码」，再看微信的语音浮窗。前两项只说明 DeskPilot 收到并解码了音频。若微信没有响应，确认已退出「按键测试」和「测试麦克风」，并检查两边的按住说话快捷键。若有浮窗却没有文字，再核对麦克风选择和网络连接。

DeskPilot 在本地解码遥控器音频并写入虚拟设备，不保存录音，也不修改系统默认输入输出。语音转文字由所选输入法处理。自动选择顺序为 `DeskPilot Mic`、`MiRemoteV 2ch`、`BlackHole 2ch`。手动选定的设备离线时停止输出。已有可用设备时可跳过驱动安装。

如需安装 DeskPilot Mic 1.0.1，请在「高级设置 → 管理驱动」中选择本地镜像 `Optional` 下的 `DeskPilotMic.pkg`，或直接打开该安装包。系统安装器需要管理员授权，完成后重启 Mac。卸载时使用同目录的 `Uninstall-DeskPilotMic.pkg`，只移除 DeskPilot Mic。驱动包独立于应用，仅用于本机测试，未签署安装器证书或公证。

### 验证 DeskPilot Mic

驱动使用 48 kHz 双声道 Float32，回环延迟为 3072 帧（64 毫秒）。应用负责将遥控器的 16 kHz 单声道音频转换为设备格式。多应用同时读取时共享同一条时间线，最后一个客户端停止后清空缓冲区。

- 在 Linux 或 macOS 上可独立验证缓冲、时钟、静音和多客户端启停。此测试不加载系统驱动。

  ```sh
  mkdir -p build
  c++ -std=c++17 -O2 -pthread Drivers/DeskPilotMic/CheckLoopback.cpp -o build/check-mic-core
  ./build/check-mic-core
  ```

- macOS 的 `check` 还会加载构建目录中的驱动，核对设备属性并测试回环。无需安装或授权麦克风。
- 真机验证需先安装驱动并重启，在 DeskPilot 中明确选择 DeskPilot Mic，打开「语音诊断 → 测试麦克风」。执行以下命令后，在 10 秒内按住遥控器语音键说话。终端可能请求麦克风权限。

  ```sh
  cmake --preset debug
  cmake --build --preset debug --target probeMic
  ./build/debug/probe-mic
  ```

  应用音量条显示解码结果。探针只打开 DeskPilot Mic 的设备 UID，在内存中统计输入样本，不录音、不切换默认设备。请关闭向该设备播放音频的其他程序，避免干扰。探针检测到信号后，退出麦克风测试，再单独验证输入法识别和松键后的尾音。

## 本机构建

需要 macOS 14 或更高版本、Swift 5.10 或更高版本以及 macOS SDK。主程序由 SwiftPM 编译，CMake 和 Ninja 负责构建、测试、安装和打包。使用预设需要 CMake 3.24 或更高版本和 Ninja，可用 `brew install cmake ninja` 安装。

```sh
git clone https://github.com/xqcache/DeskPilot.git
cd DeskPilot
```

首次运行 `./configure-signing.sh` 会创建本机签名身份 DeskPilot Local Code Signing，向登录钥匙串写入证书、私钥和备份密码。已有本地签名配置时请跳过这一步。生成的证书仅用于本机开发，不安装受信任的根证书。签名使用登录钥匙串中的私钥，构建脚本同时核对公开证书和本地指纹。此身份不用于对外发布或公证。

- `.local-signing/DeskPilot.p12` 是临时保存在本地项目目录的加密身份备份，密码存放在登录钥匙串的 DeskPilot.p12 项。不要上传、提交或分享此文件。妥善备份到私密位置后，可以从项目目录移走 P12。
- `.local-signing/DeskPilot.cer` 是公开证书，`.signing-identity` 是钥匙串身份指纹。构建需要保留这两个文件。删除 build 不影响签名。机器迁移时请恢复原身份和配套配置，不要重新生成证书。
- 主程序、访达扩展和辅助进程都会校验签名。身份不一致时构建停止。只有未配置本机身份的 GitHub Actions 环境显式指定 SIGN_IDENTITY=- 时使用临时签名。切换签名可能需要重新授权。

首次从临时签名迁移后，系统可能仍显示旧授权。请在屏幕与系统音频录制的上方列表中移除旧的 DeskPilot，再从权限页拖入当前应用并启用，按提示重新启动。窗口置顶不需要开启「仅系统录音」。辅助功能若也未生效，按同样步骤处理。

### 在 VS Code 中构建

用 VS Code 打开仓库根目录，安装 CMake Tools。在命令面板执行 `CMake: Select Configure Preset`，选择 `debug` 或 `release`，执行 `CMake: Configure`。日常使用 `CMake: Build`，需要测试或打包时通过 `CMake: Build Target` 选择目标。若将 `dmg` 设为默认目标，打包后记得切回 `all`。

| 目标 | Debug | Release |
| --- | --- | --- |
| `all` 或 `DeskPilot` | `build/debug/DeskPilot.app` | `build/release/DeskPilot.app` |
| `check` | 编译、单测、访达通信和驱动回环测试 | 同 Debug |
| `DeskPilotMic` | 本机架构虚拟麦克风驱动 | 通用架构虚拟麦克风驱动 |
| `pkg` | 不提供 | 在 `build/release/` 生成驱动安装和卸载包 |
| `install` | `install/debug/DeskPilot.app` | `install/release/DeskPilot.app` |
| `dmg` | 不提供 | 完整检查、安装和打包到 `build/release/` |
| `clean` | 清理 Debug 编译产物 | 清理 Release 编译产物 |

普通构建只更新对应配置的 App。选择 `CMake: Install` 或构建 `install` 目标才会更新项目内的安装副本。`dmg` 会自动执行 Release 安装。`clean` 保留安装副本、已生成的 DMG 和校验文件。以上操作都不会替换 `/Applications` 里的应用或主动注册访达扩展。

### 命令行

```sh
# Debug，保留调试符号
cmake --preset debug
cmake --build --preset debug
cmake --build --preset debug --target check
cmake --install build/debug

# Release，启用优化
cmake --preset release
cmake --build --preset release
cmake --install build/release
```

`cmake --install` 复制上次成功构建的应用。若想先编译再安装，可用 `cmake --build --preset debug --target install`。只想编译 App 时也可直接运行 `./build.sh`（默认 Release）或 `./build.sh debug`，无需 CMake。删除 `build/` 后重新执行对应的配置命令即可。

### 制作本地 DMG

```sh
cmake --preset release
cmake --build --preset release --target dmg
```

该目标依次完成 Release 构建、功能独立性检查、Swift 单测、只读访达通信测试、虚拟麦克风回环测试和项目内安装，再从 `install/release/DeskPilot.app` 制作压缩镜像。镜像包含通用版 DeskPilot、指向「应用程序」的快捷方式以及可选驱动安装和卸载包。打包脚本会只读挂载镜像，核对主程序、访达扩展与 XPC 服务的签名、版本、架构和文件内容，然后弹出镜像。

文件名来自实际版本、构建号和处理器架构，例如 `build/release/DeskPilot-0.6.5-27-macOS-universal.dmg`。同目录的 `.dmg.sha256` 可用以下命令校验。

```sh
(cd build/release && shasum -a 256 -c DeskPilot-*.dmg.sha256)
```

镜像校验通过后才替换同名文件。制作过程使用仓库中的访达布局模板，不需要旧 DMG 或已安装的 App。本地打包沿用本机签名，未经 Apple 公证。此命令不会上传安装包。

## 启动和切换

首次启动会打开设置。以后左键点击菜单栏的 D 形图标，再点「设置」。右键点击该图标（或按住 Control 点击）可选择「重启 DeskPilot」或「退出 DeskPilot」。设置窗口打开时，DeskPilot 显示在 Dock 和 ⌘Tab 切换器中。按 ⌘W 关闭设置后，菜单栏服务继续运行。退出程序可用快捷面板的「退出 DeskPilot」。在「通用」中选择是否登录时启动。

- 快捷键默认是 ⌃⌥⌘T 和 ⌃⌘E，每次新开终端和访达窗口。通用设置只支持导出和恢复 DeskPilot 自身的备份。旧应用仍占用组合键时，退出它后在快捷键页点「重试注册」。
- 访达增强需要在权限管理里点击访达扩展的「打开设置」，启用 DeskPilot。若 FinderOpenHere 仍在运行，两个扩展可能同时显示。访达扩展在主应用退出后也可能由系统加载。要停用菜单，请关闭访达增强开关或禁用扩展。
- 在「权限管理」点击「打开设置」时，已有悬浮卡片会收起。请先在系统设置中完成解锁，需要时再点击「悬浮显示」。卡片不会接管键盘，拖放完成或取消后会自动收起。将图标拖到权限列表或「＋」打开的选取窗口，选择 DeskPilot 并打开开关。也可以点「在访达中显示」，或复制路径后在选取窗口按 ⇧⌘G 粘贴。
- 在「访达增强」打开菜单项或分组的编辑窗口，用「菜单图标」选择系统图标或自定义图片。「打开应用」默认跟随目标应用的图标。手动选择的系统图标或图片优先，切换目标应用也会保留。系统图标支持输入完整的 SF Symbols 名称。自定义图片按比例缩放到 64 × 64 像素，保存在菜单配置和备份中。点击「恢复默认」并保存即可清除自定义选择，下次打开访达右键菜单时生效。
- 使用系统图标时，在「图标背景」点选常用色，或点「自定义」旁的色块打开系统取色器。图案会根据底色自动切换为黑色或白色。更换系统图标会保留颜色，选「无背景」可单独去除底色。一级菜单、分组和子菜单分别设置，点击「保存」后生效。
- 鼠标、缩放、媒体键及置顶默认关闭。使用鼠标处理或媒体键需要辅助功能权限。置顶需要录屏权限。切换前可先暂停原应用对应模块，防止重复处理。菜单栏可以选择前台应用、运行中的进程或本机应用包。鼠标和缩放规则按应用标识保存，置顶按进程筛选窗口。
- 点击快捷面板「点选窗口」，移到任意应用窗口，蓝框点击置顶，橙框点击取消。也可以点悬浮镜像取消置顶。Esc 或右键退出选择。此模式不受当前应用筛选限制，「窗口列表」仍按应用筛选。
- 置顶按源窗口的原始点尺寸和位置显示实时画面。首帧到达后，如辅助功能已授权且能唯一识别并移动该窗口，DeskPilot 将原窗暂移至显示器之外。支持移出屏幕的原窗可在屏幕外调整尺寸。若系统限制窗口位置，DeskPilot 会将原窗留在镜像下方。放大时先扩展镜像，缩小时先收缩原窗，按每帧的实际内容区域去除透明空白。应用的最小尺寸等限制仍然生效。缺少辅助功能权限或无法唯一定位原窗时仅跟随原窗。默认移入内容区时对齐原窗口。若原窗口被遮挡，首次点击会激活它并核对窗口编号，再将点击交给原窗口。键盘输入、快捷键和输入法由获得焦点的原应用处理。开启「鼠标穿透」后，点击会落到下方窗口。镜像支持透明度调节，不写入视频。
- 鼠标移入时，标题栏从蓝色别针处展开。移出后只保留外框和别针。贴近菜单栏且下方有空间时，标题栏改在下方展开。开启系统「减弱动态效果」后跳过回弹。指针移到四边或四角时显示对应方向的缩放光标，拖动调整大小，开启鼠标穿透后仍可操作边框和按钮。
- 红色按钮请求原应用关闭被置顶的窗口，保存和取消由原应用处理。黄色按钮将原窗口最小化到 Dock。这两项都会退出置顶。绿色按钮在当前屏幕的可用区域内最大化或还原原窗口，保持置顶。操作原窗口需要辅助功能权限。
- 拖动展开的标题栏可移动置顶窗口。点大头针、双击标题栏、在标题栏右键取消或再次点选都会解除置顶。原窗接手当前尺寸和位置，回到普通窗口的最前面。退出程序或捕获中断时尝试恢复原始位置。若显示器断开，会优先将原窗移回可见区域。异常退出后再次打开 DeskPilot，可按进程启动时间、窗口编号和位置尝试恢复。
- 显示器默认软件调光。点击「检测 DDC/CI」后探测外接显示器，读到有效数值时显示硬件控制。重新连接或重启后需要重新检测。媒体键针对主屏幕，缺少硬件音量控制时音量键交给系统。DDC 和模拟捏合使用可随系统版本变化的接口。虚拟显示器使用软件调光。
- 缩放默认使用 Control，按应用可切换模拟捏合、⌘ + / − 或停用。试用预览无需修改系统权限。

## 默认打开方式

在「访达增强 › 默认打开方式」按后缀名查看当前默认应用。可以搜索后缀、类型或应用名。列表按主后缀升序排列，同一系统文件类型的别名显示在同一行，例如 .jpg 和 .jpeg。点「更改」可从候选列表选择，也可从访达选取其他应用。点「设为默认」后系统可能要求确认。

在「全部类型」下拉菜单选择图片、文档、音频、视频、压缩包、代码或自定义分组，点「整组更改」可全选或单独勾选。搜索时仅把当前筛选结果带入选择窗口。分组修改会逐类提交和核对，若中途取消，之前已经完成的更改仍然有效。

「添加后缀」支持一次输入多项，用逗号或空格分隔。大小写和开头的点不影响匹配。已有后缀、相同类型的别名和同一批次的重复项会自动跳过。全部重复时直接关闭窗口。「仅添加」只更新自定义列表，「添加并设置」只对本次新增的类型打开应用选择器。移除自定义条目不会更改系统文件关联。默认应用由 macOS 管理，关闭访达右键菜单或退出 DeskPilot 后仍然生效。

## 访达菜单

使用「新建分组」和「添加菜单项」组织菜单。分组可放应用、Shell、AppleScript 和文件创建动作。默认的创建文件组包含 TXT、Markdown 和 DOCX。在「所属菜单」中移动动作，解散分组会保留动作。右键预览和访达参数预览不会执行脚本。快捷键编辑器的「测试运行」会真实执行。

空白处传入当前目录，文件夹传入自身。文件可选择传入本身或父目录。多选按路径保序去重，创建文件在每个目标目录创建一份，已存在的文件不会被覆盖。Shell 用 "$@" 和 "$1" 读取参数，AppleScript 用 on run argv 接收列表。脚本默认在后台执行，zsh 默认按交互登录方式启动。

创建单个文件时，访达自动定位并进入重新命名，选中最后一个扩展名前的文字。例如「会议.纪要 2.md」会选中「会议.纪要 2」。直接输入新名称，按回车确认，按 Esc 保留默认名称。自动重命名使用 DeskPilot 的「辅助功能」授权。未授权、一次创建多个文件或无法确认当前选中的新文件时，仅定位文件。

在「权限管理」中可查看扩展注册位置是否匹配及最近一次菜单响应。更新后如果连续两次未找到扩展，DeskPilot 会尝试补注册一次，保留系统原有的开关选择。若仍显示「需注册」，可在该行点「重新注册」。若已开启但没有菜单，展开「访达右键菜单没有出现？」，点击「重新注册当前扩展」。该操作只注册当前应用内的扩展，不替用户启用，也不会结束访达。到「通用 › 登录项与扩展 › 访达」确认已启用「DeskPilot 访达增强」，再在本地目录空白处右键并返回权限页重新检查。系统开关、功能开关和菜单项的显示位置分别生效。

DeskFinder.appex 在展示菜单时只传递场景类型，点击动作后传递路径和动作标识。Launcher.xpc 验证客户端签名、重新读取用户配置、验证所选动作在当前场景可用，然后执行。执行命令具有当前用户权限。只恢复可信的 DeskPilot 备份。备份含有脚本正文和路径。配置保存在 ~/Library/Application Support/DeskPilot/ 以及应用偏好设置中，原型 JSON 与原生配置格式不同。

## 功能边界

鼠标、遥控器等功能各自维护设备状态、映射规则和生命周期。通用按键、系统动作、窗口定位与统计周期放在 `Sources/DeskPilot/Shared/`。应用层在 `App.swift` 连接各项能力，`Preferences.swift` 保持原有配置格式。各功能共用 SQLite 连接工具，各自创建和维护自己的表。

新增功能时，把核心逻辑与设置界面分开。需要其他功能配合时，由应用层传入回调，明确回调缺失时的行为。将核心文件加入 `CMakeLists.txt` 的 `check_feature`，确保移除其他功能的源码后仍能通过类型检查。目前这些核心随主应用一起打包。

## 验证

- 配置 CMake 后，运行 `ctest --preset release -R Isolation --output-on-failure` 可分别检查共享层、鼠标、遥控器、用电统计、访达重命名和置顶窗口定位的依赖边界。

- `swift test` 覆盖组合键注册逻辑、取消与恢复、菜单层级、上下文过滤、Shell 和 AppleScript 参数、同名保护、DOCX 压缩包、配置校验、DDC 校验和、平滑滚动、遥控器配置、语音解码、菜单栏布局和指标计算。
- `./test-xpc.sh` 使用已构建的 Release，`./test-xpc.sh debug` 使用 Debug。测试用独立沙盒进程读取菜单，不调用真实动作。
- 已授权的本机构建可用 `/Applications/DeskPilot.app/Contents/MacOS/DeskPilot --check-pin` 自测置顶。该模式只针对自建的测试窗口，检查浅色与深色外框、横竖缩放期间的透明区域、四边四角连续拖动、快速换向、应用最小尺寸、窗口覆盖、画面更新、内容区鼠标交互、鼠标穿透、三个窗口按钮的悬停和操作，以及取消置顶后的位置恢复。
- GitHub Actions 在 macOS 上分别验证 Debug 和 Release 的构建、临时签名、单测、访达通信和安装，并用 Release 渲染 SwiftUI 界面。推送与应用版本匹配的 `v*` 标签时，工作流会制作并校验通用 DMG，等两种配置均通过后发布到 GitHub Releases，同时提供 SHA-256 校验文件。
- 本机交互验收还需在系统授权后检查实际按键、真实访达菜单、多应用滚动与缩放、外接显示器、实时窗口镜像和重新登录。

## 设计文档与原型

- [访达菜单设计](Prototype/FinderMenus.md)和 [HTML 原型](Prototype/DeskPilot.html)记录了早期交互设计，原型不参与应用构建。
- [界面设计稿与演示素材](Media/README.md)包含原始方案、可点击的 PDF、原生界面预览和生成脚本。

## 许可证与致谢

DeskPilot 自有代码采用 [MIT 许可证](LICENSE)。来自 [MonitorControl](https://github.com/MonitorControl/MonitorControl) 和 [ScrollToZoom](https://github.com/alphaArgon/ScrollToZoom) 的改编部分保留各自的 [MonitorControl 许可](Resources/Notices/MonitorControl.txt) 和 [ScrollToZoom 许可](Resources/Notices/ScrollToZoom.txt)。

滚动和窗口置顶的交互参考了 [Mos](https://github.com/Caldis/Mos) 和 [Topit](https://github.com/lihaoyun6/Topit)。遥控器功能参考了[无线麦 SayAll](https://github.com/HD838A/remote-mic-app) 的设备通信协议，由 DeskPilot 独立实现。具体来源与改动见[项目致谢](Resources/Notices/Sources.txt)。截图中的第三方应用图标和商标归各自权利人所有。

## 完整图库

这里按原始顺序保留历史版本和插画，方便对照设计变化。点击缩略图可以打开原始 PNG。

<details>
<summary>初版设计稿 · 24 张</summary>

| 01 · 概览 | 02 · 快捷键 | 03 · 访达增强 |
| --- | --- | --- |
| [![初稿 01 · 概览](Media/Guide/Thumbs/v1/01-概览.webp)](Media/Design-v1/PNG/01-概览.png) | [![初稿 02 · 快捷键](Media/Guide/Thumbs/v1/02-快捷键.webp)](Media/Design-v1/PNG/02-快捷键.png) | [![初稿 03 · 访达增强](Media/Guide/Thumbs/v1/03-访达增强.webp)](Media/Design-v1/PNG/03-访达增强.png) |

| 04 · 鼠标与滚动 | 05 · 滚动来缩放 | 06 · 显示器 |
| --- | --- | --- |
| [![初稿 04 · 鼠标与滚动](Media/Guide/Thumbs/v1/04-鼠标与滚动.webp)](Media/Design-v1/PNG/04-鼠标与滚动.png) | [![初稿 05 · 滚动来缩放](Media/Guide/Thumbs/v1/05-滚动来缩放.webp)](Media/Design-v1/PNG/05-滚动来缩放.png) | [![初稿 06 · 显示器](Media/Guide/Thumbs/v1/06-显示器.webp)](Media/Design-v1/PNG/06-显示器.png) |

| 07 · 窗口置顶 | 08 · 通用 | 09 · 权限管理 |
| --- | --- | --- |
| [![初稿 07 · 窗口置顶](Media/Guide/Thumbs/v1/07-窗口置顶.webp)](Media/Design-v1/PNG/07-窗口置顶.png) | [![初稿 08 · 通用](Media/Guide/Thumbs/v1/08-通用.webp)](Media/Design-v1/PNG/08-通用.png) | [![初稿 09 · 权限管理](Media/Guide/Thumbs/v1/09-权限管理.webp)](Media/Design-v1/PNG/09-权限管理.png) |

| 10 · 关于 | 11 · 滚动应用例外 | 12 · 按键映射 |
| --- | --- | --- |
| [![初稿 10 · 关于](Media/Guide/Thumbs/v1/10-关于.webp)](Media/Design-v1/PNG/10-关于.png) | [![初稿 11 · 滚动应用例外](Media/Guide/Thumbs/v1/11-滚动应用例外.webp)](Media/Design-v1/PNG/11-滚动应用例外.png) | [![初稿 12 · 按键映射](Media/Guide/Thumbs/v1/12-按键映射.webp)](Media/Design-v1/PNG/12-按键映射.png) |

| 13 · 缩放应用选项 | 14 · 缩放高级 | 15 · 快捷面板 |
| --- | --- | --- |
| [![初稿 13 · 缩放应用选项](Media/Guide/Thumbs/v1/13-缩放应用选项.webp)](Media/Design-v1/PNG/13-缩放应用选项.png) | [![初稿 14 · 缩放高级](Media/Guide/Thumbs/v1/14-缩放高级.webp)](Media/Design-v1/PNG/14-缩放高级.png) | [![初稿 15 · 快捷面板](Media/Guide/Thumbs/v1/15-快捷面板.webp)](Media/Design-v1/PNG/15-快捷面板.png) |

| 16 · 选择活动进程 | 17 · 编辑应用快捷键 | 18 · 编辑Shell命令 |
| --- | --- | --- |
| [![初稿 16 · 选择活动进程](Media/Guide/Thumbs/v1/16-选择活动进程.webp)](Media/Design-v1/PNG/16-选择活动进程.png) | [![初稿 17 · 编辑应用快捷键](Media/Guide/Thumbs/v1/17-编辑应用快捷键.webp)](Media/Design-v1/PNG/17-编辑应用快捷键.png) | [![初稿 18 · 编辑Shell命令](Media/Guide/Thumbs/v1/18-编辑Shell命令.webp)](Media/Design-v1/PNG/18-编辑Shell命令.png) |

| 19 · 编辑AppleScript | 20 · 创建文件 | 21 · 菜单分组 |
| --- | --- | --- |
| [![初稿 19 · 编辑AppleScript](Media/Guide/Thumbs/v1/19-编辑AppleScript.webp)](Media/Design-v1/PNG/19-编辑AppleScript.png) | [![初稿 20 · 创建文件](Media/Guide/Thumbs/v1/20-创建文件.webp)](Media/Design-v1/PNG/20-创建文件.png) | [![初稿 21 · 菜单分组](Media/Guide/Thumbs/v1/21-菜单分组.webp)](Media/Design-v1/PNG/21-菜单分组.png) |

| 22 · 访达脚本 | 23 · 权限拖动浮窗 | 24 · 快捷键行内操作 |
| --- | --- | --- |
| [![初稿 22 · 访达脚本](Media/Guide/Thumbs/v1/22-访达脚本.webp)](Media/Design-v1/PNG/22-访达脚本.png) | [![初稿 23 · 权限拖动浮窗](Media/Guide/Thumbs/v1/23-权限拖动浮窗.webp)](Media/Design-v1/PNG/23-权限拖动浮窗.png) | [![初稿 24 · 快捷键行内操作](Media/Guide/Thumbs/v1/24-快捷键行内操作.webp)](Media/Design-v1/PNG/24-快捷键行内操作.png) |

</details>

<details>
<summary>0.5.0 原生界面 · 99 张，浅色与深色对照</summary>

| 界面 | 浅色 | 深色 |
| --- | --- | --- |
| 概览 | [![概览（浅色）](Media/Guide/Thumbs/current/概览.webp)](Media/Native-0.5.0/概览.png) | [![概览（深色）](Media/Guide/Thumbs/current/概览-dark.webp)](Media/Native-0.5.0/概览-dark.png) |
| 快捷键 | [![快捷键（浅色）](Media/Guide/Thumbs/current/快捷键.webp)](Media/Native-0.5.0/快捷键.png) | [![快捷键（深色）](Media/Guide/Thumbs/current/快捷键-dark.webp)](Media/Native-0.5.0/快捷键-dark.png) |
| 访达增强 | [![访达增强（浅色）](Media/Guide/Thumbs/current/访达增强.webp)](Media/Native-0.5.0/访达增强.png) | [![访达增强（深色）](Media/Guide/Thumbs/current/访达增强-dark.webp)](Media/Native-0.5.0/访达增强-dark.png) |
| 访达菜单图标 | [![访达菜单图标（浅色）](Media/Guide/Thumbs/current/MenuSymbols.webp)](Media/Native-0.5.0/MenuSymbols.png) | [![访达菜单图标（深色）](Media/Guide/Thumbs/current/MenuSymbols-dark.webp)](Media/Native-0.5.0/MenuSymbols-dark.png) |
| 默认打开方式 | [![默认打开方式（浅色）](Media/Guide/Thumbs/current/默认打开方式.webp)](Media/Native-0.5.0/默认打开方式.png) | [![默认打开方式（深色）](Media/Guide/Thumbs/current/默认打开方式-dark.webp)](Media/Native-0.5.0/默认打开方式-dark.png) |
| 更改默认应用 | [![更改默认应用（浅色）](Media/Guide/Thumbs/current/更改默认应用.webp)](Media/Native-0.5.0/更改默认应用.png) | [![更改默认应用（深色）](Media/Guide/Thumbs/current/更改默认应用-dark.webp)](Media/Native-0.5.0/更改默认应用-dark.png) |
| 图片分组 | [![图片分组（浅色）](Media/Guide/Thumbs/current/图片分组.webp)](Media/Native-0.5.0/图片分组.png) | [![图片分组（深色）](Media/Guide/Thumbs/current/图片分组-dark.webp)](Media/Native-0.5.0/图片分组-dark.png) |
| 批量设置默认应用 | [![批量设置默认应用（浅色）](Media/Guide/Thumbs/current/批量设置默认应用.webp)](Media/Native-0.5.0/批量设置默认应用.png) | [![批量设置默认应用（深色）](Media/Guide/Thumbs/current/批量设置默认应用-dark.webp)](Media/Native-0.5.0/批量设置默认应用-dark.png) |
| 添加后缀 | [![添加后缀（浅色）](Media/Guide/Thumbs/current/添加后缀.webp)](Media/Native-0.5.0/添加后缀.png) | [![添加后缀（深色）](Media/Guide/Thumbs/current/添加后缀-dark.webp)](Media/Native-0.5.0/添加后缀-dark.png) |
| 鼠标与滚动 | [![鼠标与滚动（浅色）](Media/Guide/Thumbs/current/鼠标与滚动.webp)](Media/Native-0.5.0/鼠标与滚动.png) | [![鼠标与滚动（深色）](Media/Guide/Thumbs/current/鼠标与滚动-dark.webp)](Media/Native-0.5.0/鼠标与滚动-dark.png) |
| 应用例外 | [![应用例外（浅色）](Media/Guide/Thumbs/current/应用例外.webp)](Media/Native-0.5.0/应用例外.png) | [![应用例外（深色）](Media/Guide/Thumbs/current/应用例外-dark.webp)](Media/Native-0.5.0/应用例外-dark.png) |
| 按键映射 | [![按键映射（浅色）](Media/Guide/Thumbs/current/按键映射.webp)](Media/Native-0.5.0/按键映射.png) | [![按键映射（深色）](Media/Guide/Thumbs/current/按键映射-dark.webp)](Media/Native-0.5.0/按键映射-dark.png) |
| 滚动来缩放 | [![滚动来缩放（浅色）](Media/Guide/Thumbs/current/滚动来缩放.webp)](Media/Native-0.5.0/滚动来缩放.png) | [![滚动来缩放（深色）](Media/Guide/Thumbs/current/滚动来缩放-dark.webp)](Media/Native-0.5.0/滚动来缩放-dark.png) |
| 缩放应用 | [![缩放应用（浅色）](Media/Guide/Thumbs/current/缩放应用.webp)](Media/Native-0.5.0/缩放应用.png) | [![缩放应用（深色）](Media/Guide/Thumbs/current/缩放应用-dark.webp)](Media/Native-0.5.0/缩放应用-dark.png) |
| 高级 | [![高级（浅色）](Media/Guide/Thumbs/current/高级.webp)](Media/Native-0.5.0/高级.png) | [![高级（深色）](Media/Guide/Thumbs/current/高级-dark.webp)](Media/Native-0.5.0/高级-dark.png) |
| 显示器 | [![显示器（浅色）](Media/Guide/Thumbs/current/显示器.webp)](Media/Native-0.5.0/显示器.png) | [![显示器（深色）](Media/Guide/Thumbs/current/显示器-dark.webp)](Media/Native-0.5.0/显示器-dark.png) |
| 窗口置顶 | [![窗口置顶（浅色）](Media/Guide/Thumbs/current/窗口置顶.webp)](Media/Native-0.5.0/窗口置顶.png) | [![窗口置顶（深色）](Media/Guide/Thumbs/current/窗口置顶-dark.webp)](Media/Native-0.5.0/窗口置顶-dark.png) |
| 遥控器 | [![遥控器（浅色）](Media/Guide/Thumbs/current/遥控器.webp)](Media/Native-0.5.0/遥控器.png) | [![遥控器（深色）](Media/Guide/Thumbs/current/遥控器-dark.webp)](Media/Native-0.5.0/遥控器-dark.png) |
| 遥控器 · 设备管理 | [![遥控器 · 设备管理（浅色）](Media/Guide/Thumbs/current/Remote-0.webp)](Media/Native-0.5.0/Remote-0.png) | [![遥控器 · 设备管理（深色）](Media/Guide/Thumbs/current/Remote-0-dark.webp)](Media/Native-0.5.0/Remote-0-dark.png) |
| 遥控器 · 按键映射 | [![遥控器 · 按键映射（浅色）](Media/Guide/Thumbs/current/Remote-1.webp)](Media/Native-0.5.0/Remote-1.png) | [![遥控器 · 按键映射（深色）](Media/Guide/Thumbs/current/Remote-1-dark.webp)](Media/Native-0.5.0/Remote-1-dark.png) |
| 遥控器 · 语音输入 | [![遥控器 · 语音输入（浅色）](Media/Guide/Thumbs/current/Remote-2.webp)](Media/Native-0.5.0/Remote-2.png) | [![遥控器 · 语音输入（深色）](Media/Guide/Thumbs/current/Remote-2-dark.webp)](Media/Native-0.5.0/Remote-2-dark.png) |
| 遥控器 · 高级设置 | [![遥控器 · 高级设置（浅色）](Media/Guide/Thumbs/current/Remote-3.webp)](Media/Native-0.5.0/Remote-3.png) | [![遥控器 · 高级设置（深色）](Media/Guide/Thumbs/current/Remote-3-dark.webp)](Media/Native-0.5.0/Remote-3-dark.png) |
| 遥控器 · 使用统计 | [![遥控器 · 使用统计（浅色）](Media/Guide/Thumbs/current/Remote-4.webp)](Media/Native-0.5.0/Remote-4.png) | [![遥控器 · 使用统计（深色）](Media/Guide/Thumbs/current/Remote-4-dark.webp)](Media/Native-0.5.0/Remote-4-dark.png) |
| 菜单栏增强 | [![菜单栏增强（浅色）](Media/Guide/Thumbs/current/菜单栏增强.webp)](Media/Native-0.5.0/菜单栏增强.png) | [![菜单栏增强（深色）](Media/Guide/Thumbs/current/菜单栏增强-dark.webp)](Media/Native-0.5.0/菜单栏增强-dark.png) |
| 详情 · 双向网速 | [![详情 · 双向网速（浅色）](Media/Guide/Thumbs/current/Status-upload-download.webp)](Media/Native-0.5.0/Status-upload-download.png) | [![详情 · 双向网速（深色）](Media/Guide/Thumbs/current/Status-upload-download-dark.webp)](Media/Native-0.5.0/Status-upload-download-dark.png) |
| 详情 · 上传速度 | [![详情 · 上传速度（浅色）](Media/Guide/Thumbs/current/Status-upload.webp)](Media/Native-0.5.0/Status-upload.png) | [![详情 · 上传速度（深色）](Media/Guide/Thumbs/current/Status-upload-dark.webp)](Media/Native-0.5.0/Status-upload-dark.png) |
| 详情 · 下载速度 | [![详情 · 下载速度（浅色）](Media/Guide/Thumbs/current/Status-download.webp)](Media/Native-0.5.0/Status-download.png) | [![详情 · 下载速度（深色）](Media/Guide/Thumbs/current/Status-download-dark.webp)](Media/Native-0.5.0/Status-download-dark.png) |
| 详情 · 内存占用 | [![详情 · 内存占用（浅色）](Media/Guide/Thumbs/current/Status-memory.webp)](Media/Native-0.5.0/Status-memory.png) | [![详情 · 内存占用（深色）](Media/Guide/Thumbs/current/Status-memory-dark.webp)](Media/Native-0.5.0/Status-memory-dark.png) |
| 详情 · CPU占用 | [![详情 · CPU占用（浅色）](Media/Guide/Thumbs/current/Status-cpu.webp)](Media/Native-0.5.0/Status-cpu.png) | [![详情 · CPU占用（深色）](Media/Guide/Thumbs/current/Status-cpu-dark.webp)](Media/Native-0.5.0/Status-cpu-dark.png) |
| 详情 · GPU占用 | [![详情 · GPU占用（浅色）](Media/Guide/Thumbs/current/Status-gpu.webp)](Media/Native-0.5.0/Status-gpu.png) | [![详情 · GPU占用（深色）](Media/Guide/Thumbs/current/Status-gpu-dark.webp)](Media/Native-0.5.0/Status-gpu-dark.png) |
| 详情 · 系统盘剩余空间 | [![详情 · 系统盘剩余空间（浅色）](Media/Guide/Thumbs/current/Status-disk.webp)](Media/Native-0.5.0/Status-disk.png) | [![详情 · 系统盘剩余空间（深色）](Media/Guide/Thumbs/current/Status-disk-dark.webp)](Media/Native-0.5.0/Status-disk-dark.png) |
| 详情 · CPU温度 | [![详情 · CPU温度（浅色）](Media/Guide/Thumbs/current/Status-cpuTemp.webp)](Media/Native-0.5.0/Status-cpuTemp.png) | [![详情 · CPU温度（深色）](Media/Guide/Thumbs/current/Status-cpuTemp-dark.webp)](Media/Native-0.5.0/Status-cpuTemp-dark.png) |
| 详情 · GPU温度 | [![详情 · GPU温度（浅色）](Media/Guide/Thumbs/current/Status-gpuTemp.webp)](Media/Native-0.5.0/Status-gpuTemp.png) | [![详情 · GPU温度（深色）](Media/Guide/Thumbs/current/Status-gpuTemp-dark.webp)](Media/Native-0.5.0/Status-gpuTemp-dark.png) |
| 详情 · 系统总功率 | [![详情 · 系统总功率（浅色）](Media/Guide/Thumbs/current/Status-power.webp)](Media/Native-0.5.0/Status-power.png) | [![详情 · 系统总功率（深色）](Media/Guide/Thumbs/current/Status-power-dark.webp)](Media/Native-0.5.0/Status-power-dark.png) |
| 详情 · 实时电费 | [![详情 · 实时电费（浅色）](Media/Guide/Thumbs/current/Status-cost.webp)](Media/Native-0.5.0/Status-cost.png) | [![详情 · 实时电费（深色）](Media/Guide/Thumbs/current/Status-cost-dark.webp)](Media/Native-0.5.0/Status-cost-dark.png) |
| 用电统计 | [![用电统计（浅色）](Media/Guide/Thumbs/current/用电统计.webp)](Media/Native-0.5.0/用电统计.png) | [![用电统计（深色）](Media/Guide/Thumbs/current/用电统计-dark.webp)](Media/Native-0.5.0/用电统计-dark.png) |
| 通用 | [![通用（浅色）](Media/Guide/Thumbs/current/通用.webp)](Media/Native-0.5.0/通用.png) | [![通用（深色）](Media/Guide/Thumbs/current/通用-dark.webp)](Media/Native-0.5.0/通用-dark.png) |
| 权限管理 | [![权限管理（浅色）](Media/Guide/Thumbs/current/权限管理.webp)](Media/Native-0.5.0/权限管理.png) | [![权限管理（深色）](Media/Guide/Thumbs/current/权限管理-dark.webp)](Media/Native-0.5.0/权限管理-dark.png) |
| 关于 | [![关于（浅色）](Media/Guide/Thumbs/current/关于.webp)](Media/Native-0.5.0/关于.png) | [![关于（深色）](Media/Guide/Thumbs/current/关于-dark.webp)](Media/Native-0.5.0/关于-dark.png) |
| 快捷面板 | [![快捷面板（浅色）](Media/Guide/Thumbs/current/Quick-light.webp)](Media/Native-0.5.0/Quick-light.png) | [![快捷面板（深色）](Media/Guide/Thumbs/current/Quick-dark.webp)](Media/Native-0.5.0/Quick-dark.png) |
| 应用快捷键 | [![应用快捷键（浅色）](Media/Guide/Thumbs/current/Editor-1.webp)](Media/Native-0.5.0/Editor-1.png) | [![应用快捷键（深色）](Media/Guide/Thumbs/current/Editor-1-dark.webp)](Media/Native-0.5.0/Editor-1-dark.png) |
| Shell命令 | [![Shell命令（浅色）](Media/Guide/Thumbs/current/Editor-2.webp)](Media/Native-0.5.0/Editor-2.png) | [![Shell命令（深色）](Media/Guide/Thumbs/current/Editor-2-dark.webp)](Media/Native-0.5.0/Editor-2-dark.png) |
| AppleScript | [![AppleScript（浅色）](Media/Guide/Thumbs/current/Editor-3.webp)](Media/Native-0.5.0/Editor-3.png) | [![AppleScript（深色）](Media/Guide/Thumbs/current/Editor-3-dark.webp)](Media/Native-0.5.0/Editor-3-dark.png) |
| 创建文件 | [![创建文件（浅色）](Media/Guide/Thumbs/current/Editor-4.webp)](Media/Native-0.5.0/Editor-4.png) | [![创建文件（深色）](Media/Guide/Thumbs/current/Editor-4-dark.webp)](Media/Native-0.5.0/Editor-4-dark.png) |
| 菜单分组 | [![菜单分组（浅色）](Media/Guide/Thumbs/current/Editor-5.webp)](Media/Native-0.5.0/Editor-5.png) | [![菜单分组（深色）](Media/Guide/Thumbs/current/Editor-5-dark.webp)](Media/Native-0.5.0/Editor-5-dark.png) |
| 访达Shell脚本 | [![访达Shell脚本（浅色）](Media/Guide/Thumbs/current/Editor-6.webp)](Media/Native-0.5.0/Editor-6.png) | [![访达Shell脚本（深色）](Media/Guide/Thumbs/current/Editor-6-dark.webp)](Media/Native-0.5.0/Editor-6-dark.png) |
| 访达AppleScript | [![访达AppleScript（浅色）](Media/Guide/Thumbs/current/Editor-7.webp)](Media/Native-0.5.0/Editor-7.png) | [![访达AppleScript（深色）](Media/Guide/Thumbs/current/Editor-7-dark.webp)](Media/Native-0.5.0/Editor-7-dark.png) |
| 内置动作 | [![内置动作（浅色）](Media/Guide/Thumbs/current/Editor-8.webp)](Media/Native-0.5.0/Editor-8.png) | [![内置动作（深色）](Media/Guide/Thumbs/current/Editor-8-dark.webp)](Media/Native-0.5.0/Editor-8-dark.png) |
| 应用图标 | [![应用图标（浅色）](Media/Guide/Thumbs/current/Editor-9.webp)](Media/Native-0.5.0/Editor-9.png) | [![应用图标（深色）](Media/Guide/Thumbs/current/Editor-9-dark.webp)](Media/Native-0.5.0/Editor-9-dark.png) |

[![权限拖动浮窗](Media/Guide/Thumbs/current/拖动浮窗.webp)](Media/Native-0.5.0/拖动浮窗.png)

[查看 0.4.0 原生界面归档](Media/Native-0.4.0)

</details>

<details>
<summary>外观与场景插画 · 8 张</summary>

| Auto | Dark | Day | Dusk |
| --- | --- | --- | --- |
| [![Auto@2x](Media/Guide/Thumbs/artwork/Auto@2x.webp)](Resources/Artwork/Auto@2x.png) | [![Dark@2x](Media/Guide/Thumbs/artwork/Dark@2x.webp)](Resources/Artwork/Dark@2x.png) | [![Day@2x](Media/Guide/Thumbs/artwork/Day@2x.webp)](Resources/Artwork/Day@2x.png) | [![Dusk@2x](Media/Guide/Thumbs/artwork/Dusk@2x.webp)](Resources/Artwork/Dusk@2x.png) |

| Flight | Lake | Light | Night |
| --- | --- | --- | --- |
| [![Flight@2x](Media/Guide/Thumbs/artwork/Flight@2x.webp)](Resources/Artwork/Flight@2x.png) | [![Lake@2x](Media/Guide/Thumbs/artwork/Lake@2x.webp)](Resources/Artwork/Lake@2x.png) | [![Light@2x](Media/Guide/Thumbs/artwork/Light@2x.webp)](Resources/Artwork/Light@2x.png) | [![Night@2x](Media/Guide/Thumbs/artwork/Night@2x.webp)](Resources/Artwork/Night@2x.png) |

</details>
