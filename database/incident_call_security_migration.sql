-- =================================================================================
-- SMARTSTAY - BÁO CÁO SỰ VIỆC & KẾT NỐI CUỘC GỌI AN TOÀN (ANTI-SPAM / ANTI-ABUSE)
-- Tương thích PostgreSQL / Supabase (Idempotent - không làm mất dữ liệu hiện có)
-- =================================================================================

-- 1. Hồ sơ bảo mật & phân loại chuẩn hóa gắn 1-1 với PhieuSuCo
CREATE TABLE IF NOT EXISTS "HoSoSuCoBaoMat" (
    "MaPhieuSuCo" INT PRIMARY KEY,
    "MaToaNha" INT NOT NULL,
    "MucDoNghiemTrong" VARCHAR(20) NOT NULL DEFAULT 'Normal', -- Normal | Urgent | Critical
    "TrangThaiChuan" VARCHAR(20) NOT NULL DEFAULT 'Open',     -- Open | InProgress | Resolved | Rejected | Spam
    "LaBaoGia" BOOLEAN NOT NULL DEFAULT FALSE,
    "DanhDauSpamBoi" INT NULL,
    "LyDoDanhDau" VARCHAR(300) NULL,
    "ThoiDiemDanhDau" TIMESTAMPTZ NULL,
    "CapNhatLuc" TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CONSTRAINT "FK_HoSoSuCoBaoMat_PhieuSuCo" FOREIGN KEY ("MaPhieuSuCo") REFERENCES "PhieuSuCo"("MaPhieuSuCo") ON DELETE CASCADE,
    CONSTRAINT "FK_HoSoSuCoBaoMat_ToaNha" FOREIGN KEY ("MaToaNha") REFERENCES "ToaNha"("MaToaNha") ON DELETE CASCADE,
    CONSTRAINT "FK_HoSoSuCoBaoMat_NguoiDanhDau" FOREIGN KEY ("DanhDauSpamBoi") REFERENCES "NguoiDung"("MaNguoiDung") ON DELETE SET NULL
);

CREATE INDEX IF NOT EXISTS "IX_HoSoSuCoBaoMat_ToaNha_TrangThai"
    ON "HoSoSuCoBaoMat" ("MaToaNha", "TrangThaiChuan");

-- 2. Phiên gọi sự cố / tư vấn thuê phòng tách biệt (CallSession) với ChannelToken bí mật & chống trùng phiên
CREATE TABLE IF NOT EXISTS "PhienGoiSuCo" (
    "MaPhienGoi" VARCHAR(64) PRIMARY KEY,
    "MaPhieuSuCo" INT NULL,
    "MaToaNha" INT NOT NULL,
    "MaPhong" INT NOT NULL,
    "MaNguoiKhoiTao" INT NOT NULL,
    "MaNguoiTiepNhan" INT NULL,
    "VaiTroMucTieu" VARCHAR(32) NOT NULL DEFAULT 'QuanLy',
    "LoaiCuocGoi" VARCHAR(20) NOT NULL DEFAULT 'Video',
    "LoaiYeuCau" VARCHAR(32) NOT NULL DEFAULT 'Maintenance', -- Maintenance | RentalInquiry
    "MucDoUuTienGoi" VARCHAR(32) NOT NULL DEFAULT 'PriorityResident', -- PriorityResident | StandardInquiry
    "ChannelToken" VARCHAR(128) NOT NULL,
    "ChannelGroupHash" VARCHAR(64) NOT NULL,
    "TrangThai" VARCHAR(32) NOT NULL DEFAULT 'Ringing', -- Ringing | Connected | Rejected | Ended | Cancelled | Missed | TerminatedByMod
    "KhoiTaoLuc" TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    "KetNoiLuc" TIMESTAMPTZ NULL,
    "KetThucLuc" TIMESTAMPTZ NULL,
    "ThoiLuongGiay" INT NOT NULL DEFAULT 0,
    "LyDoKetThuc" VARCHAR(250) NULL,
    "DiaChiIpKhoiTao" VARCHAR(45) NULL,
    CONSTRAINT "FK_PhienGoiSuCo_PhieuSuCo" FOREIGN KEY ("MaPhieuSuCo") REFERENCES "PhieuSuCo"("MaPhieuSuCo") ON DELETE CASCADE,
    CONSTRAINT "FK_PhienGoiSuCo_ToaNha" FOREIGN KEY ("MaToaNha") REFERENCES "ToaNha"("MaToaNha") ON DELETE CASCADE,
    CONSTRAINT "FK_PhienGoiSuCo_Phong" FOREIGN KEY ("MaPhong") REFERENCES "Phong"("MaPhong") ON DELETE CASCADE,
    CONSTRAINT "FK_PhienGoiSuCo_NguoiKhoiTao" FOREIGN KEY ("MaNguoiKhoiTao") REFERENCES "NguoiDung"("MaNguoiDung") ON DELETE CASCADE,
    CONSTRAINT "FK_PhienGoiSuCo_NguoiTiepNhan" FOREIGN KEY ("MaNguoiTiepNhan") REFERENCES "NguoiDung"("MaNguoiDung") ON DELETE SET NULL
);

