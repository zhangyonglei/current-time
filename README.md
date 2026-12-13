# Current Time

原生 macOS 多时区时钟。纯 Objective-C + AppKit 手写，无第三方框架、无网络、无后台线程，
默认每秒只做一次按整秒对齐的重绘（隐藏秒并关闭冒号闪烁后降到每分钟一次），追求极低的 CPU / 内存占用与极小的发布体积。

界面参考 `image/image.png`：纯黑背景 + 荧光黄绿等宽字体 + 琥珀色时区标签；
额外加入扫描线、辉光、取景角标、闪烁光标等「黑客终端」细节。

![screenshort](image/image.png)

## 功能

| 需求 | 实现 |
| --- | --- |
| 不使用框架，原生程序 | 仅链接系统 Cocoa / ServiceManagement，单文件可执行程序 |
| 控制 CPU / MEM / 体积 | 显示秒时 1 Hz 对齐重绘；隐藏秒时数字按分钟更新、冒号每秒闪烁（只局部重绘冒号区域），右键 `Set Colon Blink` 选 `Steady` 可回到每分钟刷新；无后台线程；发布包约 236 KB |
| 窗口标题 | `Current Time` |
| 窗口背景 | 默认纯黑 `#000000`；右键菜单可换色并在下次启动恢复 |
| 窗口透明度 | 右键菜单 `Set Window Opacity` 可选 100%–30%；写入 `NSUserDefaults`，下次启动恢复 |
| 日期列 | 默认显示；右键菜单 `Set Date Column` 可 `Show Date` / `Hide Date`，隐藏时页眉只保留 `::`、窗口按内容收窄并持久化 |
| 周几列 | 默认在时间后显示 `Mon` / `Tue` …；右键菜单 `Set Weekday Column` 可 `Show Weekday` / `Hide Weekday`，与日期列互不影响，隐藏时窗口按内容收窄并持久化 |
| 秒显示 | 默认显示秒（`HH:mm:ss`）；右键菜单 `Set Seconds` 可 `Show Seconds` / `Hide Seconds`，隐藏后改为 `HH:mm`、数字按分钟刷新、时与分之间的冒号默认按整秒闪烁（`Set Colon Blink` 可改为常亮）、LIVE 常亮，页眉显示 `SYNC 60s`，窗口按内容收窄并持久化 |
| 文字字型 | 默认使用终端等宽字体（Menlo）；右键菜单 `Set Font Style` 可切换 `Default` / `Helvetica Neue` / `LED` / `7-Segment` / `7-Segment Bar`。Helvetica Neue 用 24pt 粗体数字（Fliqlo 风格），LED 用自绘点阵，7-Segment 用自绘细线七段/十四段数码管，7-Segment Bar 用自绘厚条形七段/十四段数码管（端头 45° 斜切、段间留缝），均不引入第三方字体文件；时间与时区标签跟随所选字型，AM/PM 固定用 Default 的 Menlo-Bold 以保持易读 |
| 12/24 小时制 | 默认 24 小时制；右键菜单 `Set Clock Format` 可切换 `24-Hour` / `12-Hour`，12 小时制显示 `hh:mm(:ss)` + AM/PM |
| AM/PM 位置 | 12 小时制下默认贴在时间左上角；右键菜单 `Set AM/PM Position` 可切到 `Top Right` 右上角，24 小时制下该项置灰 |
| 背景闪烁提醒 | 默认在每小时 15/25/30/45/55/60 分刻度闪烁；也可切换为「从设置时刻起算、每 5–120 分钟一次」的间隔模式（5 分钟递增，两种模式互斥）；右键菜单可总开关、独立勾选闪烁范围（`Window` 整窗背景 / `Edge Glow` 窗口外沿光晕 / `Screen Edge` 屏幕四边向内光晕，可任意叠加）、设置间隔、逐项勾选时刻及自定义闪烁颜色（默认柔和暗绿） |
| 开机自启 | 右键菜单 `Launch at Login` 勾选即加入登录项（macOS 13+ 的 `SMAppService`），再次点击移除；状态由系统登录项维护 |
| 窗口行为 | 始终置顶（floating level）；宽度按内容自适应，左右留白对称，行距紧凑 |
| 窗口位置 | 退出（⌘Q / 关闭窗口）时记录主窗口位置，下次启动恢复到原处；显示器布局变化导致越界时收回到最近的屏幕可见区域 |
| 右键菜单 | 窗口任意位置（含标题栏）右键：`About Current Time` / `Set Window Background` / `Set Window Opacity` / `Set Date Column` / `Set Weekday Column` / `Set Seconds` / `Set Colon Blink` / `Set Font Style` / `Set Clock Format` / `Set AM/PM Position` / `Set Background Flash` / `Launch at Login` |
| 多时区显示 | 默认 CST / UTC / GMT / PST，顺序与标签可配置；不显示 UTC 偏移 |
| 黑客高级感 | 荧光配色、文字辉光、扫描线、四角取景框、闪烁光标、LIVE 指示 |
| 自适应对比度 | 换背景色后按亮度自动加深/提亮文字、扫描线与角标，标题栏外观同步切换 |
| 关于窗口 | 图标、版本号、编译时间、作者 Zhang Yonglei、Copyright，独立自绘窗口（菜单 `About Current Time`） |
| 编译信息自动更新 | 每次 `make build` 自动递增版本号并刷新编译时间 |

