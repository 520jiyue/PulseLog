<h1 align="center">PulseLog</h1>

<p align="center">
  <strong>把一杯水、一晚睡眠和一次就诊，放回同一条时间线。</strong><br>
  Android 7.0+ · 简体中文 · 本地加密存储 · Flutter · MIT
</p>

<p align="center">
  <a href="https://github.com/520jiyue/PulseLog/releases/download/v1.0.0/PulseLog-v1.0.0-android.apk"><strong>下载 Android v1.0.0</strong></a> ·
  <a href="https://github.com/520jiyue/PulseLog/releases/latest">最新版本</a> ·
  <a href="docs/guide.md">图文教程</a> ·
  <a href="docs/backup.md">安装与换机</a> ·
  <a href="https://github.com/520jiyue/PulseLog/issues">反馈问题</a>
</p>

<p align="center">
  <img src="docs/images/today.png" width="24%" alt="今日，饮水进度与四张日常卡片">
  <img src="docs/images/sleep.png" width="24%" alt="生活，睡眠分期和近七天趋势">
  <img src="docs/images/vitals.png" width="24%" alt="体征，体重变化曲线">
  <img src="docs/images/archive.png" width="24%" alt="档案，病历、复查和数据管理">
</p>

PulseLog 是一款个人健康记录应用。无需注册或配置 AI，就能手动记饮食、看体重趋势、整理病历。连接小米运动健康后，频繁采样的血氧会汇成一行，点开仍能逐条查看。

> 本仓库的界面图使用独立测试库中的模拟数据渲染。点击图片可以查看大图。

## 第一次打开

1. [下载安装包](https://github.com/520jiyue/PulseLog/releases/tag/v1.0.0)。已有测试版的用户请先看 [迁移步骤](docs/backup.md#从测试版迁移或换手机)，卸载会清除应用内数据。
2. 启动后如果看到助手，点左下角的 **四格按钮** 进入「今日」。点 **+200** 记录一杯 200 ml 的水。
3. 向下滑到「今日记录」，点饮水汇总查看明细。想补记昨天的水，先用顶部日历选日期，再点容量并确认时间。

想先逛一圈？打开「档案 → 手环与数据源」，滑到底部点「载入示例」。体验后可在原处「清除示例」。

## 按需查阅

| 想做什么 | 从哪里进入 | 图文说明 |
| --- | --- | --- |
| 查某天的记录、展开同一分钟的多杯水 | 今日 / 生活 → 喝水 | [时间线与饮水](docs/guide.md#查看和修改饮水记录) |
| 对比一晚睡眠和七天均值 | 生活 → 睡眠 | [饮食、睡眠与运动](docs/guide.md#饮食睡眠与运动) |
| 记体重、查手表的某次血氧读数 | 体征 → 基础体征 | [体重与采样明细](docs/guide.md#记录体重) |
| 整理病历、安排复查 | 档案 → 病历档案 / 待复查 | [就诊与复查](docs/guide.md#整理就诊资料) |
| 拍照记餐、用文字补记昨天的午餐 | 档案 → AI 助手 | [配置模型与确认草稿](docs/connections.md#拍照记餐) |
| 同步小米手环、导入运动或体征 | 档案 → 手环与数据源 | [小米同步](docs/connections.md#小米运动健康) · [GPX 和 CSV](docs/connections.md#导入文件) |
| 安装、换机、备份或导出 | 档案 → 备份与安全 | [安装与数据管理](docs/backup.md) |

## 数据保存在什么地方

- **本机** · 数据库使用 SQLCipher，附件加密保存。换机请使用加密备份。导出的 JSON 和 CSV 是明文文件。
- **AI 服务** · 使用助手时，输入、相关对话和随附照片会发给你配置的服务。[查看摘要与照片设置](docs/connections.md#发送前的隐私设置)。
- **小米运动健康** · 这是可选的非官方接入。相同外部记录再次同步时以小米云端为准，本地删除的读数可能重新出现。

请勿在公开 Issue 中上传病历、轨迹、备份、原始日志、账号凭证或 API Key。需要复现问题时，请优先使用演示数据。

## 参与开发

```sh
flutter pub get
flutter analyze
flutter test
flutter run
```

[开发与构建指南](CONTRIBUTING.md) · [版本记录](CHANGELOG.md) · [设计说明](DESIGN.md) · [阶段验收记录](docs/optimization_verification.md) · [MIT 许可证](LICENSE)
