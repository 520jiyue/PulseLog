<div align="center">

<img src="docs/brand/pulselog.png" width="112" height="112" alt="PulseLog Logo" />

# PulseLog

**Daily habits, wearable readings, and medical records — on one timeline.**

Local-first · No account required · Encrypted on device · Bring your own AI & wearable sync

<br />

[![Release](https://img.shields.io/badge/Release-v1.0.0-E11D48?style=flat-square)](https://github.com/520jiyue/PulseLog/releases/tag/v1.0.0)
[![Android](https://img.shields.io/badge/Android-7.0%2B-0F172A?style=flat-square&logo=android&logoColor=white)](https://github.com/520jiyue/PulseLog/releases/tag/v1.0.0)
[![Flutter](https://img.shields.io/badge/Flutter-3.50.4-0A84FF?style=flat-square&logo=flutter&logoColor=white)](pubspec.yaml)
[![SQLCipher](https://img.shields.io/badge/Storage-SQLCipher-334155?style=flat-square&logo=sqlite&logoColor=white)](lib/core/database)
[![License](https://img.shields.io/badge/License-MIT-10B981?style=flat-square)](LICENSE)

<br />

**[↓ Download Android APK (79.2 MiB)](https://github.com/520jiyue/PulseLog/releases/download/v1.0.0/PulseLog-v1.0.0-android.apk)**
&nbsp;·&nbsp;
[User Guide](docs/guide.md)
&nbsp;·&nbsp;
[AI &amp; Sync](docs/connections.md)
&nbsp;·&nbsp;
[Changelog](CHANGELOG.md)
&nbsp;·&nbsp;
[简体中文](README.md)

</div>

<br />

<p align="center">
  <img src="docs/images/assistant.png" width="23%" alt="AI Assistant" />
  <img src="docs/images/today.png" width="23%" alt="Today Overview" />
  <img src="docs/images/vitals.png" width="23%" alt="Vitals Trend" />
  <img src="docs/images/archive.png" width="23%" alt="Health Records" />
</p>

<p align="center">
  <sub>Assistant &nbsp;·&nbsp; Today &nbsp;·&nbsp; Vitals &nbsp;·&nbsp; Records (synthetic demo data; app UI is in Simplified Chinese)</sub>
</p>

---

## Highlights

<table>
  <tr>
    <td width="33%" valign="top">
      <strong>Effortless Daily Logs</strong><br /><br />
      Track water, meals, sleep, and workouts in seconds. Connect any OpenAI-compatible <b>BYOK vision model</b> for meal photo estimates — every write waits for your confirmation card.
    </td>
    <td width="33%" valign="top">
      <strong>Wearables &amp; Imports</strong><br /><br />
      Optional direct <b>Mi Fitness</b> cloud sync (sleep, heart rate, SpO2, weight, workouts), plus idempotent <b>GPX</b> and <b>CSV</b> imports. High-frequency samples collapse cleanly by day.
    </td>
    <td width="33%" valign="top">
      <strong>Local-First &amp; Visit-Ready</strong><br /><br />
      Stored locally with <b>SQLCipher</b> and encrypted attachment storage, optional app lock, and screenshot protection. One-screen appointment summary covers allergies, 90-day vitals, meds, and recent visits.
    </td>
  </tr>
</table>

> **Note**: Manual logging works completely offline with no account or API key. The new icon shown above is in the repo; the published `v1.0.0` APK still uses the previous icon.

---

## Download

| Asset | Details |
| --- | --- |
| **[PulseLog-v1.0.0-android.apk](https://github.com/520jiyue/PulseLog/releases/download/v1.0.0/PulseLog-v1.0.0-android.apk)** | Universal APK for Android 7.0+ (ARMv7 / ARM64 / x86-64) |
| [SHA-256 Checksum](https://github.com/520jiyue/PulseLog/releases/download/v1.0.0/PulseLog-v1.0.0-android.apk.sha256) | Verify download integrity |
| [All Releases](https://github.com/520jiyue/PulseLog/releases) · [v1.0.0 Source](https://github.com/520jiyue/PulseLog/tree/v1.0.0) | Release notes and source tree |

<details>
<summary><strong>Verify APK (PowerShell) &amp; Upgrade Note</strong></summary>

```powershell
(Get-FileHash .\PulseLog-v1.0.0-android.apk -Algorithm SHA256).Hash.ToLowerInvariant()
```

Expected SHA-256:

```text
22c0396295d3c8f27c84d045d87e5177034d63dc8ea9003dbc2553d17273ac2f
```

> Release and debug builds use different signatures. Back up and verify an existing install before replacing it.

</details>

---

## Documentation

Detailed walkthroughs and templates live in dedicated guides (currently in Chinese):

| Guide | What's inside |
| --- | --- |
| **[User Guide](docs/guide.md)** | Water, meals, sleep stages, workouts, weight ruler, visits, meds, and follow-ups |
| **[AI &amp; Data Sources](docs/connections.md)** | OpenAI / DeepSeek / Qwen / Gemini-compat / Ollama presets, Mi Fitness, and CSV/GPX templates |
| **[Install &amp; Backups](docs/backup.md)** | Encrypted `.pulselog` archives, plaintext JSON/CSV export, privacy boundaries, and migration |
| **[Design](DESIGN.md) · [Contributing](CONTRIBUTING.md)** | Design tokens, issue guidelines, and development workflow |

---

## Build from Source

Requires `Flutter 3.50.4`, `Dart 3.14.4`, `JDK 21`, and `Android SDK 36`.

```sh
git clone https://github.com/520jiyue/PulseLog.git
cd PulseLog
flutter pub get
flutter run
```

Analyze and run tests:

```sh
flutter analyze && flutter test
```

<details>
<summary><strong>Project Layout &amp; Release APK Build</strong></summary>

```text
lib/
├── main.dart                  App entry & shell navigation
├── core/                      Database, Riverpod providers, security, vault, backup & UI kit
├── features/
│   ├── agent/                 AI assistant, provider clients & draft cards
│   ├── timeline/              Today timeline & visit summary
│   ├── daily_habits/          Water & meal logging
│   ├── workouts_sleep/        Sleep & workout tracking
│   ├── vitals/                Vitals, trends & sample drill-down
│   ├── medical_records/       Visits, labs, medications & follow-ups
│   ├── integrations/          Mi Fitness sync & GPX/CSV import
│   └── settings_backup/       Records hub, backup & privacy settings
└── seed/                      Isolated demo data
```

Keep the `sqlcipher4` hook in `pubspec.yaml`, then pass `PULSELOG_KEYSTORE` and `PULSELOG_KEY_PASSWORD` (alias `pulselog`):

```sh
flutter build apk --release --target-platform android-arm,android-arm64,android-x64
```

</details>

---

## FAQ

<details>
<summary><strong>Can I use PulseLog without AI or Mi Fitness?</strong></summary>

Yes. Tap the bottom-left four-square button to enter Today and log everything offline by hand.

</details>

<details>
<summary><strong>Does my data go to a third-party server?</strong></summary>

No relay servers. Manual entries stay on device; AI requests go directly to your configured provider (7-day summary is toggleable); Mi Fitness connects directly to Xiaomi and can be disconnected anytime.

</details>

<details>
<summary><strong>How do I report a bug?</strong></summary>

Open an [issue](https://github.com/520jiyue/PulseLog/issues) using synthetic sample data. Never attach real medical records, backups, API keys, or account credentials. (Release builds enable screenshot protection by default.)

</details>

---

<div align="center">

**v1.0.0 · 2026-12-31** · Static analysis &amp; 85 automated tests passed · Record-keeping only, not medical advice

[MIT License](LICENSE) · [Issues](https://github.com/520jiyue/PulseLog/issues) · [Back to top ↑](#pulselog)

</div>
