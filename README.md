<p align="center"><strong>简体中文</strong> · <a href="README.en.md">English</a></p>

<p align="center">
  <img src="docs/brand/pulselog.png" width="94" height="94" alt="PulseLog">
</p>

<h1 align="center">PulseLog</h1>

<p align="center"><strong>把日常习惯、手环读数和就诊资料放在同一条时间线上。</strong></p>

<p align="center">用 Flutter 构建的本地优先健康手账。手动记录无需注册，可按需连接小米运动健康或自选 AI 模型。</p>

<p align="center">
  <a href="pubspec.yaml"><img src="https://img.shields.io/badge/Flutter-3.50.4-087FC5?style=flat-square&amp;logo=flutter&amp;logoColor=white" alt="Flutter 3.50.4"></a>
  <a href="pubspec.yaml"><img src="https://img.shields.io/badge/Dart-3.14.4-1263A9?style=flat-square&amp;logo=dart&amp;logoColor=white" alt="Dart 3.14.4"></a>
  <a href="https://github.com/520jiyue/PulseLog/releases/tag/v1.0.0"><img src="https://img.shields.io/badge/Android-7.0%2B-18845B?style=flat-square&amp;logo=android&amp;logoColor=white" alt="Android 7.0+"></a>
  <a href="lib/core/database"><img src="https://img.shields.io/badge/Storage-SQLCipher-6355D9?style=flat-square&amp;logo=sqlite&amp;logoColor=white" alt="SQLCipher"></a>
  <a href="https://github.com/520jiyue/PulseLog/releases/tag/v1.0.0"><img src="https://img.shields.io/badge/Release-v1.0.0-1565D8?style=flat-square" alt="v1.0.0"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-009A99?style=flat-square" alt="MIT License"></a>
</p>

<p align="center">
  <a href="#界面预览">界面预览</a> ·
  <a href="#下载安装">下载安装</a> ·
  <a href="#快速上手">快速上手</a> ·
  <a href="#核心功能">核心功能</a> ·
  <a href="#拍照记餐">拍照记餐</a> ·
  <a href="#设备同步">设备同步</a> ·
  <a href="#隐私与备份">隐私与备份</a> ·
  <a href="#源码构建">源码构建</a> ·
  <a href="#常见问题">常见问题</a>
</p>

<p align="center">
  <a href="https://github.com/520jiyue/PulseLog/releases/download/v1.0.0/PulseLog-v1.0.0-android.apk"><strong>↓ 下载 Android 安装包 · 79.2 MiB</strong></a>　 · 　<a href="CHANGELOG.md">更新日志</a>　 · 　<a href="https://github.com/520jiyue/PulseLog/issues">反馈问题</a>
</p>

