using System;

namespace SmartStay.Web.Models;

public static class IncidentSeverity
{
    public const string Normal = "Normal";
    public const string Urgent = "Urgent";
    public const string Critical = "Critical";

    public static readonly string[] All = { Normal, Urgent, Critical };

    public static string Normalize(string? raw)
    {
        var v = (raw ?? string.Empty).Trim().ToLowerInvariant();
        if (v is "critical" or "khẩn cấp" or "khan cap" or "khan") return Critical;
        if (v is "urgent" or "cao" or "high") return Urgent;
        return Normal;
    }

    public static string ToLegacyPriority(string normalized) => normalized switch
    {
        Critical => "Khẩn cấp",
        Urgent => "Cao",
        _ => "Trung bình"
    };
}

public static class IncidentStatus
{
    public const string Open = "Open";
    public const string InProgress = "InProgress";
    public const string Resolved = "Resolved";
    public const string Rejected = "Rejected";
    public const string Spam = "Spam";

    public static readonly string[] All = { Open, InProgress, Resolved, Rejected, Spam };

    public static string Normalize(string? raw)
    {
        var v = (raw ?? string.Empty).Trim().ToLowerInvariant();
        if (v is "spam") return Spam;
        if (v is "rejected" or "từ chối" or "tu choi" or "falsealarm") return Rejected;
        if (v is "resolved" or "hoàn thành" or "hoan thanh" or "done") return Resolved;
        if (v is "inprogress" or "đang xử lý" or "dang xu ly" or "đã tiếp nhận" or "da tiep nhan" or "đang sửa") return InProgress;
        return Open;
    }

    public static string ToLegacyStatus(string normalized) => normalized switch
    {
        InProgress => "Đang xử lý",
        Resolved => "Hoàn thành",
        Rejected => "Từ chối",
        Spam => "Spam",
        _ => "Chờ xử lý"
    };

    public static bool CanInitiateCall(string normalized)
        => normalized == Open || normalized == InProgress;
}

public static class CallContextType
{
    public const string SocialChat = "social_chat";
    public const string Incident = "incident";
    public const string Booking = "booking";

    public static string Normalize(string? rawContextType, string? rawPurpose = null, int? incidentId = null, long? socialRoomId = null)
    {
        var c = (rawContextType ?? string.Empty).Trim().ToLowerInvariant();
        if (c is "social_chat" or "socialchat" or "social" or "chat") return SocialChat;
        if (c is "booking" or "rentalinquiry" or "rental" or "inquiry") return Booking;
        if (c is "incident" or "maintenance" or "suco" or "su_co") return Incident;

        if (socialRoomId.HasValue && socialRoomId.Value > 0) return SocialChat;

        var p = CallPurpose.Normalize(rawPurpose, incidentId);
        return p switch
        {
            CallPurpose.SocialChat => SocialChat,
            CallPurpose.RentalInquiry => Booking,
            _ => Incident
        };
    }

    public static string ToCallPurpose(string contextType) => contextType switch
    {
        SocialChat => CallPurpose.SocialChat,
        Booking => CallPurpose.RentalInquiry,
        _ => CallPurpose.Maintenance
    };
}

public static class CallPurpose
{
    public const string Maintenance = "Maintenance";
    public const string RentalInquiry = "RentalInquiry";
    public const string SocialChat = "SocialChat";

    public static string Normalize(string? raw, int? incidentId)
    {
        var v = (raw ?? string.Empty).Trim().ToLowerInvariant();
        if (v is "socialchat" or "social" or "chat" or "direct")
            return SocialChat;
        if (v is "rentalinquiry" or "rental" or "inquiry" or "tu_van" or "tuvan" or "prospect" or "booking")
            return RentalInquiry;
        if (v is "maintenance" or "incident" or "suco" or "su_co")
            return Maintenance;
        return incidentId.HasValue && incidentId.Value > 0 ? Maintenance : RentalInquiry;
    }
}

