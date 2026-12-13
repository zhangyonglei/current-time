# Current Time — 项目规则与验收点

原生 macOS 多时区时钟。以下为累计需求与实现约定，后续改动须同时满足。

## 1. 技术约束

- 纯原生程序：Objective-C + AppKit / CoreGraphics，单可执行文件；不使用任何第三方框架、库或运行时（登录项使用系统 `ServiceManagement`）。
- 严格控制 CPU、内存与发布体积：定时器在显示秒 / 冒号闪烁时按整秒对齐，隐藏秒且冒号常亮时按整分对齐；冒号闪烁时只局部重绘冒号区域；无后台线程、无网络、无字体资源。
- 发布包约 252 KB（二进制约 122 KB + 图标约 112 KB，`-Oz -flto` 编译；图标经 pngcrush 无损重压），physical footprint 约 30.5 MB（每秒刷新）/ 21.8 MB（冒号常亮），窗口不可见时 CPU 0.0%；显示秒或冒号闪烁空闲 CPU 约 0.5%–0.6%，冒号常亮平均 ≈0.0%；启动到窗口上屏约 220 ms。
- 使用 Xcode 命令行工具构建，打包为 `build/CurrentTime.app`，ad-hoc 签名，可安装到 `/Applications`。
- 每次构建程序时，都针对 CPU、内存使用进行优化

## 2. 主窗口

- 标题 `Current Time`；窗口背景默认纯黑 `#000000`，可经右键菜单改色；不可手动缩放；始终置顶（`NSFloatingWindowLevel`，layer 3）；应用失活时仍保持可见。
- 刷新跟随窗口可见性：`NSWindowOcclusionState` 不含 visible（完全被遮挡 / 最小化 / 隐藏）时停掉定时器，`handleTick` 也不再自续；重新可见或回到前台时立即重绘并按当前节奏续接（显示秒 / 冒号闪烁 1 秒，冒号常亮 1 分钟）。
- 右键菜单：窗口任意位置（含标题栏）右键弹出 `About Current Time`、`Set Window Background`、`Set Window Opacity`、`Set Date Column`、`Set Weekday Column`、`Set Seconds`、`Set Colon Blink` 与 `Launch at Login`；背景子菜单含 `Default Black` 与 `Choose Color…`（系统 `NSColorPanel`），透明度子菜单含 100%、90% … 30% 预设档位，日期列子菜单含 `Show Date` / `Hide Date`，周几列子菜单含 `Show Weekday` / `Hide Weekday`，秒子菜单含 `Show Seconds` / `Hide Seconds`，冒号子菜单含 `Blink` / `Steady`，当前选项均带勾选标记。
- `Launch at Login` 为单项开关：勾选经 `SMAppService.mainAppService` 注册登录项，再次点击移除；`Enabled` 或 `RequiresApproval` 均显示勾选，注册后若需用户确认则打开「系统设置 > 通用 > 登录项」；注册/移除失败弹 `NSAlert`，不做静默处理。macOS 13 以下不添加该项。
- 背景色写入 `NSUserDefaults`（`CTWindowBackgroundColor`，sRGB 四分量），启动时恢复；`Default Black` 清除该项。
- 窗口透明度经 `NSWindow.alphaValue` 应用，范围 0.3–1.0；值写入 `NSUserDefaults`（`CTWindowOpacity`），启动时恢复，选 100% 时清除该项。
- 日期列默认显示，可经右键菜单隐藏；隐藏时时间列接管日期列位置、页眉只保留 `::`（`TIMEZONE MATRIX` 文案隐藏）、窗口宽度按内容收窄（默认三者全开 355 → 隐藏日期 258pt → 再隐藏周几 224pt → 再隐藏秒约 200pt）并保持中心。状态写入 `NSUserDefaults`（`CTShowsDateColumn`），选 `Show Date` 时清除该项。
- 周几列默认显示，位于时间之后、时区标签之前（`Mon` / `Tue` / …，按该行时区的当地星期，`EEE` + `en_US_POSIX`）；与日期列互不联动，可独立经右键菜单隐藏。隐藏时窗口按内容收窄约 33pt 并保持中心。状态写入 `NSUserDefaults`（`CTShowsWeekday`），选 `Show Weekday` 时清除该项。
- 秒默认显示（`HH:mm:ss`）；可经右键菜单隐藏，隐藏后改为 `HH:mm`、数字按整分刷新、时与分之间的冒号默认按整秒闪烁（`Set Colon Blink` 可改 `Steady`，显示秒时置灰；`CTColonBlinkDisabled`）（`LIVE` 圆点常亮、页眉 `SYNC 60s`）并收窄窗口。状态写入 `NSUserDefaults`（`CTShowsSeconds`），选 `Show Seconds` 时清除该项。
- 对比度自适应：按背景相对亮度（WCAG 分界 0.179）决定加深或提亮；时间/日期/标签目标 ≥ 4.5:1，序号/页眉等次要文字 ≥ 3.5:1；浅色底停用文字辉光、扫描线转深色；窗口 `appearance` 同步 `Aqua` / `DarkAqua`。
- 页眉：左侧 `:: TIMEZONE MATRIX`（整体右移 12pt，避免与左上角取景框相贴），右侧 `● LIVE / SYNC 1s`（隐藏秒时为 `SYNC 60s`）；不再显示 `CURRENT TIME`；隐藏日期列时左侧只保留 `::`，`TIMEZONE MATRIX` 文案隐藏。
- 每行内容：序号、日期、时间、周几、时区标签。不显示 `UTC±hh:mm` 偏移；不显示作者、Copyright、编译时间、版本号等底部信息。
- 排版基准：时间 22pt、日期 12.5pt、周几 12.5pt（日期色，位于时间后 10pt）、时区标签 14pt、序号 9pt；行高 27pt，行间只留约 1pt 空隙；页边距 18/14pt，四角取景框 12pt。
- 尺寸自适应：宽度 = 行内容宽度 + 左右各 18pt 对称留白；高度由时区行数决定（默认 4 行约 355×169pt）。标签变长、时区增减或日期/周几/秒显隐时自动调整，并保持窗口中心位置。
- 窗口位置记忆：退出时（⌘Q 经 `applicationWillTerminate`、关闭窗口经 `windowWillClose`）把主窗口左下角写入 `NSUserDefaults`（`CTWindowOrigin`，两个数）；启动时在尺寸自适应之后恢复，首次启动仍居中。恢复时按与窗口重叠面积最大的屏幕做越界校正：外接屏断开或位置越界则收回到该屏 `visibleFrame` 内（避开菜单栏 / Dock），不会把窗口留在屏幕外。偏好里手写的字符串数值同样接受。
- 视觉风格：荧光黄绿时间 + 琥珀色时区标签、文字辉光、细扫描线、四角取景框、`LIVE` 闪烁指示，参考 `image/image.png`。

