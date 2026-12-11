-- SmartStay: System Settings Key-Value Store (Supabase PostgreSQL)
-- Lưu bền vững toàn bộ cấu hình Thông tin chung, Tài chính/Dịch vụ, Vận hành & SLA.
-- Idempotent migration.

CREATE TABLE IF NOT EXISTS public.system_settings (
    setting_key VARCHAR(64) PRIMARY KEY,
    setting_value TEXT NOT NULL DEFAULT '',
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_by INTEGER NULL
);
