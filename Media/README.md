# DeskPilot 宣传素材

- Design-v1 原样保存了确认的初稿，共 24 张 PNG 和一份 PDF，含早期迁移入口。
- Promo 用于剪辑的新版设计图，共 27 张 PNG，尺寸为 2040 × 1440。图中的窗口、进程和配置为演示数据。DeskPilot 0.4.0 已按此稿实现原生页面。置顶交互已调整为原尺寸显示，制作该片段时请以新版实录为准。
- [交互设计稿](Promo/DeskPilot-Review.pdf)支持点击侧栏和部分按钮跳转。第 15 页点击「点选窗口」可以进入演示。
- 下方脚本会在本地生成 `Promo/DeskPilot-PNG.zip`，其中包含 27 张设计图。仓库直接提供 [PNG 原图](Promo/PNG)。
- 剪辑置顶片段时，可按 15、25、26、27 顺序使用。图 16 展示保留的进程选择菜单，图 07 展示设置页的窗口列表。

两个目录各自的 SHA256SUMS 用于校验图片和 PDF。在对应目录运行 `shasum -a 256 -c SHA256SUMS` 即可检查。

## 重新出图

在项目根目录运行以下命令会更新 Promo，原始归档不受影响。渲染使用本机的应用图标、系统字体和 SF Symbols，需要先构建本地应用。生成 PDF 和压缩包需要 Python 环境中已有 reportlab 和 pypdf。

```sh
mkdir -p .build Media/Promo/PNG
cat Media/Promo/Source/{main,select,run}.swift > .build/promodesign.swift
swiftc .build/promodesign.swift -o .build/promodesign
.build/promodesign
python3 Media/Promo/Source/book.py
(cd Media/Promo && shasum -a 256 PNG/*.png DeskPilot-Review.pdf > SHA256SUMS)
```

## 0.4.0 原生界面预览

Native-0.4.0 归档开发期间用独立示例配置渲染的原生窗口，包括浅色、深色、快捷面板和编辑器。保留的预览早于本轮访达诊断和置顶恢复调整。实际系统授权、选窗和置顶动作请以实机录制为准。
