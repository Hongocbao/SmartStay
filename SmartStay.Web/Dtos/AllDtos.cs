namespace SmartStay.Web.Dtos;

public class LoginRequestDto
{
    public string TenDangNhap { get; set; } = string.Empty;
    public string MatKhau { get; set; } = string.Empty;
}

public class ChangePasswordRequestDto
{
    public string MatKhauHienTai { get; set; } = string.Empty;
    public string MatKhauMoi { get; set; } = string.Empty;
}

public class RegisterRequestDto
{
    public string TenDangNhap { get; set; } = string.Empty;
    public string MatKhau { get; set; } = string.Empty;
    public string HoTen { get; set; } = string.Empty;
    public string SoDienThoai { get; set; } = string.Empty;
    public string Email { get; set; } = string.Empty;
    public string SoCanCuoc { get; set; } = string.Empty;
    public string? SoPhong { get; set; }
    public string? VaiTro { get; set; } = "CuDan";
    public string? LoaiNguoiDung { get; set; } = "SinhVien";
    public string? MaXacThucNoiBo { get; set; }
}

public class LoginResponseDto
{
    public string Token { get; set; } = string.Empty;
    public int MaNguoiDung { get; set; }
    public string TenDangNhap { get; set; } = string.Empty;
    public string HoTen { get; set; } = string.Empty;
    public string VaiTro { get; set; } = string.Empty;
    public string? SoPhong { get; set; }
    public bool CanDoiMatKhau { get; set; }
}

public class TinhBacThangRequestDto
{
    public int MaPhong { get; set; }
    public decimal ChiSoDienDau { get; set; }
    public decimal ChiSoDienCuoi { get; set; }
    public decimal ChiSoNuocDau { get; set; }
    public decimal ChiSoNuocCuoi { get; set; }
}

public class ChiTietBacThangItemDto
{
    public string TenDichVu { get; set; } = string.Empty;
    public int ThuTuBac { get; set; }
    public string MoTaBac { get; set; } = string.Empty;
    public decimal SoLuong { get; set; }
    public decimal DonGia { get; set; }
    public decimal ThanhTien { get; set; }
}

public class KetQuaTinhBacThangDto
{
    public decimal SanLuongDien { get; set; }
    public decimal TienDien { get; set; }
    public decimal SanLuongNuoc { get; set; }
    public decimal TienNuoc { get; set; }
    public decimal TienPhong { get; set; }
    public decimal TienDichVu { get; set; }
    public decimal TongTien { get; set; }
    public string UrlVietQr { get; set; } = string.Empty;
    public List<ChiTietBacThangItemDto> ChiTietBacThang { get; set; } = new();
}

public class TaoPhieuSuCoDto
{
    public int MaPhong { get; set; }
    public int MaDanhMuc { get; set; }
    public string TieuDe { get; set; } = string.Empty;
    public string MoTa { get; set; } = string.Empty;
    public string MucDoUuTien { get; set; } = "Trung bình";
    public string? DuongDanAnh { get; set; }
}

public class DoiTrangThaiSuCoDto
{
    public string TrangThaiMoi { get; set; } = string.Empty;
    public int? MaNhanVienKyThuat { get; set; }
    public decimal ChiPhiVatTu { get; set; } = 0;
    public string? GhiChu { get; set; }
}

public class GuiTraoDoiDto
{
    public string NoiDung { get; set; } = string.Empty;
}

public class DanhGiaSuCoDto
{
    public int SoSao { get; set; }
    public string? NhanXet { get; set; }
}

public class XacNhanThanhToanDto
{
    public decimal SoTien { get; set; }
    public string? DuongDanBienLai { get; set; }
    public string? MaGiaoDich { get; set; }
    public string? GhiChu { get; set; }
    public string? PhuongThucThanhToan { get; set; }
    public string? PaymentMethod { get; set; }
}

public class DuyetThanhToanDto
{
    public decimal? SoTienThucNhan { get; set; }
    public string? GhiChu { get; set; }
    public string? PhuongThucThanhToan { get; set; }
    public string? PaymentMethod { get; set; }
}

public class TuChoiThanhToanDto
{
    public string? LyDo { get; set; }
}

public class BatchMeterRowDto
{
    public string KyHieuPhong { get; set; } = string.Empty;
    public decimal ChiSoDienCu { get; set; }
    public decimal ChiSoDienMoi { get; set; }
    public decimal ChiSoNuocCu { get; set; }
    public decimal ChiSoNuocMoi { get; set; }
    public decimal TienDichVuCoDinh { get; set; } = 300_000m;
}

public class BatchGenerateInvoicesDto
{
    public int? Thang { get; set; }
    public int? Nam { get; set; }
    public List<BatchMeterRowDto>? Rows { get; set; }
}

public class TroLyChatRequestDto
{
    public string TinNhan { get; set; } = string.Empty;
    public int? MaPhong { get; set; }
    public string? VaiTro { get; set; }
    public string? SoPhong { get; set; }
    public string? ImageBase64 { get; set; }
}
