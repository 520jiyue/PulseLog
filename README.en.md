<p align="center"><a href="README.md">简体中文</a> · <strong>English</strong></p>

<p align="center">
  <img src="docs/brand/pulselog.png" width="94" height="94" alt="PulseLog">
</p>

<h1 align="center">PulseLog</h1>

<p align="center"><strong>Your daily habits, wearable readings and medical history on one timeline.</strong></p>

<p align="center">A local-first health journal built with Flutter. Log by hand without an account, or connect Mi Fitness and your own AI provider.</p>

<p align="center">
  <a href="pubspec.yaml"><img src="https://img.shields.io/badge/Flutter-3.50.4-087FC5?style=flat-square&amp;logo=flutter&amp;logoColor=white" alt="Flutter 3.50.4"></a>
  <a href="pubspec.yaml"><img src="https://img.shields.io/badge/Dart-3.14.4-1263A9?style=flat-square&amp;logo=dart&amp;logoColor=white" alt="Dart 3.14.4"></a>
  <a href="https://github.com/520jiyue/PulseLog/releases/tag/v1.0.0"><img src="https://img.shields.io/badge/Android-7.0%2B-18845B?style=flat-square&amp;logo=android&amp;logoColor=white" alt="Android 7.0+"></a>
  <a href="lib/core/database"><img src="https://img.shields.io/badge/Storage-SQLCipher-6355D9?style=flat-square&amp;logo=sqlite&amp;logoColor=white" alt="SQLCipher"></a>
  <a href="https://github.com/520jiyue/PulseLog/releases/tag/v1.0.0"><img src="https://img.shields.io/badge/Release-v1.0.0-1565D8?style=flat-square" alt="v1.0.0"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-009A99?style=flat-square" alt="MIT License"></a>
</p>

<p align="center">
  <a href="#gallery">Gallery</a> ·
  <a href="#install">Install</a> ·
  <a href="#first-steps">First steps</a> ·
  <a href="#features">Features</a> ·
  <a href="#photo-logging">Photo logging</a> ·
  <a href="#sync">Sync</a> ·
  <a href="#privacy-and-backups">Privacy and backups</a> ·
  <a href="#build">Build</a> ·
  <a href="#faq">FAQ</a>
</p>

<p align="center">
  <a href="https://github.com/520jiyue/PulseLog/releases/download/v1.0.0/PulseLog-v1.0.0-android.apk"><strong>↓ Download APK · 79.2 MiB</strong></a>　 · 　<a href="CHANGELOG.md">Changelog</a>　 · 　<a href="https://github.com/520jiyue/PulseLog/issues">Report an issue</a>
</p>