public static class CallPriority
{
    public const string PriorityResident = "PriorityResident";
    public const string StandardInquiry = "StandardInquiry";
}

public static class CallSessionStatus
{
    public const string Ringing = "Ringing";
    public const string Connected = "Connected";
    public const string Rejected = "Rejected";
    public const string Ended = "Ended";
    public const string Cancelled = "Cancelled";
    public const string Missed = "Missed";
    public const string TerminatedByMod = "TerminatedByMod";

    public static bool IsActive(string status)
        => status == Ringing || status == Connected;
}

public static class IncidentCallAuditActions
{
    public const string IncidentCreated = "INCIDENT_CREATED";
    public const string IncidentCreateRateLimited = "INCIDENT_CREATE_RATE_LIMITED";
    public const string IncidentIdorDenied = "INCIDENT_IDOR_DENIED";
    public const string IncidentStatusUpdated = "INCIDENT_STATUS_UPDATED";
    public const string IncidentMarkedSpam = "INCIDENT_MARKED_SPAM";

    public const string CallAllowed = "CALL_ALLOWED";
    public const string CallDeniedForbidden = "CALL_DENIED_FORBIDDEN";
    public const string CallDeniedRestricted = "CALL_DENIED_RESTRICTED";
    public const string CallDeniedCooldown = "CALL_DENIED_COOLDOWN";
    public const string CallDeniedRateLimit = "CALL_DENIED_RATE_LIMIT";
    public const string CallDeniedDuplicateSession = "CALL_DENIED_DUPLICATE_SESSION";
    public const string CallDeniedInvalidIncident = "CALL_DENIED_INVALID_INCIDENT";

    public const string CallAccepted = "CALL_ACCEPTED";
    public const string CallRejected = "CALL_REJECTED";
    public const string CallConnected = "CALL_CONNECTED";
    public const string CallEnded = "CALL_ENDED";
    public const string CallSignalRejected = "CALL_SIGNAL_REJECTED";

    public const string UserCallAutoBlocked = "USER_CALL_AUTO_BLOCKED";
    public const string UserCallRestricted = "USER_CALL_RESTRICTED";
    public const string UserCallUnrestricted = "USER_CALL_UNRESTRICTED";
}

/// <summary>
/// Hồ sơ bảo mật và phân loại chuẩn hóa 1-1 cho mỗi phiếu sự cố (PhieuSuCo).
/// </summary>
public class HoSoSuCoBaoMat
{
    public int MaPhieuSuCo { get; set; }
    public int MaToaNha { get; set; }
    public string MucDoNghiemTrong { get; set; } = IncidentSeverity.Normal;
    public string TrangThaiChuan { get; set; } = IncidentStatus.Open;
    public bool LaBaoGia { get; set; }
    public int? DanhDauSpamBoi { get; set; }
    public string? LyDoDanhDau { get; set; }
    public DateTime? ThoiDiemDanhDau { get; set; }
    public DateTime CapNhatLuc { get; set; } = DateTime.UtcNow;

    public virtual PhieuSuCo MaPhieuSuCoNavigation { get; set; } = null!;
    public virtual ToaNha MaToaNhaNavigation { get; set; } = null!;
    public virtual NguoiDung? DanhDauSpamBoiNavigation { get; set; }
}

