# PulseLog 架构设计与分阶段实施计划

## Goal Description

构建 **PulseLog**：一款面向个人的统一健康档案移动应用，将分散在医院工具、手机相册与手环 App 中的**病历档案、基础体征、睡眠生理数据与运动记录**整合到同一条可回看、可对照的个人健康时间线中，兼顾日常健康复盘与就诊复查快速查阅。

### 已确认的核心决策

| 维度 | 决策 |
| --- | --- |
| **客户端栈** | 纯 **Flutter (Dart)** 跨端应用（Android / iOS，架构支持后续扩展桌面端） |
| **服务端栈（后续）** | **Rust** 多端同步服务端（如 `axum` + `sqlx`），客户端先通过同步友好表结构与 `sync_outbox` 解耦 |
| **存储与隐私** | **本地优先**（`drift` + SQLite）+ 加密备份包导出/恢复（`.pulselog`） |
| **穿戴数据接入** | **暂留空、接口先行**：MVP 抽象出可插拔 `WearableConnector` / `FileImportAdapter` 层，内置手动录入与模拟数据；后续再按需接入开源组件 |

> [!NOTE]
> 此文档记录初期设计。实际构建步骤和发布范围见 README。

---

## 启动基线

> [!IMPORTANT]
> 按以下默认方案启动，正式保存真实数据前需通过隐私与恢复验收。
> 1. **首版目标设备**：默认优先跑通 **Android（+ 可选 Windows 桌面端快速预览 UI）**，代码保持对 iOS 兼容（无平台硬耦合）。
> 2. **加密策略分步落地**：开发期先跑通明文 Drift（**Phase 1A**），在存入真实健康数据前于 **Phase 1B** 完成数据库与附件静态加密、系统密钥存储、应用锁、后台遮盖、日志脱敏与系统备份排除。
> 3. **附件存储方式**：病历图片/PDF 采用**本地文件保险库（内容寻址 SHA-256 去重）+ SQLite 存元数据**，避免数据库膨胀并方便以后在 Rust 服务端做对象/增量同步。

---

## 系统架构设计

### 分层架构图

```mermaid
flowchart TD
    subgraph UI["Flutter UI Layer (Material 3)"]
        T1["总览与统一时间线"]
        T2["病历档案与复查模式"]
        T3["基础体征与趋势图表"]
        T4["睡眠/运动与设置备份"]
    end

    subgraph State["State & Routing"]
        RP["Riverpod Providers / Controllers"]
        GR["go_router 导航"]
    end

    subgraph Domain["Domain Layer (纯 Dart)"]
        UC["Use Cases (CRUD / 聚合 / 复查摘要 / 去重)"]
        REPO_IF["Repository 抽象接口"]
        CONN_IF["WearableConnector / FileImportAdapter (预留接口)"]
    end

    subgraph Data["Local-First Data Layer"]
        DRIFT["Drift (SQLite) 本地库 + sync_outbox"]
        VAULT["Attachment Vault (SHA-256 内容寻址文件库)"]
        BACKUP["Encrypted Backup Engine (.pulselog)"]
        STUB["Manual / Seed / Future OSS Adapters"]
    end

    subgraph Future["Future Extensions (后续阶段)"]
        OSS["开源穿戴适配器\n(health / health_connector / fit_tool / gpx)"]
        RUST["Rust Sync Server\n(axum + sqlx + Postgres/SQLite)"]
    end

    UI --> State --> Domain
    REPO_IF --> DRIFT
    REPO_IF --> VAULT
    UC --> BACKUP
    CONN_IF --> STUB
    STUB -.-> OSS
    DRIFT -.->|"sync_outbox 增量推送/拉取"| RUST
    VAULT -.->|"SHA-256 Blob 同步"| RUST
```

### 核心数据模型（同步友好 ER 图）

