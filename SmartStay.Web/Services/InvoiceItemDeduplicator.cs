using SmartStay.Web.Models;

namespace SmartStay.Web.Services;

/// <summary>
/// Khử trùng phòng thủ các dòng ChiTietHoaDon bị nhân đôi trong CSDL (cùng nội dung/loại/số lượng/đơn giá/thành tiền nhưng khác MaChiTiet PK)
/// để tránh cộng gấp đôi Tiền phòng, Dịch vụ, Điện, Nước trên API Hóa đơn, Chia tiền phòng và Trợ lý AI.
/// </summary>
public static class InvoiceItemDeduplicator
{
    public static decimal CalcItemTotal(ChiTietHoaDon item) =>
        item.ThanhTien ?? (item.SoLuong * item.DonGia);

    public static List<ChiTietHoaDon> Deduplicate(IEnumerable<ChiTietHoaDon>? items)
    {
        if (items == null) return new List<ChiTietHoaDon>();

        // Bước 1: Khử trùng theo khóa chính MaChiTiet (trường hợp JOIN lặp dòng)
        var uniqueByPk = items
            .GroupBy(i => i.MaChiTiet)
            .Select(g => g.First())
            .OrderBy(i => i.MaChiTiet)
            .ToList();

        // Bước 2: Khử trùng theo chữ ký nghiệp vụ (LoaiKhoanThu, MoTa, SoLuong, DonGia, ThanhTien)
        // giữ lại dòng có MaChiTiet nhỏ nhất để bảo vệ số liệu ngay cả khi bảng ChiTietHoaDon còn dữ liệu seed bị lặp.
        return uniqueByPk
            .GroupBy(i => (
                Type: (i.LoaiKhoanThu ?? string.Empty).Trim().ToUpperInvariant(),
                Desc: NormalizeSpaces(i.MoTa),
                Qty: Math.Round(i.SoLuong, 4),
                UnitPrice: Math.Round(i.DonGia, 2),
                Total: Math.Round(CalcItemTotal(i), 2),
                IncidentId: i.MaPhieuSuCo ?? 0))
            .Select(g => g.OrderBy(x => x.MaChiTiet).First())
            .OrderBy(i => i.MaChiTiet)
            .ToList();
    }

    private static string NormalizeSpaces(string? raw)
    {
        if (string.IsNullOrWhiteSpace(raw)) return string.Empty;
        return string.Join(' ', raw.Trim().Split((char[]?)null, StringSplitOptions.RemoveEmptyEntries))
            .ToUpperInvariant();
    }
}
