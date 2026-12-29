/// Cấu hình tách cổng SmartStay (không xóa mã nguồn — có thể phục hồi nhanh bất kỳ lúc nào).
///
/// - Mặc định `true`: Ứng dụng & Web Flutter chỉ dành riêng cho **Cư dân** (`CuDan`),
///   ẩn hoàn toàn tùy chọn/demo/đăng ký Ban Quản lý & Kỹ thuật viên và giấu hoàn toàn
///   đường dẫn Web Admin khỏi giao diện người dùng.
/// - Muốn bật lại chế độ đa vai trò trên Flutter: truyền
///   `--dart-define=RESIDENT_ONLY_PORTAL=false` khi build hoặc đổi `defaultValue` thành `false`.
class SmartStayPortalConfig {
  SmartStayPortalConfig._();

  static const bool residentOnlyPortal = bool.fromEnvironment(
    'RESIDENT_ONLY_PORTAL',
    defaultValue: true,
  );
}