所有业务表统一携带同步元数据：`id (UUID v4)`、`created_at`、`updated_at`、`deleted_at`（软删除）、`sync_version`、`device_id`。时间字段统一存储 **UTC 毫秒时间戳 + `tz_offset_minutes`**，避免跨时区出行时夜间睡眠归日错乱。

```mermaid
erDiagram
    USER_PROFILE ||--o{ MEDICAL_VISITS : owns
    USER_PROFILE ||--o{ VITAL_RECORDS : owns
    USER_PROFILE ||--o{ WORKOUT_RECORDS : owns
    USER_PROFILE ||--o{ SLEEP_SESSIONS : owns
    USER_PROFILE ||--o{ DATA_SOURCES : owns
    METRIC_DEFINITIONS ||--o{ VITAL_RECORDS : defines
    MEDICAL_VISITS ||--o{ LAB_REPORTS : contains
    LAB_REPORTS ||--o{ LAB_RESULTS : includes
    MEDICAL_VISITS ||--o{ MEDICATIONS : prescribes
    MEDICAL_VISITS ||--o{ FOLLOW_UPS : schedules
    BLOBS ||--o{ MEDICAL_ATTACHMENTS : referenced_by
    MEDICAL_VISITS ||--o{ MEDICAL_ATTACHMENTS : has
    DATA_SOURCES ||--o| SOURCE_SYNC_STATE : local_state
    DATA_SOURCES ||--o{ VITAL_RECORDS : provides
    DATA_SOURCES ||--o{ SLEEP_SESSIONS : provides
    DATA_SOURCES ||--o{ WORKOUT_RECORDS : provides

    USER_PROFILE {
        string id PK
        string display_name
        string birth_date
        string biological_sex
        real default_height_cm
        string blood_type
        string allergies_json
        string chronic_conditions_json
        string emergency_contact
        int created_at
        int updated_at
        int deleted_at
        int sync_version
        string device_id
    }

    METRIC_DEFINITIONS {
        string code PK
        string display_name
        string category
        string canonical_unit
        int decimal_places
        string display_kind
        int sort_order
    }

    MEDICAL_VISITS {
        string profile_id FK
        string id PK
        int visit_date
        int tz_offset_minutes
        string hospital
        string department
        string doctor_name
        string visit_type
        string chief_complaint
        string diagnosis
        string notes
        string tags_json
        int created_at
        int updated_at
        int deleted_at
        int sync_version
        string device_id
    }

    LAB_REPORTS {
        string id PK
        string visit_id FK
        string profile_id FK
        string hospital
        int report_date
        int tz_offset_minutes
        string title
        string attachment_id FK
        string review_status
        int created_at
        int updated_at
        int deleted_at
        int sync_version
        string device_id
    }

    LAB_RESULTS {
        string id PK
        string report_id FK
        string item_code
        string item_name_raw
        real value_num
        string value_text
        string unit
        real ref_low
        real ref_high
        string abnormal_flag
        int confirmed_at
        int created_at
        int updated_at
        int deleted_at
        int sync_version
        string device_id
    }

    MEDICATIONS {
        string id PK
        string profile_id FK
        string visit_id FK
        string name
        string dosage
        string frequency
        int start_date
        int end_date
        string status
        string note
        int created_at
        int updated_at
        int deleted_at
        int sync_version
        string device_id
    }

    FOLLOW_UPS {
        string id PK
        string profile_id FK
        string visit_id FK
        int due_date
        string content
        string reminder_status
        int created_at
        int updated_at
        int deleted_at
        int sync_version
        string device_id
    }

    MEDICAL_ATTACHMENTS {
        string id PK
        string visit_id FK
        string category
        string file_name
        string mime_type
        int file_size
        string blob_id FK
        string ocr_text
        int created_at
        int updated_at
        int deleted_at
        int sync_version
        string device_id
    }

    BLOBS {
        string id PK
        string sha256 UK
        string vault_rel_path
        int created_at
        int updated_at
        int deleted_at
        int sync_version
        string device_id
    }

    DATA_SOURCES {
        string profile_id FK
        string id PK
        string provider_key
        string display_name
        int priority
        string config_json
        int created_at
        int updated_at
        int deleted_at
        int sync_version
        string device_id
    }

    SOURCE_SYNC_STATE {
        string source_id PK
        string record_type PK
        string last_sync_cursor
        int last_sync_at
        string status
        string last_error
    }

    VITAL_RECORDS {
        string profile_id FK
        string id PK
        string measurement_group_id
        string context_json
        string metric_type
        real value_num
        string unit
        int recorded_at
        int tz_offset_minutes
        string source_id FK
        string external_id
        string note
        int created_at
        int updated_at
        int deleted_at
        int sync_version
        string device_id
    }

    SLEEP_SESSIONS {
        string profile_id FK
        string id PK
        int start_at
        int end_at
        int tz_offset_minutes
        string sleep_type
        int end_offset_minutes
        int total_minutes
        int deep_minutes
        int light_minutes
        int rem_minutes
        int awake_minutes
        real sleep_score
        string stages_json
        string source_id FK
        string external_id
        int created_at
        int updated_at
        int deleted_at
        int sync_version
        string device_id
    }

    WORKOUT_RECORDS {
        string profile_id FK
        string id PK
        string activity_type
        int start_at
        int tz_offset_minutes
        int end_at
        int duration_seconds
        real distance_meters
        real calories_kcal
        real avg_hr
        real max_hr
        string route_rel_path
        string note
        string source_id FK
        string external_id
        int created_at
        int updated_at
        int deleted_at
        int sync_version
        string device_id
    }

    SYNC_OUTBOX {
        int seq PK
        string operation_id UK
        int base_version
        int retry_count
        int next_retry_at
        string last_error
        string status
        string entity_table
        string entity_id
        string operation
        string payload_json
        int created_at
        int synced_at
    }
```

