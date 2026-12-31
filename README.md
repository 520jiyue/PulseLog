# PulseLog

PulseLog 是一个以本地保存为主的个人健康记录应用。日常记录、手环数据、就诊资料和复查计划都可以按日期查看。界面使用简体中文。

[下载 Android 正式版](https://github.com/520jiyue/PulseLog/releases/latest) · [查看更新记录](https://github.com/520jiyue/PulseLog/releases) · [反馈问题](https://github.com/520jiyue/PulseLog/issues)

## 功能

- **今日**按时间展示饮食、饮水、体征、运动、睡眠和就医记录。高频采样按当地日期、来源、指标和单位汇总，点开可查看单次读数。
- **生活**支持饮水、记餐、睡眠分期和活动趋势。同一分钟的同类饮品可以展开，按笔删除或撤销。
- **体征**支持体重、血压、血氧、心率等指标及检验报告。每日最低心率和静息心率独立展示。
- **档案**提供健康卡、就诊摘要、用药记录、复查计划、加密备份与导出。
- **助手**支持自配兼容服务，用文字或照片生成记录草稿，确认后再写入。图片识别需要模型支持视觉输入。

## 安装与迁移

v1.0.0 提供 Android 7.0 及以上的通用 APK，包含 ARMv7、ARM64 和 x86-64 运行库。请从 Releases 下载 APK 和对应的 SHA-256 校验文件。Windows 上可用 `Get-FileHash .\PulseLog-v1.0.0-android.apk -Algorithm SHA256` 比对。

正式版采用独立签名，无法覆盖使用调试签名的同包名测试版。请先在旧版的「档案 → 备份与安全」导出加密备份，将文件保存在应用目录之外，保管口令，并在另一台设备或独立环境验证恢复。卸载会删除应用内数据。恢复前也要备份目标设备的现有档案。

## 数据与隐私

- 数据库使用 SQLCipher，附件在本机加密保存。可以启用应用锁。明文导出文件需要自行妥善保管。
- 使用 AI 时，当前输入、随附照片和有关对话会发送到你配置的服务。自动健康摘要可在设置中管理。关闭本地保存照片仍会将本次识别用的图片发送给所选模型。
- 小米运动健康为可选的非官方接入。登录和同步会与小米服务通信，可用性受账号、地区和接口变更影响。同一外部记录再次同步时以云端数据为准，本地删除的同步项可能重新出现。
- 请勿在公开 Issue 中粘贴病历、原始日志、备份、验证码、密钥或账号凭证。

## 开发

本次构建使用 Flutter 3.50.4、Dart 3.14.4、JDK 21 和 Android SDK。保留项目的 SQLCipher 原生构建配置。仓库包含 iOS 工程，本版仅在 Android 模拟器上验收。

```sh
flutter pub get
flutter analyze
flutter test
flutter run
```

发布构建使用自己的密钥库，别名为 `pulselog`，密钥与密钥库使用相同口令。通过环境变量 `PULSELOG_KEYSTORE` 提供密钥库绝对路径，通过 `PULSELOG_KEY_PASSWORD` 提供口令。签名材料请保存在仓库之外。

```sh
flutter build apk --release --target-platform android-arm,android-arm64,android-x64
```

[设计说明](DESIGN.md) · [开发阶段验收记录](docs/optimization_verification.md) · [MIT 许可证](LICENSE)