## 构建与运行

```bash
make build     # 编译打包 build/CurrentTime.app（版本号自增）
make run       # 构建并启动
make render    # 离屏渲染主窗口、关于窗口与光晕预览（build/preview*.png）
make icon      # 重新生成 assets/CurrentTime.icns（需要 Pillow 与 Xcode 自带 pngcrush）
make test      # 运行时区配置解析测试
make install   # 构建并复制到 /Applications
make clean     # 清理产物
```

要求：Xcode 命令行工具（`xcode-select --install`），macOS 11+（开机自启开关需 macOS 13+）。

## 配置时区

配置为纯文本 `键 = 时区标识符`，`#` 开头为注释，标签自动转大写：

```ini
# 显示标签 = 时区标识符（见 /usr/share/zoneinfo）
CST  = Asia/Shanghai
UTC  = UTC
GMT  = Europe/London
PST  = America/Los_Angeles
```

查找顺序：

1. 环境变量 `CURRENT_TIME_CONFIG=/path/to/zones.conf`
2. 与 `.app` 同级的 `zones.conf`（便携模式）
3. `~/Library/Application Support/CurrentTime/zones.conf`（不存在时自动生成默认配置）

保存后 **1 秒内自动生效**，也可用菜单 `View > Reload Configuration`（⌘R）手动重载。
非法时区标识符会被忽略；全部无效时回退到内置默认时区，界面不会空白。

## 版本与编译时间

- `tools/build.sh` 读取 `.build-number` 并 +1，生成版本号 `1.0.<构建号>`；
- 同时把编译时间写入自动生成的 `src/CTBuildInfo.h`；
- 版本号同步写入 `Info.plist` 的 `CFBundleShortVersionString` / `CFBundleVersion`；
- 关于窗口显示 `v<版本号>` 与 `BUILD <编译时间>`，主窗口不再显示底部信息。

## 图标

`assets/CurrentTime.icns`：黑底霓虹表盘（12 刻度环、经线球体、10:10 指针、琥珀秒针与刻度弧），
与界面同色系。由 `tools/make_icon.py` 用 Pillow 以 2× 超采样绘制，再按 macOS 图标规格生成
16–1024 全尺寸；大尺寸量化为 256 色，并用 Xcode 自带 `pngcrush` 无损重压后回填 icns 内部
PNG 块，最后删掉与 1x 块像素完全相同的 `ic13` / `ic14`（128@2x / 256@2x）重复块，
图标约 **84 KB**（较 `iconutil` 默认输出小一半以上，16–1024 px 的系统渲染逐像素不变）。

## 资源占用

在 Apple Silicon / macOS 27 上实测：

