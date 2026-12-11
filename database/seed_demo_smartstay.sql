-- =================================================================================
-- SMARTSTAY - DEMO SEED DATA QUY MÔ LỚN (CHUẨN SUPABASE POSTGRESQL - MỐC 11/12/2026)
-- =================================================================================
-- Quy mô dữ liệu:
--   • 3 Tòa nhà (A, B, C) • 36 Phòng (24 Đang ở, 4 Ở ghép còn chỗ, 6 Trống, 2 Bảo trì)
--   • 32 Cư dân Việt Nam • 28 Hợp đồng hiệu lực đến 2027
--   • 168 Hóa đơn + 336 Chỉ số điện nước + 672 Chi tiết hóa đơn (6 tháng 07/2026 - 12/2026)
--   • 14 Phiếu sự cố Kanban (đủ 4 cột & 4 mức ưu tiên)
--   • 5 Phiếu đăng ký thuê/chuyển phòng Chờ duyệt • 6 Thông báo mới tháng 12/2026
-- Cam kết an toàn:
--   • KHÔNG xóa dữ liệu hay tài khoản đang có (admin, 2380600133, NguyenB...).
--   • Idempotent 100% (chạy lại nhiều lần không lỗi), tự đồng bộ IDENTITY sequences.
-- =================================================================================

BEGIN;

-- Đảm bảo các cột/bảng mở rộng tồn tại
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
    v_toa_c INT;

    v_lp_studio INT;
    v_lp_deluxe INT;
    v_lp_coliving INT;
    v_lp_duplex INT;

    v_dv_dien INT;
    v_dv_nuoc INT;
    v_dv_ql INT;

    v_dm_maylanh INT;
    v_dm_dien INT;
    v_dm_nuoc INT;
    v_dm_noithat INT;
    v_dm_khoa INT;
    v_dm_khac INT;

    v_bank_bin VARCHAR(10);
    v_bank_acc VARCHAR(30);
    v_bank_holder VARCHAR(100);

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

    -- Helper IDs cho Kanban & Bookings
    v_cd_bao INT;
