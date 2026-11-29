-- Additive profile/avatar migration for SmartStay PostgreSQL.
ALTER TABLE IF EXISTS "NguoiDung"
    ADD COLUMN IF NOT EXISTS "AvatarUrl" VARCHAR(500);
