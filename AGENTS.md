# Magpie 手机监控：Agent 说明

**开始任何工作之前，先读同目录下的 `AGENTS.local.md`。** 它存放本机的私有信息（官方项目源码在本机的位置、本机工具链状态），不提交到 git；文件不存在时跳过。

本仓库是官方项目 Magpie 的手机监控版本：Flutter 应用（`magpie_monitor`，Dart），运行在 Android 和 iOS 上，通过 HTTP/SSE 读取远端 Magpie 网关，显示实时路由、已结算 Token、请求账本和额度窗口。同时提供桌面小组件：Android 端用 Kotlin（`RemoteViews` + WorkManager），iOS 端用 Swift（WidgetKit）。`README.md` 是产品行为说明；修改刷新、隐私、升级或小组件行为之前，先读对应章节。需要对照网关接口的实现时，查官方项目源码，位置见 `AGENTS.local.md`。

## 命令

在仓库根目录（`pubspec.yaml` 所在目录）执行：

```sh
flutter pub get
flutter analyze               # 必须零问题；CI 检查项
flutter test                  # Dart 测试，使用内存 SQLite（FFI），不访问网络
flutter build apk --debug
flutter run
flutter build apk --release   # 未设置 MAGPIE_MOBILE_RELEASE_* 三个变量时会中止
```

Android 小组件测试（需要模拟器；CI 执行的就是这些）：

```sh
# 在 android/ 下执行；需先 flutter pub get 或完成一次 debug 构建，以生成 local.properties
./gradlew --no-daemon -PmagpieWidgetTests :app:assembleDebug :app:assembleDebugAndroidTest :app:testDebugUnitTest
# 在仓库根目录执行
bash .github/scripts/test-widgets.sh
```

CI 固定的版本：Flutter stable 3.50.2（Dart `^3.14.2`）、JDK 17、Gradle 9.5.0、AGP 9.3.1、Kotlin 2.4.20、compileSdk 36、minSdk 26、iOS 17.0。

**本机工具链：**现状记录在 `AGENTS.local.md`。依赖本机检查之前，先运行 `flutter --version` 和 `java -version` 确认。工具不可用时，直接说明没有运行静态检查和测试；真正的把关是 CI（`.github/workflows/ci.yml`，在 PR 和 `main` 分支 push 时运行）。

## 目录结构

- `lib/main.dart`：`main()` 中的装配、四个 Tab 的外壳（`MagpieApp` / `MagpieHome`）、`GatewayFormPage`，以及后台入口 `widgetBackground()`。
- `lib/connections/`：网关记录、密钥存储、`RemoteClient`（HTTP）、`gatewayBase()` 地址解析。
- `lib/monitor/`：首页、`MonitorController`（顶层 `ChangeNotifier`）、首页模块偏好。
- `lib/routes/`：SSE 连接与解析、路由状态与控制器、列表/详情页、路由动画。
- `lib/usage/`：用量模型、账本与额度仓库、关注额度偏好。
- `lib/settings/`、`lib/widgets/`：设置页；小组件桥接、快照模型、Android 小组件编辑器。
- `lib/storage/mobile_database.dart`：sqflite 表结构与迁移。
- `android/app/src/main/kotlin/com/example/magpie_monitor/`：原生小组件、安全存储、WorkManager Worker。
- `android/app/src/androidTest/kotlin/com/magpie/mobilemonitor/`、`android/app/src/test/kotlin/com/magpie/mobilemonitor/`：instrumentation 测试与 JVM 测试。
- `ios/Runner/`：应用本体、`AppDelegate.swift`（Keychain 通道）、`WidgetBridge.swift`（小组件通道、后台任务）。`ios/MonitorWidget/`：WidgetKit 扩展。
- `test/`：与 `lib/` 对应的 Flutter 测试。

## 架构规则