ALTER TABLE "PhienGoiSuCo" ALTER COLUMN "MaPhieuSuCo" DROP NOT NULL;
ALTER TABLE "PhienGoiSuCo" ADD COLUMN IF NOT EXISTS "LoaiYeuCau" VARCHAR(32) NOT NULL DEFAULT 'Maintenance';
ALTER TABLE "PhienGoiSuCo" ADD COLUMN IF NOT EXISTS "MucDoUuTienGoi" VARCHAR(32) NOT NULL DEFAULT 'PriorityResident';

CREATE INDEX IF NOT EXISTS "IX_PhienGoiSuCo_User_Time"
    ON "PhienGoiSuCo" ("MaNguoiKhoiTao", "KhoiTaoLuc" DESC);

CREATE INDEX IF NOT EXISTS "IX_PhienGoiSuCo_ToaNha_Status"
    ON "PhienGoiSuCo" ("MaToaNha", "TrangThai", "KhoiTaoLuc" DESC);

-- Tín hiệu WebRTC có token/phiên được kiểm tra ở REST API; hỗ trợ Flutter polling an toàn.
CREATE TABLE IF NOT EXISTS "PhienGoiTinHieu" (
    "MaTinHieu" BIGSERIAL PRIMARY KEY,
    "MaPhienGoi" VARCHAR(64) NOT NULL,
    "MaNguoiGui" INT NOT NULL,
    "LoaiTinHieu" VARCHAR(20) NOT NULL,
    "PayloadJson" TEXT NOT NULL,
    "TaoLuc" TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CONSTRAINT "FK_PhienGoiTinHieu_PhienGoiSuCo" FOREIGN KEY ("MaPhienGoi") REFERENCES "PhienGoiSuCo"("MaPhienGoi") ON DELETE CASCADE,
    CONSTRAINT "FK_PhienGoiTinHieu_NguoiGui" FOREIGN KEY ("MaNguoiGui") REFERENCES "NguoiDung"("MaNguoiDung") ON DELETE CASCADE
);
CREATE INDEX IF NOT EXISTS "IX_PhienGoiTinHieu_Session_Sequence"
    ON "PhienGoiTinHieu" ("MaPhienGoi", "MaTinHieu");

-- One active call slot per user, shared between initiator and receiver roles.
CREATE TABLE IF NOT EXISTS "NguoiDungTrongPhienGoiHoatDong" (
    "MaNguoiDung" INT PRIMARY KEY,
    "MaPhienGoi" VARCHAR(64) NOT NULL,
    "TaoLuc" TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CONSTRAINT "FK_NguoiDungTrongPhienGoi_NguoiDung" FOREIGN KEY ("MaNguoiDung") REFERENCES "NguoiDung"("MaNguoiDung") ON DELETE CASCADE,
    CONSTRAINT "FK_NguoiDungTrongPhienGoi_PhienGoi" FOREIGN KEY ("MaPhienGoi") REFERENCES "PhienGoiSuCo"("MaPhienGoi") ON DELETE CASCADE
);
CREATE INDEX IF NOT EXISTS "IX_NguoiDungTrongPhienGoi_PhienGoi"
    ON "NguoiDungTrongPhienGoiHoatDong" ("MaPhienGoi");

-- Shared cross-worker sliding-window counter for WebRTC signaling flood control.
CREATE TABLE IF NOT EXISTS "GioiHanTinHieuCuocGoi" (
    "MaNguoiDung" INT PRIMARY KEY,
    "BatDauCuaSoUtc" TIMESTAMPTZ NOT NULL,
    "SoLuong" INT NOT NULL DEFAULT 0,
    CONSTRAINT "FK_GioiHanTinHieuCuocGoi_NguoiDung" FOREIGN KEY ("MaNguoiDung") REFERENCES "NguoiDung"("MaNguoiDung") ON DELETE CASCADE
);

