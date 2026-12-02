-- =====================================================================
-- V45__db_integrity_p1.sql —— 结构审查 P1 加固（2026-12-02）
--
-- 前置数据核对（真库只读，2026-12-02）：
--   · payment_orders 18 行 / exam_orders 1 行 / bed_applications 1 行；
--   · 孤儿引用：payment→appointment 0、payment→user 0、exam→user 0、exam→family 0、
--     appointment→patient_index 0、appointment→family 0、msg user 与会话属主 0、
--     bed→doctor/ward 0、bed→patient_index 1（唯一 1 条床申请的患者不在主索引，本轮**不建**该 FK）；
--   · users.phone_hash / user_extended.id_card_hash 重复组均为 0（唯一键可加）；
--   · 状态值实测均在目标集合内（见各 CHECK 注释）。
--
-- 边界：只加约束/索引，不改业务行、不删列。加约束后写入非法值由 DB 拒绝（1452/3819/1062），
--       应用层错误码映射不在本迁移范围。
-- 回滚：按各段注释逐条 DROP；CHECK 回滚不影响数据。
-- =====================================================================

-- ---------- 1. 身份唯一：手机号 / 证件号哈希 ----------
-- 目的：同一手机号不得绑定两个账号（否则按手机号登录命中不确定）；同一证件不得实名多账号。
-- 允许多行 NULL（未绑定/未实名用户不受影响）。
ALTER TABLE users
    ADD CONSTRAINT uk_users_phone_hash UNIQUE (phone_hash);

ALTER TABLE user_extended
    ADD CONSTRAINT uk_user_extended_id_card_hash UNIQUE (id_card_hash);

-- ---------- 2. 问诊消息归属：用户必须属于该会话 ----------
-- 前置：为 consultations 建 (id, user_id) 唯一键，作为复合 FK 的被引用键（id 已是 PK，不会冲突）。
ALTER TABLE consultations
    ADD CONSTRAINT uq_consultations_id_user UNIQUE (id, user_id);

ALTER TABLE consultation_messages
    ADD CONSTRAINT fk_msg_consult_user
    FOREIGN KEY (consultation_id, user_id) REFERENCES consultations (id, user_id);

-- ---------- 3. 预约归属：就诊人 / 家属 ----------
-- 历史 appointments.patient_ref 全为 NULL（实测 0 行有值），加 FK 不撞历史；
-- 家属维度用复合 FK，锁死「家属必须属于该预约的账号」。
ALTER TABLE appointments
    ADD CONSTRAINT fk_appt_patient
    FOREIGN KEY (patient_ref) REFERENCES patient_index (patient_ref);

ALTER TABLE appointments
    ADD CONSTRAINT fk_appt_family
    FOREIGN KEY (user_id, family_member_id) REFERENCES family_members (user_id, id);

-- ---------- 4. 支付 / 检查订单：补用户与业务对象外键 ----------
ALTER TABLE payment_orders
    ADD CONSTRAINT fk_payment_user
    FOREIGN KEY (user_id) REFERENCES users (id);

ALTER TABLE payment_orders
    ADD CONSTRAINT fk_payment_appointment
    FOREIGN KEY (appointment_id) REFERENCES appointments (id);

ALTER TABLE exam_orders
    ADD CONSTRAINT fk_exam_user
    FOREIGN KEY (user_id) REFERENCES users (id);

ALTER TABLE exam_orders
    ADD CONSTRAINT fk_exam_family
    FOREIGN KEY (family_member_id) REFERENCES family_members (id) ON DELETE SET NULL;

-- ---------- 5. 床位申请：补医生 / 科室 / 病区外键；幂等键按医生隔离 ----------
ALTER TABLE bed_applications
    ADD CONSTRAINT fk_bed_app_doctor
    FOREIGN KEY (doctor_id) REFERENCES doctors (id);

ALTER TABLE bed_applications
    ADD CONSTRAINT fk_bed_app_department
    FOREIGN KEY (department_id) REFERENCES departments (id);

ALTER TABLE bed_applications
    ADD CONSTRAINT fk_bed_app_ward
    FOREIGN KEY (ward_id) REFERENCES wards (id);

-- 原 uq_bed_app_idem(idempotency_key) 是全局唯一：两位医生用同一键会互相撞成 409。
-- 幂等语义应为「同一医生同一键」，配合 BedApplicationRepository 按 doctor_id 查询（代码同步修改）。
ALTER TABLE bed_applications DROP INDEX uq_bed_app_idem;
ALTER TABLE bed_applications
    ADD CONSTRAINT uq_bed_app_doctor_idem UNIQUE (doctor_id, idempotency_key);

-- ---------- 6. 关键状态字典（CHECK） ----------
-- 实测值：appointments = PENDING/CONFIRMED/CHECKED_IN/COMPLETED/CANCELLED/NO_SHOW/EXPIRED
--        payment_orders = UNPAID/PAID/REFUNDED（注释另允许 FAILED/CLOSED）
--        exam_orders = BOOKED/CANCELLED/COMPLETED
--        bed_applications = PENDING（注释允许 APPROVED/REJECTED/CANCELLED）
--        health_records.report_status = READY/REVIEWING/PENDING/NULL
ALTER TABLE appointments
    ADD CONSTRAINT chk_appointments_status CHECK (
        status IN ('PENDING','CONFIRMED','CHECKED_IN','COMPLETED','CANCELLED','NO_SHOW','EXPIRED')
    );

ALTER TABLE payment_orders
    ADD CONSTRAINT chk_payment_status CHECK (
        status IN ('UNPAID','PAID','FAILED','CLOSED','REFUNDED')
    );

ALTER TABLE exam_orders
    ADD CONSTRAINT chk_exam_status CHECK (
        status IN ('BOOKED','CANCELLED','COMPLETED')
    );

ALTER TABLE bed_applications
    ADD CONSTRAINT chk_bed_app_status CHECK (
        status IN ('PENDING','APPROVED','REJECTED','CANCELLED')
    );

ALTER TABLE health_records
    ADD CONSTRAINT chk_hr_report_status CHECK (
        report_status IS NULL OR report_status IN ('READY','REVIEWING','PENDING')
    );

-- =====================================================================
-- 已知不建：bed_applications.patient_ref → patient_index
-- 原因：现有 1 条申请的患者 ref 不在主索引（patient_index 0 行），属主数据缺口而非脏数据；
-- 待患者主索引回填后再由后续迁移补 FK。
--
-- 验收：
--   SELECT COUNT(*) FROM payment_orders p LEFT JOIN users u ON u.id=p.user_id WHERE u.id IS NULL; -- 0
--   INSERT INTO payment_orders(... appointment_id='not-exist' ...) → 1452
--   INSERT INTO appointments(... status='READ') → 3819
--   INSERT INTO users(phone_hash=<已存在值>) → 1062
-- =====================================================================
