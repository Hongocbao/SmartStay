-- =================================================================================
-- SMARTSTAY - DEMO SEED DATA (CHUẨN SUPABASE POSTGRESQL - MỐC 11/12/2026)
-- =================================================================================
-- Cách dùng: Copy toàn bộ nội dung file này, dán vào Supabase SQL Editor và bấm Run.
-- Cam kết an toàn:
--   1. KHÔNG xóa (DROP/DELETE/TRUNCATE) dữ liệu hay tài khoản đang có (admin, 2380600133, NguyenB...).
--   2. Sử dụng ON CONFLICT DO NOTHING / kiểm tra tồn tại -> chạy lại nhiều lần không lỗi.
--   3. Tự động tra cứu Foreign Key động & đồng bộ lại sequence IDENTITY ở cuối script.
--   4. Phủ đầy đủ dữ liệu 6 tháng (07/2026 - 12/2026) cho Web Admin + Flutter Client.
-- =================================================================================

BEGIN;

-- Đảm bảo các cột/bảng mở rộng (Room Discovery & System Settings) tồn tại trước khi seed
ALTER TABLE IF EXISTS "Phong" ADD COLUMN IF NOT EXISTS "TieuDeChoThue" TEXT NULL;
ALTER TABLE IF EXISTS "Phong" ADD COLUMN IF NOT EXISTS "TienIchNoiBat" TEXT NULL;
ALTER TABLE IF EXISTS "Phong" ADD COLUMN IF NOT EXISTS "DangMoChoThue" BOOLEAN NOT NULL DEFAULT TRUE;
ALTER TABLE IF EXISTS "Phong" ADD COLUMN IF NOT EXISTS "LaPhongNoiBat" BOOLEAN NOT NULL DEFAULT FALSE;
ALTER TABLE IF EXISTS "Phong" ADD COLUMN IF NOT EXISTS "LuotXem" INT NOT NULL DEFAULT 18;
ALTER TABLE IF EXISTS "Phong" ADD COLUMN IF NOT EXISTS "DiemDanhGia" DOUBLE PRECISION NOT NULL DEFAULT 4.8;
ALTER TABLE IF EXISTS "Phong" ADD COLUMN IF NOT EXISTS "CapNhatLuc" TIMESTAMPTZ NOT NULL DEFAULT NOW();