### 数据约束与长期兼容

- 首版单档案。所有查询按档案隔离，子记录通过父外键继承归属。业务表补齐公共同步字段，设备游标、凭据与队列独立于可同步数据。
- METRIC_DEFINITIONS 管理指标代码、单位、精度与显示方式。血压用同组 ID 关联，血糖保留测量场景。BMI 使用称重时已知的最近身高，缺失时不推算。睡眠按醒来地日期统计，主睡眠和午睡分开。
- LAB_REPORTS 保存就诊、医院、报告日期及原件引用。LAB_RESULTS 保存报告 ID、项目代码和原名、数值或文本、单位、原报告参考上下限与异常标记。仅对可比单位绘图，保留原值。OCR 结果经人工确认再进入趋势。
- MEDICATIONS 记录药名、剂量、频次、起止日期和就诊来源，替代 medications_json 双写。FOLLOW_UPS 记录复查日期、内容和提醒状态。复查摘要区分历史处方和当前用药。
- 附件引用和文件对象分离。软删除保留期、备份读取及待同步引用均结束后再回收文件。开发示例与真实档案隔离。
- 导入按来源实例、实体类型和非空外部 ID 幂等更新，复合指标包含分量代码。无 ID 手录允许同一时刻多条记录。跨源疑似重复保留原文，按来源优先级统计并允许人工调整。
- 同步使用操作 ID 去重，版本冲突与删除冲突保留双方供确认。服务端变更游标独立于实体版本。恢复备份后重建本机身份与同步基线，禁止直接重放旧队列。

### 信息架构（4 个主 Tab + 全局快捷录入）

1. **总览 (`Timeline`)**
   - 顶部紧凑状态卡：最新身高/体重/BMI、近 7 天平均睡眠、本周运动时长/次数。
   - **「看病复查模式」入口**：一键切换为精简只读视图（血型、过敏史、慢病标签、近 3 次就诊诊断与用药、近 90 天体征趋势），方便门诊直接展示给医生看。
   - **统一健康时间线**：按日期聚合病历、体征异常/更新、睡眠和运动事件，支持按类别与时间范围筛选，直观对照身体变化。
