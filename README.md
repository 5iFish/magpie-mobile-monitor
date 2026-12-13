# Magpie 手机监控

Flutter 客户端连接远端 Magpie 网关，在 iOS 和 Android 上查看实时路由、已结算 Token、请求账本与额度窗口。首页默认跟随系统外观，支持调整首页模块顺序、隐藏模块和隐藏 provider 账号别名。

Android 安装包见 [GitHub Releases](https://github.com/5iFish/magpie-mobile-monitor/releases)。下载同一版本的 `app-release.apk` 和 `app-release.apk.sha256` 后，可用 `sha256sum -c app-release.apk.sha256` 核对文件。

## 运行

需要 Flutter stable、Android SDK 和 JDK 17 或更高版本。iOS 构建需要 macOS、Xcode 和 iOS 17 SDK。

在仓库根目录（`pubspec.yaml` 所在目录）执行：

    flutter pub get
    flutter test
    flutter analyze
    flutter run

Android 最低支持 API 26。构建调试 APK 可运行 flutter build apk --debug。iOS 最低部署目标为 17.0，可在 macOS 上运行 flutter build ios --simulator。

## 构建发布版

发布 APK 使用独立的 release 签名。密钥和密码不放在仓库里，构建时从三个环境变量读取：

- MAGPIE_MOBILE_RELEASE_KEYSTORE_BASE64：密钥库文件内容的 base64，单行。
- MAGPIE_MOBILE_RELEASE_KEY_PASSWORD：密钥库密码，同时用作私钥密码。
- MAGPIE_MOBILE_RELEASE_KEY_ALIAS：密钥别名。

设置后在 `pubspec.yaml` 所在目录运行 `flutter build apk --release`，产物在 `build/app/outputs/flutter-apk/app-release.apk`。每次构建会把密钥库解码到 build 目录，该目录不进入 git。缺少任一变量时 release 构建会在执行任何任务前报错停止，debug 构建不受影响。

手机只接受同一把钥匙签名的升级包。密钥库或密码丢失后，新包无法覆盖安装已发布的版本，只能卸载重装。

## 连接网关

在 Magpie 的“设置 → 网络与共享”启用局域网共享并创建网关密钥。打开 App 后添加网关，填写名称、地址和密钥。地址可使用网关根地址或 /v1 地址，反向代理路径前缀会保留。HTTP 和 HTTPS 都可以连接。地址不写协议时，回环、链路本地、私有或 CGNAT 地址以及 `localhost`、`.local`、`.home.arpa` 名称按 HTTP 处理，其余按 HTTPS 处理，因此只提供 HTTP 的公网网关要写明 `http://`。HTTP 连接里密钥和读数在网络上不加密。iOS 目前只允许本地网络地址使用 HTTP。

密钥保存在 iOS Keychain 或 Android Keystore 保护的应用私有存储。更换网关地址时需要重新输入密钥。应用不会跟随带认证信息的跨地址重定向。

## 查看路由与额度

活动路由从左到右显示 Agent、Magpie 和实际尝试过的供应商及模型。多次尝试在右侧上下排列，各自连接到 Magpie，无需横向滚动。首页各张活动卡片和路由详情都显示喜鹊携带请求飞过网关。上游响应期间，圆点停留在上游旁。回退时喜鹊先返回网关，再飞向下一个上游。请求结束后，喜鹊把结果带回 Agent。心跳和中途收到的快照不会重播历史飞行。开启系统的「减少动态效果」后，路径保持静止。

首页和「全部额度窗口」按账号、共享池和周期显示额度，不累加不同账号或周期的百分比。Agy 优先显示网关报告的共享池读数，分别保留 5 小时、7 天等窗口。如果网关只返回模型，App 将同一账号的 Gemini 系和 Claude、GPT、Codex 系分成两组，各显示该组中最低的已知剩余百分比。网关明确报告的独立池和其他补充窗口仍单独显示。

从 1.0.0 覆盖升级到新版时，App 会重新读取请求账本，修正旧版把部分请求显示为 0 Token 的问题。无需卸载、重新输入密钥或重新添加桌面卡片。

## 首页用量趋势

首页不再显示最近请求列表；独立「路由」页、正在处理的路由及请求结束时的返回动画仍保留。

用量趋势默认按时间堆叠柱状图，可切换为各系列独立的平滑折线。范围为 **今天、滚动 24 小时、近 7 天、近 30 天**；模型、模型·供应商、供应商、Agent、网关密钥五种拆分共用 Token、费用、请求数、吞吐、首字延迟、流量六种指标。吞吐和首字延迟不堆叠，无计时样本保持空缺。触摸或拖动图表查看时间桶，或打开「时间桶明细」逐项读取；系列统计可展开，支持排序、分页、系列筛选、图例开关与纹理辅助。三个固定色槽配合编号、名称及形状，其他加法系列合并为灰色「其他」，筛选/排序不改变已分配的颜色。

图表读取 `GET /v1/magpie/usage/requests?period=...&tz=<设备 IANA 时区>&offset=0&limit=1`。`series` / `by` 是网关对整个匹配周期的汇总，不是这一行账本的统计；现有游标账本同步仍服务路由详情和用量页。筛选由网关执行，支持模型、供应商、Agent、网关密钥、账号、用途、来源、电脑、结果和搜索；可按日桶进一步查看当天统计。

新版网关响应中的 `zone`、`dayStart`、`since`、`until` 是有效边界，网关配置的时区优先于设备时区；App 不重建或猜测桶，不把自然日当成滚动 24 小时。旧网关缺少这些元数据时明确提示；返回周期与请求不一致时拒绝显示。近 7/30 天是包含今天的日历窗口，今天通常为 24 个小时桶，滚动 24 小时保留分钟/秒起点（25 个边界桶），DST 以接口实际分桶为准。`since` / `until` 可比缓存统计构造时更新；实际横轴位置始终使用 `series[].time`，不以范围元数据等距插值，也不生成合成数据点。

费用显示 API 的 **USD 有效价格**，未计价数量单独列出，不推测币种换算。Token 合计包含输入、输出、缓存读写；首字延迟为 `ttft_ms / timed`；吞吐优先使用每条回复速度的 2% 直方图中位数，单样本取精确值，旧网关才使用 `decode_out / decode_ms`；会话记录速度下界用 `≥` 标记。缓存命中率为 `cache_read / (input + cache_read + cache_write - cache_unknown)`。缺失的读数或计时样本显示「未提供」，不填成零。

首页可见且 App 在前台时默认每 5 秒读取趋势，可改为关闭、5/10/30 秒、1/5/15/30 分钟；切后台、离开首页或隐藏模块会停下趋势定时器，已有摘要/额度/桌面卡片刷新不受影响。打开首页、手动刷新和请求结算仍可触发读取。范围、图形、指标和间隔保存在本机 `app_settings`，不保存筛选中的账号或密钥名称。网关/密钥版本变化、清除缓存、快速范围或筛选切换均丢弃过期响应。

## 关注额度与 Android 桌面卡片

在「设置 → 关注的订阅额度」选择当前网关的订阅账号。首页和全部额度页把关注项排在前面，其他额度仍可查看。Android 桌面卡片只读取关注账号，按供应商和额度池分组，同组并排显示 5 小时和 7 天窗口。只有一个窗口时使用整行；其他周期另占一行。卡片按供应商与额度/模型分组稳定排序，组内先显示 5h、再显示 7d，不随剩余百分比、重置时间或刷新结果改变位置。同一供应商、额度池和周期下，卡片对有百分比读数的关注账号取算术平均，倒计时取该周期最早的已知重置时间。可关注任意数量的订阅。桌面默认最多显示 2 组，可改为 1–5 组，实际组数随卡片大小调整。没有关注时会显示设置提示。

首次从 Android 桌面的组件选择器放置 Magpie，可选择 **小（2×2）**、**中（2×4）** 或 **大（4×4）** 三档卡片：小卡默认显示活动路由，中卡和大卡默认显示「综合监控」。系统选择器会分别预览小卡的活动路由、中卡的 Token 与关注额度，以及大卡更完整的路由、用量和额度布局。2×4 左栏显示路由或今日 Token，右栏最多显示 3 组额度，每组一行百分比和一行进度条。4×4 显示路由、今日 Token 和最多 5 组额度。4×4 和宽版纯额度卡片为每个窗口显示百分比、进度条和重置倒计时。以后打开 **Magpie → 设置 → 桌面卡片**，点相应卡片即可选网关、模板和 Token 周期；预览使用同一套桌面渲染和最近的真实读数。点保存才会更新该卡片，返回或取消不会改变桌面。旧版已经选定单一额度窗口的卡片保留原选择，首次设置关注时可沿用对应的订阅。iOS 的桌面配置仍通过系统 WidgetKit 编辑器完成，同样支持小/中/大三种尺寸及综合监控。

Android 桌面「路由」卡片以飞鸟路径为主体。最近的快照有活动请求时，喜鹊在 Agent、Magpie 和上游之间循环飞行，供应商端使用本地品牌图标；未知供应商显示通用图标和原名称，缺少供应商时显示「等待上游」。计时显示在右上角，底部显示模型和状态。较小的卡片会精简文字。动画由桌面本地播放，每次往返不代表新增请求。卡片更新为空闲或已过期的快照时，动画停止。编辑器预览、关闭系统动画或桌面暂停播放时显示静态画面。

Android 卡片编辑器支持跟随系统背景、常用浅深色或自定义 Hex 颜色，并可单独调整背景不透明度；设置只保存在对应卡片中。半透明只会透出桌面背景，带来玻璃感；Android 标准桌面小组件无法跨启动器可靠模糊其后的壁纸，因此这不是真正的毛玻璃效果。

## 刷新行为

App 前台保持路由 SSE 连接，断线后从最近应用的事件游标恢复。请求结束后读取 Magpie 确认的 Token 用量与账本记录，不估算生成期间的 Token。用量与额度在打开 App、切回前台、手动刷新和前台校准时更新。

原生桌面小组件包括综合监控、活动路由、网关状态、Token 和关注额度模板。App 前台的新读数会立即写入桌面快照。Android 后台定时刷新由原生 Kotlin 在 `WidgetWorker` 中轻量拉取（无需每次冷启动 Flutter 引擎），点击卡片右上角刷新按钮或时间戳可立即加急刷新并显示「刷新中…」。如需切回桌面后保持秒级/分钟级动态更新，可在 **设置 → 桌面卡片** 开启「后台实时更新桌面卡片」：开启后使用静音常驻通知保持路由 SSE 与每分钟用量/额度同步，息屏自动暂停并在亮屏时立即刷新。iOS 使用 WidgetKit 与系统后台刷新，刷新时间由操作系统调度。卡片显示快照时间。浏览器连接状态当前由远端网关接口限制为本机可读，因此远端实例会显示“远端未提供”。

小组件快照只包含渲染所需的摘要、实例名称和读数时间，不包含密钥、网关地址、邮箱、请求正文或原始账本。删除网关或更换密钥会清除旧快照。

## CI

独立仓库 `5iFish/magpie-mobile-monitor` 的 GitHub Actions 以仓库根目录为工作目录。`ci.yml` 在 pull request、`main` 分支 push、手动运行，以及发布工作流的 reusable workflow 调用中执行完整的 `flutter analyze`、`flutter test`、Android JVM 测试和 `.testing` instrumentation 测试。CI 使用 Flutter stable 3.50.2、Temurin JDK 17、Android SDK platform 36、build-tools 36.0.0、NDK 28.2.13676358 和 CMake 3.22.1。

PR CI 只构建 debug 和测试 APK，不读取 `mobile-release` environment 或任何签名变量。`release.yml` 只响应 `v*` tag，先在同一个 tag 上复跑 CI，再检查 tag 与 `pubspec.yaml` 版本一致，最后在 `mobile-release` environment 中构建并发布签名 APK。发布所需的三个签名变量见上文；它们不应写入仓库或普通 CI 变量。instrumentation 步骤同时要求输出 `OK (N tests)` 并且没有失败标记，避免仅依赖 `am instrument` 的返回码。

## 验证

Android 原生组件测试用单独的 `com.magpie.mobilemonitor.testing` 安装包，不会覆盖正式 App。在 `android/` 里使用 `-PmagpieWidgetTests` 构建 `:app:assembleDebug`、`:app:assembleDebugAndroidTest` 和 `:app:testDebugUnitTest`。模拟器上的 instrumentation 覆盖实际 RemoteViews 预览、按组件 ID 保存、关注筛选、按尺寸限制行数及 WorkManager 一次刷新；后台测试只访问模拟器里的测试网关。

Flutter 逻辑测试使用本机 SQLite FFI，不访问真实 Magpie 服务。完整测试运行 flutter test，静态检查运行 flutter analyze。Android APK 使用 flutter build apk --debug 构建。发布构建会由 R8 压缩 Java 代码，靠反射创建的类要在 android/app/proguard-rules.pro 里保留构造函数，因此改动 Android 依赖后要在设备或模拟器上实际启动一次发布包。iOS WidgetKit 扩展、签名和设备上的刷新需要在 macOS 与 iOS 设备上验证。