## 3. 时区配置

- 纯文本格式 `显示标签 = 时区标识符`，`#` 开头为注释；标签自动转大写，无效标识符忽略。
- 默认配置：`CST = Asia/Shanghai`、`UTC = UTC`、`GMT = Europe/London`、`PST = America/Los_Angeles`。
- 查找顺序：环境变量 `CURRENT_TIME_CONFIG` → `.app` 同级 `zones.conf` → `~/Library/Application Support/CurrentTime/zones.conf`（不存在时自动生成默认配置）。
- 保存后 1 秒内自动热重载；菜单 `View > Reload Configuration`（⌘R）可手动重载。全部条目无效时回退默认配置。
- 标签长度与行数变化时，主窗口随之调整宽高，左右留白保持对称。

## 4. About 窗口

- 入口：菜单 `Current Time > About Current Time`；自绘窗口，与主界面同风格（纯黑、扫描线、角标、辉光），同样置顶。
- 内容：应用图标、`CURRENT TIME`、`TIMEZONE MONITOR`、`v<版本号>`、`BUILD <编译时间>`、`作者 Zhang Yonglei`、`Copyright © 2026 Zhang Yonglei`。
- 关闭：Esc 或 ⌘W；窗口固定尺寸 420×300pt。

## 5. 图标

- `assets/CurrentTime.icns`：黑底霓虹表盘（12 刻度、经线球体、10:10 指针、琥珀秒针与外弧），16–1024 全尺寸，大尺寸 256 色量化控制体积。
- 由 `tools/make_icon.py` 生成（`make icon`，需要 Pillow）；构建时复制为 `Contents/Resources/AppIcon.icns` 并写入 `CFBundleIconFile=AppIcon`。

## 6. 构建、版本与安装

- `make build`：读取 `.build-number` 自增，生成版本号 `1.0.<n>`；同时把编译时间写入 `src/CTBuildInfo.h` 和 `Info.plist`（`CFBundleVersion`）。
- 版本号与编译时间展示在 About 窗口，主窗口不显示；每次编译自动刷新。
- 常用命令：`make build` / `make run` / `make render`（主窗口 + About 预览）/ `make icon` / `make test` / `make install` / `make clean`。
- 构建完成后默认安装覆盖 `/Applications/CurrentTime.app` 并启动；停掉正在运行的旧实例时需在回复中说明。

