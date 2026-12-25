# DeskPilot 宣传素材

## 0.6.5 原生界面

[浏览浅色和深色图册](Native-0.6.5/README.md)。设置页来自应用的离线预览。快捷面板使用同版本的原生组件，分别展开各项指标，首图将菜单栏指标预览与 CPU 双栏面板排在一起。设备及统计为示例数据。原尺寸图为无损 WebP，缩略图位于 `thumbs/`。

## 历史设计与宣传册

- [鼠标增强宣传册](Promo/DeskPilot-Mouse.pdf)保留确认时的 18 个浅深色场景与可点击目录。剪辑时可从设计目录的 01–04 演示缩放开关，再看 08–11 的侧键配置。后续实装将「菜单栏增强」移到了「功能」分组。下方脚本只重绘早期宣传稿。

- Design-v1 原样保存了确认的初稿，共 24 张 PNG 和一份 PDF，含早期迁移入口。
- Promo 用于剪辑的新版设计图，共 27 张 PNG，尺寸为 2040 × 1440。图中的窗口、进程和配置为演示数据。DeskPilot 0.4.0 已按此稿实现原生页面。置顶交互已调整为原尺寸显示，制作该片段时请以新版实录为准。
- [交互设计稿](Promo/DeskPilot-Review.pdf)支持点击侧栏和部分按钮跳转。第 15 页点击「点选窗口」可以进入演示。
- 下方脚本会在本地生成 `Promo/DeskPilot-PNG.zip`，其中包含 27 张设计图。仓库直接提供 [PNG 原图](Promo/PNG)。
- 剪辑置顶片段时，可按 15、25、26、27 顺序使用。图 16 展示保留的进程选择菜单，图 07 展示设置页的窗口列表。

两个目录各自的 SHA256SUMS 用于校验图片和 PDF。在对应目录运行 `shasum -a 256 -c SHA256SUMS` 即可检查。

## 重新出图

在项目根目录运行以下命令会更新 Promo，原始归档不受影响。渲染使用本机的应用图标、系统字体和 SF Symbols，请先[构建 Release 应用](../README.md#本机构建)以生成 `build/release/DeskPilot.app`。生成 PDF 和压缩包需要 Python 环境中已有 reportlab 和 pypdf。

```sh
mkdir -p .build Media/Promo/PNG
cat Media/Promo/Source/{main,select,run}.swift > .build/promodesign.swift
swiftc .build/promodesign.swift -o .build/promodesign
.build/promodesign
python3 Media/Promo/Source/book.py
(cd Media/Promo && shasum -a 256 PNG/*.png DeskPilot-Review.pdf > SHA256SUMS)
```

## 0.5.0 原生界面预览

[99 张原生截图](Native-0.5.0)包含菜单栏三档宽度、指标详情、用电统计、遥控器配置及使用统计等页面。使用示例配置和模拟读数。可在项目根目录重新渲染，仅复制 PNG，不提交渲染目录内的配置文件。

```sh
mkdir -p .build/preview
build/release/DeskPilot.app/Contents/MacOS/DeskPilot --render "$PWD/.build/preview"
cp .build/preview/*.png Media/Native-0.5.0/
bash Media/Guide/Source/thumbnails.sh
```

## 0.4.0 原生界面预览

Native-0.4.0 归档开发期间用独立示例配置渲染的原生窗口，包括浅色、深色、快捷面板和编辑器。保留的预览早于本轮访达诊断和置顶恢复调整。实际系统授权、选窗和置顶动作请以实机录制为准。
## 早期操作动图

[Guide](Guide) 收录 14 段 GIF 和默认打开方式的原生示例图。动画用已有设计稿和本地绘制的指针、菜单、键盘输入模拟操作，不会更改系统设置。GIF 每 160 毫秒取一帧，宽度最多 672 像素，末帧多停留片刻。静态图通过 WebP 缩略图链接到原始 PNG，保留宣传用原图的分辨率。

在 macOS 上安装 Swift、FFmpeg 和 libwebp 后，从项目根目录执行下面的命令。单独更新某段动画时，可在第一条命令后加上文件名，省略扩展名，例如 `03-finder`。

```sh
bash Media/Guide/Source/render.sh
bash Media/Guide/Source/thumbnails.sh
```

[动画脚本](Guide/Source) 复用了 Promo 的 AppKit 绘制函数。更新截图后，请确认画面中的按钮位置和动图指针仍然对应。