2. **病历 (`Records`)**
   - 按就诊时间倒序列表，支持医院、科室、就诊类型（门诊/急诊/住院/体检/复查）、标签与全文关键词检索。
   - 详情页含结构化字段（主诉、诊断、用药、备注）+ 分类附件墙（化验单/处方/影像/票据），支持全屏缩放看图与 PDF 预览。
3. **体征 (`Trends`)**
   - 身高/体重/BMI 长期趋势曲线（预留血压、静息心率、血氧、血糖等 `metric_type` 扩展位）。
   - 睡眠时长/分期与运动周月统计图表，统一支持 `7天 / 30天 / 90天 / 1年 / 全部` 切换。
4. **我的 (`Profile`)**
   - 个人基础健康卡（血型、过敏史、慢病、紧急联系人）。
   - **数据源中心（预留槽位）**：展示手动录入通道与「待接入：HealthKit / Health Connect / 手环文件导入」占位入口。
   - **数据安全与备份**：加密导出/恢复 `.pulselog`、存储占用统计、预留「云端同步（Rust 服务端）」配置入口。
5. **全局快捷录入 (`+`)**：底部弹出面板，一键进入 `记病历` / `记体征` / `记运动` / `记睡眠`。

---

## 目录结构规划

```text
PulseLog/
├── lib/
│   ├── main.dart
│   ├── app.dart
│   ├── core/
│   │   ├── database/            # Drift Schema, Tables, Migrations, DAO, sync_outbox 事务封装
│   │   ├── vault/               # 本地附件 SHA-256 存储、去重、清理孤儿文件
│   │   ├── backup/              # .pulselog 加密归档导入/导出（manifest + zip + AEAD）
│   │   ├── sync/                # SyncMeta, OutboxEntry, Future Rust SyncClient 接口占位
│   │   ├── theme/               # Material 3 色彩与排版令牌（清爽低噪健康风，浅/深色）
│   │   ├── router/              # go_router 路由表
│   │   └── widgets/             # 通用空状态、筛选芯片、指标卡片、日期分组头
│   ├── features/
│   │   ├── timeline/            # 统一时间线 & 看病复查模式
│   │   ├── medical_records/     # 病历 CRUD、检索、附件库与预览
│   │   │   ├── visits/          # 就诊记录
│   │   │   ├── lab_reports/     # 结构化检验报告与指标项（OCR 人工确认后入库趋势）
│   │   │   ├── medications/     # 历史处方与当前用药
│   │   │   └── follow_ups/      # 复查计划与提醒
│   │   ├── vitals/              # 基础体征 CRUD、BMI 自动计算、趋势图表
│   │   ├── workouts_sleep/      # 睡眠/运动记录 CRUD、聚合统计、分期条与图表
│   │   ├── integrations/        # 预留可插拔穿戴适配层（抽象接口 + 注册表 + 示例数据导入）
│   │   └── settings_backup/     # 个人基础健康卡、数据源中心、加密备份/恢复
│   └── seed/                    # 开发期可选示例数据（方便无手环阶段完整验证图表与时间线）
├── test/
│   ├── core/                    # Drift 迁移/事务/outbox、Vault 去重、加密备份往返测试
│   └── features/                # BMI/睡眠归日/时间线聚合/检索逻辑单测与关键 Widget 测试
├── pubspec.yaml
└── analysis_options.yaml
```

### 核心解耦接口草案（预留穿戴与 Rust 同步）