CREATE TABLE IF NOT EXISTS "PhongMedia" (
    "Id" SERIAL PRIMARY KEY,
    "MaPhong" INT NOT NULL REFERENCES "Phong"("MaPhong") ON DELETE CASCADE,
    "KyHieuPhong" VARCHAR(32) NOT NULL,
    "LoaiMedia" VARCHAR(16) NOT NULL DEFAULT 'Image',
    "Url" TEXT NOT NULL,
    "MoTa" TEXT NULL,
    "ThuTu" INT NOT NULL DEFAULT 0,
    "TaoLuc" TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS "PhieuDangKyPhong" (
    "MaPhieu" VARCHAR(64) PRIMARY KEY,
    "MaPhong" INT NOT NULL REFERENCES "Phong"("MaPhong") ON DELETE CASCADE,
    "KyHieuPhong" VARCHAR(32) NOT NULL,
    "PhongHienTai" VARCHAR(32) NULL,
    "MaCuDan" INT NULL REFERENCES "CuDan"("MaCuDan") ON DELETE SET NULL,
    "LoaiYeuCau" VARCHAR(32) NOT NULL DEFAULT 'ThueMoi',
    "HoTen" TEXT NOT NULL,
    "SoDienThoai" VARCHAR(32) NOT NULL,
    "SoCanCuoc" VARCHAR(32) NULL,
    "NgayDuKienVaoO" DATE NOT NULL DEFAULT CURRENT_DATE,
    "GhiChu" TEXT NULL,
    "TrangThai" VARCHAR(32) NOT NULL DEFAULT 'ChoDuyet',
    "LyDoTuChoi" TEXT NULL,
    "MaHopDongTao" INT NULL REFERENCES "HopDong"("MaHopDong") ON DELETE SET NULL,
    "TaoLuc" TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    "CapNhatLuc" TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS public.system_settings (
    setting_key VARCHAR(64) PRIMARY KEY,
    setting_value TEXT NOT NULL DEFAULT '',
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_by INTEGER NULL REFERENCES "NguoiDung"("MaNguoiDung") ON DELETE SET NULL
);

DO $$
DECLARE
    v_pwd_hash CONSTANT VARCHAR(256) := '$2a$11$FoiXjrhx5r4JkHQe4.49te0RHlFTtzy/HFRTnouZz/G3KanTYJHXW'; -- Mật khẩu: 123456

    v_role_admin INT;
    v_role_quanly INT;
    v_role_kythuat INT;
    v_role_cudan INT;

    v_admin_id INT;
    v_kythuat_id INT;

    v_toa_a INT;
    v_toa_b INT;

    v_lp_studio INT;
    v_lp_deluxe INT;
    v_lp_coliving INT;
    v_lp_duplex INT;

    v_dv_dien INT;
    v_dv_nuoc INT;
    v_dv_wifi INT;
    v_dv_rac INT;
    v_dv_ql INT;

    v_dm_maylanh INT;
    v_dm_dien INT;
    v_dm_nuoc INT;
    v_dm_noithat INT;
    v_dm_khoa INT;

    v_bank_bin VARCHAR(10);
    v_bank_acc VARCHAR(30);
    v_bank_holder VARCHAR(100);

    -- Biến vòng lặp seed phòng, cư dân, hợp đồng, hóa đơn
    r_room RECORD;
    v_phong_id INT;
    v_user_id INT;
    v_cudan_id INT;
    v_hd_id INT;
    v_hoadon_id INT;
    v_cs_dien_id BIGINT;
    v_cs_nuoc_id BIGINT;

    v_month_idx INT;
    v_ky DATE;
    v_ky_code TEXT;
    v_so_hd TEXT;
    v_elec_prev DECIMAL(18,2);
    v_elec_curr DECIMAL(18,2);
    v_elec_used DECIMAL(18,2);
    v_water_prev DECIMAL(18,2);
    v_water_curr DECIMAL(18,2);
    v_water_used DECIMAL(18,2);
    v_elec_cost DECIMAL(18,2);
    v_water_cost DECIMAL(18,2);
    v_svc_cost DECIMAL(18,2) := 200000.00;
    v_total DECIMAL(18,2);
    v_inv_status VARCHAR(15);
    v_due_date DATE;
    v_qr_content TEXT;
    v_qr_url TEXT;

    v_p305_id INT;
    v_p306_id INT;
    v_p101_id INT;
    v_p201_id INT;
    v_p302_id INT;
    v_b101_id INT;
    v_b202_id INT;

    v_cd_bao INT;
    v_cd_p101 INT;
    v_cd_p201 INT;
    v_cd_b101 INT;
    v_cd_b202 INT;
BEGIN
    -- =========================================================================
    -- 1. VAI TRÒ & TÀI KHOẢN HỆ THỐNG (KHÔNG GHI ĐÈ TÀI KHOẢN ĐANG CÓ)
    -- =========================================================================
    INSERT INTO "VaiTro" ("TenVaiTro", "MoTa") VALUES
        ('Admin',   'Quản trị viên toàn quyền hệ thống'),
        ('QuanLy',  'Quản lý vận hành cơ sở lưu trú'),
        ('KyThuat', 'Nhân viên kỹ thuật bảo trì'),
        ('CuDan',   'Cư dân lưu trú tại phòng')
    ON CONFLICT ("TenVaiTro") DO NOTHING;

    SELECT "MaVaiTro" INTO v_role_admin   FROM "VaiTro" WHERE "TenVaiTro" = 'Admin'   LIMIT 1;
    SELECT "MaVaiTro" INTO v_role_quanly  FROM "VaiTro" WHERE "TenVaiTro" = 'QuanLy'  LIMIT 1;
    SELECT "MaVaiTro" INTO v_role_kythuat FROM "VaiTro" WHERE "TenVaiTro" = 'KyThuat' LIMIT 1;
    SELECT "MaVaiTro" INTO v_role_cudan   FROM "VaiTro" WHERE "TenVaiTro" = 'CuDan'   LIMIT 1;

    -- Đảm bảo tồn tại tối thiểu 1 Admin, 1 Quản lý, 1 Kỹ thuật viên
    INSERT INTO "NguoiDung" ("TenDangNhap", "ThuDienTu", "SoDienThoai", "MaBamMatKhau", "HoTen", "MaVaiTro", "DangHoatDong", "CanDoiMatKhau")
    VALUES
        ('admin',   'admin@smartstay.vn',   '0900000001', v_pwd_hash, 'Quản Trị Viên',    v_role_admin,   TRUE, FALSE),
        ('quanly',  'quanly@smartstay.vn',  '0900000002', v_pwd_hash, 'Nguyễn Hoàng Nam', v_role_quanly,  TRUE, FALSE),
        ('kythuat', 'kythuat@smartstay.vn', '0900000003', v_pwd_hash, 'Trần Văn Tuấn',    v_role_kythuat, TRUE, FALSE)
    ON CONFLICT ("TenDangNhap") DO NOTHING;

    SELECT "MaNguoiDung" INTO v_admin_id   FROM "NguoiDung" WHERE "MaVaiTro" = v_role_admin   ORDER BY "MaNguoiDung" LIMIT 1;
    SELECT "MaNguoiDung" INTO v_kythuat_id FROM "NguoiDung" WHERE "MaVaiTro" = v_role_kythuat ORDER BY "MaNguoiDung" LIMIT 1;
    IF v_kythuat_id IS NULL THEN v_kythuat_id := v_admin_id; END IF;

    -- =========================================================================
    -- 2. CẤU HÌNH TỔ CHỨC & SYSTEM SETTINGS (GIỮ NGUYÊN NẾU ĐÃ CÓ)
    -- =========================================================================
    INSERT INTO "CauHinhToChuc" (
        "MaToChuc", "TenToChuc", "DiaChi", "SoDienThoai", "ThuDienTu",
        "MaNganHang", "SoTaiKhoanNganHang", "TenChuTaiKhoan", "SoNgayHanThanhToan", "NguoiCapNhat"
    ) VALUES (
        1, 'SmartStay Co-Living Residence', '475A Điện Biên Phủ, P.25, Bình Thạnh, TP.HCM',
        '19008899', 'support@smartstay.vn', '970422', '0987654321', 'SMARTSTAY MANAGEMENT', 10, v_admin_id
    ) ON CONFLICT ("MaToChuc") DO NOTHING;

    SELECT COALESCE(NULLIF("MaNganHang", ''), '970422'),
           COALESCE(NULLIF("SoTaiKhoanNganHang", ''), '0987654321'),
           COALESCE(NULLIF("TenChuTaiKhoan", ''), 'SMARTSTAY MANAGEMENT')
    INTO v_bank_bin, v_bank_acc, v_bank_holder
    FROM "CauHinhToChuc" ORDER BY "MaToChuc" LIMIT 1;

    INSERT INTO public.system_settings (setting_key, setting_value, updated_by) VALUES
        ('building_name',       'SmartStay Co-Living Residence', v_admin_id),
        ('building_address',    '475A Điện Biên Phủ, P.25, Bình Thạnh, TP.HCM', v_admin_id),
        ('hotline',             '1900 8899 24', v_admin_id),
        ('meter_closing_day',   '28', v_admin_id),
        ('fixed_service_fee',   '200000', v_admin_id),
        ('sla_urgent_hours',    '2', v_admin_id),
        ('sla_high_hours',      '8', v_admin_id),
        ('sla_medium_hours',    '24', v_admin_id),
        ('sla_low_hours',       '72', v_admin_id),
        ('allow_self_register', 'true', v_admin_id),
        ('chat_max_image_mb',   '10', v_admin_id)
    ON CONFLICT (setting_key) DO NOTHING;

    -- =========================================================================
    -- 3. DỊCH VỤ, BIỂU GIÁ BẬC THANG & DANH MỤC SỰ CỐ
    -- =========================================================================
    INSERT INTO "DichVu" ("TenDichVu", "DonVi", "LoaiDichVu", "DangHoatDong") VALUES
        ('Điện sinh hoạt',          'kWh',   'BacThang', TRUE),
        ('Nước sinh hoạt',          'm³',    'BacThang', TRUE),
        ('Internet Wifi tốc độ cao','Phòng', 'CoDinh',   TRUE),
        ('Vệ sinh & Thu gom rác',   'Phòng', 'CoDinh',   TRUE),
        ('Phí quản lý & Bảo trì',   'Phòng', 'CoDinh',   TRUE)
    ON CONFLICT ("TenDichVu") DO NOTHING;

    SELECT "MaDichVu" INTO v_dv_dien FROM "DichVu" WHERE "TenDichVu" = 'Điện sinh hoạt' LIMIT 1;
    SELECT "MaDichVu" INTO v_dv_nuoc FROM "DichVu" WHERE "TenDichVu" = 'Nước sinh hoạt' LIMIT 1;
    SELECT "MaDichVu" INTO v_dv_wifi FROM "DichVu" WHERE "TenDichVu" = 'Internet Wifi tốc độ cao' LIMIT 1;
    SELECT "MaDichVu" INTO v_dv_rac  FROM "DichVu" WHERE "TenDichVu" = 'Vệ sinh & Thu gom rác' LIMIT 1;
    SELECT "MaDichVu" INTO v_dv_ql   FROM "DichVu" WHERE "TenDichVu" = 'Phí quản lý & Bảo trì' LIMIT 1;

    IF NOT EXISTS (SELECT 1 FROM "BacGia" WHERE "MaDichVu" = v_dv_dien) THEN
        INSERT INTO "BacGia" ("MaDichVu", "ThuTuBac", "SoLuongTu", "SoLuongDen", "DonGia", "HieuLucTu") VALUES
            (v_dv_dien, 1,   0,  50, 1800.00, '2026-01-01'),
            (v_dv_dien, 2,  51, 100, 2200.00, '2026-01-01'),
            (v_dv_dien, 3, 101, 200, 2700.00, '2026-01-01'),
            (v_dv_dien, 4, 201, NULL, 3200.00, '2026-01-01');
    END IF;

    IF NOT EXISTS (SELECT 1 FROM "BacGia" WHERE "MaDichVu" = v_dv_nuoc) THEN
        INSERT INTO "BacGia" ("MaDichVu", "ThuTuBac", "SoLuongTu", "SoLuongDen", "DonGia", "HieuLucTu") VALUES
            (v_dv_nuoc, 1,  0,   5, 12000.00, '2026-01-01'),
            (v_dv_nuoc, 2,  6,  10, 15000.00, '2026-01-01'),
            (v_dv_nuoc, 3, 11, NULL, 18000.00, '2026-01-01');
    END IF;

    INSERT INTO "DanhMucSuCo" ("TenDanhMuc") VALUES
        ('Máy lạnh'), ('Điện'), ('Nước'), ('Nội thất'), ('Khóa từ / Cửa'), ('Khác')
    ON CONFLICT ("TenDanhMuc") DO NOTHING;

    SELECT "MaDanhMuc" INTO v_dm_maylanh FROM "DanhMucSuCo" WHERE "TenDanhMuc" = 'Máy lạnh' LIMIT 1;
    SELECT "MaDanhMuc" INTO v_dm_dien    FROM "DanhMucSuCo" WHERE "TenDanhMuc" = 'Điện' LIMIT 1;
    SELECT "MaDanhMuc" INTO v_dm_nuoc    FROM "DanhMucSuCo" WHERE "TenDanhMuc" = 'Nước' LIMIT 1;
    SELECT "MaDanhMuc" INTO v_dm_noithat FROM "DanhMucSuCo" WHERE "TenDanhMuc" = 'Nội thất' LIMIT 1;
    SELECT "MaDanhMuc" INTO v_dm_khoa    FROM "DanhMucSuCo" WHERE "TenDanhMuc" = 'Khóa từ / Cửa' LIMIT 1;

    -- =========================================================================
    -- 4. TÒA NHÀ (2 TÒA A & B) VÀ LOẠI PHÒNG (4 LOẠI)
    -- =========================================================================
    INSERT INTO "ToaNha" ("TenToaNha", "DiaChi", "TongSoTang", "MoTa", "DangHoatDong") VALUES
        ('Tòa nhà A - Co-Living SmartStay', '475A Điện Biên Phủ, P.25, Bình Thạnh, TP.HCM', 5, 'Khu căn hộ Co-Living thông minh trung tâm Bình Thạnh', TRUE),
        ('Tòa nhà B - SmartStay Residence', '475B Điện Biên Phủ, P.25, Bình Thạnh, TP.HCM', 5, 'Khu căn hộ Studio & Duplex hiện đại có ban công rộng', TRUE)
    ON CONFLICT ("TenToaNha") DO NOTHING;

    SELECT "MaToaNha" INTO v_toa_a FROM "ToaNha" WHERE "TenToaNha" LIKE 'Tòa nhà A%' ORDER BY "MaToaNha" LIMIT 1;
    SELECT "MaToaNha" INTO v_toa_b FROM "ToaNha" WHERE "TenToaNha" LIKE 'Tòa nhà B%' ORDER BY "MaToaNha" LIMIT 1;

    INSERT INTO "LoaiPhong" ("TenLoaiPhong", "GiaCoBan", "SucChua", "MoTa") VALUES
        ('Studio Co-Living 1 Giường', 3600000.00, 1, 'Phòng Studio full nội thất, khóa vân tay IoT, cửa sổ thoáng'),
        ('Deluxe Ban Công Rộng',      5000000.00, 2, 'Phòng rộng 30–34m² có ban công riêng, bếp từ và tủ lạnh lớn'),
        ('Co-Living Ở Ghép 3 Giường', 3500000.00, 3, 'Mô hình ở ghép 3 giường riêng tư, có rèm & tủ khóa từng người'),
        ('Duplex Thông Tầng Cao Cấp', 6200000.00, 2, 'Căn hộ gác lửng 40m² thiết kế tối giản phong cách Nhật')
    ON CONFLICT ("TenLoaiPhong") DO NOTHING;

    SELECT "MaLoaiPhong" INTO v_lp_studio   FROM "LoaiPhong" WHERE "TenLoaiPhong" LIKE 'Studio%'   ORDER BY "MaLoaiPhong" LIMIT 1;
    SELECT "MaLoaiPhong" INTO v_lp_deluxe   FROM "LoaiPhong" WHERE "TenLoaiPhong" LIKE 'Deluxe%'   ORDER BY "MaLoaiPhong" LIMIT 1;
    SELECT "MaLoaiPhong" INTO v_lp_coliving FROM "LoaiPhong" WHERE "TenLoaiPhong" LIKE 'Co-Living%' ORDER BY "MaLoaiPhong" LIMIT 1;
    SELECT "MaLoaiPhong" INTO v_lp_duplex   FROM "LoaiPhong" WHERE "TenLoaiPhong" LIKE 'Duplex%'   ORDER BY "MaLoaiPhong" LIMIT 1;

    -- =========================================================================
    -- 5. 16 PHÒNG (TÒA A: 8 PHÒNG, TÒA B: 8 PHÒNG)
    --    10 Đang ở | 2 Ở ghép còn chỗ (P.305, B.202) | 3 Trống (P.102, P.302, B.302) | 1 Bảo trì (P.306)
    -- =========================================================================
    FOR r_room IN
        SELECT * FROM (VALUES
            -- Tòa A (8 phòng)
            ('P.101', v_toa_a, v_lp_studio,   1, 22.00, 1, 3600000.00, 'Đang ở',  FALSE, FALSE, 42, 'Studio P.101 • Tầng 1 tiện di chuyển', 'Khóa vân tay IoT,Máy lạnh Inverter,Wi-Fi 6,Tủ lạnh riêng'),
            ('P.102', v_toa_a, v_lp_studio,   1, 24.00, 1, 3800000.00, 'Trống',   TRUE,  TRUE,  148, 'Studio P.102 • Full nội thất mới 100%', 'Khóa vân tay IoT,Máy lạnh Inverter,Ban công đón nắng,Wi-Fi 6,Kệ bếp riêng'),
            ('P.201', v_toa_a, v_lp_studio,   2, 23.00, 1, 3700000.00, 'Đang ở',  FALSE, FALSE, 55, 'Studio P.201 • Cửa sổ thoáng mát', 'Khóa vân tay IoT,Máy lạnh Inverter,Wi-Fi 6,Bàn học rộng'),
            ('P.202', v_toa_a, v_lp_deluxe,   2, 30.00, 2, 4900000.00, 'Đang ở',  FALSE, FALSE, 64, 'Deluxe P.202 • Ban công hướng công viên', 'Khóa vân tay IoT,Ban công lớn,Bếp từ đôi,Máy giặt riêng,Wi-Fi 6'),
            ('P.301', v_toa_a, v_lp_studio,   3, 22.50, 1, 3500000.00, 'Đang ở',  FALSE, FALSE, 71, 'Studio P.301 • View yên tĩnh tầng 3', 'Khóa vân tay IoT,Máy lạnh Inverter,Wi-Fi 6,Tủ lạnh riêng'),
            ('P.302', v_toa_a, v_lp_studio,   3, 25.00, 1, 3900000.00, 'Trống',   TRUE,  TRUE,  186, 'Studio P.302 • Căn góc 2 mặt thoáng (Hot)', 'Khóa vân tay IoT,Ban công 2 mặt,Máy lạnh Inverter,Smart TV 43",Wi-Fi 6'),
            ('P.305', v_toa_a, v_lp_coliving, 3, 28.00, 3, 3500000.00, 'Đang ở',  TRUE,  TRUE,  132, 'Co-Living P.305 • Ở ghép 2/3 giường (Còn 1 chỗ)', '3 Giường riêng có rèm,Khóa vân tay IoT,Máy lạnh Inverter,Bàn học riêng,Wi-Fi 6'),
            ('P.306', v_toa_a, v_lp_studio,   3, 22.50, 1, 3500000.00, 'Bảo trì', FALSE, FALSE, 29, 'Studio P.306 • Đang bảo trì hệ thống điện', 'Khóa vân tay IoT,Máy lạnh Inverter,Wi-Fi 6'),
            -- Tòa B (8 phòng)
            ('B.101', v_toa_b, v_lp_studio,   1, 24.00, 1, 3800000.00, 'Đang ở',  FALSE, FALSE, 49, 'Studio B.101 • Tòa B hiện đại', 'Khóa vân tay IoT,Máy lạnh Inverter,Kệ bếp từ,Wi-Fi 6'),
            ('B.102', v_toa_b, v_lp_deluxe,   1, 32.00, 2, 5200000.00, 'Đang ở',  FALSE, FALSE, 77, 'Deluxe B.102 • Không gian rộng cho 2 người', 'Khóa vân tay IoT,Ban công riêng,Tủ lạnh 200L,Máy nước nóng,Wi-Fi 6'),
            ('B.201', v_toa_b, v_lp_studio,   2, 25.00, 1, 4000000.00, 'Đang ở',  FALSE, FALSE, 61, 'Studio B.201 • Ánh sáng tự nhiên', 'Khóa vân tay IoT,Máy lạnh Inverter,Cửa sổ lớn,Wi-Fi 6'),
            ('B.202', v_toa_b, v_lp_coliving, 2, 30.00, 3, 4500000.00, 'Đang ở',  TRUE,  FALSE, 118, 'Co-Living B.202 • Ở ghép 2/3 giường (Còn 1 chỗ)', '3 Giường riêng tư,Khóa vân tay IoT,Ban công thoáng,Máy lạnh Inverter,Wi-Fi 6'),
            ('B.301', v_toa_b, v_lp_deluxe,   3, 34.00, 2, 5500000.00, 'Đang ở',  FALSE, FALSE, 83, 'Deluxe B.301 • View Landmark 81 cực đẹp', 'Khóa vân tay IoT,Ban công view đẹp,Bếp từ,Máy giặt riêng,Wi-Fi 6'),
            ('B.302', v_toa_b, v_lp_deluxe,   3, 32.00, 2, 5200000.00, 'Trống',   TRUE,  TRUE,  164, 'Deluxe B.302 • Ban công rộng sẵn sàng vào ở', 'Khóa vân tay IoT,Ban công đón nắng,Bếp từ,Tủ lạnh Inverter,Wi-Fi 6'),
            ('B.401', v_toa_b, v_lp_studio,   4, 26.00, 1, 4200000.00, 'Đang ở',  FALSE, FALSE, 58, 'Studio B.401 • Tầng cao yên tĩnh', 'Khóa vân tay IoT,Máy lạnh Inverter,Smart TV,Wi-Fi 6'),
            ('B.402', v_toa_b, v_lp_duplex,   4, 40.00, 2, 6200000.00, 'Đang ở',  FALSE, FALSE, 95, 'Duplex B.402 • Gác lửng thông tầng cao cấp', 'Khóa vân tay IoT,Gác lửng gỗ,Bếp đảo,Máy giặt sấy,Wi-Fi 6')
        ) AS t(code, toa_id, lp_id, tang, dt, sc, gia, st, mo_thue, noi_bat, views, tieu_de, tien_ich)
    LOOP
        SELECT "MaPhong" INTO v_phong_id FROM "Phong" WHERE UPPER("KyHieuPhong") = UPPER(r_room.code) LIMIT 1;
        IF v_phong_id IS NULL THEN
            INSERT INTO "Phong" (
                "MaToaNha", "MaLoaiPhong", "KyHieuPhong", "SoTang", "DienTich", "SucChua", "GiaThue",
                "TrangThai", "MoTa", "TieuDeChoThue", "TienIchNoiBat", "DangMoChoThue", "LaPhongNoiBat", "LuotXem", "DiemDanhGia"
            ) VALUES (
                r_room.toa_id, r_room.lp_id, r_room.code, r_room.tang, r_room.dt, r_room.sc, r_room.gia,
                r_room.st, 'Căn hộ thông minh đạt chuẩn SmartStay, an ninh 3 lớp 24/7, thiết kế hiện đại nhiều ánh sáng tự nhiên.',
                r_room.tieu_de, r_room.tien_ich, r_room.mo_thue, r_room.noi_bat, r_room.views, 4.9
            ) RETURNING "MaPhong" INTO v_phong_id;
        ELSE
            -- Chỉ cập nhật nhẹ thông tin mô tả/sức chứa cho P.305 & P.306 nếu chưa đầy đủ
            UPDATE "Phong"
            SET "SucChua" = CASE WHEN UPPER("KyHieuPhong") IN ('P.305', 'B.202') THEN 3 ELSE "SucChua" END,
                "TieuDeChoThue" = COALESCE(NULLIF("TieuDeChoThue", ''), r_room.tieu_de),
                "TienIchNoiBat" = COALESCE(NULLIF("TienIchNoiBat", ''), r_room.tien_ich),
                "LaPhongNoiBat" = CASE WHEN UPPER("KyHieuPhong") IN ('P.102', 'P.302', 'B.302') THEN TRUE ELSE "LaPhongNoiBat" END
            WHERE "MaPhong" = v_phong_id;
        END IF;
    END LOOP;

    SELECT "MaPhong" INTO v_p101_id FROM "Phong" WHERE UPPER("KyHieuPhong") = 'P.101' LIMIT 1;
    SELECT "MaPhong" INTO v_p201_id FROM "Phong" WHERE UPPER("KyHieuPhong") = 'P.201' LIMIT 1;
    SELECT "MaPhong" INTO v_p302_id FROM "Phong" WHERE UPPER("KyHieuPhong") = 'P.302' LIMIT 1;
    SELECT "MaPhong" INTO v_p305_id FROM "Phong" WHERE UPPER("KyHieuPhong") = 'P.305' LIMIT 1;
    SELECT "MaPhong" INTO v_p306_id FROM "Phong" WHERE UPPER("KyHieuPhong") = 'P.306' LIMIT 1;
    SELECT "MaPhong" INTO v_b101_id FROM "Phong" WHERE UPPER("KyHieuPhong") = 'B.101' LIMIT 1;
    SELECT "MaPhong" INTO v_b202_id FROM "Phong" WHERE UPPER("KyHieuPhong") = 'B.202' LIMIT 1;

    -- Giường cho 2 phòng Ở ghép còn chỗ (P.305 và B.202: 2 Đang ở + 1 Trống)
    IF v_p305_id IS NOT NULL AND NOT EXISTS (SELECT 1 FROM "Giuong" WHERE "MaPhong" = v_p305_id) THEN
        INSERT INTO "Giuong" ("MaPhong", "KyHieuGiuong", "GiaThueThang", "TrangThai", "GhiChu") VALUES
            (v_p305_id, 'Giường A (Trưởng phòng)', 1200000.00, 'Đang ở', 'Hồ Ngọc Bảo'),
            (v_p305_id, 'Giường B',                1150000.00, 'Đang ở', 'Nguyễn Dương Bảo'),
            (v_p305_id, 'Giường C',                1150000.00, 'Trống',  'Sẵn sàng ghép phòng Nam');
    END IF;

    IF v_b202_id IS NOT NULL AND NOT EXISTS (SELECT 1 FROM "Giuong" WHERE "MaPhong" = v_b202_id) THEN
        INSERT INTO "Giuong" ("MaPhong", "KyHieuGiuong", "GiaThueThang", "TrangThai", "GhiChu") VALUES
            (v_b202_id, 'Giường A (Trưởng phòng)', 1550000.00, 'Đang ở', 'Phan Mỹ Duyên'),
            (v_b202_id, 'Giường B',                1475000.00, 'Đang ở', 'Võ Ngọc Hân'),
            (v_b202_id, 'Giường C',                1475000.00, 'Trống',  'Sẵn sàng ghép phòng Nữ');
    END IF;

    -- Ảnh đẹp & Video Tour cho các phòng chưa có media (đặc biệt 3 phòng Trống P.102, P.302, B.302)
    INSERT INTO "PhongMedia" ("MaPhong", "KyHieuPhong", "LoaiMedia", "Url", "MoTa", "ThuTu")
    SELECT p."MaPhong", p."KyHieuPhong", 'Image',
        CASE (p."MaPhong" % 5)
            WHEN 0 THEN 'https://images.unsplash.com/photo-1522708323590-d24dbb6b0267?auto=format&fit=crop&w=1080&q=80'
            WHEN 1 THEN 'https://images.unsplash.com/photo-1502672260266-1c1ef2d93688?auto=format&fit=crop&w=1080&q=80'
            WHEN 2 THEN 'https://images.unsplash.com/photo-1560448204-e02f11c3d0e2?auto=format&fit=crop&w=1080&q=80'
            WHEN 3 THEN 'https://images.unsplash.com/photo-1505693416388-ac5ce068fe85?auto=format&fit=crop&w=1080&q=80'
            ELSE        'https://images.unsplash.com/photo-1554995207-c18c203602cb?auto=format&fit=crop&w=1080&q=80'
        END,
        'Không gian chính phòng ' || p."KyHieuPhong", 0
    FROM "Phong" p
    WHERE NOT EXISTS (SELECT 1 FROM "PhongMedia" m WHERE m."MaPhong" = p."MaPhong" AND m."LoaiMedia" = 'Image');

    INSERT INTO "PhongMedia" ("MaPhong", "KyHieuPhong", "LoaiMedia", "Url", "MoTa", "ThuTu")
    SELECT p."MaPhong", p."KyHieuPhong", 'Image',
        'https://images.unsplash.com/photo-1586023492125-27b2c045efd7?auto=format&fit=crop&w=1080&q=80',
        'Góc bàn làm việc & ánh sáng tự nhiên phòng ' || p."KyHieuPhong", 1
    FROM "Phong" p
    WHERE (SELECT COUNT(*) FROM "PhongMedia" m WHERE m."MaPhong" = p."MaPhong" AND m."LoaiMedia" = 'Image') < 2;

    INSERT INTO "PhongMedia" ("MaPhong", "KyHieuPhong", "LoaiMedia", "Url", "MoTa", "ThuTu")
    SELECT p."MaPhong", p."KyHieuPhong", 'Video',
        'https://www.w3schools.com/html/mov_bbb.mp4',
        'Video Tour HD thực tế phòng ' || p."KyHieuPhong", 10
    FROM "Phong" p
    WHERE UPPER(p."KyHieuPhong") IN ('P.102', 'P.302', 'B.302', 'P.305', 'B.202')
      AND NOT EXISTS (SELECT 1 FROM "PhongMedia" m WHERE m."MaPhong" = p."MaPhong" AND m."LoaiMedia" = 'Video');

    -- =========================================================================
    -- 6. 12 CƯ DÂN VIỆT NAM & HỢP ĐỒNG CÒN HẠN ĐẾN 2027
    --    (Không ghi đè 2380600133 hay tài khoản có sẵn như NguyenB)
    -- =========================================================================
    FOR r_room IN
        SELECT * FROM (VALUES
            -- (username, email, phone, fullname, dob, gender, cccd, addr, emg_name, emg_phone, room_code, is_rep)
            ('2380600133',     'hongocbao@smartstay.vn',    '0901234567', 'Hồ Ngọc Bảo',       '2003-05-15', 'Nam', '079203001234', '475A Điện Biên Phủ, Bình Thạnh, TP.HCM', 'Hồ Văn Minh (Phụ huynh)',   '0988776655', 'P.305', TRUE),
            ('nguyenduongbao', 'duongbao@smartstay.vn',     '0902345678', 'Nguyễn Dương Bảo',  '2003-08-21', 'Nam', '079203002345', '128 Xô Viết Nghệ Tĩnh, Bình Thạnh',      'Nguyễn Văn Hùng',           '0912334455', 'P.305', FALSE),
            ('tranminhkhoi',   'minhkhoi@smartstay.vn',     '0903112233', 'Trần Minh Khôi',    '2001-03-12', 'Nam', '079201003456', '24 Võ Văn Ngân, TP. Thủ Đức, TP.HCM',    'Trần Văn Dũng',             '0913223344', 'P.101', TRUE),
            ('lethaovy',       'thaovy@smartstay.vn',       '0904223344', 'Lê Thảo Vy',        '2002-11-04', 'Nữ',  '079302004567', '85 Nguyễn Thị Minh Khai, Quận 1',        'Lê Thị Hạnh',               '0914334455', 'P.201', TRUE),
            ('phamquocanh',    'quocanh@smartstay.vn',      '0905334455', 'Phạm Quốc Anh',     '2000-07-19', 'Nam', '079200005678', '19 Phan Đăng Lưu, Phú Nhuận, TP.HCM',    'Phạm Văn Sơn',              '0915445566', 'P.202', TRUE),
            ('danggiahuy',     'giahuy@smartstay.vn',       '0906445566', 'Đặng Gia Huy',      '2002-02-28', 'Nam', '079202006789', '62 Bạch Đằng, Bình Thạnh, TP.HCM',       'Đặng Thị Mai',              '0916556677', 'P.301', TRUE),
            ('buikhanhlinh',   'khanhlinh@smartstay.vn',    '0907556677', 'Bùi Khánh Linh',    '2001-09-10', 'Nữ',  '079301007890', '140 Lê Văn Sỹ, Quận 3, TP.HCM',          'Bùi Quốc Tuấn',             '0917667788', 'B.101', TRUE),
            ('huynhtanphat',   'tanphat@smartstay.vn',      '0908667788', 'Huỳnh Tấn Phát',    '1999-12-05', 'Nam', '079199008901', '33 Nguyễn Gia Trí, Bình Thạnh, TP.HCM',  'Huỳnh Văn Lợi',             '0918778899', 'B.102', TRUE),
            ('ngophuonganh',   'phuonganh@smartstay.vn',    '0909778899', 'Ngô Phương Anh',    '2003-04-22', 'Nữ',  '079303009012', '210 Hai Bà Trưng, Quận 1, TP.HCM',       'Ngô Thị Lan',               '0919889900', 'B.201', TRUE),
            ('phanmyduyen',    'myduyen@smartstay.vn',      '0911223344', 'Phan Mỹ Duyên',     '2002-06-17', 'Nữ',  '079302010123', '45 Ung Văn Khiêm, Bình Thạnh, TP.HCM',   'Phan Văn Thành',            '0921334455', 'B.202', TRUE),
            ('vongochan',      'ngochan@smartstay.vn',      '0912334466', 'Võ Ngọc Hân',       '2003-10-08', 'Nữ',  '079303011234', '78 Điện Biên Phủ, Bình Thạnh, TP.HCM',   'Võ Minh Quang',             '0922445566', 'B.202', FALSE),
            ('dohoanglong',    'hoanglong@smartstay.vn',    '0913445577', 'Đỗ Hoàng Long',     '1998-01-25', 'Nam', '079198012345', '502 Cách Mạng Tháng 8, Quận 3, TP.HCM',  'Đỗ Thị Thu',                '0923556677', 'B.301', TRUE),
            ('truongminhanh',  'minhanh@smartstay.vn',      '0914556688', 'Trương Minh Anh',   '2001-08-14', 'Nữ',  '079301013456', '99 Nguyễn Hữu Cảnh, Bình Thạnh',         'Trương Văn Hải',            '0924667788', 'B.401', TRUE),
            ('nguyenvietduc',  'vietduc@smartstay.vn',      '0915667799', 'Nguyễn Việt Đức',   '1997-05-30', 'Nam', '079197014567', '15 Thảo Điền, TP. Thủ Đức, TP.HCM',      'Nguyễn Thị Hương',          '0925778899', 'B.402', TRUE)
        ) AS t(uname, email, phone, hoten, dob, gender, cccd, addr, emg_name, emg_phone, room_code, is_rep)
    LOOP
        -- 6a. NguoiDung
        SELECT "MaNguoiDung" INTO v_user_id FROM "NguoiDung" WHERE "TenDangNhap" = r_room.uname LIMIT 1;
        IF v_user_id IS NULL THEN
            INSERT INTO "NguoiDung" ("TenDangNhap", "ThuDienTu", "SoDienThoai", "MaBamMatKhau", "HoTen", "MaVaiTro", "DangHoatDong", "CanDoiMatKhau")
            VALUES (r_room.uname, r_room.email, r_room.phone, v_pwd_hash, r_room.hoten, v_role_cudan, TRUE, FALSE)
            ON CONFLICT DO NOTHING
            RETURNING "MaNguoiDung" INTO v_user_id;

            IF v_user_id IS NULL THEN
                SELECT "MaNguoiDung" INTO v_user_id FROM "NguoiDung" WHERE "TenDangNhap" = r_room.uname OR "SoDienThoai" = r_room.phone LIMIT 1;
            END IF;
        END IF;

        -- 6b. CuDan
        SELECT "MaCuDan" INTO v_cudan_id FROM "CuDan" WHERE "MaNguoiDung" = v_user_id LIMIT 1;
        IF v_cudan_id IS NULL THEN
            INSERT INTO "CuDan" ("MaNguoiDung", "NgaySinh", "GioiTinh", "SoCanCuoc", "DiaChiThuongTru", "TenNguoiLienHeKhanCap", "SoDienThoaiKhanCap")
            VALUES (v_user_id, r_room.dob::DATE, r_room.gender, r_room.cccd, r_room.addr, r_room.emg_name, r_room.emg_phone)
            ON CONFLICT DO NOTHING
            RETURNING "MaCuDan" INTO v_cudan_id;

            IF v_cudan_id IS NULL THEN
                SELECT "MaCuDan" INTO v_cudan_id FROM "CuDan" WHERE "MaNguoiDung" = v_user_id LIMIT 1;
            END IF;
        END IF;

        -- 6c. HopDong hiệu lực đến 2027 cho từng phòng (1 hợp đồng đang hiệu lực / phòng)
        SELECT "MaPhong" INTO v_phong_id FROM "Phong" WHERE UPPER("KyHieuPhong") = UPPER(r_room.room_code) LIMIT 1;
        IF v_phong_id IS NOT NULL AND v_cudan_id IS NOT NULL THEN
            SELECT "MaHopDong" INTO v_hd_id
            FROM "HopDong"
            WHERE "MaPhong" = v_phong_id AND "TrangThai" = 'Đang hiệu lực'
            ORDER BY "MaHopDong" LIMIT 1;

            IF v_hd_id IS NULL THEN
                INSERT INTO "HopDong" (
                    "SoHopDong", "MaPhong", "NgayBatDau", "NgayKetThuc",
                    "TienThueHangThang", "TienDatCoc", "DieuKhoan", "TrangThai", "NguoiTao"
                )
                SELECT
                    'HD-2026-' || REPLACE(UPPER(p."KyHieuPhong"), '.', ''),
                    p."MaPhong",
                    DATE '2026-06-01',
                    DATE '2027-06-30',
                    p."GiaThue",
                    p."GiaThue" * 2,
                    'Hợp đồng thuê căn hộ SmartStay thời hạn 12 tháng. Thanh toán định kỳ trước ngày 10 hàng tháng qua VietQR.',
                    'Đang hiệu lực',
                    v_admin_id
                FROM "Phong" p WHERE p."MaPhong" = v_phong_id
                ON CONFLICT ("SoHopDong") DO NOTHING
                RETURNING "MaHopDong" INTO v_hd_id;

                IF v_hd_id IS NULL THEN
                    SELECT "MaHopDong" INTO v_hd_id FROM "HopDong" WHERE "MaPhong" = v_phong_id ORDER BY "MaHopDong" DESC LIMIT 1;
                END IF;
            ELSE
                -- Gia hạn hợp đồng cũ (nếu sắp hết hạn 2026) sang 2027 để demo mượt
                UPDATE "HopDong"
                SET "NgayKetThuc" = GREATEST("NgayKetThuc", DATE '2027-06-30')
                WHERE "MaHopDong" = v_hd_id;
            END IF;

            -- 6d. Gắn cư dân vào hợp đồng
            INSERT INTO "CuDanHopDong" ("MaHopDong", "MaCuDan", "LaDaiDien", "NgayChuyenVao", "NgayChuyenRa")
            VALUES (v_hd_id, v_cudan_id, r_room.is_rep, DATE '2026-06-01', NULL)
            ON CONFLICT ("MaHopDong", "MaCuDan") DO NOTHING;
        END IF;
    END LOOP;

    SELECT c."MaCuDan" INTO v_cd_bao  FROM "CuDan" c JOIN "NguoiDung" u ON u."MaNguoiDung" = c."MaNguoiDung" WHERE u."TenDangNhap" = '2380600133'   LIMIT 1;
    SELECT c."MaCuDan" INTO v_cd_p101 FROM "CuDan" c JOIN "NguoiDung" u ON u."MaNguoiDung" = c."MaNguoiDung" WHERE u."TenDangNhap" = 'tranminhkhoi' LIMIT 1;
    SELECT c."MaCuDan" INTO v_cd_p201 FROM "CuDan" c JOIN "NguoiDung" u ON u."MaNguoiDung" = c."MaNguoiDung" WHERE u."TenDangNhap" = 'lethaovy'     LIMIT 1;
    SELECT c."MaCuDan" INTO v_cd_b101 FROM "CuDan" c JOIN "NguoiDung" u ON u."MaNguoiDung" = c."MaNguoiDung" WHERE u."TenDangNhap" = 'buikhanhlinh' LIMIT 1;
    SELECT c."MaCuDan" INTO v_cd_b202 FROM "CuDan" c JOIN "NguoiDung" u ON u."MaNguoiDung" = c."MaNguoiDung" WHERE u."TenDangNhap" = 'phanmyduyen'  LIMIT 1;

    -- =========================================================================
    -- 7. CHỈ SỐ ĐIỆN NƯỚC & HÓA ĐƠN 6 THÁNG (07/2026 -> 12/2026)
    --    Biểu đồ Doanh thu (u098) + Donut Cơ cấu chi phí (u097) + Parallel Coords (u387)
    --    Tháng 12/2026 có đủ 3 trạng thái: Đã thanh toán, Chưa thanh toán (P.305 có VietQR), Quá hạn (B.301)
    -- =========================================================================
    FOR r_room IN
        SELECT hd."MaHopDong", p."MaPhong", p."KyHieuPhong", hd."TienThueHangThang",
               (SELECT c."MaNguoiDung"
                FROM "CuDanHopDong" ch
                JOIN "CuDan" c ON c."MaCuDan" = ch."MaCuDan"
                WHERE ch."MaHopDong" = hd."MaHopDong"
                ORDER BY ch."LaDaiDien" DESC LIMIT 1) AS payer_uid
        FROM "HopDong" hd
        JOIN "Phong" p ON p."MaPhong" = hd."MaPhong"
        WHERE hd."TrangThai" = 'Đang hiệu lực'
          AND UPPER(p."KyHieuPhong") IN ('P.101','P.201','P.202','P.301','P.305','B.101','B.102','B.201','B.202','B.301','B.401','B.402')
        ORDER BY p."MaPhong"
    LOOP
        -- Mốc chỉ số khởi điểm tháng 07/2026 riêng từng phòng
        v_elec_prev  := 1100 + (r_room."MaPhong" * 45);
        v_water_prev := 40   + (r_room."MaPhong" * 3);

        FOR v_month_idx IN 0..5 LOOP
            v_ky      := (DATE '2026-07-01' + (v_month_idx || ' month')::INTERVAL)::DATE;
            v_ky_code := TO_CHAR(v_ky, 'YYYYMM');
            v_so_hd   := 'HD-' || v_ky_code || '-' || REPLACE(UPPER(r_room."KyHieuPhong"), '.', '');

            -- Tiêu thụ tự nhiên có dao động nhẹ theo tháng (tháng 7-8 nóng hơn, tháng 12 cao điểm)
            v_elec_used  := 95 + ((r_room."MaPhong" * 13 + v_month_idx * 17) % 85);
            v_water_used := 6  + ((r_room."MaPhong" * 3  + v_month_idx * 2)  % 9);
            v_elec_curr  := v_elec_prev  + v_elec_used;
            v_water_curr := v_water_prev + v_water_used;

            -- 7a. Ghi ChiSoSuDung (Điện & Nước) nếu chưa có
            SELECT "MaChiSo" INTO v_cs_dien_id
            FROM "ChiSoSuDung"
            WHERE "MaPhong" = r_room."MaPhong" AND "MaDichVu" = v_dv_dien AND "KyTinhTien" = v_ky AND "LoaiGhiChiSo" = 'Monthly'
            LIMIT 1;

            IF v_cs_dien_id IS NULL THEN
                INSERT INTO "ChiSoSuDung" ("MaPhong", "MaDichVu", "KyTinhTien", "LoaiGhiChiSo", "ChiSoTruoc", "ChiSoHienTai", "NgayGhiChiSo", "BatThuong", "GhiChu", "NguoiGhiNhan")
                VALUES (r_room."MaPhong", v_dv_dien, v_ky, 'Monthly', v_elec_prev, v_elec_curr, (v_ky + INTERVAL '27 day')::DATE, FALSE, 'Chốt chỉ số điện định kỳ ' || TO_CHAR(v_ky, 'MM/YYYY'), v_admin_id)
                RETURNING "MaChiSo" INTO v_cs_dien_id;
            END IF;

            SELECT "MaChiSo" INTO v_cs_nuoc_id
            FROM "ChiSoSuDung"
            WHERE "MaPhong" = r_room."MaPhong" AND "MaDichVu" = v_dv_nuoc AND "KyTinhTien" = v_ky AND "LoaiGhiChiSo" = 'Monthly'
            LIMIT 1;

            IF v_cs_nuoc_id IS NULL THEN
                INSERT INTO "ChiSoSuDung" ("MaPhong", "MaDichVu", "KyTinhTien", "LoaiGhiChiSo", "ChiSoTruoc", "ChiSoHienTai", "NgayGhiChiSo", "BatThuong", "GhiChu", "NguoiGhiNhan")
                VALUES (r_room."MaPhong", v_dv_nuoc, v_ky, 'Monthly', v_water_prev, v_water_curr, (v_ky + INTERVAL '27 day')::DATE, FALSE, 'Chốt chỉ số nước định kỳ ' || TO_CHAR(v_ky, 'MM/YYYY'), v_admin_id)
                RETURNING "MaChiSo" INTO v_cs_nuoc_id;
            END IF;

            -- Tính tiền điện bậc thang (4 bậc: 1800 / 2200 / 2700 / 3200)
            v_elec_cost :=
                LEAST(v_elec_used, 50) * 1800
                + GREATEST(0, LEAST(v_elec_used - 50, 50)) * 2200
                + GREATEST(0, LEAST(v_elec_used - 100, 100)) * 2700
                + GREATEST(0, v_elec_used - 200) * 3200;

            -- Tính tiền nước bậc thang (3 bậc: 12000 / 15000 / 18000)
            v_water_cost :=
                LEAST(v_water_used, 5) * 12000
                + GREATEST(0, LEAST(v_water_used - 5, 5)) * 15000
                + GREATEST(0, v_water_used - 10) * 18000;

            v_total := r_room."TienThueHangThang" + v_elec_cost + v_water_cost + v_svc_cost;

            -- Trạng thái hóa đơn: Tháng 07..11/2026 đã thanh toán; Tháng 12/2026 đủ 3 trạng thái
            IF v_month_idx < 5 THEN
                v_inv_status := 'Đã thanh toán';
                v_due_date   := (v_ky + INTERVAL '9 day')::DATE;
            ELSE
                IF UPPER(r_room."KyHieuPhong") IN ('P.305', 'B.202') THEN
                    v_inv_status := 'Chưa thanh toán';
                    v_due_date   := DATE '2026-12-15';
                ELSIF UPPER(r_room."KyHieuPhong") = 'B.301' THEN
                    v_inv_status := 'Quá hạn';
                    v_due_date   := DATE '2026-12-05';
                ELSE
                    v_inv_status := 'Đã thanh toán';
                    v_due_date   := DATE '2026-12-10';
                END IF;
            END IF;

            v_qr_content := 'SMARTSTAY ' || REPLACE(UPPER(r_room."KyHieuPhong"), '.', '') || ' T' || TO_CHAR(v_ky, 'MMYYYY');
            v_qr_url := 'https://img.vietqr.io/image/' || v_bank_bin || '-' || v_bank_acc || '-compact2.png?amount='
                        || ROUND(v_total)::BIGINT::TEXT
                        || '&addInfo=' || REPLACE(v_qr_content, ' ', '%20')
                        || '&accountName=' || REPLACE(v_bank_holder, ' ', '%20');

            -- 7b. Tạo HoaDon nếu chưa tồn tại
            SELECT "MaHoaDon" INTO v_hoadon_id FROM "HoaDon" WHERE "SoHoaDon" = v_so_hd LIMIT 1;
            IF v_hoadon_id IS NULL THEN
                INSERT INTO "HoaDon" (
                    "SoHoaDon", "MaHopDong", "KyTinhTien", "NgayPhatHanh", "NgayDenHan",
                    "TongTien", "TrangThai", "NoiDungQR", "DuongDanQR", "NguoiTao", "ThoiDiemCongBo"
                ) VALUES (
                    v_so_hd, r_room."MaHopDong", v_ky, v_ky, v_due_date,
                    v_total, v_inv_status, v_qr_content, v_qr_url, v_admin_id, v_ky::TIMESTAMP
                ) RETURNING "MaHoaDon" INTO v_hoadon_id;

                -- 7c. 4 dòng ChiTietHoaDon (TienPhong, Dien, Nuoc, DichVu) cho biểu đồ Donut u097
                INSERT INTO "ChiTietHoaDon" ("MaHoaDon", "LoaiKhoanThu", "MoTa", "MaDichVu", "MaChiSo", "SoLuong", "DonGia") VALUES
                    (v_hoadon_id, 'TienPhong', 'Tiền thuê phòng ' || r_room."KyHieuPhong" || ' kỳ ' || TO_CHAR(v_ky, 'MM/YYYY'), NULL, NULL, 1, r_room."TienThueHangThang"),
                    (v_hoadon_id, 'Dien',      'Tiền điện sinh hoạt (' || v_elec_used::INT || ' kWh)',  v_dv_dien, v_cs_dien_id, v_elec_used,  ROUND(v_elec_cost / NULLIF(v_elec_used, 0), 2)),
                    (v_hoadon_id, 'Nuoc',      'Tiền nước sinh hoạt (' || v_water_used::INT || ' m³)', v_dv_nuoc, v_cs_nuoc_id, v_water_used, ROUND(v_water_cost / NULLIF(v_water_used, 0), 2)),
                    (v_hoadon_id, 'DichVu',    'Phí dịch vụ cố định (Wifi 6, Rác, Quản lý)',           v_dv_ql,   NULL,         1,            v_svc_cost);

                -- 7d. Bản ghi ThanhToan cho các hóa đơn Đã thanh toán
                IF v_inv_status = 'Đã thanh toán' THEN
                    INSERT INTO "ThanhToan" (
                        "MaHoaDon", "SoTien", "PhuongThucThanhToan", "ThoiDiemThanhToan",
                        "MaGiaoDich", "TrangThai", "NguoiGuiThanhToan", "NguoiXacNhan", "ThoiDiemXacNhan", "GhiChu"
                    ) VALUES (
                        v_hoadon_id, v_total, 'VietQR', (v_ky + INTERVAL '5 day')::TIMESTAMP,
                        'VQR' || v_ky_code || REPLACE(UPPER(r_room."KyHieuPhong"), '.', ''),
                        'Đã xác nhận', COALESCE(r_room.payer_uid, v_admin_id), v_admin_id,
                        (v_ky + INTERVAL '5 day' + INTERVAL '10 minute')::TIMESTAMP,
                        'Đối soát tự động qua VietQR NAPAS 247'
                    );
                END IF;
            END IF;

            -- Cập nhật chỉ số kỳ trước cho tháng kế tiếp
            v_elec_prev  := v_elec_curr;
            v_water_prev := v_water_curr;
        END LOOP;
    END LOOP;

    -- =========================================================================
    -- 8. SỰ CỐ KANBAN (6 PHIẾU ĐỦ 4 TRẠNG THÁI & 4 MỨC ĐỘ ƯU TIÊN)
    -- =========================================================================
    INSERT INTO "PhieuSuCo" (
        "SoPhieuSuCo", "MaPhong", "MaCuDan", "MaDanhMuc", "TieuDe", "MoTa",
        "UuTien", "TrangThai", "NguoiDuocGiao", "HanXuLy", "ThoiDiemTao",
        "ThoiDiemGiao", "ThoiDiemBatDau", "ThoiDiemHoanThanh", "ChiPhiVatTu", "GhiChuXuLy", "DanhGia", "NhanXetDanhGia"
    ) VALUES
        -- Cột 1: Mới tiếp nhận / Chờ xử lý (Khẩn cấp & Thấp)
        ('SC-202612-01', v_p201_id, COALESCE(v_cd_p201, v_cd_bao), v_dm_nuoc,
         'Rò rỉ ống cấp nước dưới bồn rửa phòng P.201',
         'Nước rỉ liên tục dưới chậu rửa mặt, cần kỹ thuật khóa van và thay dây cấp nước gấp.',
         'Khẩn cấp', 'Chờ xử lý', NULL, TIMESTAMP '2026-12-11 12:00:00', TIMESTAMP '2026-12-11 08:30:00',
         NULL, NULL, NULL, 0, NULL, NULL, NULL),

        ('SC-202612-02', v_b101_id, COALESCE(v_cd_b101, v_cd_bao), v_dm_dien,
         'Đèn hành lang trước cửa phòng B.101 bị nhấp nháy',
         'Bóng LED cảm biến hành lang nhấp nháy nhẹ buổi tối, nhờ thay bóng mới khi tiện.',
         'Thấp', 'Chờ xử lý', NULL, TIMESTAMP '2026-12-14 17:00:00', TIMESTAMP '2026-12-10 19:20:00',
         NULL, NULL, NULL, 0, NULL, NULL, NULL),

        -- Cột 2: Đang xử lý (Khẩn cấp & Cao)
        ('SC-202612-03', v_p306_id, COALESCE(v_cd_bao, v_cd_p101), v_dm_dien,
         'Kiểm tra & thay CB chống giật phòng P.306 (Bảo trì)',
         'CB tổng nhảy khi bật bếp từ công suất cao, kỹ thuật đang thay aptomat RCBO mới.',
         'Khẩn cấp', 'Đang xử lý', v_kythuat_id, TIMESTAMP '2026-12-11 14:00:00', TIMESTAMP '2026-12-11 07:45:00',
         TIMESTAMP '2026-12-11 08:00:00', TIMESTAMP '2026-12-11 08:15:00', NULL, 320000, 'Đang kiểm tra tải đường dây bếp và thay RCBO 32A.', NULL, NULL),

        ('SC-202612-04', v_p305_id, COALESCE(v_cd_bao, v_cd_p101), v_dm_maylanh,
         'Máy lạnh phòng P.305 kêu to và kém lạnh',
         'Máy lạnh chạy 15 phút có tiếng rung dàn lạnh và nhiệt độ không xuống dưới 25°C.',
         'Cao', 'Đang xử lý', v_kythuat_id, TIMESTAMP '2026-12-11 17:00:00', TIMESTAMP '2026-12-10 21:10:00',
         TIMESTAMP '2026-12-11 08:20:00', TIMESTAMP '2026-12-11 09:00:00', NULL, 150000, 'Đang vệ sinh lưới lọc và bơm bổ sung gas R32.', NULL, NULL),

        -- Cột 3: Chờ nghiệm thu (Trung bình)
        ('SC-202612-05', v_b202_id, COALESCE(v_cd_b202, v_cd_bao), v_dm_khoa,
         'Khóa vân tay IoT phòng B.202 nhận diện chậm',
         'Kỹ thuật đã thay 4 pin AA Alkaline và hiệu chỉnh cảm biến vân tay, chờ cư dân xác nhận.',
         'Trung bình', 'Chờ nghiệm thu', v_kythuat_id, TIMESTAMP '2026-12-11 18:00:00', TIMESTAMP '2026-12-09 14:00:00',
         TIMESTAMP '2026-12-09 14:30:00', TIMESTAMP '2026-12-10 09:00:00', NULL, 60000, 'Đã thay pin mới và test mở cửa 10/10 lần thành công.', NULL, NULL),

        -- Cột 4: Hoàn thành (Trung bình - có đánh giá 5 sao)
        ('SC-202612-06', v_p101_id, COALESCE(v_cd_p101, v_cd_bao), v_dm_noithat,
         'Chỉnh lại bản lề cánh tủ quần áo phòng P.101',
         'Cánh tủ bị xệ nhẹ khi đóng mở, đã căn chỉnh và thay 2 bản lề giảm chấn mới.',
         'Trung bình', 'Hoàn thành', v_kythuat_id, TIMESTAMP '2026-12-08 17:00:00', TIMESTAMP '2026-12-07 10:15:00',
         TIMESTAMP '2026-12-07 10:30:00', TIMESTAMP '2026-12-07 13:30:00', TIMESTAMP '2026-12-07 14:20:00', 85000,
         'Hoàn tất thay bản lề giảm chấn, cửa tủ đóng êm.', 5, 'Kỹ thuật hỗ trợ rất nhanh và gọn gàng!')
    ON CONFLICT ("SoPhieuSuCo") DO NOTHING;

    -- =========================================================================
    -- 9. PHIẾU ĐĂNG KÝ THUÊ PHÒNG CHỜ DUYỆT (DEMO BẤM DUYỆT TRỰC TIẾP)
    -- =========================================================================
    IF v_p302_id IS NOT NULL THEN
        INSERT INTO "PhieuDangKyPhong" (
            "MaPhieu", "MaPhong", "KyHieuPhong", "PhongHienTai", "MaCuDan",
            "LoaiYeuCau", "HoTen", "SoDienThoai", "SoCanCuoc",
            "NgayDuKienVaoO", "GhiChu", "TrangThai", "TaoLuc", "CapNhatLuc"
        ) VALUES (
            'DKP-DEMO-202612-01', v_p302_id, 'P.302', NULL, NULL,
            'ThueMoi', 'Lý Hoàng Gia Bảo', '0938112299', '079204009988',
            DATE '2026-12-15', 'Đã xem Video Tour căn góc P.302, mong muốn ký hợp đồng 12 tháng và nhận phòng ngày 15/12.',
            'ChoDuyet', NOW() - INTERVAL '2 hour', NOW() - INTERVAL '2 hour'
        ) ON CONFLICT ("MaPhieu") DO NOTHING;
    END IF;

    IF v_p305_id IS NOT NULL THEN
        INSERT INTO "PhieuDangKyPhong" (
            "MaPhieu", "MaPhong", "KyHieuPhong", "PhongHienTai", "MaCuDan",
            "LoaiYeuCau", "HoTen", "SoDienThoai", "SoCanCuoc",
            "NgayDuKienVaoO", "GhiChu", "TrangThai", "TaoLuc", "CapNhatLuc"
        ) VALUES (
            'DKP-DEMO-202612-02', v_p305_id, 'P.305', NULL, NULL,
            'ThueMoi', 'Trần Hoàng Gia Bảo', '0939223388', '079203007766',
            DATE '2026-12-14', 'Xin đăng ký ở ghép Giường C phòng P.305 (sinh viên HUTECH năm 4, lối sống gọn gàng).',
            'ChoDuyet', NOW() - INTERVAL '45 minute', NOW() - INTERVAL '45 minute'
        ) ON CONFLICT ("MaPhieu") DO NOTHING;
    END IF;

    -- =========================================================================
    -- 10. 3 THÔNG BÁO CHUNG CƯ MỚI THÁNG 12/2026
    -- =========================================================================
    IF NOT EXISTS (SELECT 1 FROM "ThongBao" WHERE "TieuDe" = 'Lịch chốt chỉ số điện nước kỳ tháng 12/2026') THEN
        INSERT INTO "ThongBao" ("TieuDe", "NoiDung", "PhamViNhan", "MaToaNha", "ThoiDiemCongBo", "TrangThai", "NguoiTao", "ThoiDiemTao")
        VALUES (
            'Lịch chốt chỉ số điện nước kỳ tháng 12/2026',
            'Ban Quản lý sẽ tiến hành chốt chỉ số công tơ điện, nước toàn khu vào ngày 28/12/2026. Cư dân có thể sử dụng tính năng AI Quét Công Tơ trên ứng dụng SmartStay để tự kiểm tra và dự toán chi phí trước kỳ phát hành hóa đơn.',
            'Toàn bộ', NULL, TIMESTAMP '2026-12-10 09:00:00', 'Đã gửi', v_admin_id, TIMESTAMP '2026-12-10 09:00:00'
        );
    END IF;

    IF NOT EXISTS (SELECT 1 FROM "ThongBao" WHERE "TieuDe" = 'Thông báo bảo trì định kỳ thang máy Tòa nhà A') THEN
        INSERT INTO "ThongBao" ("TieuDe", "NoiDung", "PhamViNhan", "MaToaNha", "ThoiDiemCongBo", "TrangThai", "NguoiTao", "ThoiDiemTao")
        VALUES (
            'Thông báo bảo trì định kỳ thang máy Tòa nhà A',
            'Từ 09:00 đến 11:30 ngày 13/12/2026, đội ngũ kỹ thuật sẽ bảo trì định kỳ thang máy số 1 Tòa nhà A. Trong thời gian này quý cư dân vui lòng sử dụng thang máy số 2 hoặc thang bộ. Xin cảm ơn sự thông cảm của quý cư dân!',
            'Tòa nhà', v_toa_a, TIMESTAMP '2026-12-09 15:30:00', 'Đã gửi', v_admin_id, TIMESTAMP '2026-12-09 15:30:00'
        );
    END IF;

    IF NOT EXISTS (SELECT 1 FROM "ThongBao" WHERE "TieuDe" = 'Quy định an toàn PCCC & Sạc xe điện cuối năm 2026') THEN
        INSERT INTO "ThongBao" ("TieuDe", "NoiDung", "PhamViNhan", "MaToaNha", "ThoiDiemCongBo", "TrangThai", "NguoiTao", "ThoiDiemTao")
        VALUES (
            'Quy định an toàn PCCC & Sạc xe điện cuối năm 2026',
            'Để đảm bảo an toàn phòng cháy chữa cháy dịp cuối năm, Ban Quản lý đề nghị toàn thể cư dân: (1) Không sạc xe máy điện/xe đạp điện qua đêm sau 23:00 tại hầm xe; (2) Không để vật dụng cản trở lối thoát hiểm hành lang; (3) Tắt bếp từ và thiết bị công suất lớn khi ra khỏi phòng.',
            'Toàn bộ', NULL, TIMESTAMP '2026-12-08 08:00:00', 'Đã gửi', v_admin_id, TIMESTAMP '2026-12-08 08:00:00'
        );
    END IF;
END $$;

-- =================================================================================
-- 11. ĐỒNG BỘ LẠI TOÀN BỘ IDENTITY SEQUENCES (CHỐNG TRÙNG PK KHI THÊM MỚI TỪ APP/WEB)
-- =================================================================================
SELECT setval(pg_get_serial_sequence('"VaiTro"', 'MaVaiTro'),           COALESCE((SELECT MAX("MaVaiTro")      FROM "VaiTro"), 1), true);
SELECT setval(pg_get_serial_sequence('"NguoiDung"', 'MaNguoiDung'),     COALESCE((SELECT MAX("MaNguoiDung")   FROM "NguoiDung"), 1), true);
SELECT setval(pg_get_serial_sequence('"ToaNha"', 'MaToaNha'),           COALESCE((SELECT MAX("MaToaNha")      FROM "ToaNha"), 1), true);
SELECT setval(pg_get_serial_sequence('"LoaiPhong"', 'MaLoaiPhong'),     COALESCE((SELECT MAX("MaLoaiPhong")   FROM "LoaiPhong"), 1), true);
SELECT setval(pg_get_serial_sequence('"Phong"', 'MaPhong'),             COALESCE((SELECT MAX("MaPhong")       FROM "Phong"), 1), true);
SELECT setval(pg_get_serial_sequence('"Giuong"', 'MaGiuong'),           COALESCE((SELECT MAX("MaGiuong")      FROM "Giuong"), 1), true);
SELECT setval(pg_get_serial_sequence('"CuDan"', 'MaCuDan'),             COALESCE((SELECT MAX("MaCuDan")       FROM "CuDan"), 1), true);
SELECT setval(pg_get_serial_sequence('"HopDong"', 'MaHopDong'),         COALESCE((SELECT MAX("MaHopDong")     FROM "HopDong"), 1), true);
SELECT setval(pg_get_serial_sequence('"DichVu"', 'MaDichVu'),           COALESCE((SELECT MAX("MaDichVu")      FROM "DichVu"), 1), true);
SELECT setval(pg_get_serial_sequence('"BacGia"', 'MaBacGia'),           COALESCE((SELECT MAX("MaBacGia")      FROM "BacGia"), 1), true);
SELECT setval(pg_get_serial_sequence('"ChiSoSuDung"', 'MaChiSo'),       COALESCE((SELECT MAX("MaChiSo")       FROM "ChiSoSuDung"), 1), true);
SELECT setval(pg_get_serial_sequence('"HoaDon"', 'MaHoaDon'),           COALESCE((SELECT MAX("MaHoaDon")      FROM "HoaDon"), 1), true);
SELECT setval(pg_get_serial_sequence('"ChiTietHoaDon"', 'MaChiTiet'),   COALESCE((SELECT MAX("MaChiTiet")     FROM "ChiTietHoaDon"), 1), true);
SELECT setval(pg_get_serial_sequence('"ThanhToan"', 'MaThanhToan'),     COALESCE((SELECT MAX("MaThanhToan")   FROM "ThanhToan"), 1), true);
SELECT setval(pg_get_serial_sequence('"DanhMucSuCo"', 'MaDanhMuc'),     COALESCE((SELECT MAX("MaDanhMuc")     FROM "DanhMucSuCo"), 1), true);
SELECT setval(pg_get_serial_sequence('"PhieuSuCo"', 'MaPhieuSuCo'),     COALESCE((SELECT MAX("MaPhieuSuCo")   FROM "PhieuSuCo"), 1), true);
SELECT setval(pg_get_serial_sequence('"ThongBao"', 'MaThongBao'),       COALESCE((SELECT MAX("MaThongBao")    FROM "ThongBao"), 1), true);

COMMIT;

-- Kiểm tra nhanh số lượng bản ghi sau khi chạy seed
SELECT
    (SELECT COUNT(*) FROM "ToaNha")           AS so_toa_nha,
    (SELECT COUNT(*) FROM "Phong")            AS tong_phong,
    (SELECT COUNT(*) FROM "CuDan")            AS tong_cu_dan,
    (SELECT COUNT(*) FROM "HopDong" WHERE "TrangThai" = 'Đang hiệu lực') AS hop_dong_hieu_luc,
    (SELECT COUNT(*) FROM "HoaDon")           AS tong_hoa_don,
    (SELECT COUNT(*) FROM "PhieuSuCo")        AS tong_su_co,
    (SELECT COUNT(*) FROM "PhieuDangKyPhong" WHERE "TrangThai" = 'ChoDuyet') AS phieu_dang_ky_cho_duyet,
    (SELECT COUNT(*) FROM "ThongBao")         AS tong_thong_bao;