BEGIN
    -- =========================================================================
    -- 1. VAI TRÒ & TÀI KHOẢN HỆ THỐNG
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

    INSERT INTO "NguoiDung" ("TenDangNhap", "ThuDienTu", "SoDienThoai", "MaBamMatKhau", "HoTen", "MaVaiTro", "DangHoatDong", "CanDoiMatKhau")
    VALUES
        ('admin',    'admin@smartstay.vn',    '0900000001', v_pwd_hash, 'Quản Trị Viên',    v_role_admin,   TRUE, FALSE),
        ('quanly',   'quanly@smartstay.vn',   '0900000002', v_pwd_hash, 'Nguyễn Hoàng Nam', v_role_quanly,  TRUE, FALSE),
        ('kythuat',  'kythuat@smartstay.vn',  '0900000003', v_pwd_hash, 'Trần Văn Tuấn',    v_role_kythuat, TRUE, FALSE),
        ('kythuat2', 'kythuat2@smartstay.vn', '0900000004', v_pwd_hash, 'Nguyễn Văn Bình',  v_role_kythuat, TRUE, FALSE)
    ON CONFLICT ("TenDangNhap") DO NOTHING;

    SELECT "MaNguoiDung" INTO v_admin_id   FROM "NguoiDung" WHERE "MaVaiTro" = v_role_admin   ORDER BY "MaNguoiDung" LIMIT 1;
    SELECT "MaNguoiDung" INTO v_kythuat_id FROM "NguoiDung" WHERE "MaVaiTro" = v_role_kythuat ORDER BY "MaNguoiDung" LIMIT 1;
    IF v_kythuat_id IS NULL THEN v_kythuat_id := v_admin_id; END IF;

    -- =========================================================================
    -- 2. CẤU HÌNH TỔ CHỨC & SYSTEM SETTINGS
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
    SELECT "MaDanhMuc" INTO v_dm_khac    FROM "DanhMucSuCo" WHERE "TenDanhMuc" = 'Khác' LIMIT 1;

    -- =========================================================================
    -- 4. 3 TÒA NHÀ (A, B, C) & 4 LOẠI PHÒNG
    -- =========================================================================
    INSERT INTO "ToaNha" ("TenToaNha", "DiaChi", "TongSoTang", "MoTa", "DangHoatDong") VALUES
        ('Tòa nhà A - Co-Living SmartStay', '475A Điện Biên Phủ, P.25, Bình Thạnh, TP.HCM', 5, 'Khu căn hộ Co-Living thông minh trung tâm Bình Thạnh', TRUE),
        ('Tòa nhà B - SmartStay Residence', '475B Điện Biên Phủ, P.25, Bình Thạnh, TP.HCM', 5, 'Khu căn hộ Studio & Deluxe hiện đại có ban công rộng', TRUE),
        ('Tòa nhà C - SmartStay SkyView',   '475C Điện Biên Phủ, P.25, Bình Thạnh, TP.HCM', 5, 'Khu căn hộ Duplex & Co-Living tầm nhìn Landmark 81', TRUE)
    ON CONFLICT ("TenToaNha") DO NOTHING;

    SELECT "MaToaNha" INTO v_toa_a FROM "ToaNha" WHERE "TenToaNha" LIKE 'Tòa nhà A%' ORDER BY "MaToaNha" LIMIT 1;
    SELECT "MaToaNha" INTO v_toa_b FROM "ToaNha" WHERE "TenToaNha" LIKE 'Tòa nhà B%' ORDER BY "MaToaNha" LIMIT 1;
    SELECT "MaToaNha" INTO v_toa_c FROM "ToaNha" WHERE "TenToaNha" LIKE 'Tòa nhà C%' ORDER BY "MaToaNha" LIMIT 1;

    INSERT INTO "LoaiPhong" ("TenLoaiPhong", "GiaCoBan", "SucChua", "MoTa") VALUES
        ('Studio Co-Living 1 Giường', 3600000.00, 1, 'Phòng Studio full nội thất, khóa vân tay IoT, cửa sổ thoáng'),
        ('Deluxe Ban Công Rộng',      5200000.00, 2, 'Phòng rộng 30–35m² có ban công riêng, bếp từ và tủ lạnh lớn'),
        ('Co-Living Ở Ghép 3 Giường', 3800000.00, 3, 'Mô hình ở ghép 3 giường riêng tư, có rèm & tủ khóa từng người'),
        ('Duplex Thông Tầng Cao Cấp', 6800000.00, 2, 'Căn hộ gác lửng 40–48m² thiết kế tối giản phong cách Nhật')
    ON CONFLICT ("TenLoaiPhong") DO NOTHING;

    SELECT "MaLoaiPhong" INTO v_lp_studio   FROM "LoaiPhong" WHERE "TenLoaiPhong" LIKE 'Studio%'   ORDER BY "MaLoaiPhong" LIMIT 1;
    SELECT "MaLoaiPhong" INTO v_lp_deluxe   FROM "LoaiPhong" WHERE "TenLoaiPhong" LIKE 'Deluxe%'   ORDER BY "MaLoaiPhong" LIMIT 1;
    SELECT "MaLoaiPhong" INTO v_lp_coliving FROM "LoaiPhong" WHERE "TenLoaiPhong" LIKE 'Co-Living%' ORDER BY "MaLoaiPhong" LIMIT 1;
    SELECT "MaLoaiPhong" INTO v_lp_duplex   FROM "LoaiPhong" WHERE "TenLoaiPhong" LIKE 'Duplex%'   ORDER BY "MaLoaiPhong" LIMIT 1;

    -- =========================================================================
    -- 5. 36 PHÒNG TRÊN 3 TÒA A, B, C (MỖI TÒA 12 PHÒNG)
    --    24 Đang ở nguyên căn | 4 Ở ghép còn chỗ (P.305, B.202, C.202, C.305)
    --    6 Trống nổi bật (P.102, P.302, B.302, B.501, C.102, C.402) | 2 Bảo trì (P.306, C.306)
    -- =========================================================================
    FOR r_room IN
        SELECT * FROM (VALUES
            -- ===== TÒA A (12 phòng) =====
            ('P.101', v_toa_a, v_lp_studio,   1, 22.00, 1, 3600000.00, 'Đang ở',  FALSE, FALSE, 42,  'Studio P.101 • Tầng 1 tiện di chuyển', 'Khóa vân tay IoT,Máy lạnh Inverter,Wi-Fi 6,Tủ lạnh riêng'),
            ('P.102', v_toa_a, v_lp_studio,   1, 24.00, 1, 3800000.00, 'Trống',   TRUE,  TRUE,  148, 'Studio P.102 • Full nội thất mới 100%', 'Khóa vân tay IoT,Máy lạnh Inverter,Ban công đón nắng,Wi-Fi 6,Kệ bếp riêng'),
            ('P.201', v_toa_a, v_lp_studio,   2, 23.00, 1, 3700000.00, 'Đang ở',  FALSE, FALSE, 55,  'Studio P.201 • Cửa sổ thoáng mát', 'Khóa vân tay IoT,Máy lạnh Inverter,Wi-Fi 6,Bàn học rộng'),
            ('P.202', v_toa_a, v_lp_deluxe,   2, 30.00, 2, 4900000.00, 'Đang ở',  FALSE, FALSE, 64,  'Deluxe P.202 • Ban công hướng công viên', 'Khóa vân tay IoT,Ban công lớn,Bếp từ đôi,Máy giặt riêng,Wi-Fi 6'),
            ('P.301', v_toa_a, v_lp_studio,   3, 22.50, 1, 3500000.00, 'Đang ở',  FALSE, FALSE, 71,  'Studio P.301 • View yên tĩnh tầng 3', 'Khóa vân tay IoT,Máy lạnh Inverter,Wi-Fi 6,Tủ lạnh riêng'),
            ('P.302', v_toa_a, v_lp_studio,   3, 25.00, 1, 3900000.00, 'Trống',   TRUE,  TRUE,  186, 'Studio P.302 • Căn góc 2 mặt thoáng (Hot)', 'Khóa vân tay IoT,Ban công 2 mặt,Máy lạnh Inverter,Smart TV 43",Wi-Fi 6'),
            ('P.305', v_toa_a, v_lp_coliving, 3, 28.00, 3, 3500000.00, 'Đang ở',  TRUE,  TRUE,  165, 'Co-Living P.305 • Ở ghép 2/3 giường (Còn 1 chỗ)', '3 Giường riêng có rèm,Khóa vân tay IoT,Máy lạnh Inverter,Bàn học riêng,Wi-Fi 6'),
            ('P.306', v_toa_a, v_lp_studio,   3, 22.50, 1, 3500000.00, 'Bảo trì', FALSE, FALSE, 29,  'Studio P.306 • Đang bảo trì hệ thống điện', 'Khóa vân tay IoT,Máy lạnh Inverter,Wi-Fi 6'),
            ('P.401', v_toa_a, v_lp_deluxe,   4, 31.00, 2, 5100000.00, 'Đang ở',  FALSE, FALSE, 82,  'Deluxe P.401 • Không gian làm việc rộng rãi', 'Khóa vân tay IoT,Ban công thoáng,Bếp từ,Tủ lạnh 200L,Wi-Fi 6'),
            ('P.402', v_toa_a, v_lp_deluxe,   4, 32.00, 2, 5300000.00, 'Đang ở',  FALSE, FALSE, 74,  'Deluxe P.402 • Nội thất gỗ sồi tối giản', 'Khóa vân tay IoT,Ban công riêng,Máy giặt riêng,Smart TV,Wi-Fi 6'),
            ('P.501', v_toa_a, v_lp_duplex,   5, 42.00, 2, 6600000.00, 'Đang ở',  FALSE, FALSE, 112, 'Duplex P.501 • Gác lửng trần cao view đẹp', 'Khóa vân tay IoT,Gác lửng gỗ,Bếp đảo,Máy giặt sấy,Wi-Fi 6'),
            ('P.502', v_toa_a, v_lp_duplex,   5, 44.00, 2, 6900000.00, 'Đang ở',  FALSE, FALSE, 124, 'Duplex P.502 • Penthouse mini tầng thượng', 'Khóa vân tay IoT,Sân vườn nhỏ,Bếp từ đôi,Smart TV 50",Wi-Fi 6'),

            -- ===== TÒA B (12 phòng) =====
            ('B.101', v_toa_b, v_lp_studio,   1, 24.00, 1, 3800000.00, 'Đang ở',  FALSE, FALSE, 49,  'Studio B.101 • Tòa B hiện đại', 'Khóa vân tay IoT,Máy lạnh Inverter,Kệ bếp từ,Wi-Fi 6'),
            ('B.102', v_toa_b, v_lp_deluxe,   1, 32.00, 2, 5200000.00, 'Đang ở',  FALSE, FALSE, 77,  'Deluxe B.102 • Không gian rộng cho 2 người', 'Khóa vân tay IoT,Ban công riêng,Tủ lạnh 200L,Máy nước nóng,Wi-Fi 6'),
            ('B.201', v_toa_b, v_lp_studio,   2, 25.00, 1, 4000000.00, 'Đang ở',  FALSE, FALSE, 61,  'Studio B.201 • Ánh sáng tự nhiên', 'Khóa vân tay IoT,Máy lạnh Inverter,Cửa sổ lớn,Wi-Fi 6'),
            ('B.202', v_toa_b, v_lp_coliving, 2, 30.00, 3, 4500000.00, 'Đang ở',  TRUE,  TRUE,  138, 'Co-Living B.202 • Ở ghép 2/3 giường (Còn 1 chỗ)', '3 Giường riêng tư,Khóa vân tay IoT,Ban công thoáng,Máy lạnh Inverter,Wi-Fi 6'),
            ('B.301', v_toa_b, v_lp_deluxe,   3, 34.00, 2, 5500000.00, 'Đang ở',  FALSE, FALSE, 83,  'Deluxe B.301 • View Landmark 81 cực đẹp', 'Khóa vân tay IoT,Ban công view đẹp,Bếp từ,Máy giặt riêng,Wi-Fi 6'),
            ('B.302', v_toa_b, v_lp_deluxe,   3, 32.00, 2, 5200000.00, 'Trống',   TRUE,  TRUE,  174, 'Deluxe B.302 • Ban công rộng sẵn sàng vào ở', 'Khóa vân tay IoT,Ban công đón nắng,Bếp từ,Tủ lạnh Inverter,Wi-Fi 6'),
            ('B.401', v_toa_b, v_lp_studio,   4, 26.00, 1, 4200000.00, 'Đang ở',  FALSE, FALSE, 58,  'Studio B.401 • Tầng cao yên tĩnh', 'Khóa vân tay IoT,Máy lạnh Inverter,Smart TV,Wi-Fi 6'),
            ('B.402', v_toa_b, v_lp_duplex,   4, 40.00, 2, 6200000.00, 'Đang ở',  FALSE, FALSE, 95,  'Duplex B.402 • Gác lửng thông tầng cao cấp', 'Khóa vân tay IoT,Gác lửng gỗ,Bếp đảo,Máy giặt sấy,Wi-Fi 6'),
            ('B.405', v_toa_b, v_lp_studio,   4, 23.50, 1, 3900000.00, 'Đang ở',  FALSE, FALSE, 66,  'Studio B.405 • Thiết kế tối giản chuẩn Nhật', 'Khóa vân tay IoT,Máy lạnh Inverter,Bàn làm việc,Wi-Fi 6'),
            ('B.501', v_toa_b, v_lp_duplex,   5, 45.00, 2, 7200000.00, 'Trống',   TRUE,  TRUE,  210, 'Duplex B.501 • Căn góc SkyView toàn cảnh TP', 'Khóa vân tay IoT,Gác lửng kính,Bếp đảo,Máy giặt sấy,Smart TV 55"'),
            ('B.502', v_toa_b, v_lp_deluxe,   5, 35.00, 2, 5700000.00, 'Đang ở',  FALSE, FALSE, 89,  'Deluxe B.502 • Ban công rộng hướng sông Sài Gòn', 'Khóa vân tay IoT,Ban công lớn,Bếp từ đôi,Tủ lạnh 250L,Wi-Fi 6'),
            ('B.503', v_toa_b, v_lp_studio,   5, 27.00, 1, 4400000.00, 'Đang ở',  FALSE, FALSE, 73,  'Studio B.503 • Gần khu sân thượng BBQ', 'Khóa vân tay IoT,Máy lạnh Inverter,Kệ bếp riêng,Wi-Fi 6'),

            -- ===== TÒA C (12 phòng) =====
            ('C.101', v_toa_c, v_lp_studio,   1, 21.50, 1, 3450000.00, 'Đang ở',  FALSE, FALSE, 44,  'Studio C.101 • Gần sảnh lễ tân & bãi xe', 'Khóa vân tay IoT,Máy lạnh Inverter,Wi-Fi 6'),
            ('C.102', v_toa_c, v_lp_studio,   1, 24.50, 1, 3850000.00, 'Trống',   TRUE,  TRUE,  152, 'Studio C.102 • Mới bàn giao nội thất 2026', 'Khóa vân tay IoT,Máy lạnh Inverter,Bếp từ,Tủ lạnh riêng,Wi-Fi 6'),
            ('C.201', v_toa_c, v_lp_deluxe,   2, 31.50, 2, 5150000.00, 'Đang ở',  FALSE, FALSE, 68,  'Deluxe C.201 • Phù hợp gia đình trẻ / 2 bạn', 'Khóa vân tay IoT,Ban công riêng,Bếp từ,Máy giặt,Wi-Fi 6'),
            ('C.202', v_toa_c, v_lp_coliving, 2, 30.00, 3, 4200000.00, 'Đang ở',  TRUE,  FALSE, 129, 'Co-Living C.202 • Ở ghép 2/3 giường (Còn 1 chỗ)', '3 Giường riêng tư,Khóa vân tay IoT,Tủ đồ cá nhân,Máy lạnh Inverter,Wi-Fi 6'),
            ('C.301', v_toa_c, v_lp_studio,   3, 25.50, 1, 4100000.00, 'Đang ở',  FALSE, FALSE, 57,  'Studio C.301 • Cửa sổ kịch trần nhiều nắng', 'Khóa vân tay IoT,Máy lạnh Inverter,Rèm 2 lớp,Wi-Fi 6'),
            ('C.305', v_toa_c, v_lp_coliving, 3, 29.00, 3, 4100000.00, 'Đang ở',  TRUE,  FALSE, 119, 'Co-Living C.305 • Ở ghép 2/3 giường (Còn 1 chỗ)', '3 Giường riêng có rèm,Khóa vân tay IoT,Bàn học riêng,Wi-Fi 6'),
            ('C.306', v_toa_c, v_lp_studio,   3, 23.00, 1, 3600000.00, 'Bảo trì', FALSE, FALSE, 21,  'Studio C.306 • Đang sơn mới & nâng cấp máy lạnh', 'Khóa vân tay IoT,Máy lạnh Inverter,Wi-Fi 6'),
            ('C.401', v_toa_c, v_lp_deluxe,   4, 34.50, 2, 5600000.00, 'Đang ở',  FALSE, FALSE, 91,  'Deluxe C.401 • View thoáng không bị chắn', 'Khóa vân tay IoT,Ban công rộng,Bếp từ đôi,Máy giặt riêng,Wi-Fi 6'),
            ('C.402', v_toa_c, v_lp_deluxe,   4, 33.00, 2, 5400000.00, 'Trống',   TRUE,  TRUE,  168, 'Deluxe C.402 • Ban công rộng & Full nội thất', 'Khóa vân tay IoT,Ban công lớn,Bếp từ,Tủ lạnh 220L,Smart TV,Wi-Fi 6'),
            ('C.405', v_toa_c, v_lp_studio,   4, 26.50, 1, 4300000.00, 'Đang ở',  FALSE, FALSE, 63,  'Studio C.405 • Không gian làm việc Work-from-Home', 'Khóa vân tay IoT,Bàn làm việc 1m6,Máy lạnh Inverter,Wi-Fi 6'),
            ('C.501', v_toa_c, v_lp_duplex,   5, 46.00, 2, 7400000.00, 'Đang ở',  FALSE, FALSE, 134, 'Duplex C.501 • Căn hộ thông tầng cao cấp nhất', 'Khóa vân tay IoT,Gác lửng gỗ,Bếp đảo,Máy giặt sấy,Smart TV 55"'),
            ('C.502', v_toa_c, v_lp_duplex,   5, 48.00, 2, 7500000.00, 'Đang ở',  FALSE, FALSE, 141, 'Duplex C.502 • SkyView Landmark 81 toàn cảnh', 'Khóa vân tay IoT,Ban công Panorama,Bếp đảo,Máy giặt sấy,Wi-Fi 6')
        ) AS t(code, toa_id, lp_id, tang, dt, sc, gia, st, mo_thue, noi_bat, views, tieu_de, tien_ich)
    LOOP
        SELECT "MaPhong" INTO v_phong_id FROM "Phong" WHERE UPPER("KyHieuPhong") = UPPER(r_room.code) LIMIT 1;
        IF v_phong_id IS NULL THEN
            INSERT INTO "Phong" (
                "MaToaNha", "MaLoaiPhong", "KyHieuPhong", "SoTang", "DienTich", "SucChua", "GiaThue",
                "TrangThai", "MoTa", "TieuDeChoThue", "TienIchNoiBat", "DangMoChoThue", "LaPhongNoiBat", "LuotXem", "DiemDanhGia"
            ) VALUES (
                r_room.toa_id, r_room.lp_id, r_room.code, r_room.tang, r_room.dt, r_room.sc, r_room.gia,
                r_room.st, 'Căn hộ thông minh chuẩn SmartStay, an ninh 3 lớp 24/7, ánh sáng tự nhiên tràn ngập, vận hành số hóa 100%.',
                r_room.tieu_de, r_room.tien_ich, r_room.mo_thue, r_room.noi_bat, r_room.views, 4.9
            ) RETURNING "MaPhong" INTO v_phong_id;
        ELSE
            UPDATE "Phong"
            SET "SucChua" = CASE WHEN UPPER("KyHieuPhong") IN ('P.305', 'B.202', 'C.202', 'C.305') THEN 3 ELSE "SucChua" END,
                "TrangThai" = CASE WHEN UPPER("KyHieuPhong") IN ('P.401', 'P.402') THEN 'Đang ở' ELSE "TrangThai" END,
                "TieuDeChoThue" = COALESCE(NULLIF("TieuDeChoThue", ''), r_room.tieu_de),
                "TienIchNoiBat" = COALESCE(NULLIF("TienIchNoiBat", ''), r_room.tien_ich),
                "LaPhongNoiBat" = CASE WHEN UPPER("KyHieuPhong") IN ('P.102', 'P.302', 'B.302', 'B.501', 'C.102', 'C.402') THEN TRUE ELSE "LaPhongNoiBat" END
            WHERE "MaPhong" = v_phong_id;
        END IF;
    END LOOP;

    -- Giường cho 4 phòng Ở ghép còn chỗ (P.305, B.202, C.202, C.305: mỗi phòng 2 Đang ở + 1 Trống)
    FOR r_room IN
        SELECT p."MaPhong", p."KyHieuPhong", p."GiaThue"
        FROM "Phong" p
        WHERE UPPER(p."KyHieuPhong") IN ('P.305', 'B.202', 'C.202', 'C.305')
          AND NOT EXISTS (SELECT 1 FROM "Giuong" g WHERE g."MaPhong" = p."MaPhong")
    LOOP
        INSERT INTO "Giuong" ("MaPhong", "KyHieuGiuong", "GiaThueThang", "TrangThai", "GhiChu") VALUES
            (r_room."MaPhong", 'Giường A (Trưởng phòng)', ROUND(r_room."GiaThue" / 3.0, -4), 'Đang ở', 'Đã có cư dân'),
            (r_room."MaPhong", 'Giường B',                ROUND(r_room."GiaThue" / 3.0, -4), 'Đang ở', 'Đã có cư dân'),
            (r_room."MaPhong", 'Giường C',                ROUND(r_room."GiaThue" / 3.0, -4), 'Trống',  'Sẵn sàng ghép phòng');
    END LOOP;

    -- Ảnh thực tế sắc nét & Video Tour HD cho toàn bộ phòng chưa có media
    INSERT INTO "PhongMedia" ("MaPhong", "KyHieuPhong", "LoaiMedia", "Url", "MoTa", "ThuTu")
    SELECT p."MaPhong", p."KyHieuPhong", 'Image',
        CASE (p."MaPhong" % 6)
            WHEN 0 THEN 'https://images.unsplash.com/photo-1522708323590-d24dbb6b0267?auto=format&fit=crop&w=1080&q=80'
            WHEN 1 THEN 'https://images.unsplash.com/photo-1502672260266-1c1ef2d93688?auto=format&fit=crop&w=1080&q=80'
            WHEN 2 THEN 'https://images.unsplash.com/photo-1560448204-e02f11c3d0e2?auto=format&fit=crop&w=1080&q=80'
            WHEN 3 THEN 'https://images.unsplash.com/photo-1505693416388-ac5ce068fe85?auto=format&fit=crop&w=1080&q=80'
            WHEN 4 THEN 'https://images.unsplash.com/photo-1554995207-c18c203602cb?auto=format&fit=crop&w=1080&q=80'
            ELSE        'https://images.unsplash.com/photo-1616486338812-3dadae4b4ace?auto=format&fit=crop&w=1080&q=80'
        END,
        'Không gian chính phòng ' || p."KyHieuPhong", 0
    FROM "Phong" p
    WHERE NOT EXISTS (SELECT 1 FROM "PhongMedia" m WHERE m."MaPhong" = p."MaPhong" AND m."LoaiMedia" = 'Image');

    INSERT INTO "PhongMedia" ("MaPhong", "KyHieuPhong", "LoaiMedia", "Url", "MoTa", "ThuTu")
    SELECT p."MaPhong", p."KyHieuPhong", 'Image',
        'https://images.unsplash.com/photo-1586023492125-27b2c045efd7?auto=format&fit=crop&w=1080&q=80',
        'Khu vực học tập & làm việc phòng ' || p."KyHieuPhong", 1
    FROM "Phong" p
    WHERE (SELECT COUNT(*) FROM "PhongMedia" m WHERE m."MaPhong" = p."MaPhong" AND m."LoaiMedia" = 'Image') < 2;

    INSERT INTO "PhongMedia" ("MaPhong", "KyHieuPhong", "LoaiMedia", "Url", "MoTa", "ThuTu")
    SELECT p."MaPhong", p."KyHieuPhong", 'Video',
        'https://www.w3schools.com/html/mov_bbb.mp4',
        'Video Tour HD thực tế phòng ' || p."KyHieuPhong", 10
    FROM "Phong" p
    WHERE (p."TrangThai" = 'Trống' OR UPPER(p."KyHieuPhong") IN ('P.305', 'B.202', 'C.202', 'C.305'))
      AND NOT EXISTS (SELECT 1 FROM "PhongMedia" m WHERE m."MaPhong" = p."MaPhong" AND m."LoaiMedia" = 'Video');

    -- =========================================================================
    -- 6. 32 CƯ DÂN VIỆT NAM & 28 HỢP ĐỒNG HIỆU LỰC ĐẾN 2027
    -- =========================================================================
    FOR r_room IN
        SELECT * FROM (VALUES
            -- Tòa A (10 cư dân cho 9 phòng đang ở; P.305 có 2 bạn ở ghép)
            ('2380600133',     'hongocbao@smartstay.vn',    '0901234567', 'Hồ Ngọc Bảo',       '2003-05-15', 'Nam', '079203001234', '475A Điện Biên Phủ, Bình Thạnh, TP.HCM', 'Hồ Văn Minh (Phụ huynh)', '0988776655', 'P.305', TRUE),
            ('nguyenduongbao', 'duongbao@smartstay.vn',     '0902345678', 'Nguyễn Dương Bảo',  '2003-08-21', 'Nam', '079203002345', '128 Xô Viết Nghệ Tĩnh, Bình Thạnh',      'Nguyễn Văn Hùng',         '0912334455', 'P.305', FALSE),
            ('tranminhkhoi',   'minhkhoi@smartstay.vn',     '0903112233', 'Trần Minh Khôi',    '2001-03-12', 'Nam', '079201003456', '24 Võ Văn Ngân, TP. Thủ Đức, TP.HCM',    'Trần Văn Dũng',           '0913223344', 'P.101', TRUE),
            ('lethaovy',       'thaovy@smartstay.vn',       '0904223344', 'Lê Thảo Vy',        '2002-11-04', 'Nữ',  '079302004567', '85 Nguyễn Thị Minh Khai, Quận 1',        'Lê Thị Hạnh',             '0914334455', 'P.201', TRUE),
            ('phamquocanh',    'quocanh@smartstay.vn',      '0905334455', 'Phạm Quốc Anh',     '2000-07-19', 'Nam', '079200005678', '19 Phan Đăng Lưu, Phú Nhuận, TP.HCM',    'Phạm Văn Sơn',            '0915445566', 'P.202', TRUE),
            ('danggiahuy',     'giahuy@smartstay.vn',       '0906445566', 'Đặng Gia Huy',      '2002-02-28', 'Nam', '079202006789', '62 Bạch Đằng, Bình Thạnh, TP.HCM',       'Đặng Thị Mai',            '0916556677', 'P.301', TRUE),
            ('vuducthinh',     'ducthinh@smartstay.vn',     '0906114422', 'Vũ Đức Thịnh',      '1999-09-18', 'Nam', '079199015678', '112 Điện Biên Phủ, Quận 3, TP.HCM',      'Vũ Văn Hải',              '0916112233', 'P.401', TRUE),
            ('maithanhhuong',  'thanhhuong@smartstay.vn',   '0906225533', 'Mai Thanh Hương',   '2000-12-03', 'Nữ',  '079300016789', '77 Nguyễn Văn Đậu, Bình Thạnh',          'Mai Văn Trung',           '0916223344', 'P.402', TRUE),
            ('trinhquangvinh', 'quangvinh@smartstay.vn',    '0906336644', 'Trịnh Quang Vinh',  '1996-04-09', 'Nam', '079196017890', '205 Thảo Điền, TP. Thủ Đức',             'Trịnh Thị Nga',           '0916334455', 'P.501', TRUE),
            ('caongocdiep',    'ngocdiep@smartstay.vn',     '0906447755', 'Cao Ngọc Diệp',     '1998-07-26', 'Nữ',  '079398018901', '14 Võ Thị Sáu, Quận 1, TP.HCM',          'Cao Văn Phước',           '0916445566', 'P.502', TRUE),

            -- Tòa B (11 cư dân cho 10 phòng đang ở; B.202 có 2 bạn ở ghép)
            ('buikhanhlinh',   'khanhlinh@smartstay.vn',    '0907556677', 'Bùi Khánh Linh',    '2001-09-10', 'Nữ',  '079301007890', '140 Lê Văn Sỹ, Quận 3, TP.HCM',          'Bùi Quốc Tuấn',           '0917667788', 'B.101', TRUE),
            ('huynhtanphat',   'tanphat@smartstay.vn',      '0908667788', 'Huỳnh Tấn Phát',    '1999-12-05', 'Nam', '079199008901', '33 Nguyễn Gia Trí, Bình Thạnh, TP.HCM',  'Huỳnh Văn Lợi',           '0918778899', 'B.102', TRUE),
            ('ngophuonganh',   'phuonganh@smartstay.vn',    '0909778899', 'Ngô Phương Anh',    '2003-04-22', 'Nữ',  '079303009012', '210 Hai Bà Trưng, Quận 1, TP.HCM',       'Ngô Thị Lan',             '0919889900', 'B.201', TRUE),
            ('phanmyduyen',    'myduyen@smartstay.vn',      '0911223344', 'Phan Mỹ Duyên',     '2002-06-17', 'Nữ',  '079302010123', '45 Ung Văn Khiêm, Bình Thạnh, TP.HCM',   'Phan Văn Thành',          '0921334455', 'B.202', TRUE),
            ('vongochan',      'ngochan@smartstay.vn',      '0912334466', 'Võ Ngọc Hân',       '2003-10-08', 'Nữ',  '079303011234', '78 Điện Biên Phủ, Bình Thạnh, TP.HCM',   'Võ Minh Quang',           '0922445566', 'B.202', FALSE),
            ('dohoanglong',    'hoanglong@smartstay.vn',    '0913445577', 'Đỗ Hoàng Long',     '1998-01-25', 'Nam', '079198012345', '502 Cách Mạng Tháng 8, Quận 3, TP.HCM',  'Đỗ Thị Thu',              '0923556677', 'B.301', TRUE),
            ('truongminhanh',  'minhanh@smartstay.vn',      '0914556688', 'Trương Minh Anh',   '2001-08-14', 'Nữ',  '079301013456', '99 Nguyễn Hữu Cảnh, Bình Thạnh',         'Trương Văn Hải',          '0924667788', 'B.401', TRUE),
            ('nguyenvietduc',  'vietduc@smartstay.vn',      '0915667799', 'Nguyễn Việt Đức',   '1997-05-30', 'Nam', '079197014567', '15 Thảo Điền, TP. Thủ Đức, TP.HCM',      'Nguyễn Thị Hương',        '0925778899', 'B.402', TRUE),
            ('lythuytrang',    'thuytrang@smartstay.vn',    '0916778800', 'Lý Thùy Trang',     '2002-03-27', 'Nữ',  '079302019012', '88 Phan Xích Long, Phú Nhuận',           'Lý Văn Khải',             '0926889900', 'B.405', TRUE),
            ('hoangbaonam',    'baonam@smartstay.vn',       '0917889911', 'Hoàng Bảo Nam',     '1998-11-11', 'Nam', '079198020123', '312 Nơ Trang Long, Bình Thạnh',          'Hoàng Thị Kim',           '0927990011', 'B.502', TRUE),
            ('dinhphuonglinh', 'phuonglinh@smartstay.vn',   '0918990022', 'Đinh Phương Linh',  '2001-06-06', 'Nữ',  '079301021234', '54 Trần Quang Khải, Quận 1',             'Đinh Văn Tùng',           '0928001122', 'B.503', TRUE),

            -- Tòa C (11 cư dân cho 9 phòng đang ở; C.202 và C.305 mỗi phòng 2 bạn ở ghép)
            ('luongminhtri',   'minhtri@smartstay.vn',      '0931112233', 'Lương Minh Trí',    '2002-01-19', 'Nam', '079202022345', '18 Nguyễn Công Trứ, Bình Thạnh',         'Lương Văn Phát',          '0941112233', 'C.101', TRUE),
            ('taquynhan',      'quynhan@smartstay.vn',      '0932223344', 'Tạ Quỳnh An',       '2000-08-29', 'Nữ',  '079300023456', '67 Hoàng Diệu 2, TP. Thủ Đức',           'Tạ Văn Sơn',              '0942223344', 'C.201', TRUE),
            ('nguyenhoangphuc','hoangphuc@smartstay.vn',    '0933334455', 'Nguyễn Hoàng Phúc', '2003-07-02', 'Nam', '079203024567', '215 Kha Vạn Cân, TP. Thủ Đức',           'Nguyễn Văn Toàn',         '0943334455', 'C.202', TRUE),
            ('phamgiabao',     'giabao@smartstay.vn',       '0934445566', 'Phạm Gia Bảo',      '2003-09-14', 'Nam', '079203025678', '90 Lê Quang Định, Bình Thạnh',           'Phạm Thị Hoa',            '0944445566', 'C.202', FALSE),
            ('tranngocnhi',    'ngocnhi@smartstay.vn',      '0935556677', 'Trần Ngọc Nhi',     '2001-12-20', 'Nữ',  '079301026789', '142 Đinh Tiên Hoàng, Bình Thạnh',        'Trần Văn Cường',          '0945556677', 'C.301', TRUE),
            ('lekhanhvy',      'khanhvy@smartstay.vn',      '0936667788', 'Lê Khánh Vy',       '2004-02-11', 'Nữ',  '079304027890', '39 Chu Văn An, Bình Thạnh',              'Lê Minh Tiến',            '0946667788', 'C.305', TRUE),
            ('dominhchau',     'minhchau@smartstay.vn',     '0937778899', 'Đỗ Minh Châu',      '2004-05-03', 'Nữ',  '079304028901', '104 Phạm Văn Đồng, Gò Vấp',              'Đỗ Văn Hậu',              '0947778899', 'C.305', FALSE),
            ('vuanhkiet',      'anhkiet@smartstay.vn',      '0938889900', 'Vũ Anh Kiệt',       '1997-10-16', 'Nam', '079197029012', '280 Điện Biên Phủ, Quận 10',             'Vũ Thị Thanh',            '0948889900', 'C.401', TRUE),
            ('nguyenthaomy',   'thaomy@smartstay.vn',       '0939990011', 'Nguyễn Thảo My',    '2000-04-25', 'Nữ',  '079300030123', '51 Nguyễn Đình Chiểu, Quận 3',           'Nguyễn Văn Định',         '0949990011', 'C.405', TRUE),
            ('trandangkhoa',   'dangkhoa@smartstay.vn',     '0961112244', 'Trần Đăng Khoa',    '1995-08-08', 'Nam', '079195031234', '188 Nguyễn Hữu Cảnh, Bình Thạnh',        'Trần Thị Bích',           '0971112244', 'C.501', TRUE),
            ('phamminhthu',    'minhthu@smartstay.vn',      '0962223355', 'Phạm Minh Thư',     '1996-11-28', 'Nữ',  '079396032345', '72 Trần Não, TP. Thủ Đức',               'Phạm Quốc Bảo',           '0972223355', 'C.502', TRUE)
        ) AS t(uname, email, phone, hoten, dob, gender, cccd, addr, emg_name, emg_phone, room_code, is_rep)
    LOOP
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
                UPDATE "HopDong"
                SET "NgayKetThuc" = GREATEST("NgayKetThuc", DATE '2027-06-30')
                WHERE "MaHopDong" = v_hd_id;
            END IF;

            INSERT INTO "CuDanHopDong" ("MaHopDong", "MaCuDan", "LaDaiDien", "NgayChuyenVao", "NgayChuyenRa")
            VALUES (v_hd_id, v_cudan_id, r_room.is_rep, DATE '2026-06-01', NULL)
            ON CONFLICT ("MaHopDong", "MaCuDan") DO NOTHING;
        END IF;
    END LOOP;

    SELECT c."MaCuDan" INTO v_cd_bao FROM "CuDan" c JOIN "NguoiDung" u ON u."MaNguoiDung" = c."MaNguoiDung" WHERE u."TenDangNhap" = '2380600133' LIMIT 1;

    -- =========================================================================
    -- 7. CHỈ SỐ ĐIỆN NƯỚC & 168 HÓA ĐƠN (28 PHÒNG x 6 THÁNG 07/2026 -> 12/2026)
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
        ORDER BY p."MaPhong"
    LOOP
        v_elec_prev  := 1050 + (r_room."MaPhong" * 37);
        v_water_prev := 35   + (r_room."MaPhong" * 3);

        FOR v_month_idx IN 0..5 LOOP
            v_ky      := (DATE '2026-07-01' + (v_month_idx || ' month')::INTERVAL)::DATE;
            v_ky_code := TO_CHAR(v_ky, 'YYYYMM');
            v_so_hd   := 'HD-' || v_ky_code || '-' || REPLACE(UPPER(r_room."KyHieuPhong"), '.', '');

            -- Tiêu thụ tự nhiên tăng nhẹ dần cuối năm để đường xu hướng u098 & trục u387 đẹp
            v_elec_used  := 85 + ((r_room."MaPhong" * 19 + v_month_idx * 14) % 135) + (v_month_idx * 6);
            v_water_used := 5  + ((r_room."MaPhong" * 4  + v_month_idx * 2)  % 11);
            v_elec_curr  := v_elec_prev  + v_elec_used;
            v_water_curr := v_water_prev + v_water_used;

            SELECT "MaChiSo" INTO v_cs_dien_id
            FROM "ChiSoSuDung"
            WHERE "MaPhong" = r_room."MaPhong" AND "MaDichVu" = v_dv_dien AND "KyTinhTien" = v_ky AND "LoaiGhiChiSo" = 'Monthly'
            LIMIT 1;

            IF v_cs_dien_id IS NULL THEN
                INSERT INTO "ChiSoSuDung" ("MaPhong", "MaDichVu", "KyTinhTien", "LoaiGhiChiSo", "ChiSoTruoc", "ChiSoHienTai", "NgayGhiChiSo", "BatThuong", "GhiChu", "NguoiGhiNhan")
                VALUES (r_room."MaPhong", v_dv_dien, v_ky, 'Monthly', v_elec_prev, v_elec_curr, (v_ky + INTERVAL '27 day')::DATE, FALSE, 'Chốt chỉ số điện ' || TO_CHAR(v_ky, 'MM/YYYY'), v_admin_id)
                RETURNING "MaChiSo" INTO v_cs_dien_id;
            END IF;

            SELECT "MaChiSo" INTO v_cs_nuoc_id
            FROM "ChiSoSuDung"
            WHERE "MaPhong" = r_room."MaPhong" AND "MaDichVu" = v_dv_nuoc AND "KyTinhTien" = v_ky AND "LoaiGhiChiSo" = 'Monthly'
            LIMIT 1;

            IF v_cs_nuoc_id IS NULL THEN
                INSERT INTO "ChiSoSuDung" ("MaPhong", "MaDichVu", "KyTinhTien", "LoaiGhiChiSo", "ChiSoTruoc", "ChiSoHienTai", "NgayGhiChiSo", "BatThuong", "GhiChu", "NguoiGhiNhan")
                VALUES (r_room."MaPhong", v_dv_nuoc, v_ky, 'Monthly', v_water_prev, v_water_curr, (v_ky + INTERVAL '27 day')::DATE, FALSE, 'Chốt chỉ số nước ' || TO_CHAR(v_ky, 'MM/YYYY'), v_admin_id)
                RETURNING "MaChiSo" INTO v_cs_nuoc_id;
            END IF;

            v_elec_cost :=
                LEAST(v_elec_used, 50) * 1800
                + GREATEST(0, LEAST(v_elec_used - 50, 50)) * 2200
                + GREATEST(0, LEAST(v_elec_used - 100, 100)) * 2700
                + GREATEST(0, v_elec_used - 200) * 3200;

            v_water_cost :=
                LEAST(v_water_used, 5) * 12000
                + GREATEST(0, LEAST(v_water_used - 5, 5)) * 15000
                + GREATEST(0, v_water_used - 10) * 18000;

            v_total := r_room."TienThueHangThang" + v_elec_cost + v_water_cost + v_svc_cost;

            -- Tháng 07..11/2026: Đã thanh toán toàn bộ -> biểu đồ doanh thu 6 tháng lên đều ~135-150tr/tháng
            -- Tháng 12/2026: 21 Đã thanh toán, 5 Chờ thanh toán (có P.305 VietQR), 2 Quá hạn (B.301, C.401)
            IF v_month_idx < 5 THEN
                v_inv_status := 'Đã thanh toán';
                v_due_date   := (v_ky + INTERVAL '9 day')::DATE;
            ELSE
                IF UPPER(r_room."KyHieuPhong") IN ('P.305', 'P.202', 'B.202', 'B.401', 'C.202') THEN
                    v_inv_status := 'Chưa thanh toán';
                    v_due_date   := DATE '2026-12-15';
                ELSIF UPPER(r_room."KyHieuPhong") IN ('B.301', 'C.401') THEN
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

            SELECT "MaHoaDon" INTO v_hoadon_id FROM "HoaDon" WHERE "SoHoaDon" = v_so_hd LIMIT 1;
            IF v_hoadon_id IS NULL THEN
                INSERT INTO "HoaDon" (
                    "SoHoaDon", "MaHopDong", "KyTinhTien", "NgayPhatHanh", "NgayDenHan",
                    "TongTien", "TrangThai", "NoiDungQR", "DuongDanQR", "NguoiTao", "ThoiDiemCongBo"
                ) VALUES (
                    v_so_hd, r_room."MaHopDong", v_ky, v_ky, v_due_date,
                    v_total, v_inv_status, v_qr_content, v_qr_url, v_admin_id, v_ky::TIMESTAMP
                ) RETURNING "MaHoaDon" INTO v_hoadon_id;

                INSERT INTO "ChiTietHoaDon" ("MaHoaDon", "LoaiKhoanThu", "MoTa", "MaDichVu", "MaChiSo", "SoLuong", "DonGia") VALUES
                    (v_hoadon_id, 'TienPhong', 'Tiền thuê phòng ' || r_room."KyHieuPhong" || ' kỳ ' || TO_CHAR(v_ky, 'MM/YYYY'), NULL, NULL, 1, r_room."TienThueHangThang"),
                    (v_hoadon_id, 'Dien',      'Tiền điện sinh hoạt (' || v_elec_used::INT || ' kWh)',  v_dv_dien, v_cs_dien_id, v_elec_used,  ROUND(v_elec_cost / NULLIF(v_elec_used, 0), 2)),
                    (v_hoadon_id, 'Nuoc',      'Tiền nước sinh hoạt (' || v_water_used::INT || ' m³)', v_dv_nuoc, v_cs_nuoc_id, v_water_used, ROUND(v_water_cost / NULLIF(v_water_used, 0), 2)),
                    (v_hoadon_id, 'DichVu',    'Phí dịch vụ cố định (Wifi 6, Rác, Quản lý)',           v_dv_ql,   NULL,         1,            v_svc_cost);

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

            v_elec_prev  := v_elec_curr;
            v_water_prev := v_water_curr;
        END LOOP;
    END LOOP;

    -- =========================================================================
    -- 8. 14 PHIẾU SỰ CỐ KANBAN (4 CHỜ XỬ LÝ | 4 ĐANG XỬ LÝ | 3 CHỜ NGHIỆM THU | 3 HOÀN THÀNH)
    -- =========================================================================
    FOR r_room IN
        SELECT * FROM (VALUES
            -- Chờ xử lý (4 phiếu)
            ('SC-202612-01', 'P.201', v_dm_nuoc,    'Rò rỉ ống cấp nước dưới bồn rửa phòng P.201',         'Nước rỉ liên tục dưới chậu rửa mặt, cần khóa van và thay dây cấp nước gấp.', 'Khẩn cấp',   'Chờ xử lý',      NULL,         TIMESTAMP '2026-12-11 12:00:00', TIMESTAMP '2026-12-11 08:30:00', 0,      NULL, NULL, NULL),
            ('SC-202612-02', 'B.101', v_dm_dien,    'Đèn hành lang trước cửa phòng B.101 bị nhấp nháy',    'Bóng LED cảm biến hành lang nhấp nháy nhẹ buổi tối, nhờ thay bóng mới.',     'Thấp',       'Chờ xử lý',      NULL,         TIMESTAMP '2026-12-14 17:00:00', TIMESTAMP '2026-12-10 19:20:00', 0,      NULL, NULL, NULL),
            ('SC-202612-07', 'C.401', v_dm_dien,    'Mất điện cục bộ ổ cắm khu bếp phòng C.401',           'CB nhánh bếp bị nhảy không gạt lên lại được, cần kỹ thuật kiểm tra gấp.',   'Khẩn cấp',   'Chờ xử lý',      NULL,         TIMESTAMP '2026-12-11 13:00:00', TIMESTAMP '2026-12-11 09:10:00', 0,      NULL, NULL, NULL),
            ('SC-202612-08', 'B.402', v_dm_maylanh, 'Máy lạnh gác lửng B.402 chảy nước xuống sàn gỗ',      'Dàn lạnh nhỏ giọt khi chạy chế độ Cool 22°C, cần thông ống thoát nước.',    'Cao',        'Chờ xử lý',      NULL,         TIMESTAMP '2026-12-11 18:00:00', TIMESTAMP '2026-12-11 07:50:00', 0,      NULL, NULL, NULL),

            -- Đang xử lý (4 phiếu)
            ('SC-202612-03', 'P.306', v_dm_dien,    'Kiểm tra & thay CB chống giật phòng P.306 (Bảo trì)', 'CB tổng nhảy khi bật bếp từ công suất cao, đang thay aptomat RCBO 32A.',     'Khẩn cấp',   'Đang xử lý',     v_kythuat_id, TIMESTAMP '2026-12-11 14:00:00', TIMESTAMP '2026-12-11 07:45:00', 320000, 'Đang kiểm tra tải đường dây bếp và thay RCBO 32A.', NULL, NULL),
            ('SC-202612-04', 'P.305', v_dm_maylanh, 'Máy lạnh phòng P.305 kêu to và kém lạnh',             'Máy lạnh chạy 15 phút có tiếng rung dàn lạnh, nhiệt độ không xuống 25°C.',   'Cao',        'Đang xử lý',     v_kythuat_id, TIMESTAMP '2026-12-11 17:00:00', TIMESTAMP '2026-12-10 21:10:00', 150000, 'Đang vệ sinh lưới lọc và bơm bổ sung gas R32.', NULL, NULL),
            ('SC-202612-09', 'C.306', v_dm_noithat, 'Sơn dặm tường và nâng cấp máy lạnh phòng C.306',      'Bảo trì định kỳ trước khi mở cho thuê lại trong tuần tới.',                  'Trung bình', 'Đang xử lý',     v_kythuat_id, TIMESTAMP '2026-12-12 17:00:00', TIMESTAMP '2026-12-09 10:00:00', 480000, 'Đã hoàn thành sơn lớp 1, chuẩn bị lắp dàn lạnh mới.', NULL, NULL),
            ('SC-202612-10', 'P.501', v_dm_nuoc,    'Máy nước nóng phòng P.501 làm nóng chậm',             'Cần kiểm tra thanh đốt và cảm biến nhiệt bình nóng lạnh.',                   'Cao',        'Đang xử lý',     v_kythuat_id, TIMESTAMP '2026-12-11 16:30:00', TIMESTAMP '2026-12-10 18:40:00', 220000, 'Đang thay rơ-le nhiệt chính hãng.', NULL, NULL),

            -- Chờ nghiệm thu (3 phiếu)
            ('SC-202612-05', 'B.202', v_dm_khoa,    'Khóa vân tay IoT phòng B.202 nhận diện chậm',         'Đã thay 4 pin AA Alkaline và hiệu chỉnh cảm biến vân tay, chờ xác nhận.',    'Trung bình', 'Chờ nghiệm thu', v_kythuat_id, TIMESTAMP '2026-12-11 18:00:00', TIMESTAMP '2026-12-09 14:00:00', 60000,  'Đã thay pin mới và test mở cửa 10/10 lần thành công.', NULL, NULL),
            ('SC-202612-11', 'C.202', v_dm_khac,    'Nâng cấp bộ phát Wi-Fi 6 hành lang tầng 2 Tòa C',     'Đã thay Access Point băng tần kép, tốc độ đạt 300Mbps.',                     'Cao',        'Chờ nghiệm thu', v_kythuat_id, TIMESTAMP '2026-12-11 15:00:00', TIMESTAMP '2026-12-09 09:30:00', 0,      'Đã đo tốc độ mạng tại C.201 & C.202, chờ cư dân xác nhận.', NULL, NULL),
            ('SC-202612-12', 'P.402', v_dm_nuoc,    'Thay vòi sen tăng áp nhà tắm phòng P.402',            'Vòi sen cũ bị rỉ khớp nối, đã thay bộ vòi sen inox 304 mới.',                'Trung bình', 'Chờ nghiệm thu', v_kythuat_id, TIMESTAMP '2026-12-11 17:00:00', TIMESTAMP '2026-12-08 16:00:00', 190000, 'Đã lắp xong và thử áp lực nước ổn định.', NULL, NULL),

            -- Hoàn thành (3 phiếu có đánh giá 5 sao)
            ('SC-202612-06', 'P.101', v_dm_noithat, 'Chỉnh lại bản lề cánh tủ quần áo phòng P.101',        'Cánh tủ bị xệ nhẹ khi đóng mở, đã thay 2 bản lề giảm chấn mới.',             'Trung bình', 'Hoàn thành',     v_kythuat_id, TIMESTAMP '2026-12-08 17:00:00', TIMESTAMP '2026-12-07 10:15:00', 85000,  'Hoàn tất thay bản lề giảm chấn, cửa tủ đóng êm.', 5, 'Kỹ thuật hỗ trợ rất nhanh và gọn gàng!'),
            ('SC-202612-13', 'B.502', v_dm_maylanh, 'Vệ sinh định kỳ 2 máy lạnh căn hộ B.502',             'Vệ sinh dàn nóng, dàn lạnh và xịt khử khuẩn theo lịch cuối năm.',            'Thấp',       'Hoàn thành',     v_kythuat_id, TIMESTAMP '2026-12-06 17:00:00', TIMESTAMP '2026-12-05 09:00:00', 200000, 'Đã vệ sinh sạch sẽ, máy lạnh chạy êm và mát sâu.', 5, 'Rất hài lòng với dịch vụ kỹ thuật SmartStay!'),
            ('SC-202612-14', 'C.501', v_dm_khoa,    'Cài thêm vân tay & thẻ từ dự phòng cho C.501',        'Đã đồng bộ thêm 2 dấu vân tay và cấp 1 thẻ từ NFC mới.',                     'Thấp',       'Hoàn thành',     v_kythuat_id, TIMESTAMP '2026-12-04 17:00:00', TIMESTAMP '2026-12-03 14:20:00', 50000,  'Đã cập nhật quyền mở cửa trên khóa IoT.', 5, 'Xử lý chỉ trong 15 phút, quá chuyên nghiệp.')
        ) AS t(code, room_code, dm_id, tieu_de, mo_ta, uu_tien, trang_thai, assigned_id, han_xl, tao_luc, chi_phi, ghi_chu, danh_gia, nhan_xet)
    LOOP
        SELECT "MaPhong" INTO v_phong_id FROM "Phong" WHERE UPPER("KyHieuPhong") = UPPER(r_room.room_code) LIMIT 1;
        SELECT ch."MaCuDan" INTO v_cudan_id
        FROM "HopDong" hd
        JOIN "CuDanHopDong" ch ON ch."MaHopDong" = hd."MaHopDong"
        WHERE hd."MaPhong" = v_phong_id AND hd."TrangThai" = 'Đang hiệu lực'
        ORDER BY ch."LaDaiDien" DESC LIMIT 1;

        IF v_phong_id IS NOT NULL THEN
            INSERT INTO "PhieuSuCo" (
                "SoPhieuSuCo", "MaPhong", "MaCuDan", "MaDanhMuc", "TieuDe", "MoTa",
                "UuTien", "TrangThai", "NguoiDuocGiao", "HanXuLy", "ThoiDiemTao",
                "ThoiDiemHoanThanh", "ChiPhiVatTu", "GhiChuXuLy", "DanhGia", "NhanXetDanhGia"
            ) VALUES (
                r_room.code, v_phong_id, COALESCE(v_cudan_id, v_cd_bao), r_room.dm_id, r_room.tieu_de, r_room.mo_ta,
                r_room.uu_tien, r_room.trang_thai, r_room.assigned_id, r_room.han_xl, r_room.tao_luc,
                CASE WHEN r_room.trang_thai = 'Hoàn thành' THEN r_room.tao_luc + INTERVAL '4 hour' ELSE NULL END,
                r_room.chi_phi, r_room.ghi_chu, r_room.danh_gia, r_room.nhan_xet
            ) ON CONFLICT ("SoPhieuSuCo") DO NOTHING;
        END IF;
    END LOOP;

    -- =========================================================================
    -- 9. 5 PHIẾU ĐĂNG KÝ THUÊ / CHUYỂN PHÒNG CHỜ DUYỆT (DEMO BẤM DUYỆT TRỰC TIẾP)
    -- =========================================================================
    FOR r_room IN
        SELECT * FROM (VALUES
            ('DKP-DEMO-202612-01', 'P.302', NULL,    'ThueMoi',     'Lý Hoàng Gia Bảo',  '0938112299', '079204009988', DATE '2026-12-15', 'Đã xem Video Tour căn góc P.302, mong muốn ký hợp đồng 12 tháng.'),
            ('DKP-DEMO-202612-02', 'P.305', NULL,    'ThueMoi',     'Trần Hoàng Gia Bảo','0939223388', '079203007766', DATE '2026-12-14', 'Xin đăng ký ở ghép Giường C phòng P.305 (sinh viên HUTECH năm 4).'),
            ('DKP-DEMO-202612-03', 'B.302', NULL,    'ThueMoi',     'Nguyễn Thanh Tùng', '0937334477', '079199006655', DATE '2026-12-18', 'Đăng ký thuê nguyên căn Deluxe B.302 có ban công, ở 2 anh em.'),
            ('DKP-DEMO-202612-04', 'B.202', NULL,    'ThueMoi',     'Lê Ngọc Bảo Trâm',  '0936445566', '079303005544', DATE '2026-12-16', 'Đăng ký ở ghép Giường C phòng Nữ B.202, lối sống sạch sẽ yên tĩnh.'),
            ('DKP-DEMO-202612-05', 'C.402', 'P.101', 'ChuyenPhong', 'Trần Minh Khôi',    '0903112233', '079201003456', DATE '2026-12-20', 'Xin nâng hạng từ Studio P.101 sang Deluxe C.402 có ban công lớn.')
        ) AS t(ma_phieu, room_code, cur_room, loai, ho_ten, sdt, cccd, ngay_vao, ghi_chu)
    LOOP
        SELECT "MaPhong" INTO v_phong_id FROM "Phong" WHERE UPPER("KyHieuPhong") = UPPER(r_room.room_code) LIMIT 1;
        IF v_phong_id IS NOT NULL THEN
            INSERT INTO "PhieuDangKyPhong" (
                "MaPhieu", "MaPhong", "KyHieuPhong", "PhongHienTai", "MaCuDan",
                "LoaiYeuCau", "HoTen", "SoDienThoai", "SoCanCuoc",
                "NgayDuKienVaoO", "GhiChu", "TrangThai", "TaoLuc", "CapNhatLuc"
            ) VALUES (
                r_room.ma_phieu, v_phong_id, r_room.room_code, r_room.cur_room, NULL,
                r_room.loai, r_room.ho_ten, r_room.sdt, r_room.cccd,
                r_room.ngay_vao, r_room.ghi_chu, 'ChoDuyet', NOW() - INTERVAL '90 minute', NOW() - INTERVAL '90 minute'
            ) ON CONFLICT ("MaPhieu") DO NOTHING;
        END IF;
    END LOOP;

    -- =========================================================================
    -- 10. 6 THÔNG BÁO CHUNG CƯ MỚI THÁNG 12/2026
    -- =========================================================================
    FOR r_room IN
        SELECT * FROM (VALUES
            ('Lịch chốt chỉ số điện nước kỳ tháng 12/2026',
             'Ban Quản lý sẽ tiến hành chốt chỉ số công tơ điện, nước toàn khu vào ngày 28/12/2026. Cư dân có thể dùng tính năng AI Quét Công Tơ trên ứng dụng SmartStay để tự kiểm tra và dự toán chi phí trước kỳ phát hành hóa đơn.',
             'Toàn bộ', NULL::INT, TIMESTAMP '2026-12-10 09:00:00'),
            ('Thông báo bảo trì định kỳ thang máy Tòa nhà A',
             'Từ 09:00 đến 11:30 ngày 13/12/2026, đội ngũ kỹ thuật sẽ bảo trì định kỳ thang máy số 1 Tòa nhà A. Trong thời gian này quý cư dân vui lòng sử dụng thang máy số 2 hoặc thang bộ.',
             'Tòa nhà', v_toa_a, TIMESTAMP '2026-12-09 15:30:00'),
            ('Quy định an toàn PCCC & Sạc xe điện cuối năm 2026',
             'Đề nghị toàn thể cư dân: (1) Không sạc xe máy điện qua đêm sau 23:00 tại hầm xe; (2) Không để vật dụng cản trở lối thoát hiểm hành lang; (3) Tắt bếp từ và thiết bị công suất lớn khi ra khỏi phòng.',
             'Toàn bộ', NULL::INT, TIMESTAMP '2026-12-08 08:00:00'),
            ('Đêm tiệc kết nối cư dân Giáng sinh SmartStay 2026',
             'Mời toàn thể cư dân 3 tòa nhà A, B, C tham dự tiệc BBQ & Acoustic tối 24/12/2026 (18:30 – 21:30) tại sân thượng Tòa nhà B. Miễn phí đồ ăn nhẹ và bốc thăm trúng thưởng voucher giảm 500.000đ tiền phòng!',
             'Toàn bộ', NULL::INT, TIMESTAMP '2026-12-07 17:00:00'),
            ('Hoàn tất nâng cấp hạ tầng Wi-Fi 6 tốc độ 500Mbps Tòa B & C',
             'Ban Quản lý đã nâng cấp toàn bộ hệ thống Access Point Wi-Fi 6 tại Tòa B và Tòa C. Nếu gặp vấn đề kết nối, cư dân vui lòng gửi phiếu sự cố trên ứng dụng để kỹ thuật hỗ trợ trong 30 phút.',
             'Tòa nhà', v_toa_b, TIMESTAMP '2026-12-05 10:00:00'),
            ('Hướng dẫn thanh toán hóa đơn tự động qua mã VietQR NAPAS 247',
             'Từ tháng 12/2026, mọi hóa đơn chuyển khoản đúng nội dung VietQR trên App SmartStay sẽ được hệ thống tự động đối soát và gạch nợ trong vòng 30 giây, không cần chụp biên lai gửi thủ công.',
             'Toàn bộ', NULL::INT, TIMESTAMP '2026-12-02 08:30:00')
        ) AS t(tieu_de, noi_dung, pham_vi, ma_toa, cong_bo)
    LOOP
        IF NOT EXISTS (SELECT 1 FROM "ThongBao" WHERE "TieuDe" = r_room.tieu_de) THEN
            INSERT INTO "ThongBao" ("TieuDe", "NoiDung", "PhamViNhan", "MaToaNha", "ThoiDiemCongBo", "TrangThai", "NguoiTao", "ThoiDiemTao")
            VALUES (r_room.tieu_de, r_room.noi_dung, r_room.pham_vi, r_room.ma_toa, r_room.cong_bo, 'Đã gửi', v_admin_id, r_room.cong_bo);
        END IF;
    END LOOP;
END $$;

-- =================================================================================
-- 11. ĐỒNG BỘ LẠI TOÀN BỘ IDENTITY SEQUENCES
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

-- Kiểm tra nhanh tổng số bản ghi sau khi nạp
SELECT
    (SELECT COUNT(*) FROM "ToaNha")           AS so_toa_nha,
    (SELECT COUNT(*) FROM "Phong")            AS tong_phong,
    (SELECT COUNT(*) FROM "CuDan")            AS tong_cu_dan,
    (SELECT COUNT(*) FROM "HopDong" WHERE "TrangThai" = 'Đang hiệu lực') AS hop_dong_hieu_luc,
    (SELECT COUNT(*) FROM "HoaDon")           AS tong_hoa_don,
    (SELECT COUNT(*) FROM "ChiSoSuDung")      AS tong_chi_so_dien_nuoc,
    (SELECT COUNT(*) FROM "PhieuSuCo")        AS tong_su_co_kanban,
    (SELECT COUNT(*) FROM "PhieuDangKyPhong" WHERE "TrangThai" = 'ChoDuyet') AS phieu_dang_ky_cho_duyet,
    (SELECT COUNT(*) FROM "ThongBao")         AS tong_thong_bao;