-- Rebuild active participant claims when this migration is applied to an existing deployment.
INSERT INTO "NguoiDungTrongPhienGoiHoatDong" ("MaNguoiDung", "MaPhienGoi", "TaoLuc")
SELECT active."MaNguoiDung", active."MaPhienGoi", NOW()
FROM (
    SELECT DISTINCT ON (participants."MaNguoiDung") participants."MaNguoiDung", participants."MaPhienGoi"
    FROM (
        SELECT "MaNguoiKhoiTao" AS "MaNguoiDung", "MaPhienGoi", "KhoiTaoLuc"
        FROM "PhienGoiSuCo" WHERE "TrangThai" IN ('Ringing', 'Connected')
        UNION ALL
        SELECT "MaNguoiTiepNhan" AS "MaNguoiDung", "MaPhienGoi", "KetNoiLuc" AS "KhoiTaoLuc"
        FROM "PhienGoiSuCo" WHERE "MaNguoiTiepNhan" IS NOT NULL AND "TrangThai" = 'Connected'
    ) participants
    ORDER BY participants."MaNguoiDung", participants."KhoiTaoLuc" DESC NULLS LAST
) active
ON CONFLICT ("MaNguoiDung") DO NOTHING;

-- Chống Race Condition ở tầng DB: 1 sự cố chỉ có tối đa 1 phiên gọi đang Ringing hoặc Connected
DROP INDEX IF EXISTS "UX_PhienGoiSuCo_ActivePerIncident";
CREATE UNIQUE INDEX IF NOT EXISTS "UX_PhienGoiSuCo_ActivePerIncident"
    ON "PhienGoiSuCo" ("MaPhieuSuCo")
    WHERE "MaPhieuSuCo" IS NOT NULL AND "TrangThai" IN ('Ringing', 'Connected');

-- Không cho một tài khoản khởi tạo hoặc tham gia nhiều phiên hoạt động cùng lúc,
-- kể cả khi ứng dụng chạy nhiều bản sao trên các tiến trình khác nhau.
CREATE UNIQUE INDEX IF NOT EXISTS "UX_PhienGoiSuCo_ActiveInitiator"
    ON "PhienGoiSuCo" ("MaNguoiKhoiTao")
    WHERE "TrangThai" IN ('Ringing', 'Connected');

CREATE UNIQUE INDEX IF NOT EXISTS "UX_PhienGoiSuCo_ActiveReceiver"
    ON "PhienGoiSuCo" ("MaNguoiTiepNhan")
    WHERE "MaNguoiTiepNhan" IS NOT NULL AND "TrangThai" IN ('Ringing', 'Connected');

-- 3. Trạng thái hạn chế quyền gọi & phạm vi trực ban của NguoiDung
CREATE TABLE IF NOT EXISTS "TrangThaiHanCheCuocGoi" (
    "MaNguoiDung" INT PRIMARY KEY,
    "MaToaNhaQuanLy" INT NULL, -- NULL = Toàn hệ thống (Admin / Trực ban tổng), khác NULL = Phạm vi 1 tòa nhà
    "SoLanViPham" INT NOT NULL DEFAULT 0,
    "SoLanCanhBao" INT NOT NULL DEFAULT 0,
    "BiHanCheGoi" BOOLEAN NOT NULL DEFAULT FALSE,
    "ChanGoiDen" TIMESTAMPTZ NULL,
    "CanRaSoat" BOOLEAN NOT NULL DEFAULT FALSE,
    "LyDoHanChe" VARCHAR(300) NULL,
    "LanViPhamCuoi" TIMESTAMPTZ NULL,
    "CapNhatBoi" INT NULL,
    "CapNhatLuc" TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CONSTRAINT "FK_HanCheCuocGoi_NguoiDung" FOREIGN KEY ("MaNguoiDung") REFERENCES "NguoiDung"("MaNguoiDung") ON DELETE CASCADE,
    CONSTRAINT "FK_HanCheCuocGoi_ToaNha" FOREIGN KEY ("MaToaNhaQuanLy") REFERENCES "ToaNha"("MaToaNha") ON DELETE SET NULL,
    CONSTRAINT "FK_HanCheCuocGoi_CapNhatBoi" FOREIGN KEY ("CapNhatBoi") REFERENCES "NguoiDung"("MaNguoiDung") ON DELETE SET NULL
);

CREATE INDEX IF NOT EXISTS "IX_HanCheCuocGoi_Flagged"
    ON "TrangThaiHanCheCuocGoi" ("CanRaSoat", "BiHanCheGoi", "ChanGoiDen");

