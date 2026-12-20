-- =============================================================================
-- SmartStay - Script dọn dẹp an toàn dữ liệu kiểm thử [TEST_BB] trên Supabase
-- Mục tiêu:
--   1) Tài khoản test: test_bb_user (và các tài khoản có tiền tố [TEST_BB])
--   2) Phòng test: P.BB9
--   3) Phiếu sự cố test: SC-2026-0490 và mọi phiếu có tiền tố [TEST_BB]
--   4) Nhóm chat test: [TEST_BB] Nhóm QA và tin nhắn/phản ứng liên quan
--   5) Thông báo / Phiếu đặt phòng / Vé khách / Chợ đồ cũ / Lệnh phạt [TEST_BB]
--
-- BẢO VỆ TUYỆT ĐỐI dữ liệu demo gốc:
--   - KHÔNG BAO GIỜ chạm tới: admin, quanly, ktv_hung, 2380600133, P.305, HD-2026-0305
-- =============================================================================

-- =============================================================================
-- BƯỚC 1: CHẠY RIÊNG PHẦN SELECT NÀY TRƯỚC ĐỂ ĐỐI CHIẾU BẢN GHI SẼ BỊ XÓA
-- =============================================================================

-- 1.1. Tài khoản test
SELECT "MaNguoiDung", "TenDangNhap", "HoTen", "ThuDienTu", "SoDienThoai"
FROM "NguoiDung"
WHERE ("TenDangNhap" = 'test_bb_user' OR "HoTen" ILIKE '[TEST_BB]%' OR "ThuDienTu" = 'testbb@example.com')
  AND "TenDangNhap" NOT IN ('admin', 'quanly', 'ktv_hung', '2380600133');

-- 1.2. Phòng test
SELECT "MaPhong", "KyHieuPhong", "SoTang", "TrangThai", "GiaThue"
FROM "Phong"
WHERE "KyHieuPhong" = 'P.BB9'
  AND "KyHieuPhong" <> 'P.305';

-- 1.3. Phiếu sự cố test
SELECT "MaPhieuSuCo", "SoPhieuSuCo", "TieuDe", "TrangThai", "ThoiDiemTao"
FROM "PhieuSuCo"
WHERE "SoPhieuSuCo" = 'SC-2026-0490'
   OR "TieuDe" ILIKE '[TEST_BB]%'
   OR "MoTa" ILIKE '[TEST_BB]%';

-- 1.4. Nhóm chat test
SELECT id, room_type, name, created_by, created_at
FROM chat_rooms
WHERE name ILIKE '[TEST_BB]%';

-- 1.5. Phiếu đăng ký phòng / Thông báo / Lệnh phạt spam / Vé khách / Chợ đồ cũ test
SELECT "MaPhieu", "HoTen", "TrangThai", "GhiChu"
FROM "PhieuDangKyPhong"
WHERE "HoTen" ILIKE '[TEST_BB]%' OR COALESCE("GhiChu", '') ILIKE '[TEST_BB]%';

SELECT "MaThongBao", "TieuDe", "PhamViNhan"
FROM "ThongBao"
WHERE "TieuDe" ILIKE '[TEST_BB]%' OR "NoiDung" ILIKE '[TEST_BB]%';

SELECT id, user_id, scope, reason, is_active
FROM user_spam_penalties
WHERE reason ILIKE '[TEST_BB]%'
   OR user_id IN (SELECT "MaNguoiDung" FROM "NguoiDung" WHERE "TenDangNhap" = 'test_bb_user');


-- =============================================================================
-- BƯỚC 2: SAU KHI XÁC NHẬN KẾT QUẢ BƯỚC 1 ĐÚNG, BÔI ĐEN VÀ CHẠY KHỐI TRANSACTION DƯỚI ĐÂY
-- (Để thử nghiệm trước mà chưa ghi thật, đổi COMMIT; ở dòng cuối thành ROLLBACK;)
-- =============================================================================
/*
BEGIN;

-- 2.1. Dọn nhóm chat & tin nhắn [TEST_BB] (bao gồm "[TEST_BB] Nhóm QA")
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

-- 2.2. Dọn phiếu sự cố SC-2026-0490 và mọi phiếu [TEST_BB] (gỡ FK nullable trước)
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

-- 2.3. Dọn lệnh phạt spam, thông báo, phiếu đặt phòng, vé khách, chợ đồ cũ [TEST_BB]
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
   OR "MaNguoiDung" IN (SELECT "MaNguoiDung" FROM "NguoiDung" WHERE "TenDangNhap" = 'test_bb_user');

DELETE FROM guest_passes
WHERE guest_name ILIKE '[TEST_BB]%';

DELETE FROM "VeKhachVangLai"
WHERE "TenKhach" ILIKE '[TEST_BB]%';

DELETE FROM "ChoDoCuTin"
WHERE "TieuDe" ILIKE '[TEST_BB]%';

-- 2.4. Dọn phòng thử nghiệm P.BB9 (chỉ khi không có hợp đồng thật gắn vào)
DELETE FROM "PhongMedia"
WHERE "MaPhong" IN (SELECT "MaPhong" FROM "Phong" WHERE "KyHieuPhong" = 'P.BB9');

DELETE FROM "Phong"
WHERE "KyHieuPhong" = 'P.BB9'
  AND "KyHieuPhong" <> 'P.305'
  AND NOT EXISTS (SELECT 1 FROM "HopDong" h WHERE h."MaPhong" = "Phong"."MaPhong");

-- 2.5. Dọn tài khoản thử nghiệm test_bb_user (bảo vệ tuyệt đối tài khoản demo gốc)
DELETE FROM friendships
WHERE requester_id IN (SELECT "MaNguoiDung" FROM "NguoiDung" WHERE "TenDangNhap" = 'test_bb_user')
   OR addressee_id IN (SELECT "MaNguoiDung" FROM "NguoiDung" WHERE "TenDangNhap" = 'test_bb_user');

DELETE FROM ai_copilot_messages
WHERE user_id IN (SELECT "MaNguoiDung" FROM "NguoiDung" WHERE "TenDangNhap" = 'test_bb_user');

DELETE FROM "CuDan"
WHERE "MaNguoiDung" IN (
    SELECT "MaNguoiDung" FROM "NguoiDung"
    WHERE ("TenDangNhap" = 'test_bb_user' OR "HoTen" ILIKE '[TEST_BB]%')
      AND "TenDangNhap" NOT IN ('admin', 'quanly', 'ktv_hung', '2380600133')
);

DELETE FROM "NguoiDung"
WHERE ("TenDangNhap" = 'test_bb_user' OR "HoTen" ILIKE '[TEST_BB]%')
  AND "TenDangNhap" NOT IN ('admin', 'quanly', 'ktv_hung', '2380600133');

COMMIT;
*/
