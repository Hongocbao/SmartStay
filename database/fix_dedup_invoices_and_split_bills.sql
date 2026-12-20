-- =============================================================================
-- SMARTSTAY - KIỂM TRA & DỌN DẸP AN TOÀN HÓA ĐƠN / CHI TIẾT TRÙNG & SPLIT BILL CŨ
-- Môi trường: Supabase PostgreSQL
-- QUY TẮC AN TOÀN:
--   1. Luôn chạy PHẦN 1 (SELECT kiểm tra) TRƯỚC để xem chính xác bản ghi trùng (nếu có).
--   2. KHÔNG xóa bản ghi đang có khóa ngoại ThanhToan xác nhận; luôn giữ lại bản ghi
--      ưu tiên: đã thanh toán / có ThanhToan -> MaHoaDon lớn nhất.
--   3. PHẦN 2 được bọc trong TRANSACTION để có thể ROLLBACK nếu kết quả không như ý.
-- =============================================================================

-- =============================================================================
-- PHẦN 1: CHỈ ĐỌC (SELECT KIỂM TRA TRƯỚC - AN TOÀN 100%)
-- =============================================================================

-- 1.1. Kiểm tra các hóa đơn trùng cùng (MaHopDong, Tháng/Năm KyTinhTien)
SELECT
    hd."MaHopDong",
    p."KyHieuPhong",
    TO_CHAR(h."KyTinhTien", 'YYYY-MM') AS ky_thang,
    COUNT(*) AS so_ban_ghi,
    ARRAY_AGG(h."MaHoaDon" ORDER BY h."MaHoaDon") AS ds_ma_hoa_don,
    ARRAY_AGG(h."SoHoaDon" ORDER BY h."MaHoaDon") AS ds_so_hoa_don,
    ARRAY_AGG(h."TrangThai" ORDER BY h."MaHoaDon") AS ds_trang_thai
FROM "HoaDon" h
JOIN "HopDong" hd ON hd."MaHopDong" = h."MaHopDong"
JOIN "Phong" p ON p."MaPhong" = hd."MaPhong"
GROUP BY hd."MaHopDong", p."KyHieuPhong", TO_CHAR(h."KyTinhTien", 'YYYY-MM')
HAVING COUNT(*) > 1
ORDER BY ky_thang DESC, p."KyHieuPhong";

-- 1.2. Kiểm tra các dòng ChiTietHoaDon bị lặp cùng (MaHoaDon, LoaiKhoanThu, MoTa, SoLuong, DonGia)
SELECT
    ct."MaHoaDon",
    h."SoHoaDon",
    ct."LoaiKhoanThu",
    ct."MoTa",
    ct."SoLuong",
    ct."DonGia",
    COUNT(*) AS so_dong_trung,
    ARRAY_AGG(ct."MaChiTiet" ORDER BY ct."MaChiTiet") AS ds_ma_chi_tiet
FROM "ChiTietHoaDon" ct
JOIN "HoaDon" h ON h."MaHoaDon" = ct."MaHoaDon"
GROUP BY ct."MaHoaDon", h."SoHoaDon", ct."LoaiKhoanThu", ct."MoTa", ct."SoLuong", ct."DonGia"
HAVING COUNT(*) > 1
ORDER BY ct."MaHoaDon" DESC;

-- 1.3. Kiểm tra thành viên ở ghép hiện tại của P.305 & bảng chia tiền room_split_bills
SELECT
    p."KyHieuPhong",
    hd."SoHopDong",
    u."TenDangNhap",
    u."HoTen",
    ch."LaDaiDien",
    ch."NgayChuyenRa"
FROM "CuDanHopDong" ch
JOIN "HopDong" hd ON hd."MaHopDong" = ch."MaHopDong"
JOIN "Phong" p ON p."MaPhong" = hd."MaPhong"
JOIN "CuDan" cd ON cd."MaCuDan" = ch."MaCuDan"
JOIN "NguoiDung" u ON u."MaNguoiDung" = cd."MaNguoiDung"
WHERE UPPER(p."KyHieuPhong") = 'P.305'
  AND hd."TrangThai" = 'Đang hiệu lực'
ORDER BY ch."LaDaiDien" DESC, cd."MaCuDan";

SELECT id, room_code, billing_period, invoice_code, total_amount, fixed_cost, utility_cost, members_json, updated_at
FROM room_split_bills
WHERE UPPER(room_code) = 'P.305'
ORDER BY updated_at DESC;

-- 1.4. Kiểm tra các phiếu PhieuDangKyPhong có mã phòng bị ghép tiền tố lặp (VD: P.B.501 -> B.501)
SELECT "MaPhieu", "KyHieuPhong", "PhongHienTai", "LoaiYeuCau", "TrangThai"
FROM "PhieuDangKyPhong"
WHERE "KyHieuPhong" ~ '^P\.[A-Z]+\.[A-Z0-9]+'
   OR "PhongHienTai" ~ '^P\.[A-Z]+\.[A-Z0-9]+';


-- =============================================================================
-- PHẦN 2: DỌN TRÙNG AN TOÀN (CHỈ CHẠY SAU KHI XEM KẾT QUẢ PHẦN 1)
-- Bỏ comment khối BEGIN ... COMMIT bên dưới để thực thi trên Supabase SQL Editor.
-- =============================================================================

