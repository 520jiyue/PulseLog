<div align="center">

<img src="docs/brand/pulselog.png" width="112" height="112" alt="PulseLog Logo" />

# PulseLog

**把日常习惯、手环读数和就诊资料，放进同一条时间线。**

本地优先 · 无需注册 · 本机加密存储 · 按需接入 AI 与穿戴数据

<br />

[![Release](https://img.shields.io/badge/Release-v1.0.2-E11D48?style=flat-square)](https://github.com/520jiyue/PulseLog/releases/tag/v1.0.2)
[![Android](https://img.shields.io/badge/Android-7.0%2B-0F172A?style=flat-square&logo=android&logoColor=white)](https://github.com/520jiyue/PulseLog/releases/tag/v1.0.2)
[![Flutter](https://img.shields.io/badge/Flutter-3.50.4-0A84FF?style=flat-square&logo=flutter&logoColor=white)](pubspec.yaml)
[![SQLCipher](https://img.shields.io/badge/Storage-SQLCipher-334155?style=flat-square&logo=sqlite&logoColor=white)](lib/core/database)
[![License](https://img.shields.io/badge/License-MIT-10B981?style=flat-square)](LICENSE)

<br />

**[↓ 下载 Android 安装包 (80.1 MiB)](https://github.com/520jiyue/PulseLog/releases/download/v1.0.2/PulseLog-v1.0.2-android.apk)**
&nbsp;·&nbsp;
[使用手册](docs/guide.md)
&nbsp;·&nbsp;
[AI 与数据源](docs/connections.md)
&nbsp;·&nbsp;
[更新日志](CHANGELOG.md)
&nbsp;·&nbsp;
[English](README.en.md)

</div>

<br />

<p align="center">
  <img src="docs/images/agent-topics.png" width="23%" alt="AI 助手" />
  <img src="docs/images/today.png" width="23%" alt="今日总览" />
  <img src="docs/images/vitals.png" width="23%" alt="体征趋势" />
  <img src="docs/images/archive.png" width="23%" alt="健康档案" />
</p>

<p align="center">
  <sub>AI 助手 &nbsp;·&nbsp; 今日总览 &nbsp;·&nbsp; 体征趋势 &nbsp;·&nbsp; 健康档案（以上均为隔离示例数据渲染）</sub>
</p>

---

## 核心亮点

<table>
  <tr>
    <td width="33%" valign="top">
      <strong>每天省心记</strong><br /><br />
      喝水、饮食、睡眠、运动随手可记。支持 <b>BYOK 多模态 AI</b> 拍照估算餐食营养、口语快速记账，所有写入先经<b>草稿确认卡</b>把关。
    </td>
    <td width="33%" valign="top">
      <strong>穿戴与文件导入</strong><br /><br />
      可选直连<b>小米运动健康</b>同步睡眠、心率、血氧、体重与运动；也支持标准 <b>GPX 轨迹</b>与中英文 <b>CSV</b> 幂等导入，高频采样自动按天折叠。
    </td>
    <td width="33%" valign="top">
      <strong>本地优先与就医复盘</strong><br /><br />
      数据留在本机 <b>SQLCipher</b> 加密库与加密附件保险库，支持应用锁与防截屏。就诊前一屏查看过敏史、近 90 天体征、用药、待复查与近 3 次病历。
    </td>
  </tr>
</table>

> **提示**：日常记录与病历可完全离线使用，无需配置 AI 或登录账号。`v1.0.2` 支持从 `v1.0.1` 覆盖更新。新功能包括[手环补记](docs/connections.md#手动补记手环读数)、[自选模型](docs/connections.md#配置一次模型)和[更新与反馈](docs/guide.md#更新与反馈)。

---

## 下载与安装

| 资源 | 说明 |
| --- | --- |
| **[PulseLog-v1.0.2-android.apk](https://github.com/520jiyue/PulseLog/releases/download/v1.0.2/PulseLog-v1.0.2-android.apk)** | Android 7.0+ 通用包（ARMv7 / ARM64 / x86-64） |
| [SHA-256 校验文件](https://github.com/520jiyue/PulseLog/releases/download/v1.0.2/PulseLog-v1.0.2-android.apk.sha256) | 核对安装包完整性 |
| [所有版本](https://github.com/520jiyue/PulseLog/releases) · [v1.0.2 源码](https://github.com/520jiyue/PulseLog/tree/v1.0.2) | 历史版本、说明与源码 |

<details>
<summary><strong>校验 APK（Windows PowerShell） &amp; 迁移提示</strong></summary>

```powershell
(Get-FileHash .\PulseLog-v1.0.2-android.apk -Algorithm SHA256).Hash.ToLowerInvariant()
```

预期值：

```text
11b0814c1aa55a8a0c21a26a1b4d2fa5d16fb5da72cfbeee82eaf171073532b1
```

> 正式版与调试版签名不同，覆盖安装可能冲突。如旧版中有真实数据，请先[导出并验证加密备份](docs/backup.md#从测试版迁移或换手机)。

</details>

---

## 文档导航

完整教程、截图演示与模板均拆在独立文档中，按需查阅：

| 文档 | 内容 |
| --- | --- |
| **[图文使用手册](docs/guide.md)** | 饮水、饮食、睡眠分期、运动、体重标尺、病历、用药与复查全流程 |
| **[AI 与数据源接入](docs/connections.md)** | 模型预设（OpenAI / DeepSeek / 通义千问 / Gemini 兼容 / Ollama）、小米运动健康与 GPX/CSV 模板 |
| **[安装、备份与换机](docs/backup.md)** | `.pulselog` 加密归档、JSON/CSV 明文导出、隐私边界与恢复核验 |
| **[设计说明](DESIGN.md) · [贡献指南](CONTRIBUTING.md)** | 视觉规范、问题反馈模板与开发约定 |

---

## 快速构建

环境要求：`Flutter 3.50.4` · `Dart 3.14.4` · `JDK 21` · `Android SDK 36`

```sh
git clone https://github.com/520jiyue/PulseLog.git
cd PulseLog
flutter pub get
flutter run
```

运行静态检查与自动化测试：

```sh
flutter analyze && flutter test
```

<details>
<summary><strong>项目结构 &amp; Release 签名打包</strong></summary>

```text
lib/
├── main.dart                  应用入口与主导航
├── core/                      数据库、Riverpod 状态、加密、附件库、备份与通用组件
├── features/
│   ├── agent/                 AI 助手、模型客户端与草稿确认
│   ├── timeline/              今日时间线与就诊摘要
│   ├── daily_habits/          饮水与饮食
│   ├── workouts_sleep/        睡眠与运动
│   ├── vitals/                基础体征、趋势与采样明细
│   ├── medical_records/       病历、检验、用药与复查
│   ├── integrations/          小米运动健康直连与 GPX/CSV 导入
│   └── settings_backup/       档案与备份安全设置
└── seed/                      隔离示例数据
```

发布打包请保留 `pubspec.yaml` 中的 `sqlcipher4` 配置，并通过环境变量提供 `PULSELOG_KEYSTORE` 与 `PULSELOG_KEY_PASSWORD`（别名 `pulselog`）：

```sh
flutter build apk --release --target-platform android-arm,android-arm64,android-x64
```

</details>

---

## 常见问题

<details>
<summary><strong>不配置 AI 或不登录小米账号能用吗？</strong></summary>

可以。首次打开点左下角四格按钮进入「今日」，全部日常记录、体征、病历与复查均可离线手动维护。

</details>

<details>
<summary><strong>数据会上传到第三方服务器吗？</strong></summary>

手动记录保存在本机。使用 AI 时，提问、所选照片和启用的摘要会发往你配置的模型服务。小米同步直连小米服务，可随时断开。检查更新会访问 GitHub，诊断日志由你手动保存与分享。

</details>

<details>
<summary><strong>为什么无法截图？如何反馈问题？</strong></summary>

在「档案 → 更新与反馈」中，可检查正式版、预览并保存诊断日志。[查看操作步骤](docs/guide.md#更新与反馈)

Android 正式版默认开启防截屏与后台遮盖。提交 [Issue](https://github.com/520jiyue/PulseLog/issues) 时请尽量使用示例数据复现，切勿附带真实病历、备份、密钥或账号凭证。

</details>

---

<div align="center">

**v1.0.2 · 2027-01-03** · 手环补记、助手输入与更新反馈 · 仅作个人记录整理，不提供医疗诊断或处方

[MIT License](LICENSE) · [反馈问题](https://github.com/520jiyue/PulseLog/issues) · [回到顶部 ↑](#pulselog)

</div>