- **刻意保持最少的依赖。** 状态管理只用 `ChangeNotifier` + `ListenableBuilder`；HTTP 用 `dart:io` 的 `HttpClient`；密钥走项目自己的 method channel。运行时依赖：`material_ui`、`cupertino_ui`、`crypto`、`intl`、`sqflite`。`sqflite_common_ffi` 只作为开发依赖；真机上使用 sqflite 插件，`sqlite3` 固定使用系统库（`pubspec.yaml` 的 `hooks.user_defines`）。
- **密钥绝不进入 SQLite、快照或小组件 catalog。** `remote_instances` 只保存 `secret_reference`（`gateway:<id>:<version>`）；密钥值保存在 Android Keystore / iOS Keychain，通过通道 `magpie.mobile/secure-storage`（`read`、`write`、`delete`）访问。设置新密钥（修改地址时必须重新输入）会让 `secretVersion` 递增，清空该网关的缓存读数和账本，并使其小组件快照失效。
- **丢弃过期的结果。** 异步读取的结果，只有在该网关仍被选中且 `secretVersion` 未变时才会采用（`_isSelected` / `_isCurrent`，以及传给 `UsageRepository` 的 `isCurrent` 回调）。新增异步路径时保留这个守卫，它防止把一个网关的数据显示到另一个网关下。
- **HTTP**（`lib/connections/remote_client.dart`）：从不跟随重定向（`followRedirects = false`），避免转发 Bearer 密钥；地址含用户信息、查询参数或片段时拒绝；`gatewayBase()` 在路径不以 `/v1` 结尾时补上 `/v1`，因此反向代理的路径前缀会保留。接口：`GET /v1/magpie/route-events/snapshot`；`GET /v1/magpie/route-events?after=<cursor>`（SSE 事件 `route`、`heartbeat`、`reset`；断线后从游标恢复，返回 409 表示需要重新读取快照）；`GET /v1/magpie/usage?period=today|7d`；`GET /v1/magpie/usage/requests?cursor=...&limit=500`；`GET /v1/magpie/quotas?kept=1`。
- **两个 Flutter 引擎为小组件提供数据。** 前台应用和后台无界面引擎（Android 的 `WidgetWorker`、iOS 的 `BGAppRefreshTask`）都执行 `lib/main.dart` 里的 `widgetBackground()`，可能同时发布快照。一次刷新必须以 `backgroundFinished` 结束（否则 Android 会重试）。重命名这个入口时，要同步修改 `WidgetWorker.kt` 和 `ios/Runner/WidgetBridge.swift`。
- **快照写入采用比较并交换。** `WidgetBridge.publish` 先 `readSnapshot`，再带 `previous` 调用 `writeSnapshot`；原生端返回 `saved`、`conflict`（重试）或 `removed`（网关不在 catalog 中，或版本已变）。数据库打开时设置了 `rollbackActiveTransactionOnOpen: false`，同样是因为会有两个引擎。两处都不要简化。
- **小组件快照是跨语言契约**（`WidgetSnapshot`，`schemaVersion = 1`）：由 Dart 写入，由 Kotlin（`WidgetStore.kt`、`MagpieWidgetProvider.kt`）和 Swift（`WidgetBridge.swift`、`MonitorConfiguration.swift`、`MonitorWidget.swift`）校验并渲染。改结构要三处一起改。已放置的小组件会一直沿用 `WidgetSnapshot.windowKey()` 生成的 ID，所以它的输入不能变。快照和 catalog 只保存展示所需的摘要：不含密钥、网关地址、邮箱（替换为 `账户`）、请求正文或原始账本行。
- **通道 `magpie.mobile/widgets`。** Dart 调用原生：`catalog`、`clear`、`readSnapshot`、`writeSnapshot`、`boundIds`、`bindings`、`saveBinding`、`previewBinding`、`widgetPreferences`、`backgroundFinished`。原生调用 Dart：`linkAvailable`。iOS 只实现了 `catalog`、`clear`、`readSnapshot`、`writeSnapshot`、`boundIds`、`takeLink`、`backgroundFinished`；其余方法会抛出 `MissingPluginException`，因此 Android 专用的界面要用 `!kIsWeb && defaultTargetPlatform == TargetPlatform.android` 判断，桥接调用要捕获 `MissingPluginException`。
- **存储。** `app_settings` 是存放偏好的键值表（`theme`、`dashboard`、`hide_provider_aliases`、`quota_follow_preferences`、`selected_instance_id`）。`remote_cache` 按 `data_key` 缓存读数（`route_monitor`、`summary:<period>`）。表结构定义在 `MobileDatabase.createSchema`，测试也用它建内存数据库。影响已有安装的改动：递增 `version`，在 `_upgrade` 中加分支，并在 `test/mobile_database_migration_test.dart` 中覆盖。
- **README 中的产品规则。** 只显示网关在请求结束后确认的 Token，不估算进行中的用量。每家供应商的额度取剩余最少的窗口，百分比不相加。系统要求减少动态效果时，路由动画关闭。

