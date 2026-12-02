# 数据库结构基线 · 2026-12-02

> 库：`wechar_dev` @ MySQL 8.0.41（InnoDB / utf8mb4_unicode_ci / `DATETIME(3)` UTC）
> 范围：49 张业务表（+ `flyway_schema_history` = 50 张）+ Flyway V1–V46
> 口径：结构以迁移文件与 `information_schema` 实测为准；契约（to-be）不作为实现事实。

## 1. 分域与表清单（49）

| 域 | 表 |
| --- | --- |
| 身份与账号（8） | `users` `user_profiles` `user_extended` `user_preferences` `voice_preferences` `auth_sessions` `sms_challenges` `consents` |
| 就诊人与家属（6） | `patient_index` `his_patient_map` `family_members` `family_invitations` `legacy_patient_read_grant` `platform_role_grant` |
| 目录与号源（7） | `departments` `doctors` `doctor_slots` `doctor_schedules` `doctor_online_status` `medical_institutions` `his_master_data_map` |
| 预约与床位（5） | `appointments` `appointment_status_events` `wards` `beds` `bed_applications` |
| 档案与报告（5） | `health_records` `health_record_attachments` `health_report_details` `health_report_sections` `health_report_items` |
| 问诊与 AI（8） | `consultations` `consultation_messages` `messages` `ai_tasks` `care_plan_requests` `tts_cache` `asr_inputs` `custom_voices` |
| 交易与对账（4） | `payment_orders` `exam_orders` `his_cancel_tasks` `his_reconcile_diffs` |
| 内容与资源（4） | `contents` `health_articles` `home_block_config` `resource_asset` |
| 平台治理（2） | `audit_events` `deletion_requests` |

## 2. 主关系（父 → 子）

```text
users
 ├─ user_profiles / user_extended / user_preferences / voice_preferences   (1:1, user_id 唯一)
 ├─ auth_sessions / consents / messages / deletion_requests                 (1:N)
 ├─ family_members ──(user_id, id)──> health_records / appointments
 ├─ patient_index (owner_user_id)
 │    └─ his_patient_map (platform_id, 跨库字符串，无 FK)
 ├─ appointments   (user_id / slot_id / doctor_id / department_id / patient_ref / family_member_id)
 │    ├─ appointment_status_events
 │    ├─ payment_orders (appointment_id 唯一)
 │    └─ his_cancel_tasks (appointment_id 唯一)
 ├─ health_records (user_id, family_member_id, patient_ref)
 │    ├─ health_record_attachments (record_id,user_id 复合 FK, CASCADE)
 │    └─ health_report_details (record_id 唯一, 1:1)
 │         └─ health_report_sections ──> health_report_items
 └─ consultations (user_id, doctor_id)
      └─ consultation_messages ((consultation_id,user_id) 复合 FK)

departments ──> doctors ──> doctor_slots / doctor_schedules / doctor_online_status
     └─ wards ──> beds ──> bed_applications
```

## 3. 状态字典（V45 起由 CHECK 兜底）

| 表 | 字段 | 允许值 |
| --- | --- | --- |
| `appointments` | `status` | PENDING / CONFIRMED / CHECKED_IN / COMPLETED / CANCELLED / NO_SHOW / EXPIRED |
| `payment_orders` | `status` | UNPAID / PAID / FAILED / CLOSED / REFUNDED |
| `exam_orders` | `status` | BOOKED / CANCELLED / COMPLETED |
| `bed_applications` | `status` | PENDING / APPROVED / REJECTED / CANCELLED |
| `health_records` | `report_status` | NULL / READY / REVIEWING / PENDING |
| `doctor_slots` | `status` | OPEN / CLOSED（另有 `chk_slots_remaining` 0..capacity） |

## 4. 迁移地图

| 版本 | 主题 |
| --- | --- |
| V1–V6 | 核心账号 / 患者 / 问诊 AI / 病区床位 / 审计 |
| V7–V13 | 前端契约字段 / 扩展资料 / 附件 / 报告状态 / 短信与医生账号 / 注销 / 科普 |
| V14–V20 | 资源库登记（local/remote 投递） |
| V21–V26 | 医生互通 / 排班 / 资源目录 / 会话索引 / 资源摘除 |
| V27–V33 | 电子报告结构 / 资源 / 床位申请 / 推送报告 / HIS 字段 / 安全列 / 报告投影 |
| V34–V38 | 演示支付 / 检查预约 / 主数据映射 / 退费 / 撤销补偿与对账 |
| V39–V43 | 患者主索引 / 历史降级读 / 预约患者双键 / 科普视频元数据 |
| V44–V46 | 结构审查修复：排序规则与 TEXT、归属外键与状态 CHECK、号源收口 |

## 5. 已知边界（不在本轮自动修复）

| 项 | 现状 | 后续动作 |
| --- | --- | --- |
| `sms_challenges.phone_hash_legacy` | 保留列做 HMAC 双读，>1 天已清零 | 代码移除 legacy 比对后 DROP COLUMN |
| `bed_applications.patient_ref` → `patient_index` | 1 条存量患者不在主索引，暂不建 FK | 主索引回填后补迁移 |
| 临床文本静态加密 | 问诊/报告正文仍明文（等保） | TDE 或信封加密 + key_version |
| 审计防篡改 | 应用层只追加，运行账号仍 ALL | 拆分迁移/运行/审计账号 |
| 机构主数据 | `departments.hospital_id` 与 `medical_institutions` 双轨 | 定主从后补 FK |
| 零外键表 | contents / tts_cache / asr_inputs / audit_events / home_block_config / sms_challenges / health_articles / resource_asset / medical_institutions / his_master_data_map / his_reconcile_diffs / platform_role_grant | 多为目录/缓存/日志，按需补 |
