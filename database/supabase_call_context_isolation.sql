-- =============================================================================
-- SmartStay: Call Context Isolation Migration (social_chat | incident | booking)
-- Bổ sung context_type, context_id, caller_id, participant_ids cho PhienGoiSuCo & NhatKyCuocGoi
-- =============================================================================

-- 1. Bảng PhienGoiSuCo
ALTER TABLE IF EXISTS "PhienGoiSuCo"
    ADD COLUMN IF NOT EXISTS "MaNguoiNhan" INTEGER,
    ADD COLUMN IF NOT EXISTS "MaPhongChat" BIGINT,
    ADD COLUMN IF NOT EXISTS context_type VARCHAR(24) NOT NULL DEFAULT 'incident',
    ADD COLUMN IF NOT EXISTS context_id VARCHAR(64) NOT NULL DEFAULT '',
    ADD COLUMN IF NOT EXISTS caller_id INTEGER,
    ADD COLUMN IF NOT EXISTS participant_ids TEXT NOT NULL DEFAULT '[]';

UPDATE "PhienGoiSuCo"
SET context_type = CASE
        WHEN "LoaiYeuCau" = 'SocialChat' THEN 'social_chat'
        WHEN "LoaiYeuCau" = 'RentalInquiry' THEN 'booking'
        ELSE 'incident'
    END,
    context_id = CASE
        WHEN "MaPhongChat" IS NOT NULL THEN "MaPhongChat"::TEXT
        WHEN "MaPhieuSuCo" IS NOT NULL THEN "MaPhieuSuCo"::TEXT
        ELSE COALESCE("MaPhong"::TEXT, '')
    END,
    caller_id = COALESCE(caller_id, "MaNguoiKhoiTao")
WHERE caller_id IS NULL OR context_id = '';

CREATE INDEX IF NOT EXISTS ix_phiengoisuco_context
    ON "PhienGoiSuCo" (context_type, context_id, "KhoiTaoLuc" DESC);

-- 2. Bảng NhatKyCuocGoi
ALTER TABLE IF EXISTS "NhatKyCuocGoi"
    ADD COLUMN IF NOT EXISTS context_type VARCHAR(24) NOT NULL DEFAULT 'incident',
    ADD COLUMN IF NOT EXISTS context_id VARCHAR(64) NOT NULL DEFAULT '',
    ADD COLUMN IF NOT EXISTS caller_id INTEGER,
    ADD COLUMN IF NOT EXISTS participant_ids TEXT NOT NULL DEFAULT '[]';

UPDATE "NhatKyCuocGoi"
SET caller_id = COALESCE(caller_id, "MaNguoiGoi"),
    participant_ids = CASE
        WHEN participant_ids = '[]' AND "MaNguoiGoi" IS NOT NULL THEN
            CASE
                WHEN "MaNguoiNhan" IS NOT NULL AND "MaNguoiNhan" <> "MaNguoiGoi"
                    THEN '[' || "MaNguoiGoi" || ',' || "MaNguoiNhan" || ']'
                ELSE '[' || "MaNguoiGoi" || ']'
            END
        ELSE participant_ids
    END
WHERE caller_id IS NULL OR participant_ids = '[]';

CREATE INDEX IF NOT EXISTS ix_nhatkycuocgoi_context_time
    ON "NhatKyCuocGoi" (context_type, context_id, "ThoiDiem" DESC);
