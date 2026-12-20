-- =============================================================================
-- SMARTSTAY - SCRIPT DỌN DẸP AN TOÀN DỮ LIỆU TRÙNG, RÁC & [TEST_BB] TRÊN SUPABASE
-- Tệp: database/cleanup_browserbase_and_dups.sql
--
-- MỤC TIÊU (đã đối chiếu 100% tên bảng & cột thực tế từ SmartStayDbContext):
--   1) Dọn dòng ChiTietHoaDon bị lặp đôi trên HD-202612-P305 và toàn bộ HoaDon khác
--      (giữ đúng 1 bộ dòng chuẩn mỗi loại; kiểm tra & dọn HoaDon trùng kỳ nếu có).
--   2) Xóa dữ liệu kiểm thử [TEST_BB] còn sót: tài khoản test_bb_user, phòng P.BB9,
--      phiếu sự cố SC-2026-0490 ("[TEST_BB] Rò nước kiểm thử"), lệnh phạt/chat/thông báo [TEST_BB].
--   3) Xóa bản ghi rác trong personal_meter_logs tạo ngày 20/12/2026 (~08:31 UTC)
--      có electric_old = 1 (gây lệch chỉ số điện kỳ trước trên màn AI Quét Công Tơ).
--   4) Xóa 2 tin nhắn ảnh cũ ngày 10–11/12/2026 trong phòng chat #4 đang trỏ tới
--      /uploads/chat-media/u-4/... và /api/chat/media/u-4/... (bị HTTP 404).
--
-- BẢO VỆ TUYỆT ĐỐI DỮ LIỆU DEMO GỐC:
--   - KHÔNG BAO GIỜ xóa: admin, quanly, kythuat, kythuat2, ktv_hung, 2380600133,
--     nguyenduongbao, P.305, HD-2026-P305, HD-2026-0305.
--
-- HƯỚNG DẪN CHẠY AN TOÀN TRÊN SUPABASE SQL EDITOR:
--   Bước 1: Chỉ bôi đen và chạy PHẦN 1 (toàn bộ là SELECT chỉ đọc) để kiểm tra bản ghi.
--   Bước 2: Bôi đen chạy PHẦN 2 (mặc định kết thúc bằng ROLLBACK; để chạy thử khô / dry-run).
--   Bước 3: Khi xác nhận số dòng bị xóa hoàn toàn chính xác, đổi ROLLBACK; -> COMMIT; và chạy lại PHẦN 2.
-- =============================================================================


-- =============================================================================
-- PHẦN 1: CHỈ ĐỌC (SELECT ĐỐI CHIẾU TRƯỚC — AN TOÀN 100%)
-- =============================================================================

-- 1.1. Kiểm tra dòng ChiTietHoaDon bị lặp đôi (HD-202612-P305 và tất cả hóa đơn khác)
SELECT
    ct."MaHoaDon",
    h."SoHoaDon",
    ct."LoaiKhoanThu",
    ct."MoTa",
    ct."SoLuong",
    ct."DonGia",
    COALESCE(ct."ThanhTien", ct."SoLuong" * ct."DonGia") AS thanh_tien,
    COUNT(*) AS so_dong_trung,
    ARRAY_AGG(ct."MaChiTiet" ORDER BY ct."MaChiTiet") AS ds_ma_chi_tiet
FROM "ChiTietHoaDon" ct
JOIN "HoaDon" h ON h."MaHoaDon" = ct."MaHoaDon"
GROUP BY
    ct."MaHoaDon",
    h."SoHoaDon",
    UPPER(TRIM(ct."LoaiKhoanThu")),
    ct."LoaiKhoanThu",
    UPPER(REGEXP_REPLACE(TRIM(COALESCE(ct."MoTa", '')), '\s+', ' ', 'g')),
    ct."MoTa",
    ct."SoLuong",
    ct."DonGia",
    COALESCE(ct."ThanhTien", ct."SoLuong" * ct."DonGia"),
    COALESCE(ct."MaPhieuSuCo", 0)
HAVING COUNT(*) > 1
ORDER BY ct."MaHoaDon" DESC, MIN(ct."MaChiTiet");

-- 1.2. Kiểm tra hóa đơn trùng cùng (MaHopDong, Tháng/Năm KyTinhTien)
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

-- 1.3. Kiểm tra bản ghi room_split_bills bị sai số liệu (fixed_cost > 5tr hoặc total_amount > 5tr ở P.305)
SELECT id, room_code, billing_period, invoice_code, total_amount, fixed_cost, utility_cost, updated_at
FROM room_split_bills
WHERE UPPER(room_code) = 'P.305'
ORDER BY updated_at DESC;

