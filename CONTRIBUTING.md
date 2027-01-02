[PulseLog 首页](README.md) / **反馈与开发**　·　[版本记录](CHANGELOG.md)

# 参与 PulseLog

## 反馈问题

先在 [已有 Issues](https://github.com/520jiyue/PulseLog/issues) 中搜索相似问题。若需要 [新建 Issue](https://github.com/520jiyue/PulseLog/issues/new)，可以复制下面的模板。

```text
应用版本 / Android 版本 / 设备型号
发生位置（例如 体征 → 基础体征 → 最近记录）
数据来源（手动、示例、小米或文件）
复现步骤
预期结果
实际结果
出现频率
```

日期错位时请补充设备时区、是否跨午夜。同步异常时请说明是首次、手动还是回到前台触发。可以用「档案 → 手环与数据源 → 载入示例」构造截图。

如使用开发版，复现问题后可在「档案 → 更新与反馈 → 导出诊断日志」预览 TXT。仅附上核对过的相关行，并注明问题发生时间和时区。日志以 UTC 记录，最新事件在前。HTTP 状态表示请求结果，不能单独证明业务操作成功。

**提交前请检查隐私。** 公开反馈中请移除姓名、就诊资料、精确位置、设备标识和账号信息。不要附带原始日志、数据库、备份、轨迹文件、Cookie、验证码、API Key 或签名材料。

## 在本地运行

v1 构建环境使用 Flutter 3.50.4、Dart 3.14.4、JDK 21 和 Android SDK。使用独立的 Android 模拟器，避免和装有个人数据的同包名应用冲突。

```sh
git clone https://github.com/520jiyue/PulseLog.git
cd PulseLog
flutter doctor -v
flutter pub get
flutter devices
flutter run
```

- 如果有多个设备，使用 `flutter run -d <设备 ID>` 指定。调试运行无需正式签名。
- [pubspec.yaml](pubspec.yaml) 的 sqlite3 原生构建钩子指定了 `sqlcipher4`。首次构建需要下载原生库，遇到下载失败时检查网络和缓存，保留加密库配置。
- 仓库含 iOS 工程。v1 发布包和验收范围见 [版本记录](CHANGELOG.md)。

## 从哪里读代码

| 任务 | 从这些目录开始 |
| --- | --- |
| 日期选择、今日时间线 | [timeline](lib/features/timeline) · [本地日期处理](lib/core/calendar_days.dart) |
| 饮水饮食、睡眠运动 | [daily_habits](lib/features/daily_habits) · [workouts_sleep](lib/features/workouts_sleep) |
| 体征、病历与报告 | [vitals](lib/features/vitals) · [medical_records](lib/features/medical_records) |
| 模型调用、拍照草稿 | [agent](lib/features/agent) |
| 设备和文件导入 | [integrations](lib/features/integrations) · [sync](lib/core/sync) |
| 设置、存储与恢复 | [settings_backup](lib/features/settings_backup) · [database](lib/core/database) · [vault](lib/core/vault) · [backup](lib/core/backup) |
| 共享组件与样式 | [widgets](lib/core/widgets) · [theme](lib/core/theme) · [设计说明](DESIGN.md) |

## 扩展手环与数据源

- **新平台**　先实现 [WearableConnector](lib/features/integrations/wearable_connector.dart)，通过 [WearableSyncService](lib/features/integrations/wearable_sync_service.dart) 写入。不同账号独立维护来源和游标。各平台负责自己的授权、断开、同步频率和并发控制。未实现的预留项留在代码中。
- **新入口**　在 [wearableSourcesProvider](lib/features/integrations/wearable_sources.dart) 注册稳定的来源标识、文案、主题色、指标、状态和操作。列表优先显示已连接来源，档案页自动汇总。新平台还需接入生命周期、清除数据和维护互斥逻辑。
- **新指标**　为 WearableMetric 声明解析后的统计字段。默认取第一项作为总数，仅在各分项互斥时设置 totalKeys。区分缺失、零值与分期等子集。若支持单值补记，在 manual 中声明已支持的 VitalMetricKind，按指标代码去重。新数据类型还需检查单位、校验、存储、趋势、导入导出及备份恢复。
- **验证**　参考 [界面与补记测试](test/features/integrations/wearable_ui_test.dart)，覆盖多个来源、指标换行、重复同步、断开后保留历史、手动记录独立和写入失败回滚。

## 提交前验证

```sh
flutter analyze
flutter test
git diff --check
```

代码变更请在 [test](test) 中补上对应场景，并在 PR 里说明复现步骤、测试结果和未验证的设备。可以根据改动选择以下检查。

- **日期和汇总** · 覆盖跨午夜睡眠、历史补记取消、同分钟多杯水和高频采样展开。
- **同步与导入** · 检查相同外部记录重复同步、手动记录独立保留，以及 [CSV 示例](docs/examples/health.csv) 的时间和单位。
- **备份和恢复** · 使用临时测试库，分别验证错误口令、取消恢复、成功恢复及附件读取。
- **界面和文档** · 只使用模拟数据。检查窄屏、图片说明、相对链接和文件名大小写。文档截图放在 [docs/images](docs/images)。

## 自行构建 Android 正式包

[Gradle 配置](android/app/build.gradle.kts) 会检查以下环境变量。使用自己的密钥库，别名为 `pulselog`，密钥与密钥库使用相同口令。

| 环境变量 | 内容 |
| --- | --- |
| `PULSELOG_KEYSTORE` | 仓库之外的密钥库绝对路径 |
| `PULSELOG_KEY_PASSWORD` | 通过本机或 CI 的秘密管理功能提供的口令 |

```sh
flutter build apk --release --target-platform android-arm,android-arm64,android-x64
```

通用 APK 位于 `build/app/outputs/flutter-apk/app-release.apk`。自行签名的版本无法直接覆盖不同签名的同包名应用。[迁移前请验证备份](docs/backup.md#从测试版迁移或换手机)。
