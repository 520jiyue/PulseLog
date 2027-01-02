[PulseLog 首页](README.md) / **版本记录**　·　[全部发布包](https://github.com/520jiyue/PulseLog/releases)

# 版本记录

## [v1.0.2](https://github.com/520jiyue/PulseLog/releases/tag/v1.0.2) · 2027-01-03

本次是 Android 小更新，重点改进手环补记和助手输入。

- **手环与数据源**　优化小米登录与同步概览，点指标看明细。手动补记支持一次填写静息心率、每日最低心率、血氧和体重，未填的项目会跳过。
- **小米同步**　连接后每次冷启动都会尝试同步最近 7 天。回到前台仍保留 15 分钟间隔，手动同步覆盖最近 14 天。
- **AI 助手**　可获取并选择服务商模型，支持营养、运动、康复和日常问答。长按发送箭头可拍照或选图。未配置时短暂提示并保留输入内容。
- **饮食与运动**　饮食表单可选用照片识别，运动表单可用文字描述回填。扩展运动类型，支持查看来源提供的运动心率和调整手动记录。
- **更新与反馈**　在「档案 → 更新与反馈」检查新版。诊断日志由你主动预览和保存，应用不会自动上传。
- **交互**　优化系统返回手势、键盘弹出和对话滚动。

构建号 3，Android 7.0 及以上，含 ARMv7、ARM64 和 x86-64。沿用 v1.0.1 正式签名，可覆盖安装。升级前建议先做[加密备份](docs/backup.md)。

[下载 APK](https://github.com/520jiyue/PulseLog/releases/download/v1.0.2/PulseLog-v1.0.2-android.apk) · [SHA-256 校验文件](https://github.com/520jiyue/PulseLog/releases/download/v1.0.2/PulseLog-v1.0.2-android.apk.sha256) · [图文教程](docs/connections.md)

## [v1.0.1](https://github.com/520jiyue/PulseLog/releases/tag/v1.0.1) · 2027-01-01

构建号 2，沿用 `v1.0.0` 正式签名（可无缝覆盖安装）。

- 采用新版 3D 珊瑚红心形桌面图标（Android 全尺寸 mipmap + 自适应图标 + iOS 全尺寸）。
- 全面重排中英文项目首页 [README.md](README.md) 与 [README.en.md](README.en.md)，精简结构并将详细操作导航至 `docs/`。

[下载 APK](https://github.com/520jiyue/PulseLog/releases/download/v1.0.1/PulseLog-v1.0.1-android.apk) · [SHA-256 校验文件](https://github.com/520jiyue/PulseLog/releases/download/v1.0.1/PulseLog-v1.0.1-android.apk.sha256)

## [v1.0.0](https://github.com/520jiyue/PulseLog/releases/tag/v1.0.0) · 2026-12-31

首个 Android 正式版，构建号 1。支持 Android 7.0 及以上，通用 APK 包含 ARMv7、ARM64 和 x86-64。

### 日常与档案

- 今日时间线按日期与分类查看记录，支持历史补记、饮水分组和手表高频采样明细。
- 生活页提供饮水目标、餐食、睡眠分期和运动趋势。体征页支持体重标尺与多时间范围趋势。
- 档案集中管理健康卡、病历附件、检验报告、就诊摘要、用药和复查计划。

### 接入与数据管理

- 可选配置 AI 助手，支持照片记餐、补充日期、编辑并确认草稿。
- 支持小米运动健康非官方同步、GPX 运动文件与 CSV 体征文件导入。
- 提供本地数据库及附件加密、应用锁、加密备份恢复和 JSON / CSV 明文导出。

### 发布验收范围

本版发布时通过 Flutter 静态分析和 85 项自动化测试，在 Android 16 x86-64 模拟器完成安装与页面检查。尚未完成 ARM 真机和 iOS 验收，发布时未联网复测小米登录和第三方模型。

[下载 APK](https://github.com/520jiyue/PulseLog/releases/download/v1.0.0/PulseLog-v1.0.0-android.apk) · [校验与测试版迁移](docs/backup.md) · [使用教程](docs/guide.md)
