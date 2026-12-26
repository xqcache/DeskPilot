# DeskPilot 功能记录

## 菜单栏快捷面板 · Magic Lamp 神奇效果

**已确认，默认保留。** 该动画参考 KDE Magic Lamp。未经用户明确同意，不得删除、关闭或以普通缩放、透视变形、淡入淡出替代。修复其他模块、重构或重新打包时也要保留。

| 操作 | 预期效果 |
| --- | --- |
| 点击菜单栏图标 | 主卡片从点击位置向下展开。入口先保持窄小，远端先展开，两侧呈连续曲线，最后恢复正常尺寸。 |
| 点击 CPU、GPU、内存或磁盘 | 详情卡片从对应仪表一侧由右向左展开。切换指标时主卡片固定，详情内容平滑切换，无闪烁、跳动或新旧内容重叠。 |
| 再点当前仪表 | 仅详情卡片沿原路径收回，再次展开不闪烁。 |
| 关闭整个面板 | 主卡片和已展开的详情卡片同时反向收回，主卡片缩回菜单栏图标。收起速度为展开的 1.25 倍。 |

主卡片展开 480 毫秒、收起 384 毫秒。详情卡片展开 450 毫秒、收起 360 毫秒。尊重 macOS 的「减弱动态效果」设置。

### 构建和回归检查

- [动画实现](Sources/DeskPilot/QuickWindow.swift) 使用 [Metal 着色器](Resources/Dashboard.metal) 的 `dashboardLamp` 函数。Release 应用包必须包含可加载的 `Contents/Resources/Dashboard.metallib`。
- [构建脚本](build.sh) 优先编译着色器。缺少工具链时只可复用源码、部署目标及校验匹配的缓存。两者均不可用时停止 Release 打包，保留现有安装。仅 Debug 允许工具链缺失时使用简化动画。
- 修改面板、动画或打包逻辑后，运行 [时序测试](Tests/DeskPilotTests/QuickPlacementTests.swift) 和 [窗口交互测试](Tests/DeskPilotTests/QuickWindowSmokeTests.swift)。在 Mac 上检查实际应用包的展开与收起，特别是动画中段的弯曲轮廓。运行 `DESKPILOT_WINDOW_TEST=1 cmake --build --preset release --target check`，交互测试直接加载本次构建的应用资源并对两张卡片做中段轮廓断言。仅核对静态截图或最终窗口尺寸无法验证神奇效果。