-- 1.4. Kiểm tra tài khoản, phòng & phiếu sự cố [TEST_BB] còn sót
SELECT "MaNguoiDung", "TenDangNhap", "HoTen", "ThuDienTu", "SoDienThoai"
FROM "NguoiDung"
WHERE ("TenDangNhap" = 'test_bb_user' OR "HoTen" ILIKE '[TEST_BB]%' OR "ThuDienTu" = 'testbb@example.com')
  AND "TenDangNhap" NOT IN ('admin', 'quanly', 'kythuat', 'kythuat2', 'ktv_hung', '2380600133', 'nguyenduongbao');

SELECT "MaPhong", "KyHieuPhong", "SoTang", "TrangThai", "GiaThue"
FROM "Phong"
WHERE UPPER("KyHieuPhong") = 'P.BB9'
  AND UPPER("KyHieuPhong") <> 'P.305';

SELECT "MaPhieuSuCo", "SoPhieuSuCo", "TieuDe", "TrangThai", "ThoiDiemTao"
FROM "PhieuSuCo"
WHERE "SoPhieuSuCo" = 'SC-2026-0490'
   OR "TieuDe" ILIKE '[TEST_BB]%'
   OR "MoTa" ILIKE '[TEST_BB]%';

SELECT id, user_id, scope, reason, issued_at, revoked_at
FROM user_spam_penalties
WHERE reason ILIKE '[TEST_BB]%'
   OR user_id IN (SELECT "MaNguoiDung" FROM "NguoiDung" WHERE "TenDangNhap" = 'test_bb_user');

SELECT "MaPhieu", "KyHieuPhong", "HoTen", "TrangThai", "GhiChu"
FROM "PhieuDangKyPhong"
WHERE "HoTen" ILIKE '[TEST_BB]%'
   OR COALESCE("GhiChu", '') ILIKE '[TEST_BB]%'
   OR "MaCuDan" IN (
       SELECT cd."MaCuDan" FROM "CuDan" cd
       JOIN "NguoiDung" u ON u."MaNguoiDung" = cd."MaNguoiDung"
       WHERE u."TenDangNhap" = 'test_bb_user'
   );

-- 1.5. Kiểm tra bản ghi rác personal_meter_logs có electric_old = 1 (ngày 20/12/2026 ~08:31 UTC)
SELECT id, user_id, room_code, mode, electric_old, electric_new, water_old, water_new, is_log_entry, created_at
FROM personal_meter_logs
WHERE electric_old = 1
   OR (UPPER(room_code) = 'P.305'
       AND created_at >= TIMESTAMPTZ '2026-12-20 08:25:00+00'
       AND created_at <= TIMESTAMPTZ '2026-12-20 08:40:00+00')
ORDER BY created_at DESC;

-- 1.6. Kiểm tra 2 tin nhắn ảnh cũ 404 trong phòng chat #4 ngày 10–11/12/2026
SELECT id, room_id, sender_id, message_type, content, media_url, created_at
FROM chat_messages
WHERE room_id = 4
  AND (
      media_url ILIKE '%/uploads/chat-media/u-4/%'
      OR media_url ILIKE '%/api/chat/media/u-4/%'
  )
  AND created_at >= TIMESTAMPTZ '2026-12-10 00:00:00+00'
  AND created_at <  TIMESTAMPTZ '2026-12-12 00:00:00+00'
ORDER BY created_at ASC;


-- =============================================================================
-- PHẦN 2: THỰC THI DỌN DẸP AN TOÀN TRONG TRANSACTION
-- Mặc định cuối khối là ROLLBACK; (chạy thử không ghi DB).
-- Sau khi xem NOTICE / số dòng ảnh hưởng đạt chuẩn, đổi ROLLBACK; -> COMMIT; để lưu thật.
-- =============================================================================

BEGIN;

-- -----------------------------------------------------------------------------
-- 2.1. Dọn dòng ChiTietHoaDon bị lặp đôi trên HD-202612-P305 & toàn bộ HoaDon
--      (giữ đúng 1 dòng MaChiTiet nhỏ nhất cho mỗi khoản thu giống hệt nhau)
-- -----------------------------------------------------------------------------
WITH dup_items AS (
    SELECT
        "MaChiTiet",
        ROW_NUMBER() OVER (
            PARTITION BY
                "MaHoaDon",
                UPPER(TRIM("LoaiKhoanThu")),
                UPPER(REGEXP_REPLACE(TRIM(COALESCE("MoTa", '')), '\s+', ' ', 'g')),
                "SoLuong",
                "DonGia",
                COALESCE("ThanhTien", "SoLuong" * "DonGia"),
                COALESCE("MaPhieuSuCo", 0)
            ORDER BY "MaChiTiet" ASC
        ) AS rn
    FROM "ChiTietHoaDon"
)
DELETE FROM "ChiTietHoaDon"
WHERE "MaChiTiet" IN (SELECT "MaChiTiet" FROM dup_items WHERE rn > 1);