> [!NOTE]
> The app interface is in Simplified Chinese. This guide includes the labels you will see on screen. Your database and attachments stay encrypted on the device. [Verify a backup](#privacy-and-backups) before you uninstall or switch phones.

## Why PulseLog?

How much did I weigh at my last appointment? Which of today's oxygen readings came before my run? How long did I sleep last week?

PulseLog gives you three ways to find the answer.

- **By day** · Put a morning weigh-in, a meal, a run and a visit on the same timeline. Pick a past day to fill a gap.
- **By measurement** · Explore 7 days, 30 days, 90 days, a year or your full history. Frequent watch samples take a single row, with the underlying readings one tap away.
- **By appointment** · Review recent measurements, current medication, pending follow-ups and your last three visits in one place.

## Gallery

<p align="center">
  <img src="docs/images/today.png" width="24%" alt="Today with calendar and water progress">
  <img src="docs/images/sleep.png" width="24%" alt="Sleep stages and weekly averages">
  <img src="docs/images/vitals.png" width="24%" alt="Weight over 90 days">
  <img src="docs/images/archive.png" width="24%" alt="Personal health records and settings">
</p>

<p align="center">今日 · Today　 /　 生活 · Habits　 /　 体征 · Vitals　 /　 档案 · Records</p>

All screens were rendered from the app using an isolated test database with synthetic records. Open any screenshot to see it at full size.

## Install

| File | Use |
| --- | --- |
| [Android v1.0.0 APK](https://github.com/520jiyue/PulseLog/releases/download/v1.0.0/PulseLog-v1.0.0-android.apk) | Android 7.0 or newer, with ARMv7, ARM64 and x86-64 libraries |
| [SHA-256 checksum](https://github.com/520jiyue/PulseLog/releases/download/v1.0.0/PulseLog-v1.0.0-android.apk.sha256) | Check the downloaded APK |
| [Latest release](https://github.com/520jiyue/PulseLog/releases/latest) · [Release history](https://github.com/520jiyue/PulseLog/releases) | Packages, notes and known limitations |
| [v1.0.0 source](https://github.com/520jiyue/PulseLog/tree/v1.0.0) | Source code for the published build |

The logo above is new. The published v1.0.0 APK still uses the previous icon.

Download the APK on your phone and open it to install. The source archives are for developers. If Android reports a signature conflict with a previous debug build, keep the old installation until you have restored a backup successfully on a separate device.

<details>
<summary>Verify the APK using PowerShell</summary>

Run this in your Downloads folder.

```powershell
(Get-FileHash .\PulseLog-v1.0.0-android.apk -Algorithm SHA256).Hash.ToLowerInvariant()
```

Expected SHA-256 for v1.0.0

```text
22c0396295d3c8f27c84d045d87e5177034d63dc8ea9003dbc2553d17273ac2f
```

If the values differ, download a fresh copy from the release page before installing.

</details>

## First steps

<p align="center">
  <img src="docs/images/assistant.png" width="31%" alt="Assistant with a grid button in the lower left">
  <img src="docs/images/today.png" width="31%" alt="Today with water shortcuts">
  <img src="docs/images/timeline.png" width="31%" alt="Timeline with water and blood oxygen groups">
</p>

1. In the assistant, tap the **four squares** at the bottom left to open Today (今日). The blue sparkle button takes you back.
2. Tap **+200** to log 200 ml. To add yesterday's drink, select yesterday on the calendar first. Confirm the time or cancel without saving.
3. Scroll down to the timeline. Use 分类 to filter by category. Tap the arrow beside 今日记录 and select 全部记录 to browse across dates.
4. For a guided tour with sample data, open 档案 → 手环与数据源 → 载入示例. Use 清除示例 in the same place to remove those samples.

In the right screenshot, **1500 ml** is the sum of seven drinks. **98%** is the latest of fourteen oxygen readings. Tap either row to see individual entries.

## Features

### Water

<p align="center">
  <img src="docs/images/water.png" width="31%" alt="Water target and seven-day average">
  <img src="docs/images/days.png" width="31%" alt="Daily totals and hourly distributions">
  <img src="docs/images/cups.png" width="31%" alt="Three drinks at 15:07 expanded">
</p>

Tap the target on the blue card in 生活 → 喝水 to change it. Use 记饮品 for coffee or tea. Here 1500 ml is 75% of a 2000 ml target. The 1621 ml below the card is a seven-day average.

Select a date and open 白水 ×3. The three drinks at 15:07 add up to 600 ml. Swipe left on one entry to delete just that drink. Tap 撤销 to undo.

### Food, sleep and exercise

<p align="center">
  <img src="docs/images/meals.png" width="31%" alt="Breakfast and lunch total 900 kcal">
  <img src="docs/images/sleep.png" width="31%" alt="Main sleep and stages for one night">
  <img src="docs/images/activity.png" width="31%" alt="Five workouts across seven days">
</p>

| Screen | What the number means |
| --- | --- |
| 饮食 · Food | Breakfast at 360 kcal and lunch at 540 kcal total 900 kcal. A dash indicates missing nutrient data. Tap 记一餐 to enter a meal manually. |
| 睡眠 · Sleep | 7 h 12 min is the seven-day average for main sleep. Naps are separate. Look up an overnight sleep on the local date you woke up. |
| 运动 · Exercise | 175 minutes and 22.6 km cover five workouts in seven days. Each session belongs to its local start date. Drag across the graph to inspect a day. |

**Why does 23:30 to 07:20 show 7 h 40 min?** The 470-minute interval includes 10 minutes awake. Deep sleep (92), light sleep (298) and REM (70) total 460 minutes.

### Weight and wearable readings

<p align="center">
  <img src="docs/images/weight.png" width="31%" alt="Weight ruler with fine adjustments">
  <img src="docs/images/recent.png" width="31%" alt="Daily readings grouped by metric">
  <img src="docs/images/oxygen.png" width="31%" alt="Oxygen detail with timestamps and range">
</p>

In 体征 → 记体征, select 体重 and check the date. Start with the previous weight, drag the ruler and adjust in 0.1 kg steps, or tap the number to type. Tap 保存 to save. Swipe along the metric selector for height, BMI, blood pressure, resting heart rate, daily minimum heart rate, oxygen saturation, glucose and temperature.

Recent entries cover the last seven local dates with data, up to 30 list items. Synced samples share a row only when the local date, source, metric and unit match. Resting heart rate remains separate from the daily minimum. Manual readings and blood pressure pairs stay distinct.

The right screen shows 14 samples ranging from 94% to 99%. The most recent is 98% at 11:15. Swipe left on a reading to delete it, or tap 撤销 to undo. See [sync behavior](#sync) before removing cloud data.

### Health records

<p align="center">
  <img src="docs/images/profile.png" width="24%" alt="Personal health card">
  <img src="docs/images/visits.png" width="24%" alt="Searchable visit records">
  <img src="docs/images/lab.png" width="24%" alt="Lab reports and items">
  <img src="docs/images/review.png" width="24%" alt="Appointment summary">
</p>

| When | Where | What to record |
| --- | --- | --- |
| Setting up | 档案 → 查看健康卡 | Blood type, height, allergies, prior conditions and emergency contact |
| After a visit | 病历档案 → 记病历 | Hospital, department, symptoms, diagnosis, tags and attachments |
| Receiving lab results | 检验报告 → 记检验 | Report date, item names, numeric or text results, units and reference bounds |
| Updating medication | 用药记录 → 添加用药 | Name, dose and frequency. Keep current and past medication separate. |
| Scheduling a follow-up | 待复查 → 新增复查 | Task and date. Tap 标为完成 when done. |
| Before a visit | 档案 → 就诊摘要 | Review the last 90 days of measurements, current medication, pending follow-ups and the last three visits. |

<details>
<summary>Medication and follow-up screens</summary>

<p align="center">
  <img src="docs/images/medication.png" width="38%" alt="Current and completed entries">
  <img src="docs/images/followup.png" width="38%" alt="Scheduled follow-up and completion control">
</p>

All entries are examples. Check original reports and prescriptions when reviewing your history. PulseLog is for record keeping and does not provide diagnoses or prescriptions.

</details>

## Photo logging

<p align="center">
  <img src="docs/images/ai-settings.png" width="31%" alt="AI settings with provider presets">
  <img src="docs/images/assistant.png" width="31%" alt="Camera and photo library buttons">
  <img src="docs/images/meals.png" width="31%" alt="Food log after confirmation">
</p>

1. Open 档案 → AI 助手. Pick an OpenAI-compatible preset, check the base URL, model and API key, then tap 测试连接 and 保存配置. For Gemini, use Gemini 兼容. The native adapter is reserved. A local Ollama endpoint may use a blank key.
2. Choose a vision-capable model. A successful text connection test does not establish image support.
3. Open the assistant and select 拍照 for the camera or 相册 for the photo library. Add the actual portion you ate, especially when sharing a dish.
4. Check the meal draft. Tap 编辑 → 调整时间 to change its time. Tap 确认记录 or 保存并确认记录 to write the meal to the journal.

| Example message | Result |
| --- | --- |
| Photo only | The assistant asks for the date. |
| 昨天吃的 | Yesterday, without requiring an exact time |
| 昨天中午 | Yesterday at 12:00, editable |
| 昨天晚上七点半 | Yesterday at 19:30 |

## Sync

<p align="center">
  <img src="docs/images/sources.png" width="31%" alt="Mi Fitness and file imports">
  <img src="docs/images/timeline.png" width="31%" alt="Timeline with synced activity">
  <img src="docs/images/oxygen.png" width="31%" alt="Individual oxygen readings">
</p>

### Mi Fitness

Sync your watch with Mi Fitness first. Open 档案 → 手环与数据源 → 连接小米账号 and sign in with the account linked to the device. Complete verification if prompted. Tap 继续同步 to resume an incomplete run.

- **Available records** depend on your account and device. Check 生活 for sleep stages, naps and workouts, and 体征 for oxygen, resting heart rate, daily minimum heart rate and weight.
- **Manual sync** looks back 14 days. At launch or on return to the foreground, a connected app can fetch the last seven days if at least 15 minutes have passed since sync.
- **Cloud precedence** means a locally deleted item may reappear if the same external record is fetched again. Disconnecting removes the connection credentials and leaves imported records on the phone.

This optional, unofficial integration uses Xiaomi cloud services. Availability varies by region and account.

### Import GPX or CSV

Select 导入 GPX / CSV 文件 → 选择文件. Use one GPX per workout, preferably with timestamped track points. For vitals, use UTF-8 CSV with a numeric value and a separate unit.

```csv
recorded_at,metric_type,value,unit
2026-12-28T07:30:00,weight,68.5,kg
2026-12-28T08:00:00,resting_hr,62,bpm
2026-12-28T08:15:00,spo2,98,%
```

[CSV template](docs/examples/health.csv) · [Supported units and metric codes](docs/connections.md#csv-体征模板)

Replace the example rows before importing. Timestamps without an offset use local time. Imports create regular records that the demo cleanup button will leave in place.

## Privacy and backups

<p align="center">
  <img src="docs/images/archive.png" width="38%" alt="Records and settings">
  <img src="docs/images/backup.png" width="38%" alt="Backup, export and privacy controls">
</p>

| Action | Where the data goes |
| --- | --- |
| Manual logging | Local SQLCipher database and encrypted attachments. App lock is optional. Screenshot protection is on by default in Android release builds. |
| AI requests | The provider receives your input, attached photos and recent conversation. You can disable the seven-day summary. Disabling local photo storage still sends images for analysis. |
| Mi Fitness | The app contacts Xiaomi for login and sync. You can disconnect at any time. |
| Export | You select the destination. JSON and CSV exports are plaintext. |

> [!WARNING]
> Restoring replaces the target records. Back up both devices separately if both contain data.

1. On the old phone, open 档案 → 备份与安全 → 导出加密备份. Enter a passphrase of at least eight characters twice. Save the `.pulselog` file outside the app and keep the passphrase separately.
2. On the new device, tap 恢复加密备份 and select the file. Check the date range, record counts and missing attachment count before confirming.
3. Verify a recent record, an older visit and an attachment before removing the old installation. Reconfigure your AI key, which stays in the system key store, and check your wearable connection.

Use the encrypted archive for migration. JSON covers selected daily records, visits, vitals and lab data without attachment files. CSV exports vitals for spreadsheet use.

## Build

The v1 build used Flutter 3.50.4, Dart 3.14.4, JDK 21 and Android SDK 36. Use a separate emulator to avoid a package conflict with an existing release installation.

```sh
git clone https://github.com/520jiyue/PulseLog.git
cd PulseLog
flutter doctor -v
flutter pub get
flutter analyze
flutter test
flutter run
```

| Source | Responsibilities |
| --- | --- |
| [Core](lib/core) | Riverpod providers, Drift storage, security, backups, attachment vault, theme and shared widgets |
| [Timeline](lib/features/timeline) · [Habits](lib/features/daily_habits) · [Activity](lib/features/workouts_sleep) | Date selection, daily logs, sleep and workouts |
| [Vitals](lib/features/vitals) · [Records](lib/features/medical_records) | Trends, measurements, visits and follow-ups |
| [Assistant](lib/features/agent) · [Integrations](lib/features/integrations) | Drafts, model clients, wearable sync and file import |
| [Tests](test) · [Demo data](lib/seed) | Regression coverage and sample records |

For a release build keep the `sqlcipher4` hook in [pubspec.yaml](pubspec.yaml). Set `PULSELOG_KEYSTORE` to the absolute path of your own keystore outside the repository. Supply `PULSELOG_KEY_PASSWORD` securely. The alias is `pulselog` and the key and store use the same password.

```sh
flutter build apk --release --target-platform android-arm,android-arm64,android-x64
```

The universal APK is written to `build/app/outputs/flutter-apk/app-release.apk`.

## FAQ

**Can I use it offline?** Yes. Use the grid button to skip the assistant and log manually. AI and cloud sync require access to their configured services.

**Why is an entry missing?** Check the selected date and category filter, then expand any grouped entries. Overnight sleep appears under the wake date.

**What about Health Connect, Apple Health and FIT?** The v1 file picker supports GPX and CSV. Other platform cards include placeholders. Android is the only published platform.

**What was tested?** The v1.0.0 release passed static analysis and 85 automated tests. Installation and screen checks ran on an Android 16 x86-64 emulator. ARM hardware and iOS were not validated. Live Xiaomi login and external models were not retested for the release.

**How can I report a bug?** [Open an issue](https://github.com/520jiyue/PulseLog/issues) with device, OS, app version, reproduction steps and expected behavior. Use sample records. Keep medical data, routes, raw logs, credentials and backups out of public reports.

[Contributing](CONTRIBUTING.md) · [Changelog](CHANGELOG.md) · [MIT license](LICENSE) · [Back to top](#pulselog)
