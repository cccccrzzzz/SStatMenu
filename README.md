<p align="center">
  <img src="Docs/Images/app-icon.png" alt="" width="88">
</p>
<h1 align="center">S Stat Menu</h1>
<p align="center">在 Mac 菜单栏看实时读数，点开仪表，回看最近一分钟。</p>
<p align="center">
  <a href="https://github.com/cccccrzzzz/SStatMenu/releases/latest">下载最新版</a> ·
  <a href="#安装">Homebrew 安装</a> ·
  <a href="#指标口径">指标口径</a> ·
  <a href="#从源码构建">从源码构建</a>
</p>

<p align="center">
  <img src="Docs/Images/cpu-light.png" width="43%" alt="浅色玻璃表盘显示 CPU 使用率、热状态和最近一分钟的变化">
  <img src="Docs/Images/memory-dark.png" width="43%" alt="深色玻璃表盘并排显示内存用量曲线与逐次压力记录">
</p>
<p align="center"><sub>CPU 使用率与内存压力 · 原生面板预览，读数使用示例数据</sub></p>

把最关心的数字留在菜单栏。需要排查卡顿时，点开面板看 CPU 峰值、内存压力、上下行速率和系统盘空间。想知道是哪个进程在忙，点右下角就能打开「活动监视器」。

## 安装

发布包适用于 **Apple Silicon · macOS 26 或更高版本**。使用 [Homebrew](https://brew.sh/zh-cn/) 安装后，在「应用程序」中打开 **S Stat Menu**。

```sh
brew install --cask cccccrzzzz/tap/sstatmenu
```

也可以从 [GitHub Releases](https://github.com/cccccrzzzz/SStatMenu/releases/latest) 下载应用 ZIP，解压后将 `S Stat Menu.app` 拖入「应用程序」。通过 Homebrew 安装的版本可用 `brew upgrade --cask cccccrzzzz/tap/sstatmenu` 更新。

> 发布包使用本地临时签名（ad hoc），尚未经 Apple 公证。若首次启动时 macOS 提示无法验证开发者，请先核对下载来源。确认可信后，可按 [Apple 的说明](https://support.apple.com/zh-cn/102445) 前往「系统设置 → 隐私与安全性」，点「仍要打开」。

## 看懂仪表

首次打开后，在菜单栏找仪表图标和 CPU 读数。S Stat Menu 没有 Dock 图标，也不会自行添加到登录项。点按图标展开面板，底部四个按钮可以切换指标。右键点按菜单栏图标可退出。

| 页面 | 看哪里 |
| --- | --- |
| CPU | 表盘外缘的三角指向当前使用率。曲线下方列出窗口内平均值、峰值和逻辑核心数。 |
| 内存 | 上方曲线表示用量，下方每一格代表一次系统压力采样。银灰、琥珀、红色分别对应正常、警告、严重，格子的高度也随等级变化。 |
| 下载 | 实线是下载，虚线是上传。量程随当前时间窗口的上下行峰值调整，两条曲线共用一套刻度。 |
| 系统盘 | 查看启动卷的已用空间、可用空间与总容量。与 CPU 和内存占用一样，量程固定在 0 到 100%。 |

把指针移到曲线上即可查看对应时刻的读数。历史窗口从 10 秒逐步展开至 60 秒。刚启动、唤醒或切换刷新间隔时，CPU 和网络需要两次采样才能算出差值。暂时缺少的读数显示为横线，曲线会在相应位置留空。

### 表盘、标尺和菜单栏

<p align="center">
  <img src="Docs/Images/silver-ruler-network-light.png" width="43%" alt="浅色雾银水平标尺，实线和虚线分别显示下载与上传速率">
  <img src="Docs/Images/silver-ruler-disk-dark.png" width="43%" alt="深色雾银水平标尺显示系统盘空间">
</p>
<p align="center"><sub>网络与系统盘 · 雾银标尺，读数使用示例数据</sub></p>

点右上角的调节按钮更改偏好。所有设置都保存在本机。

- **菜单栏**可选仅图标、CPU 使用率、内存压力、内存占用或下载速率。首次展开时会显示对应页面。仪表、圆环和短柱三种图标可选，前两种在显示百分比时会随读数变化。
- **面板**可将弧形表盘或水平标尺与玻璃、雾银两种材质自由搭配，深浅外观跟随系统。开启「减少透明度」时使用实底，关闭后恢复所选材质。
- **刷新间隔**可选 1、2 或 5 秒，默认每 2 秒更新一次。

## 指标口径

内存占用高时，先看同一时刻的压力条。占用反映用了多少内存，压力反映系统满足进程内存需求的情况。S Stat Menu 直接读取 [macOS 内核的压力等级](https://github.com/apple-oss-distributions/xnu/blob/main/bsd/kern/kern_memorystatus_notify.c)。记录按采样时刻分格，因此短暂的变化可能落在两次采样之间。详见 [Apple 对内存压力的说明](https://support.apple.com/zh-cn/guide/activity-monitor/actmntr1004/mac)。

| 指标 | 数据来源与计算方法 |
| --- | --- |
| CPU | 通过 Mach 读取所有核心的累计计时，计算相邻样本间非空闲时间的比例。热状态取自系统。 |
| 内存压力 | 读取 `kern.memorystatus_vm_pressure_level`。读取失败或遇到未知标志时，相应采样点留空。 |
| 内存用量 | 匿名页扣除可清除页，再加有线页和压缩器实际占用。压缩量已计入已用内存。交换空间取自 `vm.swapusage`，单独列出。容量以 1024 进位。 |
| 网络 | 统计启用的 `en` 系列接口，包括 Wi-Fi 和有线连接。包含局域网流量，跳过隧道、回环等接口以减少重复计数。字节速率以 1000 进位。 |
| 系统盘 | 以启动卷 `statfs` 的可用块与总块数计算占用，容量以 1000 进位。系统可清理空间可能使访达显示不同的可用容量。 |

**隐私**　采样在本机后台串行执行，只读系统计数器，不读取网络内容，也不向服务器发送数据。历史记录仅保留在内存中，睡眠时暂停，唤醒后重新采样。玻璃效果由 macOS 绘制，无需屏幕录制或管理员权限。

## 从源码构建

需要 Swift 6.2 或更高版本和 macOS 26 或更新的 SDK。项目使用 SwiftUI 和 AppKit，无第三方依赖。在仓库根目录运行下列命令。

```sh
swift test
bash Scripts/build.sh
open "dist/S Stat Menu.app"
```

打包脚本会生成图标，对本机构建的应用执行 ad hoc 签名并校验。成品位于 `dist/`。

<details>
<summary>检查弹窗交互和生成界面预览</summary>

在图形会话中运行。第一条命令检查弹窗尺寸、关闭与重开、菜单栏图标尺寸和模板属性。第二条在调试弹窗中连续点击 48 次，覆盖每个按钮的中间和两侧，并确认重开后仍显示最后选中的指标。检查期间请保持弹窗打开。

```sh
swift run SStatMenu --check-popover
swift run SStatMenu --check-switches -statusMode pressure -panelStyle ruler -seconds 1
```

下列命令采集本机读数，渲染两种材质、两种布局的深浅色预览、设置页和菜单栏图标，输出至 `.build/panels/`。雾银文件以 `silver-` 开头。去掉 `--full-history` 可以缩短等待时间。离屏预览使用中性底色，不会截取其他窗口。

```sh
swift run SStatMenu --check-panel --full-history
```

</details>

---

[查看其他 Mac 小工具及安装说明](https://github.com/cccccrzzzz/homebrew-tap)