## 编码约定

- 界面代码导入 `package:material_ui/material_ui.dart`，不导入 `package:flutter/material.dart`（Cupertino 用 `package:cupertino_ui/cupertino_ui.dart`）。
- `lib/` 内部用相对路径互相导入；测试用 `package:magpie_monitor/...`。
- 构造函数使用私有命名参数（`required this._usage`）；调用处写公开名称（`usage:`）。
- `lib/` 中没有日志框架，也没有 `print` / `debugPrint`，全仓库没有 `// ignore:`。靠保持 `flutter analyze` 零问题来解决。
- 面向用户的字符串是直接写在 Dart、Kotlin、Swift 里的中文字面量，没有 l10n。共用标签在 `AppCopy`（`lib/app_copy.dart`）；主题和颜色在 `lib/app_theme.dart`。Android 小组件颜色在 `values/` 和 `values-night/` 各有一份，两处一起改。
- 测试不使用 mock 库：数据库用 `sqfliteFfiInit` + `MobileDatabase.createSchema`，依赖用手写的小型 fake 类（`SecretStore` / `RouteFeedSource` / `UsageSource`），通道用 `setMockMethodCallHandler`。测试不访问真实的 Magpie。

## 原生端注意事项

- Kotlin 源码位于 `com/example/magpie_monitor/`，但声明的是 `package com.magpie.mobilemonitor`（Gradle 的 namespace）；测试位于 `com/magpie/mobilemonitor/`。不要为了“统一”而移动文件。
- instrumentation 测试只在 `-PmagpieWidgetTests` 下构建，该开关同时把应用 ID 改为 `com.magpie.mobilemonitor.testing`，不会覆盖正式 App。测试继承平台自带的 `InstrumentationTestCase`（JUnit 3 风格，`fun testXxx()`），基类是 `IsolatedWidgetTest`；应用中没有 AndroidX 测试运行时。新增 instrumentation 测试类后，必须把它加进 `.github/scripts/test-widgets.sh` 的 `classes=(...)`，否则 CI 不会运行。
- App 内编辑器的预览和桌面小组件共用 `MagpieWidgetProvider.viewsFor`；预览和小组件保持同一条渲染路径。
- 发布包由 R8 压缩：靠反射创建的类需要在 `android/app/proguard-rules.pro` 中保留。改动 Android 依赖后，在设备上实际启动一次发布包。
- 点击小组件使用 `magpie-monitor://widget/<gatewayId>?template=...&period=...` 和 `magpie-monitor://widget?edit=<widgetId>`。由原生代码处理（`flutter_deeplinking_enabled` 为 false），再通过 `takeLink` 交给 Dart。
- iOS：扩展直接读取 App Group `group.com.magpie.mobilemonitor`（`catalog`、`snapshot.<id>`）；ATS 只允许本地网络使用 HTTP。iOS 构建和真机上的小组件刷新只能在 macOS 上验证。
- 注释中提到的 `mobile/README.md` 是早期目录结构留下的，指的是根目录的 `README.md`。

## 发布

先设置 `pubspec.yaml` 的 `version:`，再推送与之相同的 `v<major.minor.patch>` tag。`release.yml` 会重跑 CI、核对 tag、在 `mobile-release` environment 中构建签名 APK，并发布 APK 和对应的 `.sha256`。`MAGPIE_MOBILE_RELEASE_*` 三个密钥不能写进仓库，也不能放进普通的 CI 变量。