/// <summary>
/// Phiên kết nối gọi thoại / video gắn với một sự cố bảo trì hoặc yêu cầu tư vấn thuê phòng,
/// được server cấp Session ID và Channel Token bí mật.
/// </summary>
public class PhienGoiSuCo
{
    public string MaPhienGoi { get; set; } = string.Empty;
    public int? MaPhieuSuCo { get; set; }
    public int MaToaNha { get; set; }
    public int MaPhong { get; set; }
    public int MaNguoiKhoiTao { get; set; }
    public int? MaNguoiTiepNhan { get; set; }
    public int? MaNguoiNhan { get; set; }
    public long? MaPhongChat { get; set; }
    public string ContextType { get; set; } = CallContextType.Incident;
    public string ContextId { get; set; } = string.Empty;
    public int? CallerId { get; set; }
    public string ParticipantIds { get; set; } = "[]";
    public string VaiTroMucTieu { get; set; } = "QuanLy";
    public string LoaiCuocGoi { get; set; } = "Video";
    public string LoaiYeuCau { get; set; } = CallPurpose.Maintenance;
    public string MucDoUuTienGoi { get; set; } = CallPriority.PriorityResident;
    public string ChannelToken { get; set; } = string.Empty;
    public string ChannelGroupHash { get; set; } = string.Empty;
    public string TrangThai { get; set; } = CallSessionStatus.Ringing;
    public DateTime KhoiTaoLuc { get; set; } = DateTime.UtcNow;
    public DateTime? KetNoiLuc { get; set; }
    public DateTime? KetThucLuc { get; set; }
    public int ThoiLuongGiay { get; set; }
    public string? LyDoKetThuc { get; set; }
    public string? DiaChiIpKhoiTao { get; set; }

    public virtual PhieuSuCo? MaPhieuSuCoNavigation { get; set; }
    public virtual ToaNha MaToaNhaNavigation { get; set; } = null!;
    public virtual Phong MaPhongNavigation { get; set; } = null!;
    public virtual NguoiDung MaNguoiKhoiTaoNavigation { get; set; } = null!;
    public virtual NguoiDung? MaNguoiTiepNhanNavigation { get; set; }
}

/// <summary>Tín hiệu WebRTC đã xác thực, được lưu để Flutter có thể poll an toàn qua API.</summary>
public class PhienGoiTinHieu
{
    public long MaTinHieu { get; set; }
    public string MaPhienGoi { get; set; } = string.Empty;
    public int MaNguoiGui { get; set; }
    public string LoaiTinHieu { get; set; } = string.Empty;
    public string PayloadJson { get; set; } = "{}";
    public DateTime TaoLuc { get; set; } = DateTime.UtcNow;

    public virtual PhienGoiSuCo MaPhienGoiNavigation { get; set; } = null!;
    public virtual NguoiDung MaNguoiGuiNavigation { get; set; } = null!;
}

/// <summary>DB-backed active-call slot; one row per user serializes caller/receiver roles across workers.</summary>
public class NguoiDungTrongPhienGoiHoatDong
{
    public int MaNguoiDung { get; set; }
    public string MaPhienGoi { get; set; } = string.Empty;
    public DateTime TaoLuc { get; set; } = DateTime.UtcNow;
}

public class GioiHanTinHieuCuocGoi
{
    public int MaNguoiDung { get; set; }
    public DateTime BatDauCuaSoUtc { get; set; }
    public int SoLuong { get; set; }
}

/// <summary>
/// Quản lý trạng thái hạn chế quyền gọi, đếm vi phạm spam và phạm vi tòa nhà trực ban của tài khoản.
/// </summary>
public class TrangThaiHanCheCuocGoi
{
    public int MaNguoiDung { get; set; }
    public int? MaToaNhaQuanLy { get; set; }
    public int SoLanViPham { get; set; }
    public int SoLanCanhBao { get; set; }
    public bool BiHanCheGoi { get; set; }
    public DateTime? ChanGoiDen { get; set; }
    public bool CanRaSoat { get; set; }
    public string? LyDoHanChe { get; set; }
    public DateTime? LanViPhamCuoi { get; set; }
    public int? CapNhatBoi { get; set; }
    public DateTime CapNhatLuc { get; set; } = DateTime.UtcNow;

    public virtual NguoiDung MaNguoiDungNavigation { get; set; } = null!;
    public virtual ToaNha? MaToaNhaQuanLyNavigation { get; set; }
    public virtual NguoiDung? CapNhatBoiNavigation { get; set; }
}