-- 2.2. Nếu còn hóa đơn trùng cùng (MaHopDong, YYYY-MM): chuyển FK ThanhToan sang bản ghi giữ lại trước khi xóa
WITH ranked_inv AS (
    SELECT
        h."MaHoaDon",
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

-- Xóa bản ghi room_split_bills lệch số liệu của P.305 để backend tự tính lại chuẩn từ HoaDon kỳ mới nhất
DELETE FROM room_split_bills
WHERE UPPER(room_code) = 'P.305'
  AND (fixed_cost > 5000000 OR total_amount > 5000000 OR members_json NOT LIKE '%Nguyễn Dương Bảo%');

-- -----------------------------------------------------------------------------
-- 2.3. Xóa 2 tin nhắn ảnh cũ 404 ngày 10–11/12/2026 trong phòng chat #4
-- -----------------------------------------------------------------------------
DELETE FROM chat_message_reactions
WHERE message_id IN (
    SELECT id FROM chat_messages
    WHERE room_id = 4
      AND (
          media_url ILIKE '%/uploads/chat-media/u-4/%'
          OR media_url ILIKE '%/api/chat/media/u-4/%'
      )
      AND created_at >= TIMESTAMPTZ '2026-12-10 00:00:00+00'
      AND created_at <  TIMESTAMPTZ '2026-12-12 00:00:00+00'
);

DELETE FROM chat_messages
WHERE room_id = 4
  AND (
      media_url ILIKE '%/uploads/chat-media/u-4/%'
      OR media_url ILIKE '%/api/chat/media/u-4/%'
  )
  AND created_at >= TIMESTAMPTZ '2026-12-10 00:00:00+00'
  AND created_at <  TIMESTAMPTZ '2026-12-12 00:00:00+00';

-- -----------------------------------------------------------------------------
-- 2.4. Xóa bản ghi rác personal_meter_logs có electric_old = 1 (ngày 20/12/2026 08:31 UTC)
-- -----------------------------------------------------------------------------
DELETE FROM personal_meter_logs
WHERE electric_old = 1
  AND (
      UPPER(room_code) = 'P.305'
      OR (created_at >= TIMESTAMPTZ '2026-12-20 08:25:00+00' AND created_at <= TIMESTAMPTZ '2026-12-20 08:40:00+00')
  );

-- Nếu tồn tại bảng legacy "ChiSoTuKiemTra" có DienKyTruoc = 1 thì dọn kèm an toàn
DO $$
BEGIN
    IF to_regclass('public."ChiSoTuKiemTra"') IS NOT NULL THEN
        EXECUTE 'DELETE FROM "ChiSoTuKiemTra" WHERE "DienKyTruoc" = 1';
    END IF;
END $$;

-- -----------------------------------------------------------------------------
-- 2.5. Dọn toàn bộ dữ liệu kiểm thử [TEST_BB]: SC-2026-0490, P.BB9, test_bb_user
-- -----------------------------------------------------------------------------
-- 2.5a. Nhóm chat & tin nhắn [TEST_BB]
DELETE FROM chat_message_reactions
WHERE message_id IN (
    SELECT id FROM chat_messages
    WHERE content ILIKE '[TEST_BB]%'
       OR room_id IN (SELECT id FROM chat_rooms WHERE name ILIKE '[TEST_BB]%')
       OR sender_id IN (SELECT "MaNguoiDung" FROM "NguoiDung" WHERE "TenDangNhap" = 'test_bb_user')
);

DELETE FROM chat_messages
WHERE content ILIKE '[TEST_BB]%'
   OR room_id IN (SELECT id FROM chat_rooms WHERE name ILIKE '[TEST_BB]%')
   OR sender_id IN (SELECT "MaNguoiDung" FROM "NguoiDung" WHERE "TenDangNhap" = 'test_bb_user');

DELETE FROM chat_room_members
WHERE room_id IN (SELECT id FROM chat_rooms WHERE name ILIKE '[TEST_BB]%')
   OR user_id IN (SELECT "MaNguoiDung" FROM "NguoiDung" WHERE "TenDangNhap" = 'test_bb_user');

DELETE FROM chat_rooms
WHERE name ILIKE '[TEST_BB]%';

-- 2.5b. Phiếu sự cố SC-2026-0490 & mọi phiếu [TEST_BB] (gỡ các FK nullable trước)
UPDATE "ChiTietHoaDon"
SET "MaPhieuSuCo" = NULL
WHERE "MaPhieuSuCo" IN (
    SELECT "MaPhieuSuCo" FROM "PhieuSuCo"
    WHERE "SoPhieuSuCo" = 'SC-2026-0490' OR "TieuDe" ILIKE '[TEST_BB]%' OR "MoTa" ILIKE '[TEST_BB]%'
);

UPDATE "PhienGoiSuCo"
SET "MaPhieuSuCo" = NULL
WHERE "MaPhieuSuCo" IN (
    SELECT "MaPhieuSuCo" FROM "PhieuSuCo"
    WHERE "SoPhieuSuCo" = 'SC-2026-0490' OR "TieuDe" ILIKE '[TEST_BB]%' OR "MoTa" ILIKE '[TEST_BB]%'
);

UPDATE user_spam_penalties
SET incident_id = NULL
WHERE incident_id IN (
    SELECT "MaPhieuSuCo" FROM "PhieuSuCo"
    WHERE "SoPhieuSuCo" = 'SC-2026-0490' OR "TieuDe" ILIKE '[TEST_BB]%' OR "MoTa" ILIKE '[TEST_BB]%'
);

DELETE FROM "TraoDoiSuCo"
WHERE "NoiDung" ILIKE '[TEST_BB]%'
   OR "MaPhieuSuCo" IN (
        SELECT "MaPhieuSuCo" FROM "PhieuSuCo"
        WHERE "SoPhieuSuCo" = 'SC-2026-0490' OR "TieuDe" ILIKE '[TEST_BB]%' OR "MoTa" ILIKE '[TEST_BB]%'
   );

DELETE FROM "HinhAnhSuCo"
WHERE "MaPhieuSuCo" IN (
    SELECT "MaPhieuSuCo" FROM "PhieuSuCo"
    WHERE "SoPhieuSuCo" = 'SC-2026-0490' OR "TieuDe" ILIKE '[TEST_BB]%' OR "MoTa" ILIKE '[TEST_BB]%'
);

DELETE FROM "HoSoSuCoBaoMat"
WHERE "MaPhieuSuCo" IN (
    SELECT "MaPhieuSuCo" FROM "PhieuSuCo"
    WHERE "SoPhieuSuCo" = 'SC-2026-0490' OR "TieuDe" ILIKE '[TEST_BB]%' OR "MoTa" ILIKE '[TEST_BB]%'
);

DELETE FROM "LichSuSuCo"
WHERE "MaPhieuSuCo" IN (
    SELECT "MaPhieuSuCo" FROM "PhieuSuCo"
    WHERE "SoPhieuSuCo" = 'SC-2026-0490' OR "TieuDe" ILIKE '[TEST_BB]%' OR "MoTa" ILIKE '[TEST_BB]%'
);

DELETE FROM "PhieuXuatVatTuSuCo"
WHERE "MaPhieuSuCo" IN (
    SELECT "MaPhieuSuCo" FROM "PhieuSuCo"
    WHERE "SoPhieuSuCo" = 'SC-2026-0490' OR "TieuDe" ILIKE '[TEST_BB]%' OR "MoTa" ILIKE '[TEST_BB]%'
);

DELETE FROM "PhieuSuCo"
WHERE "SoPhieuSuCo" = 'SC-2026-0490'
   OR "TieuDe" ILIKE '[TEST_BB]%'
   OR "MoTa" ILIKE '[TEST_BB]%';

-- 2.5c. Lệnh phạt spam, thông báo, phiếu đăng ký phòng, vé khách, chợ đồ cũ [TEST_BB]
DELETE FROM user_spam_penalties
WHERE reason ILIKE '[TEST_BB]%'
   OR user_id IN (SELECT "MaNguoiDung" FROM "NguoiDung" WHERE "TenDangNhap" = 'test_bb_user');

DELETE FROM "ThongBao"
WHERE "TieuDe" ILIKE '[TEST_BB]%'
   OR "NoiDung" ILIKE '[TEST_BB]%'
   OR "MaNguoiNhan" IN (SELECT "MaNguoiDung" FROM "NguoiDung" WHERE "TenDangNhap" = 'test_bb_user');

DELETE FROM "PhieuDangKyPhong"
WHERE "HoTen" ILIKE '[TEST_BB]%'
   OR COALESCE("GhiChu", '') ILIKE '[TEST_BB]%'
   OR "MaCuDan" IN (
       SELECT cd."MaCuDan" FROM "CuDan" cd
       JOIN "NguoiDung" u ON u."MaNguoiDung" = cd."MaNguoiDung"
       WHERE u."TenDangNhap" = 'test_bb_user'
   );

DELETE FROM guest_passes
WHERE guest_name ILIKE '[TEST_BB]%'
   OR user_id IN (SELECT "MaNguoiDung" FROM "NguoiDung" WHERE "TenDangNhap" = 'test_bb_user');

DO $$
BEGIN
    IF to_regclass('public."VeKhachVangLai"') IS NOT NULL THEN
        EXECUTE 'DELETE FROM "VeKhachVangLai" WHERE "TenKhach" ILIKE ''[TEST_BB]%''';
    END IF;
    IF to_regclass('public."ChoDoCuTin"') IS NOT NULL THEN
        EXECUTE 'DELETE FROM "ChoDoCuTin" WHERE "TieuDe" ILIKE ''[TEST_BB]%''';
    END IF;
END $$;

-- 2.5d. Phòng thử nghiệm P.BB9 (chỉ xóa khi không gắn hợp đồng thật)
DELETE FROM "PhongMedia"
WHERE "MaPhong" IN (SELECT "MaPhong" FROM "Phong" WHERE UPPER("KyHieuPhong") = 'P.BB9');

DELETE FROM "Giuong"
WHERE "MaPhong" IN (
    SELECT p."MaPhong" FROM "Phong" p
    WHERE UPPER(p."KyHieuPhong") = 'P.BB9'
      AND NOT EXISTS (SELECT 1 FROM "HopDong" h WHERE h."MaPhong" = p."MaPhong")
);

DELETE FROM "Phong"
WHERE UPPER("KyHieuPhong") = 'P.BB9'
  AND UPPER("KyHieuPhong") <> 'P.305'
  AND NOT EXISTS (SELECT 1 FROM "HopDong" h WHERE h."MaPhong" = "Phong"."MaPhong");

-- 2.5e. Tài khoản thử nghiệm test_bb_user (bảo vệ tuyệt đối tài khoản demo gốc)
DELETE FROM friendships
WHERE requester_id IN (SELECT "MaNguoiDung" FROM "NguoiDung" WHERE "TenDangNhap" = 'test_bb_user')
   OR addressee_id IN (SELECT "MaNguoiDung" FROM "NguoiDung" WHERE "TenDangNhap" = 'test_bb_user');

DELETE FROM ai_copilot_messages
WHERE user_id IN (SELECT "MaNguoiDung" FROM "NguoiDung" WHERE "TenDangNhap" = 'test_bb_user');

DELETE FROM personal_meter_logs
WHERE user_id IN (SELECT "MaNguoiDung" FROM "NguoiDung" WHERE "TenDangNhap" = 'test_bb_user');

DELETE FROM community_event_rsvps
WHERE user_id IN (SELECT "MaNguoiDung" FROM "NguoiDung" WHERE "TenDangNhap" = 'test_bb_user');

DELETE FROM "CuDan"
WHERE "MaNguoiDung" IN (
    SELECT "MaNguoiDung" FROM "NguoiDung"
    WHERE ("TenDangNhap" = 'test_bb_user' OR "HoTen" ILIKE '[TEST_BB]%')
      AND "TenDangNhap" NOT IN ('admin', 'quanly', 'kythuat', 'kythuat2', 'ktv_hung', '2380600133', 'nguyenduongbao')
);

DELETE FROM "NguoiDung"
WHERE ("TenDangNhap" = 'test_bb_user' OR "HoTen" ILIKE '[TEST_BB]%')
  AND "TenDangNhap" NOT IN ('admin', 'quanly', 'kythuat', 'kythuat2', 'ktv_hung', '2380600133', 'nguyenduongbao');

-- Đối chiếu nhanh sau dọn (chạy trong cùng transaction trước khi ROLLBACK/COMMIT):
SELECT
    h."SoHoaDon",
    COUNT(ct."MaChiTiet") AS so_dong_chi_tiet,
    SUM(COALESCE(ct."ThanhTien", ct."SoLuong" * ct."DonGia")) AS tong_chi_tiet,
    h."TongTien" AS tong_hoa_don
FROM "HoaDon" h
LEFT JOIN "ChiTietHoaDon" ct ON ct."MaHoaDon" = h."MaHoaDon"
WHERE h."SoHoaDon" = 'HD-202612-P305'
GROUP BY h."SoHoaDon", h."TongTien";

-- ĐỔI THÀNH COMMIT; SAU KHI ĐÃ KIỂM TRA KẾT QUẢ CHẠY THỬ AN TOÀN!
ROLLBACK;