/*
BEGIN;

-- 2.1. Xóa các dòng ChiTietHoaDon trùng lặp (chỉ giữ dòng MaChiTiet nhỏ nhất cho mỗi khoản thu trùng)
WITH dup_items AS (
    SELECT
        "MaChiTiet",
        ROW_NUMBER() OVER (
            PARTITION BY "MaHoaDon", "LoaiKhoanThu", "MoTa", "SoLuong", "DonGia"
            ORDER BY "MaChiTiet" ASC
        ) AS rn
    FROM "ChiTietHoaDon"
)
DELETE FROM "ChiTietHoaDon"
WHERE "MaChiTiet" IN (SELECT "MaChiTiet" FROM dup_items WHERE rn > 1);

-- 2.2. Nếu có 2 hóa đơn trùng cùng (MaHopDong, YYYY-MM):
--      Chuyển mọi ThanhToan (nếu có) sang hóa đơn giữ lại, rồi mới xóa hóa đơn thừa (KHÔNG làm vỡ FK)
WITH ranked_inv AS (
    SELECT
        h."MaHoaDon",
        h."MaHopDong",
        TO_CHAR(h."KyTinhTien", 'YYYY-MM') AS ky_thang,
        FIRST_VALUE(h."MaHoaDon") OVER (
            PARTITION BY h."MaHopDong", TO_CHAR(h."KyTinhTien", 'YYYY-MM')
            ORDER BY
                CASE WHEN h."TrangThai" = 'Đã thanh toán' THEN 0 ELSE 1 END,
                (SELECT COUNT(*) FROM "ThanhToan" tt WHERE tt."MaHoaDon" = h."MaHoaDon") DESC,
                h."MaHoaDon" DESC
        ) AS keep_id,
        ROW_NUMBER() OVER (
            PARTITION BY h."MaHopDong", TO_CHAR(h."KyTinhTien", 'YYYY-MM')
            ORDER BY
                CASE WHEN h."TrangThai" = 'Đã thanh toán' THEN 0 ELSE 1 END,
                (SELECT COUNT(*) FROM "ThanhToan" tt WHERE tt."MaHoaDon" = h."MaHoaDon") DESC,
                h."MaHoaDon" DESC
        ) AS rn
    FROM "HoaDon" h
)
UPDATE "ThanhToan" tt
SET "MaHoaDon" = r.keep_id
FROM ranked_inv r
WHERE tt."MaHoaDon" = r."MaHoaDon"
  AND r.rn > 1
  AND r."MaHoaDon" <> r.keep_id;

WITH ranked_inv AS (
    SELECT
        h."MaHoaDon",
        ROW_NUMBER() OVER (
            PARTITION BY h."MaHopDong", TO_CHAR(h."KyTinhTien", 'YYYY-MM')
            ORDER BY
                CASE WHEN h."TrangThai" = 'Đã thanh toán' THEN 0 ELSE 1 END,
                (SELECT COUNT(*) FROM "ThanhToan" tt WHERE tt."MaHoaDon" = h."MaHoaDon") DESC,
                h."MaHoaDon" DESC
        ) AS rn
    FROM "HoaDon" h
)
DELETE FROM "ChiTietHoaDon"
WHERE "MaHoaDon" IN (SELECT "MaHoaDon" FROM ranked_inv WHERE rn > 1);

WITH ranked_inv AS (
    SELECT
        h."MaHoaDon",
        ROW_NUMBER() OVER (
            PARTITION BY h."MaHopDong", TO_CHAR(h."KyTinhTien", 'YYYY-MM')
            ORDER BY
                CASE WHEN h."TrangThai" = 'Đã thanh toán' THEN 0 ELSE 1 END,
                (SELECT COUNT(*) FROM "ThanhToan" tt WHERE tt."MaHoaDon" = h."MaHoaDon") DESC,
                h."MaHoaDon" DESC
        ) AS rn
    FROM "HoaDon" h
)
DELETE FROM "HoaDon"
WHERE "MaHoaDon" IN (SELECT "MaHoaDon" FROM ranked_inv WHERE rn > 1);

-- 2.3. Xóa bản ghi room_split_bills cũ/lệch số liệu của P.305 để API tự đồng bộ lại đủ 2 thành viên & 0% đã thu
DELETE FROM room_split_bills
WHERE UPPER(room_code) = 'P.305'
  AND (total_amount > 5000000 OR members_json NOT LIKE '%Nguyễn Dương Bảo%');

-- 2.4. Chuẩn hóa lại mã phòng bị lặp tiền tố P.B.xxx / P.C.xxx trong PhieuDangKyPhong (nếu còn sót)
UPDATE "PhieuDangKyPhong"
SET "KyHieuPhong" = SUBSTRING("KyHieuPhong" FROM 3)
WHERE "KyHieuPhong" ~ '^P\.[A-Z]+\.[A-Z0-9]+';

UPDATE "PhieuDangKyPhong"
SET "PhongHienTai" = NULL
WHERE UPPER(COALESCE("PhongHienTai", '')) IN ('CHUA_CO_PHONG', 'P.CHUA_CO_PHONG');

COMMIT;
*/