## 7. 验证

- `make test`：时区配置解析（注释、空行、非法时区、顺序、默认回退）全部通过。
- `make render`：离屏渲染 `build/preview.png`（主窗口）与 `build/preview-about.png`（About），可用 `--render` / `--render-about` 单独调用。
- 运行状态核对：`CGWindowList` 读取窗口层级（应为 3）与尺寸；`top -l N -s 2 -pid` 采样 CPU / RSS，`vmmap -summary` 读 physical footprint。
- 刷新与可见性核对：`System Events` 把进程 `visible` 置 false 后 CPU 应为 0.0%，恢复 true 后回到约 0.7% 并继续走秒。
- 启动耗时核对：外部脚本记录 `Process.run()` 到 `CGWindowList` 出现主窗口的间隔（约 220 ms，5 次中位数）；需要分阶段数据时临时在 `main` / `applicationDidFinishLaunching` 打时间戳，测完移除。
- 像素级核对：预览中左右文字留白应相等（@2x 各 48px，即 24pt）；当前为 18pt 留白，@2x 各 36px。

## 8. 变更记录（2026-12-04）

- 去掉每行 UTC 偏移与主窗口底部作者/版权/构建/版本信息，后者迁入 About 窗口。
- 主窗口改为始终置顶、紧凑布局；移除 `CURRENT TIME`，保留 `:: TIMEZONE MATRIX`。
- 时间字号 36 → 28 → 24pt，行高 36 → 30pt；宽度按内容自适应，左右留白对称（默认约 376×196pt）。
- 新增应用图标（icns）与 `make icon`；新增 About 自绘窗口与 `--render-about` 预览。

## 9. 变更记录（2026-12-05）

- 新增右键菜单（窗口任意位置，含标题栏）：`About Current Time`、`Set Window Background`（`Default Black` / `Choose Color…`）。
- 窗口背景支持取色并持久化到 `NSUserDefaults`；启动时恢复，`Default Black` 可清除。
- 新增背景亮度自适应配色：文字/扫描线/角标按对比度目标自动调整，浅色底关闭辉光，标题栏外观同步切换。
- 新增右键菜单 `Set Window Opacity`：100%–30% 预设档位，`alphaValue` 即时生效并持久化到 `NSUserDefaults`（`CTWindowOpacity`），启动时恢复，当前档位显示勾选。
- 新增右键菜单 `Set Date Column`：`Show Date` / `Hide Date` 切换日期列，隐藏时页眉只保留 `::`（`TIMEZONE MATRIX` 文案隐藏）、窗口按内容收窄（376→260pt）并保持居中；状态持久化到 `NSUserDefaults`（`CTShowsDateColumn`），默认显示。

## 10. 变更记录（2026-12-06）

- 每行在时间之后、时区标签之前新增周几（`Mon` / `Tue` / …，按其所在时区计算当地星期），字号 14pt、用日期色。
- 新增右键菜单 `Set Weekday Column`：`Show Weekday` / `Hide Weekday`，与日期列独立；隐藏时窗口收窄约 40pt 并保持居中，状态持久化到 `NSUserDefaults`（`CTShowsWeekday`），默认显示、选 `Show Weekday` 时清除该项。
- 默认 4 时区窗口宽度 376 → 416pt（高度不变）；隐藏日期列 300pt，日期与周几都隐藏 260pt。

## 11. 变更记录（2026-12-06）

- 整体排版收紧：页边距 24/18 → 18/14pt，行高 30 → 27pt，页眉高 22 → 20pt、间距 10 → 7pt，底边 8 → 6pt；日期偏移 36 → 28pt，日期/周几/标签间距 26/13/18 → 16/10/14pt。
- 字号下调：时间 24 → 22pt，日期与周几 14 → 12.5pt，时区标签 15.5 → 14pt，序号 9.5 → 9pt；辉光半径 7 → 6pt，角标 14 → 12pt。默认 4 时区窗口 416×196 → 355×169pt。
- 新增右键菜单 `Set Seconds`：`Show Seconds` / `Hide Seconds` 切换 `HH:mm:ss` 与 `HH:mm`，隐藏时窗口收窄约 29pt 并保持居中；状态持久化到 `NSUserDefaults`（`CTShowsSeconds`），默认显示、选 `Show Seconds` 时清除该项。刷新频率仍为 1 Hz。

