-- =====================================================================
-- V46__doctor_slots_hygiene.sql —— 号源收口与索引（2026-12-02）
--
-- 背景：真库实测 372 条 `status='OPEN'` 但 `start_time` 已过的号源（TZ-03 告警）。
--   它们不再可约，却仍参与「可约号源」口径，污染容量统计与运营报表。
--   收口查询 `WHERE status='OPEN' AND start_time < ?` 目前无可用索引
--   （doctor_slots 只有 (doctor_id,start_time) 与主键），一旦上量即全表扫描。
--
-- 边界：只补索引 + 关闭已过开始时间的 OPEN 号源；不删除任何号源、不改 capacity/remaining。
-- 幂等：条件含 status='OPEN'，重复执行影响 0 行。
-- 回滚：索引可 DROP；号源状态不回滚（已过时间本就不应可约）。
-- =====================================================================

ALTER TABLE doctor_slots
    ADD KEY idx_slots_status_start (status, start_time);

UPDATE doctor_slots
   SET status = 'CLOSED', updated_at = UTC_TIMESTAMP(3)
 WHERE status = 'OPEN'
   AND start_time < UTC_TIMESTAMP(3);

-- =====================================================================
-- 验收：
--   SELECT COUNT(*) FROM doctor_slots WHERE status='OPEN' AND start_time < UTC_TIMESTAMP(3); -- 0
--   EXPLAIN SELECT id FROM doctor_slots WHERE status='OPEN' AND start_time < UTC_TIMESTAMP(3);
--   → key = idx_slots_status_start
-- =====================================================================
