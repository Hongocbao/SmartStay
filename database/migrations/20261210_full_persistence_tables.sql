-- ============================================================================
-- SmartStay Full Persistence Migration (Supabase PostgreSQL)
-- Idempotent (CREATE TABLE IF NOT EXISTS / CREATE INDEX IF NOT EXISTS)
-- ============================================================================

-- 1. Sổ theo dõi chỉ số điện nước cá nhân (RIÊNG TƯ 100% theo user_id - KHÔNG gửi Admin)
CREATE TABLE IF NOT EXISTS personal_meter_logs (
    id BIGSERIAL PRIMARY KEY,
    user_id INTEGER NOT NULL,
    room_code VARCHAR(32) NOT NULL DEFAULT 'P.305',
    mode VARCHAR(20) NOT NULL DEFAULT 'both',
    electric_old DOUBLE PRECISION NOT NULL DEFAULT 0,
    electric_new DOUBLE PRECISION NOT NULL DEFAULT 0,
    water_old DOUBLE PRECISION NOT NULL DEFAULT 0,
    water_new DOUBLE PRECISION NOT NULL DEFAULT 0,
    electric_used DOUBLE PRECISION NOT NULL DEFAULT 0,
    water_used DOUBLE PRECISION NOT NULL DEFAULT 0,
    estimated_cost DOUBLE PRECISION NOT NULL DEFAULT 0,
    consumption_summary VARCHAR(300) NOT NULL DEFAULT '',
    note VARCHAR(300),
    source VARCHAR(80) NOT NULL DEFAULT 'Web/App',
    is_log_entry BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS ix_personal_meter_logs_user_created
    ON personal_meter_logs (user_id, created_at DESC);

-- 2. Lịch sử hội thoại AI Copilot bền vững theo (user_id, role)
CREATE TABLE IF NOT EXISTS ai_copilot_messages (
    id BIGSERIAL PRIMARY KEY,
    user_id INTEGER NOT NULL,
    role VARCHAR(32) NOT NULL,
    sender VARCHAR(16) NOT NULL,
    content TEXT NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS ix_ai_copilot_messages_user_role_created
    ON ai_copilot_messages (user_id, role, created_at DESC);

-- 3. Bảng chia tiền phòng ở ghép (đồng bộ Web & Flutter, lưu trạng thái từng thành viên)
CREATE TABLE IF NOT EXISTS room_split_bills (
    id BIGSERIAL PRIMARY KEY,
    room_code VARCHAR(32) NOT NULL,
    billing_period VARCHAR(32) NOT NULL DEFAULT '2026-10',
    invoice_code VARCHAR(64) NOT NULL DEFAULT 'HĐ-2026-10-305',
    split_method VARCHAR(24) NOT NULL DEFAULT 'equal',
    total_amount NUMERIC(18, 2) NOT NULL DEFAULT 0,
    fixed_cost NUMERIC(18, 2) NOT NULL DEFAULT 0,
    utility_cost NUMERIC(18, 2) NOT NULL DEFAULT 0,
    members_json TEXT NOT NULL DEFAULT '[]',
    updated_by_user_id INTEGER NOT NULL DEFAULT 0,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE UNIQUE INDEX IF NOT EXISTS ux_room_split_bills_room_period
    ON room_split_bills (room_code, billing_period);

-- 4. Sự kiện cộng đồng nội khu & Đăng ký tham gia (RSVP)
CREATE TABLE IF NOT EXISTS community_events (
    id BIGSERIAL PRIMARY KEY,
    title VARCHAR(200) NOT NULL,
    description TEXT NOT NULL DEFAULT '',
    location VARCHAR(200) NOT NULL DEFAULT '',
    start_time TIMESTAMPTZ NOT NULL,
    end_time TIMESTAMPTZ NOT NULL,
    registration_deadline TIMESTAMPTZ NOT NULL,
    max_participants INTEGER NOT NULL DEFAULT 60,
    created_by_user_id INTEGER NOT NULL DEFAULT 0,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS community_event_rsvps (
    id BIGSERIAL PRIMARY KEY,
    event_id BIGINT NOT NULL REFERENCES community_events(id) ON DELETE CASCADE,
    user_id INTEGER NOT NULL,
    registered_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE UNIQUE INDEX IF NOT EXISTS ux_community_event_rsvps_event_user
    ON community_event_rsvps (event_id, user_id);

-- 5. Vé khách vãng lai (Guest Pass & IoT Gate QR)
CREATE TABLE IF NOT EXISTS guest_passes (
    id BIGSERIAL PRIMARY KEY,
    pass_code VARCHAR(40) NOT NULL,
    user_id INTEGER NOT NULL,
    room_code VARCHAR(32) NOT NULL DEFAULT 'P.305',
    guest_name VARCHAR(120) NOT NULL,
    guest_phone VARCHAR(30) NOT NULL DEFAULT '',
    pin_code VARCHAR(20) NOT NULL,
    duration_label VARCHAR(80) NOT NULL DEFAULT '2 giờ',
    single_use BOOLEAN NOT NULL DEFAULT FALSE,
    status VARCHAR(32) NOT NULL DEFAULT 'Active',
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    used_at TIMESTAMPTZ,
    revoked_at TIMESTAMPTZ
);
CREATE UNIQUE INDEX IF NOT EXISTS ux_guest_passes_pass_code
    ON guest_passes (pass_code);
CREATE INDEX IF NOT EXISTS ix_guest_passes_user_created
    ON guest_passes (user_id, created_at DESC);

-- 6. Nhật ký mở khóa thông minh IoT từ xa
CREATE TABLE IF NOT EXISTS iot_access_logs (
    id BIGSERIAL PRIMARY KEY,
    room_code VARCHAR(32) NOT NULL,
    user_id INTEGER NOT NULL DEFAULT 0,
    actor_name VARCHAR(120) NOT NULL DEFAULT 'SmartStay',
    method VARCHAR(80) NOT NULL DEFAULT 'Mở từ xa qua App/Web',
    is_success BOOLEAN NOT NULL DEFAULT TRUE,
    note VARCHAR(300),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS ix_iot_access_logs_created
    ON iot_access_logs (created_at DESC);

-- 7. Biên bản thanh lý Check-out hợp đồng
CREATE TABLE IF NOT EXISTS checkout_settlements (
    id BIGSERIAL PRIMARY KEY,
    settlement_code VARCHAR(64) NOT NULL,
    contract_id INTEGER,
    room_id INTEGER,
    room_code VARCHAR(32) NOT NULL,
    resident_name VARCHAR(120) NOT NULL DEFAULT '',
    contract_code VARCHAR(64) NOT NULL DEFAULT '',
    initial_deposit NUMERIC(18, 2) NOT NULL DEFAULT 0,
    unpaid_debt NUMERIC(18, 2) NOT NULL DEFAULT 0,
    damage_deduction NUMERIC(18, 2) NOT NULL DEFAULT 0,
    final_refund NUMERIC(18, 2) NOT NULL DEFAULT 0,
    inspector_name VARCHAR(120) NOT NULL DEFAULT '',
    note TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS ix_checkout_settlements_created
    ON checkout_settlements (created_at DESC);