-- 4. Đồng bộ dữ liệu sẵn có từ PhieuSuCo vào HoSoSuCoBaoMat nếu chưa có
INSERT INTO "HoSoSuCoBaoMat" ("MaPhieuSuCo", "MaToaNha", "MucDoNghiemTrong", "TrangThaiChuan", "LaBaoGia", "CapNhatLuc")
SELECT
    ps."MaPhieuSuCo",
    p."MaToaNha",
    CASE
        WHEN LOWER(COALESCE(ps."UuTien", '')) LIKE '%khẩn%' OR LOWER(COALESCE(ps."UuTien", '')) LIKE '%critical%' THEN 'Critical'
        WHEN LOWER(COALESCE(ps."UuTien", '')) LIKE '%cao%' OR LOWER(COALESCE(ps."UuTien", '')) LIKE '%urgent%' OR LOWER(COALESCE(ps."UuTien", '')) LIKE '%high%' THEN 'Urgent'
        ELSE 'Normal'
    END,
    CASE
        WHEN LOWER(COALESCE(ps."TrangThai", '')) LIKE '%hoàn%' OR LOWER(COALESCE(ps."TrangThai", '')) LIKE '%resolved%' THEN 'Resolved'
        WHEN LOWER(COALESCE(ps."TrangThai", '')) LIKE '%đang%' OR LOWER(COALESCE(ps."TrangThai", '')) LIKE '%tiếp nhận%' OR LOWER(COALESCE(ps."TrangThai", '')) LIKE '%progress%' THEN 'InProgress'
        WHEN LOWER(COALESCE(ps."TrangThai", '')) LIKE '%từ chối%' OR LOWER(COALESCE(ps."TrangThai", '')) LIKE '%reject%' THEN 'Rejected'
        WHEN LOWER(COALESCE(ps."TrangThai", '')) LIKE '%spam%' THEN 'Spam'
        ELSE 'Open'
    END,
    FALSE,
    NOW()
FROM "PhieuSuCo" ps
JOIN "Phong" p ON p."MaPhong" = ps."MaPhong"
WHERE NOT EXISTS (
    SELECT 1 FROM "HoSoSuCoBaoMat" hs WHERE hs."MaPhieuSuCo" = ps."MaPhieuSuCo"
);

-- 4b. Gán phạm vi tòa nhà mặc định cho tài khoản Quản lý / Kỹ thuật chưa có dòng trực ban (tránh lỗi 403 khi nhận cuộc gọi)
INSERT INTO "TrangThaiHanCheCuocGoi" ("MaNguoiDung", "MaToaNhaQuanLy", "CapNhatLuc")
SELECT nd."MaNguoiDung", (SELECT MIN("MaToaNha") FROM "ToaNha"), NOW()
FROM "NguoiDung" nd
JOIN "VaiTro" vt ON vt."MaVaiTro" = nd."MaVaiTro"
WHERE (LOWER(vt."TenVaiTro") LIKE '%quanly%' OR LOWER(vt."TenVaiTro") LIKE '%quản lý%'
       OR LOWER(vt."TenVaiTro") LIKE '%kythuat%' OR LOWER(vt."TenVaiTro") LIKE '%kỹ thuật%')
  AND (SELECT MIN("MaToaNha") FROM "ToaNha") IS NOT NULL
ON CONFLICT ("MaNguoiDung") DO UPDATE
SET "MaToaNhaQuanLy" = COALESCE("TrangThaiHanCheCuocGoi"."MaToaNhaQuanLy", EXCLUDED."MaToaNhaQuanLy");

-- 5. Chỉ cho backend truy cập các bảng bảo mật. Client đi qua API đã xác thực;
-- tuyệt đối không mở PostgREST cho anon/authenticated trên các bảng này.
REVOKE ALL ON TABLE
    "HoSoSuCoBaoMat", "PhienGoiSuCo", "PhienGoiTinHieu", "NguoiDungTrongPhienGoiHoatDong", "GioiHanTinHieuCuocGoi", "TrangThaiHanCheCuocGoi"
FROM PUBLIC, anon, authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE
    "HoSoSuCoBaoMat", "PhienGoiSuCo", "PhienGoiTinHieu", "NguoiDungTrongPhienGoiHoatDong", "GioiHanTinHieuCuocGoi", "TrangThaiHanCheCuocGoi"
TO service_role;
GRANT USAGE, SELECT ON SEQUENCE "PhienGoiTinHieu_MaTinHieu_seq" TO service_role;

DO $$
DECLARE
    tbl TEXT;
BEGIN
    FOREACH tbl IN ARRAY ARRAY['HoSoSuCoBaoMat', 'PhienGoiSuCo', 'PhienGoiTinHieu', 'NguoiDungTrongPhienGoiHoatDong', 'GioiHanTinHieuCuocGoi', 'TrangThaiHanCheCuocGoi']
    LOOP
        EXECUTE format('ALTER TABLE %I ENABLE ROW LEVEL SECURITY;', tbl);
        EXECUTE format('DROP POLICY IF EXISTS "AllowAll_%s" ON %I;', tbl, tbl);
        EXECUTE format('DROP POLICY IF EXISTS "BackendOnly_%s" ON %I;', tbl, tbl);
    END LOOP;
END $$;