## 12. 变更记录（2026-12-06）

- 新增右键菜单 `Launch at Login`：经系统 `ServiceManagement` 的 `SMAppService` 注册/移除登录项，勾选状态跟随系统（`Enabled` / `RequiresApproval`）；需确认时打开登录项设置，失败弹窗提示。
- 构建链接 `ServiceManagement` 系统框架（仍无第三方依赖）；macOS 13 以下隐藏该菜单项。

## 13. 变更记录（2026-12-06）

- 资源审核实测：可见空闲 CPU 0.6%–0.8%（每次 1 Hz 整窗刷新约 7 ms，与重绘面积无关）；RSS 33 MB / footprint 35 MB；冷启动到窗口上屏约 220 ms（`NSApplication` 初始化 88 ms、窗口构建与上屏 90 ms）。
- 新增窗口不可见时停表：监听 `NSWindowDidChangeOcclusionStateNotification`，不可见时 invalidate 定时器且 `handleTick` 不再自续，重新可见时立即重绘并续接；实测隐藏时 CPU 0.0%。
- 尝试过只重绘 LIVE 圆点（`setNeedsDisplayInRect`）以降低 CPU，实测无可测收益（窗口级刷新成本恒定），已回退，仅保留停表优化；启动阶段无低风险可压缩项。

## 14. 变更记录（2026-12-06）

- 隐藏秒时改为按整分对齐刷新：`scheduleNextTick` 依据 `showsSeconds` 取 1 s / 60 s 步长；`Set Seconds` 切换时重排定时器；页眉状态文案同步为 `SYNC 1s` / `SYNC 60s`，隐藏秒时 LIVE 圆点常亮。
- 实测：隐藏秒可见空闲 CPU 平均 ≈0.0%（整分一次短峰值），RSS 约 22–28 MB；tick 日志确认只在 `13:46:00` 触发一次、无每秒刷新。
- 窗口宽度随之调整：隐藏秒由 326 → 333pt（`SYNC 60s` 页眉变宽，成为宽度下限）。

## 15. 变更记录（2026-12-06）

- 体积优化：编译由 `-O2` 改为 `-Oz`，可执行文件 120 → 104 KB；`make icon` 在生成 iconset 后用 Xcode 自带 `pngcrush -brute` 无损重压，并回填 icns 内部被 `iconutil` 重新编码变大的 PNG 块，图标 247 → 112 KB、发布包 384 → 236 KB。
- 无损校验：10 个图标尺寸、`sips` 解码结果与主窗口/About 离屏渲染均逐像素一致；`make test` 全过。
- 复测：显示秒空闲 CPU 约 0.3%–0.4%，隐藏秒 0.0%（窗口不可见 0.0%）；RSS / footprint 约 27–30 MB，无回退。

## 16. 变更记录（2026-12-06）

- 新增右键菜单 `Set Font Style`：`Default` / `Helvetica Neue` / `LED` / `7-Segment`，作用于时间与时区标签；AM/PM 固定用 `Default` 的 Menlo-Bold 8.5pt，日期与周几保持 Menlo。
- `Default` 沿用 Menlo 22pt；`Helvetica Neue` 用 `HelveticaNeue-Bold` 24pt（Fliqlo 风格方形数字）；`LED` 把 Menlo 字形栅格化成点阵后逐点绘制；`7-Segment` 为自绘七段/十四段数码管（数字七段、字母十四段，时间 24pt、标签 15pt），三者都不引入任何字体文件。
- 状态写 `NSUserDefaults`（`CTFontStyle`：0 默认 / 1 Helvetica Neue / 2 LED / 3 7-Segment），选 `Default` 时清除；切换后按新字型重新收窄/加宽并保持居中。24 小时+秒下 Default 与 LED 为 355pt，Helvetica Neue 约 347–349pt，7-Segment 356pt。
- 验证：临时 ObjC 自检确认四个菜单项 tag/勾选与持久化正确、越界值回落默认；四种字型离屏渲染经 Vision OCR 均能识别时间；LED 单帧约 6.2 ms、Default/Helvetica 约 1.8 ms，1 Hz 刷新下开销可忽略。

## 17. 变更记录（2026-12-06）