```dart
// lib/features/integrations/wearable_connector.dart
enum ConnectorKind { platformApi, fileImport, remoteBridge }

class SyncBatch {
  const SyncBatch({
    this.vitals = const [],
    this.sleepSessions = const [],
    this.workouts = const [],
    this.deletedExternalIds = const [],
    this.hasMore = false,
    this.nextCursor,
  });

  final List<VitalDraft> vitals;
  final List<SleepDraft> sleepSessions;
  final List<WorkoutDraft> workouts;
  final List<String> deletedExternalIds; // 每个来源及记录类型独立游标
  final bool hasMore;
  final String? nextCursor; // 游标失效时触发重新对账，写入和游标推进同一事务
}

/// 后续接入 health / health_connector / fit_tool / gpx / open-health-sync 时仅需实现该接口
abstract interface class WearableConnector {
  String get providerKey;          // e.g. 'health_connect', 'health_kit', 'xiaomi_export'
  String get displayName;
  ConnectorKind get kind;

  Future<bool> isAvailable();
  Future<bool> requestAuthorization();
  Future<SyncBatch> fetchSince({String? cursor, DateTime? startTime, DateTime? endTime});
}
```

```dart
// lib/core/database/sync_columns.dart
mixin SyncColumns on Table {
  TextColumn get id => text()(); // UUID v4
  IntColumn get createdAt => integer()(); // UTC epoch ms
  IntColumn get updatedAt => integer()(); // UTC epoch ms
  IntColumn get deletedAt => integer().nullable()(); // 软删除时间戳
  IntColumn get syncVersion => integer().withDefault(const Constant(0))();
  TextColumn get deviceId => text()();

  @override
  Set<Column> get primaryKey => {id};
}
```

**加密备份包 (`.pulselog`) 格式**：
- 外层文件头：`magic("PLBK") + formatVersion(uint16) + kdfId + kdfParams + salt(16B) + nonce(12B)`
- 密钥派生：`Argon2id`（或 `PBKDF2-HMAC-SHA256`）从用户备份口令派生 256-bit 密钥
- 密文载荷：`AES-256-GCM` 加密的 ZIP（包含 `manifest.json`、`pulselog.sqlite` 快照与 `vault/` 附件目录）

---

## 分阶段实施路线图（Proposed Changes）

> [!NOTE]
> 每个阶段都设计为**独立可验证、可运行**的里程碑；完成并验证一个阶段后再推进下一个。

### Phase 0 — 工程初始化
- 按 README 配置 Flutter、JDK 和 Android SDK。
- 保住现有 `lib/main.dart` 与 `test/widget_test.dart`，生成完整 Flutter 工程脚手架（`pubspec.yaml`、`analysis_options.yaml`、`android/`、`ios/`）。
- 先验证 Material 3 导航、静态分析和 Widget 测试，再验证 Android 构建。
- 按阶段引入 Riverpod、go_router、drift、drift_flutter、drift_dev、build_runner、图表、文件选择、PDF 预览、安全存储及生物识别组件。

### Phase 1A — 数据内核
- Drift 迁移、单档案、`METRIC_DEFINITIONS` 字典表、业务事务和 `sync_outbox`、`BLOBS` 与附件引用分离、`DATA_SOURCES` 与本机 `SOURCE_SYNC_STATE` 分离。

### Phase 1B — 隐私与静态加密加固（真实数据门禁）
- 真实数据启用前完成数据库（SQLCipher）与附件静态加密、系统密钥存储、应用锁、后台预览遮盖、日志脱敏、系统云备份与设备迁移排除、彻底清除测试。

### Phase 2 — 病历与基础时间线
- 就诊增删改查、中文搜索、筛选、图片与 PDF 预览，时间线先展示病历。

### Phase 3 — 备份和可迁移性
- 使用 SQLite 一致性快照并固定引用附件。清单写入应用和库版本、时间、文件大小与摘要。认证文件头，限制派生参数与解压大小，拒绝越界路径。流式处理，恢复前预览，临时目录迁移校验后切换整套数据，失败回滚。排除设备凭据和队列。
- 支持 CSV / JSON 导出，明确明文风险。通过备份恢复和隐私验收后方可存入真实资料。

