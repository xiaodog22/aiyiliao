-- =====================================================================
-- V44__db_hardening_p0.sql —— 结构审查 P0 修复（2026-12-02）
--
-- 依据：数据库结构审查（2026-12-02）+ 真库只读复核：
--   · information_schema 实测 payment_orders / exam_orders / his_master_data_map /
--     his_cancel_tasks / his_reconcile_diffs = utf8mb4_0900_ai_ci，其余表 = utf8mb4_unicode_ci；
--   · 复核 SQL 已复现 ERROR 1267（payment_orders JOIN appointments）与 1271（跨表 UNION）；
--   · consultation_messages.content = varchar(4000)，144 行存量，最大长度 36（扩 TEXT 无风险）。
--
-- 边界：只改结构/清历史裸哈希，不改业务代码、不动既有迁移、不删业务行。
-- 回滚：排序规则可 CONVERT 回 0900；content 可改回 varchar(4000)（需先确认无超长行）；
--       sms_challenges 清空的是 1 天前的裸哈希，不回填（合规要求不留存）。
-- =====================================================================

-- ---------- P0-1 排序规则统一：5 张后加表落回 utf8mb4_unicode_ci ----------
ALTER TABLE payment_orders      CONVERT TO CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
ALTER TABLE exam_orders         CONVERT TO CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
ALTER TABLE his_master_data_map CONVERT TO CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
ALTER TABLE his_cancel_tasks    CONVERT TO CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
ALTER TABLE his_reconcile_diffs CONVERT TO CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;

-- ---------- P0-2 问诊正文扩到 TEXT ----------
-- 原 VARCHAR(4000)：AI 长回答（中医调理/多轮解释）超长会 1406 失败或截断，属医疗记录丢失。
-- 保持可空语义不变，只放宽长度。
ALTER TABLE consultation_messages
    MODIFY COLUMN content TEXT NULL COMMENT '消息正文；TEXT 承载长回答（原 varchar(4000) 会截断）';

-- ---------- P0-3 短信挑战裸哈希限期清零 ----------
-- 背景：V32 为 HMAC 双读保留 phone_hash_legacy = SHA-256(手机号)；11 位号空间可离线穷举。
-- 双读只需要「刚下发、尚未消费」的挑战（TTL 5 分钟）。超过 1 天的一律清空，不再留存裸哈希。
-- 不 DROP 列：SmsChallengeService / AccountService / DoctorService 仍在双读，删列会直接 500。
-- 下一版本（代码移除 legacy 比对后）再 DROP COLUMN。
UPDATE sms_challenges
   SET phone_hash_legacy = NULL
 WHERE phone_hash_legacy IS NOT NULL
   AND created_at < DATE_SUB(UTC_TIMESTAMP(3), INTERVAL 1 DAY);

-- =====================================================================
-- 验收（迁移后执行，期望值写在注释里）：
--   SELECT TABLE_NAME, TABLE_COLLATION FROM information_schema.TABLES
--    WHERE TABLE_SCHEMA=DATABASE() AND TABLE_NAME IN
--      ('payment_orders','exam_orders','his_master_data_map','his_cancel_tasks','his_reconcile_diffs');
--   → 5 行全部 utf8mb4_unicode_ci
--   SELECT COUNT(*) FROM payment_orders p JOIN appointments a ON a.id=p.appointment_id;
--   → 返回行数（不再 1267）
--   SELECT COLUMN_TYPE FROM information_schema.COLUMNS
--    WHERE TABLE_SCHEMA=DATABASE() AND TABLE_NAME='consultation_messages' AND COLUMN_NAME='content';
--   → text
-- =====================================================================