- 隐藏秒后时间行变窄，完整页眉（`:: TIMEZONE MATRIX` + `● LIVE / SYNC 60s`）会比行内容宽；现在页眉完整文案放不下时左侧自动收为 `::`，窗口宽度改由时间行决定，右侧只保留 18pt 设计留白。12 小时制隐藏秒窗口 333 → 315pt，24 小时制隐藏秒约 310pt；重新显示秒后恢复完整页眉。
- 高度仍由时区行数决定（行高 27pt + 页边距 / 页眉），不含多余纵向空白；宽度不再由 `TIMEZONE MATRIX` 文案撑开。
- `7-Segment` 线段粗细由 0.085×字号改为 0.105×字号，时区标签同步加粗；AM/PM 固定 Menlo，点阵/字宽与窗口尺寸不变。

## 18. 变更记录（2026-12-06）

- LED / 7-Segment 字型下 AM/PM 用点阵或数码管字母不易区分，现 AM/PM 固定使用 `Default` 的 Menlo-Bold 8.5pt 正常文字渲染；时间与时区标签仍跟随 `Set Font Style`。
- AM/PM 的列宽与上标位置改按 Menlo 度量，窗口宽度按内容重新计算；24 小时制下仍不显示 AM/PM。

## 19. 变更记录（2026-12-06）

- 隐藏秒时，时与分之间的冒号改为按整秒闪烁（偶数秒显示、奇数秒隐藏），数字仍按分钟更新；`scheduleNextTick` 统一按 1 秒对齐，`refreshForSecondTick` 只在冒号矩形内标脏重绘，跨分钟才整窗重绘。
- 冒号熄灭不重排文字：整行时间仍按完整字符串排版绘制，文字/数码管用 even-odd 裁剪挖掉冒号窄条，LED 点阵跳过冒号范围内的点；四种字型其余像素与改动前逐像素一致（离屏渲染 diff 为 0），熄灭帧只差冒号所在竖直窄带。
- 代价：隐藏秒也从每分钟刷新变为每秒局部重绘，空闲 CPU 约 0.7%，与显示秒时同一量级；不再保留「隐藏秒 ≈0.0%」的旧特性。

## 20. 变更记录（2026-12-06）

- 新增右键菜单 `Set Colon Blink`（`Blink` / `Steady`，默认 `Blink`，显示秒时置灰）：选 `Steady` 后冒号常亮、`scheduleNextTick` 回到 60 s 步长，空闲 CPU ≈0.0%；状态写 `NSUserDefaults`（`CTColonBlinkDisabled`，选 `Blink` 时清除）。
- CPU 优化：四个 `NSDateFormatter` 固定为 UTC，各行按 `secondsFromGMTForDate:` 平移 `NSDate` 后再格式化，不再每帧重设时区触发 ICU 重建（1200 组时区 / DST 样本输出完全一致）；LED 点阵掩码按字符串缓存（隐藏秒时一分钟内复用，缓存上限 64 条），LED / 数码管绘制跳过裁剪区外字形或点。
- 离屏单帧耗时：Default 2.03 → 1.25 ms、Helvetica Neue 1.84 → 1.05 ms、LED 4.95 → 1.59 ms、7-Segment 1.75 → 1.02 ms；实际空闲 CPU 闪烁 0.93% → 0.57%，常亮 0.03%；footprint 30.5 MB（闪烁）/ 21.8 MB（常亮）。
- 体积：编译加入 `-flto`，可执行文件 126592 → 125136 字节（122 KB），发布包仍 252 KB；其与 `-fvisibility=hidden`、`-Os`、仅导出 `_main` 等组合均只能再省约 0.1–0.2 KB，可执行文件已接近段页对齐下限。
- 渲染回归：LTO 构建与旧版在冒号常亮状态逐像素一致（660×392），四种字型隐藏秒 / 显示秒离屏对照全部 `bbox=None`。

## 21. 变更记录（2026-12-13）

- 新增窗口位置记忆：退出（⌘Q 或关闭窗口）时把主窗口左下角写入 `NSUserDefaults`（`CTWindowOrigin`），下次启动在尺寸自适应之后恢复，首次启动仍居中。
- 恢复时按与窗口重叠面积最大的屏幕做越界校正（`CTClampWindowFrame` 收进该屏 `visibleFrame`）：外接屏断开或坐标越界时窗口收回到最近的屏幕，不会留在屏幕外；`defaults` 里写成字符串的数值也接受。
- 验证（双屏 2560×1440 + 1710×1112）：写入第二屏 (2700,700) 启动后窗口落在 (2700,512) Quartz 坐标；写入 (-5000,5000) 收回到 (0,31)（贴菜单栏下沿）；System Events 拖到 (400,300) 后 ⌘Q 保存为 (400,912)，重启精确回到 (400,300)；点红叉关闭同样保存（800,1012）。