> [!NOTE]
> 日常记录和病历可以离线使用。数据库和附件在本机加密保存，手机里的数据由你保管。**换机、卸载或从测试版迁移前，请先[导出并验证备份](#隐私与备份)。**

## 为什么做 PulseLog

上次看诊时体重是多少？最近一周睡了多久？那天手表记录了几十次血氧，哪一次是出门跑步前测的？

这些问题常常要翻几处记录才能回答。PulseLog 让你从**日期、指标、就诊**三个角度找回同一段生活。

- **从一天看起**　早上的体重、中午的饭、下午的一杯水和晚上的运动按时间排列。忘记记录也能回到那天补上。
- **从变化看起**　选 7 天、30 天、90 天、1 年或全部查看趋势。手表采样先按天汇总，点开才显示每一次读数。
- **从一次复查看起**　就诊前打开摘要，核对近 90 天的体征、当前用药、待复查事项和最近 3 次就诊。就诊后再补病历和下次复查日期。

## 界面预览

<p align="center">
  <img src="docs/images/today.png" width="24%" alt="今日，日历与饮水进度">
  <img src="docs/images/sleep.png" width="24%" alt="生活，睡眠分期与清醒时长">
  <img src="docs/images/vitals.png" width="24%" alt="体征，90 天体重曲线">
  <img src="docs/images/archive.png" width="24%" alt="档案，病历、复查和数据管理">
</p>

<p align="center"><strong>今日</strong>　选日期　 · 　<strong>生活</strong>　看习惯　 · 　<strong>体征</strong>　查趋势　 · 　<strong>档案</strong>　整理就诊</p>

下文用同一天的记录演示操作。所有界面都由应用组件和独立测试库渲染，人物、记录和读数均为示例。点击截图可放大。

## 下载安装

| 下载内容 | 适用场景 |
| --- | --- |
| **[PulseLog v1.0.0 通用 APK](https://github.com/520jiyue/PulseLog/releases/download/v1.0.0/PulseLog-v1.0.0-android.apk)** | Android 7.0 及以上，包含 ARMv7、ARM64、x86-64，手机上直接安装 |
| [SHA-256 校验文件](https://github.com/520jiyue/PulseLog/releases/download/v1.0.0/PulseLog-v1.0.0-android.apk.sha256) | 核对下载内容是否完整 |
| [最新版](https://github.com/520jiyue/PulseLog/releases/latest) · [所有版本](https://github.com/520jiyue/PulseLog/releases) | 查看安装包、版本说明和已知限制 |
| [v1.0.0 源码](https://github.com/520jiyue/PulseLog/tree/v1.0.0) | 查看本次正式版对应的源代码 |

本页展示的是新版图标。已发布的 v1.0.0 安装包仍使用原图标。

1. 在手机上下载 `.apk`，打开文件，按 Android 的系统提示安装。GitHub 自动提供的 Source code 压缩包仅供开发使用。
2. 首次打开会进入「助手」。点左下角 **四格按钮** 进入「今日」，无需填写模型密钥。
3. 想先看看完整效果，可在「档案 → 手环与数据源」底部点「载入示例」，体验后在原处点「清除示例」。

<details>
<summary><strong>在 Windows 上核对 APK 校验值</strong></summary>

在下载目录打开 PowerShell，执行以下命令。

```powershell
(Get-FileHash .\PulseLog-v1.0.0-android.apk -Algorithm SHA256).Hash.ToLowerInvariant()
```

v1.0.0 对应的 SHA-256 如下。若不一致，请暂停安装并从发布页重新下载。

```text
22c0396295d3c8f27c84d045d87e5177034d63dc8ea9003dbc2553d17273ac2f
```

</details>

> [!IMPORTANT]
> 正式版与调试版签名不同，可能提示安装包冲突。旧版里有数据时，先按[测试版迁移步骤](docs/backup.md#从测试版迁移或换手机)验证能恢复，再处理旧应用。

## 快速上手

<p align="center">
  <img src="docs/images/assistant.png" width="31%" alt="助手左下角是四格入口，顶部有配置 AI">
  <img src="docs/images/today.png" width="31%" alt="今日，1500 ml 占目标 2000 ml 的 75%">
  <img src="docs/images/timeline.png" width="31%" alt="今日记录，7 次饮水和 14 次血氧分别合并成一行">
</p>

| 第一次可以试试 | 操作 | 你会看到 |
| --- | --- | --- |
| 记一杯水 | 在「今日」点 **+200** | 总量增加 200 ml，进度环同步变化 |
| 补记昨天 | 点日历选昨天，再点容量 | 时间选择器默认使用所选日期，取消就不保存 |
| 找一笔记录 | 下滑到「今日记录」，点右侧「分类」 | 只看所选类别，清除筛选可回到完整列表 |
| 跨天回顾 | 点「今日记录」旁的箭头，切换「全部记录」 | 在连续的时间线里查看多个日期 |
| 返回助手 | 点底部蓝色星光按钮 | 可以拍照、发文字或继续补充草稿 |

**读懂右图**　15:07 的 1500 ml 是当天 7 笔饮水的合计，11:15 的 98% 是 14 次血氧中的最新一次。同样占一行，饮水看总量，血氧看最新值。两行都可以点开核对。

## 核心功能

### 01　饮水 · 从一天展开到一杯

<p align="center">
  <img src="docs/images/water.png" width="31%" alt="喝水页，目标、剩余量和七日均值">
  <img src="docs/images/days.png" width="31%" alt="按天排列的饮水次数和 24 小时分布">
  <img src="docs/images/cups.png" width="31%" alt="同一分钟的三杯水可展开到每笔容量">
</p>

在「生活 → 喝水」点目标值修改每日目标。常用容量可以一键记录，茶和咖啡等其他饮品从右上角「记饮品」添加。

- **看进度**　当天 1500 ml，目标 2000 ml，完成 75%。下方的 1621 ml 是七日均值。
- **找时段**　每一天的小柱图按 24 小时展开，点一行进入当天明细。
- **改错账**　图中 15:07 的「白水 ×3」合计 600 ml。点开能看到 300、100、200 ml 三笔。只想删除误记的 100 ml，就在那一笔上左滑。误删可点「撤销」。

### 02　饮食、睡眠与运动 · 分清当天和七天

<p align="center">
  <img src="docs/images/meals.png" width="31%" alt="饮食，两餐共 900 kcal，营养素未填写">
  <img src="docs/images/sleep.png" width="31%" alt="睡眠，七日均值和指定夜晚的分期">
  <img src="docs/images/activity.png" width="31%" alt="运动，七天总量和每次跑步的距离、时长与消耗">
</p>

| 页面 | 图中数字 | 统计方式 |
| --- | --- | --- |
| 饮食 | 900 kcal | 早餐 360 加午餐 540。可手动「记一餐」或[拍照记餐](#拍照记餐)。未填写的营养素用「—」表示。 |
| 睡眠 | 7 小时 12 分 | 顶部是七天主睡眠均值，午睡单独记录。跨夜睡眠归到当地醒来日期。 |
| 运动 | 175 分钟 | 近七天共 5 次运动，合计 22.6 km。单次运动按当地开始日期归类，拖动曲线可看每天的变化。 |

<details>
<summary>为什么从 23:30 睡到 07:20，记录只有 7 小时 40 分？</summary>

起止相隔 470 分钟，其中清醒 10 分钟。深睡 92 分钟、浅睡 298 分钟、REM 70 分钟，实际合计 460 分钟。展开 1 月 1 日的主睡眠，还能看到设备提供的夜间心率、血氧和清醒次数。

</details>

### 03　体征 · 从体重标尺到手表明细

<p align="center">
  <img src="docs/images/weight.png" width="31%" alt="拖动体重标尺，支持小数微调">
  <img src="docs/images/recent.png" width="31%" alt="最近记录按天对照血氧与每日最低心率">
  <img src="docs/images/oxygen.png" width="31%" alt="血氧详情，14 次采样的曲线和各次时间">
</p>

**记体重**　打开「体征 → 记体征」，选体重和测量时间。点上次的数值作为起点，拖动标尺粗调，用加减按钮按 0.1 kg 微调，或点数字直接输入。核对后点「保存」。

**查趋势**　横向滑动指标栏，切换体重、身高、BMI、血压、静息心率、每日最低心率、血氧、血糖和体温。选好时间范围，沿曲线拖动即可读出各测量点。

**看高频记录**　「最近记录」展示最近 7 个有数据的当地日期，最多 30 个列表项。

| 数据类型 | 列表展示 | 点开后 |
| --- | --- | --- |
| 同步血氧 | 当天最新值、末次时间、次数与走势 | 例如图中 14 次，范围 94%–99%，最新 98%。可逐笔左滑删除或撤销。 |
| 静息心率、每日最低心率 | 分指标汇总，缺测留空 | 只查看所选指标，不用另一个指标补空缺 |
| 手动体征、成组血压 | 独立保留 | 保留手动测量和同次血压的对应关系 |

只有当地日期、数据来源、指标和单位一致的同步采样才会合并展示。[了解小米同步后的删除行为](#设备同步)。

### 04　档案 · 从一次门诊到下次复查

<p align="center">
  <img src="docs/images/profile.png" width="24%" alt="健康卡，身高、过敏史和紧急联系人">
  <img src="docs/images/visits.png" width="24%" alt="可按医院、诊断或症状搜索的病历">
  <img src="docs/images/lab.png" width="24%" alt="检验报告，按报告汇总检验项目">
  <img src="docs/images/review.png" width="24%" alt="就诊摘要，近期体征、用药、复查和就诊">
</p>

| 使用时机 | 从哪里进入 | 可以做什么 |
| --- | --- | --- |
| 第一次建档 | 档案 → 查看健康卡 → 编辑 | 填写血型、身高、过敏史、既往史和紧急联系人 |
| 门诊结束 | 病历档案 → 记病历 | 登记医院、科室、症状和诊断，添加附件与标签。可按门诊、急诊、住院或体检筛选 |
| 拿到报告 | 检验报告 → 记检验 | 填报告名称、医院、日期，再逐项录入数值或文本、单位、参考上下限 |
| 回家整理 | 用药记录 → 添加用药 | 记录名称、剂量、频次，分开管理当前用药与已结束的用药 |
| 约好复查 | 待复查 → 新增复查 | 写明事项和日期。复查后点「标为完成」，可在历史计划里查到 |
| 再次就诊 | 档案 → 就诊摘要 | 集中查看过敏史、近 90 天体征、当前用药、待复查和最近 3 次就诊 |

<details>
<summary><strong>查看用药和复查页面</strong></summary>

<p align="center">
  <img src="docs/images/medication.png" width="38%" alt="当前用药与已完成记录分开显示">
  <img src="docs/images/followup.png" width="38%" alt="查看计划日期并将复查标为完成">
</p>

图中的药品与剂量仅用于演示记录方式。就诊时请核对原始病历、药品和检验报告。PulseLog 用于整理个人记录，不提供诊断或处方。

</details>

## 拍照记餐

<p align="center">
  <img src="docs/images/ai-settings.png" width="31%" alt="选择兼容服务、填写模型名称并测试连接">
  <img src="docs/images/assistant.png" width="31%" alt="拍照或从相册添加一张餐食照片">
  <img src="docs/images/meals.png" width="31%" alt="确认后在饮食页查看当天餐食">
</p>

### 配置模型

在「档案 → AI 助手」选择预设，核对服务地址、模型名称和 API Key，依次点「测试连接」「保存配置」。拍照需要模型支持图片输入。可以先用一句文字测试，再试一张不含个人信息的餐食照片。

| 使用方式 | 怎么配 |
| --- | --- |
| 云端模型 | 选择 OpenAI 兼容协议。预设包括 OpenAI、DeepSeek、通义千问、硅基流动、OpenRouter 等。具体能力与费用看所选模型。 |
| Gemini | 使用「Gemini 兼容」预设。v1 的原生协议入口仍为预留。 |
| 本地 Ollama | 填写手机能访问的服务地址和已安装的模型名，密钥可留空。[查看连接限制](docs/connections.md#配置一次模型) |

### 从一张照片到一条记录

1. 点底部星光按钮进入助手，选择「拍照」或「相册」。
2. 用平时说话的方式补充日期、餐次和实际吃掉的份量。例如「昨天中午吃的，两个人分，米饭我吃了半碗」。
3. 检查草稿里的菜品、分量、热量和日期。点「编辑 → 调整时间」可手动修改。
4. 点「确认记录」或「保存并确认记录」，再回到用餐当天查看。

| 发给助手的内容 | 日期和时间如何处理 |
| --- | --- |
| 只发一张照片 | 助手追问日期，可以直接回复「昨天」 |
| 这是昨天吃的 | 先确定日期，无需编一个具体时刻 |
| 昨天中午吃的 | 预填昨天 12:00，可以再改 |
| 昨天晚上七点半吃的 | 按昨天 19:30 处理 |

> [!TIP]
> 在外就餐时，汤汁、配料和共享菜品的实际份量很难从照片判断。发送时多写一句「酱汁没吃，主菜吃了一半」，再核对草稿。**确认后才会写入饮食记录。**

## 设备同步

<p align="center">
  <img src="docs/images/sources.png" width="31%" alt="手环与数据源里的小米运动健康和文件导入入口">
  <img src="docs/images/timeline.png" width="31%" alt="运动、睡眠与高频读数在时间线上归到同一天">
  <img src="docs/images/oxygen.png" width="31%" alt="当日血氧的单次明细">
</p>

### 小米运动健康

先让手表或手环与小米运动健康完成同步，再进入「档案 → 手环与数据源 → 连接小米账号」。选择绑定设备的账号登录，按提示完成验证并同步最近 14 天。若显示「继续同步」，点它接着拉取未完成的数据。

| 可同步的数据 | 在哪里核对 | 容易混淆的地方 |
| --- | --- | --- |
| 主睡眠、午睡、分期及可用的夜间指标 | 生活 → 睡眠 | 昨晚入睡，今天醒来，在今天查看 |
| 运动类型、时间、时长、距离等 | 生活 → 运动 | 同一时段的手动和同步记录可能需要核对 |
| 血氧、静息心率、每日最低心率、体重 | 体征 → 基础体征 | 以设备实际采集并上传到小米账号的内容为准 |

- **手动刷新**　「立即同步」回看最近 14 天。连接成功后，启动或回到前台时会检查同步间隔，达到 15 分钟可自动回看最近 7 天。
- **删除规则**　相同外部记录以小米云端为准。只在本机删除，下一次同步到它时可能重新出现。
- **停止同步**　点「断开连接」清除本机连接凭证。已经导入的记录仍会保留。

这是非官方接入，受地区、账号和服务接口变化影响。应用通过小米云端获取数据，不直接配对蓝牙手环。[查看连接与排查教程](docs/connections.md#小米运动健康)

### GPX 与 CSV 文件导入

在「手环与数据源 → 导入 GPX / CSV 文件」点「选择文件」。GPX 适合导入一场运动，建议文件包含带时间的 `trkpt` 轨迹点。CSV 适合迁入体重、身高、血压、血糖、心率、血氧、体温等测量值。

```csv
recorded_at,metric_type,value,unit
2026-12-28T07:30:00,weight,68.5,kg
2026-12-28T08:00:00,resting_hr,62,bpm
2026-12-28T08:15:00,spo2,98,%
```

[下载 CSV 模板](https://raw.githubusercontent.com/520jiyue/PulseLog/master/docs/examples/health.csv) · [查看 8 种指标与单位](docs/connections.md#csv-体征模板)

模板是 UTF-8 文本，时间不带时区时按设备当地时间解析。导入前请替换示例值并核对单位。文件导入会写入普通记录，不能通过「清除示例」移除。

## 隐私与备份

<p align="center">
  <img src="docs/images/archive.png" width="38%" alt="档案底部可以进入备份与安全">
  <img src="docs/images/backup.png" width="38%" alt="备份、安全开关、明文导出与清除数据">
</p>

### 哪些数据会离开手机

| 操作 | 数据去向 | 可以控制什么 |
| --- | --- | --- |
| 手动记录、查看病历 | 本机 SQLCipher 数据库与加密附件存储 | 开启应用锁。Android 正式版默认开启防截屏与遮盖。 |
| 使用 AI | 所选服务会接收当前输入、照片和最近的相关对话 | 可关闭近 7 天日常摘要。关闭照片本地保存后，识别时仍需发送本次照片。 |
| 连接小米 | 与小米服务通信以登录和同步 | 可断开连接，手动维护已导入的数据。 |
| 备份或导出 | 写入你选择的位置 | 选择加密归档，或自行妥善保管明文文件。 |

### 换手机时怎么做

> [!WARNING]
> 恢复会覆盖目标设备上的档案。两台设备都有记录时，请先分别备份。**验证成功前，保留旧设备上的应用与数据。**

1. **旧手机**　进入「档案 → 备份与安全 → 导出加密备份」，两次输入至少 8 位的口令，把 `.pulselog` 文件另存到应用目录之外，口令分开保管。
2. **新手机**　点「恢复加密备份」，选文件并输入口令。在预览中核对日期范围、记录数、附件数和缺失附件数。
3. **验证**　确认可覆盖后再恢复。分别打开一笔近期记录、一份早期病历和一份附件，核对成功后再处理旧设备。
4. **重新连接**　AI 密钥保存在系统密钥库中，不随备份迁移。按需重新配置，并检查手环连接。

| 格式 | 包含什么 | 适合用途 |
| --- | --- | --- |
| `.pulselog` | 数据库快照和归档附件，口令保护 | 换机、重装、定期备份 |
| JSON 明文 | 饮水、饮食、就诊、体征、检验报告和结果，不含附件文件 | 结构化分析 |
| CSV 明文 | 体征时间、时区、指标、数值、单位等 | 表格筛选和统计 |

[完整的安装、备份与恢复教程](docs/backup.md) · [AI 照片与摘要设置](docs/connections.md#发送前的隐私设置)

## 源码构建

v1 使用 Flutter 3.50.4、Dart 3.14.4、JDK 21 和 Android SDK 36 构建。调试运行无需正式签名。推荐使用独立模拟器，避免和已有个人档案的同包名应用发生安装冲突。

```sh
git clone https://github.com/520jiyue/PulseLog.git
cd PulseLog
flutter doctor -v
flutter pub get
flutter devices
flutter run
```

### 技术栈

| 层次 | 选择 | 在项目中的用途 |
| --- | --- | --- |
| 界面 | Flutter、Material UI、fl_chart | 记录卡片、体征曲线、睡眠分期和交互动效 |
| 状态 | Riverpod | 将数据流和日期范围传给各页面 |
| 持久化 | Drift、SQLite、SQLCipher | 本地关系数据、按时间窗口读取、数据库加密 |
| 安全 | flutter_secure_storage、local_auth、cryptography | 系统密钥存储、应用解锁和附件保护 |
| 数据接入 | 小米运动健康、GPX、CSV、OpenAI 兼容接口 | 设备数据、文件导入和 AI 草稿 |

### 项目结构

```text
lib/
├── main.dart                   应用入口与主导航
├── core/
│   ├── database/               表结构、数据库与档案
│   ├── providers/              状态与查询
│   ├── backup/                 快照、恢复、导出
│   ├── security/               应用锁与密钥管理
│   ├── vault/                  附件存储
│   ├── sync/                   同步逻辑
│   ├── theme/                  主题与颜色
│   └── widgets/                通用组件
├── features/
│   ├── timeline/               今日时间线、就诊摘要
│   ├── daily_habits/           饮水与饮食
│   ├── workouts_sleep/         运动与睡眠
│   ├── vitals/                 体征、趋势与采样明细
│   ├── medical_records/        病历、检验、用药与复查
│   ├── agent/                  AI 设置、对话与草稿
│   ├── integrations/           小米接入与文件导入
│   └── settings_backup/        档案首页、备份与安全设置
└── seed/                       演示数据
```

### 测试与打包

```sh
flutter analyze
flutter test
```

修改具体功能时，也可以单独跑相应的回归测试。

| 验证场景 | 测试文件 |
| --- | --- |
| 日期追问与餐食草稿 | [meal_flow_test.dart](test/features/agent/meal_flow_test.dart) |
| 高频采样、分组和明细 | [recent_vitals_test.dart](test/features/vitals/recent_vitals_test.dart) |
| 手表同步与重复数据 | [wearable_sync_test.dart](test/features/integrations/wearable_sync_test.dart) |
| 体重标尺、睡眠动效 | [weight_interaction_test.dart](test/weight_interaction_test.dart) · [sleep_motion_test.dart](test/sleep_motion_test.dart) |
| 加密备份与恢复 | [backup_service_test.dart](test/core/backup/backup_service_test.dart) |

<details>
<summary><strong>自行签名并构建通用 APK</strong></summary>

保留 [pubspec.yaml](pubspec.yaml) 中的 `sqlcipher4` 构建配置。按 [Gradle 脚本](android/app/build.gradle.kts) 准备自己的签名材料，别名 `pulselog`，密钥和密钥库使用相同口令。

- `PULSELOG_KEYSTORE` 指向仓库之外的密钥库绝对路径。
- `PULSELOG_KEY_PASSWORD` 通过本机环境或 CI 的秘密管理功能提供。

```sh
flutter build apk --release --target-platform android-arm,android-arm64,android-x64
```

输出位于 `build/app/outputs/flutter-apk/app-release.apk`。请勿提交密钥库、口令或个人档案。

</details>

## 常见问题

<details>
<summary><strong>不配置 AI 或登录小米可以用吗？</strong></summary>

可以。首次启动点左下角四格按钮即可进入「今日」。饮水、饮食、睡眠、运动、体征、病历和复查都能手动维护。

</details>

<details>
<summary><strong>记录刚刚保存，为什么在今日找不到？</strong></summary>

检查顶部日期和右侧「分类」。补记内容归到选定日期，睡眠归到醒来那天。血氧和饮水还可能收在当天的汇总行里。

</details>

<details>
<summary><strong>为什么 AI 测试连接成功，却看不懂图片？</strong></summary>

连接测试通过并不能确认所选模型支持图片。请核对模型能力、所用接口和模型名称。Gemini 请选择兼容预设。

</details>

<details>
<summary><strong>能直连 Apple 健康、Health Connect 或导入 FIT 吗？</strong></summary>

v1 的文件选择入口支持 GPX 和 CSV。页面上还有其他平台的预留入口，当前可用能力以实际接入为准。仓库含 iOS 工程，当前仅发布 Android 安装包。

</details>

<details>
<summary><strong>为什么无法截图？怎样反馈问题？</strong></summary>

Android 正式版默认启用防截屏与遮盖。请优先用演示数据重现问题，按[反馈模板](CONTRIBUTING.md#反馈问题)提供版本、操作路径、预期和实际结果。不要公开病历、轨迹、备份、原始日志、账号凭证、验证码或密钥。

</details>

## 版本与贡献

**[v1.0.0](https://github.com/520jiyue/PulseLog/releases/tag/v1.0.0) · 2026-12-31**　首个 Android 正式版。发布时通过静态分析和 85 项自动化测试，完成 Android 16 x86-64 模拟器安装与页面检查。尚未完成 ARM 真机和 iOS 验收，发布时未联网复测小米登录与第三方模型。

欢迎分享复现步骤、改进文档或提交代码。开发前可先看 [贡献指南](CONTRIBUTING.md)、[设计说明](DESIGN.md) 和 [阶段验收记录](docs/optimization_verification.md)。项目使用 [MIT 许可证](LICENSE)。

<p align="center">
  <a href="docs/guide.md">图文手册</a> ·
  <a href="docs/connections.md">AI 与数据源</a> ·
  <a href="docs/backup.md">安装与换机</a> ·
  <a href="CHANGELOG.md">更新日志</a> ·
  <a href="#pulselog">回到顶部 ↑</a>
</p>