- 发布包 **236 KB**，其中可执行文件 **139 KB**、图标 **84 KB**（`-Oz -flto` + `-Wl,-dead_strip` + `strip -x`，无字体资源）
- 常驻内存：physical footprint 约 **30.5 MB**（每秒刷新时）/ **22.1 MB**（冒号常亮、按分钟刷新时），RSS 随共享库统计方式波动（AppKit 基线）；三者全开的光晕首次触发后约 **35 MB**，之后复用窗口、不再随闪烁次数增长
- 空闲 CPU：显示秒或冒号闪烁（1 Hz）约 **0.5%–0.6%**；冒号常亮、隐藏秒时回到每分钟对齐刷新，平均 **≈0.0%**
- 闪烁开销：整窗背景约 7 ms/次、窗口外沿光晕约 7 ms/次、屏幕边缘光晕约 8 ms/次、三者同开约 15 ms/次（6 帧合计）；光晕只在颜色或尺寸变化时重绘，按 5 分钟间隔折算平均 CPU **<0.01%**
- 优化措施：格式化器固定 UTC 后按各时区偏移平移时间（不再每帧重设时区触发 ICU 重建），LED 点阵掩码按字符串缓存、局部重绘时跳过裁剪区外的点；离屏单帧耗时 Default 2.03 → 1.25 ms、LED 4.95 → 1.59 ms、7-Segment 1.75 → 1.02 ms
- 窗口被完全遮挡、最小化或隐藏时暂停刷新，CPU 降至 **0.0%**，恢复可见后立即重绘并继续
- 启动到主窗口出现在屏幕约 **220 ms**（进程入口前约 28 ms，`NSApplication` 初始化约 88 ms，窗口构建与上屏约 90 ms）
- 无第三方库、无网络请求、无后台线程

## 目录结构

```
src/
  main.m           应用入口、窗口/菜单、配置热重载、按秒对齐定时器、离屏渲染
  CTClockView.h/m  主窗口自绘界面（时区行、页眉、扫描线、角标）
  CTGlowView.h/m   窗口外沿与屏幕四边光晕（透明覆盖窗口内绘制渐隐光带）
  CTAboutView.h/m  关于窗口（图标、版本、编译时间、作者、版权）
  CTZones.h/m      时区配置解析与默认配置
  CTBuildInfo.h    构建时自动生成（版本号 / 编译时间 / 作者 / Copyright）
tests/
  CTZonesTests.m   配置解析测试
assets/
  CurrentTime.icns 应用图标（16–1024 全尺寸）
tools/
  build.sh         版本自增、生成头文件、编译、打包、ad-hoc 签名
  make_icon.py     图标生成与 pngcrush 无损压缩脚本（Pillow）
```

## 说明