### Phase 4 — 体征与检验
- 手录体征、检验报告、历史 BMI、时间范围筛选和长期曲线降采样。

### Phase 5 — 复查
- 用药历史、复查提醒、健康卡、只读复查模式和可选字段 PDF 摘要。

### Phase 6 — 睡眠和运动
- 手录、分期、周月聚合、多指标对照、完整时间线、数据源接口与隔离示例数据。

### Phase 7 — 外部接入
- 按需接入 Health Connect、HealthKit、FIT / GPX 与 OCR，验证分页、删除、权限撤销和游标失效。

### Phase 8 — Rust 同步
- axum + sqlx，档案授权、增量同步、附件续传、冲突确认和旧备份恢复后的对账。

## 关键风险与防护策略

| 风险 | 对策 |
| --- | --- |
| 未来接入多个手环源导致重复记账 | 按来源幂等写入，跨源按优先级统计 |
| 跨时区/跨午夜睡眠统计错位 | 统一存 UTC 时间戳 + `tz_offset_minutes`，睡眠归日以本地唤醒日期为准 |
| 病历照片体积导致 DB 卡顿与备份失败 | DB 只存元数据与 `vault_rel_path`；附件库内容寻址去重，导出采用流式打包 |
| 加密备份恢复中断损坏现有数据 | 先解密校验 `manifest.json` 与 SHA-256 到临时目录，全部通过后再原子切换并保留上一份本地回滚副本 |

---

## Verification Plan

### Automated Tests（Phase 0–8 每阶段执行）
```bash
flutter analyze
flutter test
```
覆盖范围：
- **数据库层**：Drift 建表/迁移、软删除过滤、CRUD 同时原子写入 `sync_outbox`、`external_id` 去重幂等性。
- **Vault 层**：相同内容文件重复导入仅落盘一次、删除引用后的孤儿清理边界。
- **加密备份层**：`.pulselog` 导出→恢复往返数据一致性、错误口令拒绝、篡改密文检出。
- **领域计算**：BMI 计算、跨午夜睡眠归日、统一时间线排序与筛选。
- **关键 Widget 测试**：4-Tab 导航、新建病历表单校验、复查模式信息完整展示。

### Manual Verification（MVP 验收清单）
1. **病历闭环**：录入一条含医院/科室/诊断/用药及 2 张检查单照片的病历 → 关键词搜索命中 → 附件可缩放预览 → 进入「复查模式」信息准确简洁。
2. **体征趋势**：录入多天身高/体重 → 自动生成 BMI → 切换 `7天 / 30天 / 90天` 曲线正确更新。
3. **时间线关联**：同周内录入睡眠偏少、一次跑步和一条就诊病历 → 在总览时间线中可按时间顺序同屏对照并按类别筛选。
4. **加密备份恢复**：设置口令导出 `.pulselog` → 清空本地数据（或新装）→ 用错误口令提示失败、正确口令完整恢复病历与图片。
5. **接口预留检查**：数据源中心能清晰看到手动通道与待接入穿戴槽位，且无任何平台硬依赖报错。

---

### 补充验收
- 重复导入、跨源重复、同刻手录、外部删除和过期游标均不丢数据。
- 历史身高变更、跨时区睡眠、文本检验结果及不可换算单位分别测试。
- 旧版恢复、缺失附件、空间不足、强制中断后原库仍可用。验证日志、系统备份和后台预览无敏感信息。
- 多端并发修改及删除冲突可追溯，恢复后不会重复上传。

## 可选调整

以下事项不阻塞启动，但在进入对应阶段前可随时调整：
- **Flutter 目标运行平台**：Phase 0 你希望先配 **Android 模拟器/真机**，还是顺带启用 **Windows 桌面预览**？
- **视觉偏好**：默认采用清爽克制的低饱和医疗健康风（白底/深灰字 + 青绿主色，支持深色模式）；如果你有偏好的参考 App 或品牌设计稿（也可使用 `awesome-design-md`），可随时指定。