- 主窗口只显示各时区时间；作者、版权、编译时间与版本号都在 `About Current Time`（⌘W 或 Esc 关闭）。
- 右键窗口任意位置（含标题栏）可打开 `About Current Time`、`Set Window Background`、`Set Window Opacity`、`Set Date Column`、`Set Weekday Column`、`Set Seconds`、`Set Colon Blink`、`Set Font Style`、`Set Clock Format`、`Set AM/PM Position`、`Set Background Flash` 或 `Launch at Login`；背景子菜单可选 `Default Black` 或 `Choose Color…` 调出系统取色器，透明度子菜单可选 100%、90% … 30%，日期列子菜单可选 `Show Date` / `Hide Date`，周几列子菜单可选 `Show Weekday` / `Hide Weekday`，秒子菜单可选 `Show Seconds` / `Hide Seconds`，冒号子菜单可选 `Blink` / `Steady`，字体子菜单可选 `Default` / `Helvetica Neue` / `LED` / `7-Segment` / `7-Segment Bar`，时钟格式子菜单可选 `24-Hour` / `12-Hour`，AM/PM 位置子菜单可选 `Top Left` / `Top Right`，闪烁子菜单可开关 `Enable Flash`、用 `Set Flash Area` 独立勾选 `Window` / `Edge Glow` / `Screen Edge`、用 `Set Interval` 选择 `Off` / `5`–`120 Minutes`、按 `05`–`60` 的 5 分钟刻度勾选提醒时刻（含 `Select All` / `Clear All`），并用 `Set Flash Color` 选 `Default` 或 `Choose Color…`。
- 背景色写入 `NSUserDefaults`（`CTWindowBackgroundColor`），重启后自动恢复；`Default Black` 清除该项。
- 透明度写入 `NSUserDefaults`（`CTWindowOpacity`，0.3–1.0），重启后自动恢复；选择 100% 时清除该项，菜单中当前档位带勾选标记。
- 日期列默认显示，可隐藏；隐藏时时间列接管日期列位置、页眉只保留 `::`（`TIMEZONE MATRIX` 文案隐藏）、窗口按内容收窄并保持居中。状态写入 `NSUserDefaults`（`CTShowsDateColumn`），选择 `Show Date` 时清除该项。
- 周几列默认显示在时间之后、时区标签之前（`Mon` / `Tue` / …，按其所在时区的当地星期），可独立隐藏；隐藏时窗口收窄约 33pt 并保持居中。状态写入 `NSUserDefaults`（`CTShowsWeekday`），选择 `Show Weekday` 时清除该项。
- 秒默认显示（`HH:mm:ss`），可独立隐藏；隐藏后时间改为 `HH:mm`，数字按整分刷新、时与分之间的冒号默认按整秒闪烁（`Set Colon Blink` 可选 `Blink` / `Steady`，显示秒时该子菜单置灰），`LIVE` 常亮、页眉 `SYNC 60s`，窗口按行内容收窄（12 小时制约 52pt）并保持居中。状态写入 `NSUserDefaults`（`CTShowsSeconds`），选择 `Show Seconds` 时清除该项。
- 冒号闪烁默认开启（`Blink`）：隐藏秒时每秒只把冒号所在窄条标脏重绘，整行文字仍按完整字符串排版，不产生字距或点阵相位漂移。选 `Steady` 后冒号常亮，刷新回到每分钟一次，空闲 CPU 降至 ≈0.0%；关闭状态写入 `NSUserDefaults`（`CTColonBlinkDisabled`），选 `Blink` 时清除该项。
- 时间与时区标签默认使用 Menlo 终端等宽字体；`Set Font Style` 可切换为 `Helvetica Neue`（24pt 粗体、接近 Fliqlo 屏保的方形数字）、`LED`（把 Menlo 字形栅格化成点矩阵后逐点绘制）、`7-Segment`（自绘细线七段/十四段数码管：数字用七段，字母用十四段，线段粗细为 0.105×字号）或 `7-Segment Bar`（同样的七段/十四段骨架，但用填充厚条绘制：段厚约 0.22×字宽，端头 45° 斜切，相邻段之间留细缝，更接近实体 LED 数码管）。AM/PM 固定使用 `Default` 的 Menlo-Bold 8.5pt 正常文字渲染，避免 LED / 数码管下难以区分 AM 与 PM；四种特殊字型都不引入第三方字体文件。切换后窗口按新字型重新收窄/加宽并保持居中；状态写入 `NSUserDefaults`（`CTFontStyle`，0 默认 / 1 Helvetica Neue / 2 LED / 3 7-Segment / 4 7-Segment Bar），选择 `Default` 时清除该项。
- 时钟默认 24 小时制；切换到 12 小时制后时间改为 `hh:mm(:ss)`，小号 `AM` / `PM` 贴在时间的左上角（默认）或右上角。状态写入 `NSUserDefaults`（`CTUses12HourClock`），切回 `24-Hour` 时清除该项。
- AM/PM 位置默认左上角；选择 `Top Right` 后写入 `NSUserDefaults`（`CTAmpmAtRight`），选择 `Top Left` 时清除该项。24 小时制下 AM/PM 不显示，该子菜单的两项置灰。
- 背景闪烁默认开启，两种互斥模式：① 具体时刻——每小时 `15 / 25 / 30 / 45 / 55 / 60` 分（`60` 与 `00` 同义）触发；② 时间间隔——从右键设置那一刻起算，每 `5–120` 分钟（5 分钟递增，最小 5 分钟）触发一次，重启后按原起算时刻续算。触发时按 `Set Flash Area` 勾选的范围连闪 3 次（默认只勾 `Window` 整窗背景；可再加勾 `Edge Glow` 窗口外沿光晕、`Screen Edge` 屏幕四边向内光晕，三者可任意叠加），单帧 0.14s、总时长约 0.84s；窗口不可见时不计，也不影响秒/分的刷新节奏。
- 闪烁范围写入 `NSUserDefaults`（`CTFlashArea` 位掩码：1 整窗 / 2 外沿光晕 / 4 屏幕边缘），默认只勾 `Window` 时清除该项。`Edge Glow` 由透明覆盖窗口绘制：只在窗口外扩 10pt 内渐隐，并在窗口轮廓内侧压一圈亮边，紧贴窗口边缘；`Screen Edge` 用四条 44pt 深、点击穿透的透明边条窗口从屏幕四周向内渐隐（层级高于菜单栏，跟随主窗口所在屏幕）。两者都无阴影、只在闪烁帧出现，颜色跟随 `Set Flash Color`。
- 闪烁默认使用柔和的暗绿底色（不再全屏反相成纯黑/荧光绿），文字按该背景自适应对比度；`Set Flash Color` 里 `Choose Color…` 可自定义切换背景，选 `Default` 恢复柔和默认色。自定义色写入 `NSUserDefaults`（`CTFlashColor`）。
- 具体时刻组合写入 `NSUserDefaults`（`CTFlashMinutes`，与默认组合相同时清除该项）；间隔模式写入 `CTFlashIntervalMinutes` 与起算时刻 `CTFlashIntervalStart`。开启间隔会自动清空具体时刻，勾选任一刻度或 `Select All` 会自动关闭间隔（`Off`）；关闭总开关写入 `CTFlashDisabled`。
- 复现闪烁帧可执行 `CurrentTime --render out.png --render-flash`，单独检查窗口外沿光晕用 `CurrentTime --render-glow glow.png`、屏幕边缘光晕用 `CurrentTime --render-screen-glow screen-glow.png`（均供自检/截图，正常启动时忽略这些参数）。
- 开机自启为右键菜单 `Launch at Login` 单项开关：勾选后经 `SMAppService` 注册为登录项，再次点击移除；若系统要求确认，会打开「系统设置 > 通用 > 登录项」。状态跟随系统（启用或被要求确认时显示勾选），macOS 13 以下不显示该项。
- 文字、扫描线、角标按背景相对亮度自动调整明暗（时间/日期/标签对比度目标 ≥ 4.5:1），浅色底关闭辉光；标题栏外观同步在深色/浅色间切换。
- 主窗口页眉左侧为 `:: TIMEZONE MATRIX`（右移 12pt 避开左上角标），右侧为 `● LIVE / SYNC 1s`（隐藏秒时为 `SYNC 60s`），不再显示 `CURRENT TIME`；隐藏日期列时左侧只保留 `::`。当完整页眉比时间行宽（例如隐藏秒时）时，左侧自动收为 `::`，窗口宽度改由时间行决定，右侧只保留 18pt 设计留白；重新显示秒后恢复完整页眉。
- 主窗口始终置顶，并随配置的标签长度与时区数量自动调整宽高（默认 4 个时区约 355×169pt，左右各 18pt 对称留白；隐藏日期列约 258pt，日期与周几都隐藏约 224pt，三者全隐藏约 200pt）。
- 主窗口位置写入 `NSUserDefaults`（`CTWindowOrigin`，窗口左下角坐标），退出时（⌘Q 或关闭窗口）记录、下次启动恢复；首次启动仍居中。若上次所在的外接屏已断开或位置越界，按与窗口重叠面积最大的屏幕收回到可见区域内（避开菜单栏与 Dock），不会把窗口留在屏幕外。
- 紧凑排版：默认时间 22pt（Helvetica Neue 与两种 7-Segment 字型下为 24pt）、日期/周几 12.5pt、时区标签 14pt（7-Segment 字型下 15pt）、序号 9pt，行高 27pt；页边距 18/14pt，角标 12pt；窗口禁止手动缩放以保持排版。
- 刷新跟随窗口可见性：窗口完全被遮挡、最小化或隐藏（`NSWindowOcclusionState` 不含 visible）时停掉定时器，不再重绘；重新可见或应用回到前台时立即重绘并按当前节奏续接（显示秒 / 冒号闪烁为 1 秒，冒号常亮为 1 分钟）。
- 时区数据来自系统 zoneinfo，DST 切换由系统时区规则自动处理。
- 采用随背景亮度自适应的标题栏外观（深色底用深色外观，浅色底用浅色外观）；标题仍为 `Current Time`。
- 使用 ad-hoc 签名，本机可直接运行；分发到其他机器需自行签名/公证。
