using System;
using System.ComponentModel.DataAnnotations;

namespace SmartStay.Web.Dtos;

public class CreateIncidentRequestDto
{
    [Required(ErrorMessage = "Tiêu đề sự cố là bắt buộc.")]
    [StringLength(150, MinimumLength = 3, ErrorMessage = "Tiêu đề phải từ 3 đến 150 ký tự.")]
    public string Title { get; set; } = string.Empty;

    [Required(ErrorMessage = "Mô tả sự cố là bắt buộc.")]
    [StringLength(1000, MinimumLength = 5, ErrorMessage = "Mô tả phải từ 5 đến 1000 ký tự.")]
    public string Description { get; set; } = string.Empty;

    /// <summary>Mức độ: Normal | Urgent | Critical</summary>
    [StringLength(20)]
    public string Severity { get; set; } = "Normal";

    public int? CategoryId { get; set; }

    /// <summary>Phạm vi phòng (chỉ dùng cho Quản lý/Admin hoặc phải khớp phòng hợp đồng của cư dân)</summary>
    public int? RoomId { get; set; }

    /// <summary>Phạm vi tòa nhà (kiểm tra khớp phạm vi, chống IDOR)</summary>
    public int? BuildingId { get; set; }

    [StringLength(500)]
    public string? ImageUrl { get; set; }

    [StringLength(500)]
    public string? VideoUrl { get; set; }
}

public class UpdateIncidentStatusRequestDto
{
    /// <summary>Open | InProgress | Resolved | Rejected | Spam</summary>
    [Required(ErrorMessage = "Trạng thái mới là bắt buộc.")]
    [StringLength(20)]
    public string Status { get; set; } = string.Empty;

    public bool IsFalseAlarm { get; set; }

    [StringLength(300)]
    public string? Reason { get; set; }

    public int? AssignedTechnicianId { get; set; }

    public decimal? MaterialCost { get; set; }

    /// <summary>Tùy chọn phạt tài khoản báo cáo khi đánh dấu Spam/FalseAlarm</summary>
    public bool PenalizeReporter { get; set; } = true;

    /// <summary>Nếu > 0, khóa quyền gọi ngay cho người tạo sự cố trong X phút</summary>
    [Range(0, 43200)]
    public int BlockReporterMinutes { get; set; } = 0;
}

public class InitiateCallRequestDto
{
    /// <summary>Bắt buộc khi CallPurpose = Maintenance; để trống khi CallPurpose = RentalInquiry.</summary>
    public int? IncidentId { get; set; }

    /// <summary>Maintenance | RentalInquiry | SocialChat</summary>
    [StringLength(32)]
    public string CallPurpose { get; set; } = "Maintenance";

    /// <summary>Ngữ cảnh tách biệt chuẩn hóa: social_chat | incident | booking</summary>
    [StringLength(24)]
    public string? ContextType { get; set; }

    /// <summary>Định danh ngữ cảnh tương ứng: room_id | incident_id | booking_id (VD: DKP-...)</summary>
    [StringLength(64)]
    public string? ContextId { get; set; }

    /// <summary>Mã phòng quan tâm (tùy chọn cho cuộc gọi tư vấn thuê phòng).</summary>
    public int? RoomId { get; set; }

    /// <summary>Mã tòa nhà quan tâm (tùy chọn cho cuộc gọi tư vấn thuê phòng).</summary>
    public int? BuildingId { get; set; }

    /// <summary>Mã người dùng đích (khi gọi trực tiếp trong Chat cư dân hoặc Admin gọi phiếu đăng ký DKP-...).</summary>
    public int? TargetUserId { get; set; }

    /// <summary>Mã phòng chat 1-1 / nhóm (khi CallPurpose = SocialChat).</summary>
    public long? SocialRoomId { get; set; }

    /// <summary>Audio | Video</summary>
    [StringLength(20)]
    public string CallMode { get; set; } = "Video";

    /// <summary>QuanLy | KyThuat | Admin | CuDan</summary>
    [StringLength(32)]
    public string TargetRole { get; set; } = "QuanLy";

    [StringLength(250)]
    public string? Note { get; set; }
}

public class CallDecisionRequestDto
{
    [StringLength(250)]
    public string? Reason { get; set; }
}

public class ManageCallRestrictionRequestDto
{
    public bool IsCallRestricted { get; set; }

    /// <summary>Số phút chặn kể từ hiện tại (null hoặc 0 nếu dùng BlockedUntilUtc hoặc mở khóa)</summary>
    [Range(0, 525600)]
    public int? BlockMinutes { get; set; }

    public DateTime? BlockedUntilUtc { get; set; }

    public bool ResetViolations { get; set; }

    public bool ClearFlag { get; set; }

    [StringLength(300)]
    public string? Reason { get; set; }

    /// <summary>Phạm vi tòa nhà trực ban nếu user là QuanLy/KyThuat (null = không thay đổi hoặc toàn khu)</summary>
    public int? ManagedBuildingId { get; set; }

    public bool UpdateManagedBuilding { get; set; }
}

public class SecureHubSignalDto
{
    [Required]
    [StringLength(64)]
    public string SessionId { get; set; } = string.Empty;

    [Required]
    [StringLength(128)]
    public string ChannelToken { get; set; } = string.Empty;

    [Required]
    [StringLength(32)]
    public string SignalType { get; set; } = string.Empty;

    public object? Payload { get; set; }
}

public class IncidentSummaryDto
{
    public int IncidentId { get; set; }
    public string TicketCode { get; set; } = string.Empty;
    public int BuildingId { get; set; }
    public string BuildingName { get; set; } = string.Empty;
    public int RoomId { get; set; }
    public string RoomCode { get; set; } = string.Empty;
    public int ResidentId { get; set; }
    public int? ReporterUserId { get; set; }
    public string ReporterName { get; set; } = string.Empty;
    public string CategoryName { get; set; } = string.Empty;
    public string Title { get; set; } = string.Empty;
    public string Description { get; set; } = string.Empty;
    public string Severity { get; set; } = "Normal";
    public string Status { get; set; } = "Open";
    public string LegacyStatus { get; set; } = "Chờ xử lý";
    public bool IsFalseAlarm { get; set; }
    public string? Reason { get; set; }
    public DateTime CreatedAtUtc { get; set; }
    public bool HasActiveCall { get; set; }
    public string? ActiveCallSessionId { get; set; }
    public int? AssignedTechnicianId { get; set; }
    public string? AssignedTechnicianName { get; set; }
    public decimal? MaterialCost { get; set; }
    public List<IncidentMediaDto> MediaItems { get; set; } = new();
}

public class IncidentMediaDto
{
    public int MediaId { get; set; }
    public string Url { get; set; } = string.Empty;
    public string MediaType { get; set; } = string.Empty;
    public string Category { get; set; } = string.Empty;
    public DateTime UploadedAtUtc { get; set; }
}

public class CallSessionDto
{
    public string SessionId { get; set; } = string.Empty;
    public int? IncidentId { get; set; }
    public string TicketCode { get; set; } = string.Empty;
    public string CallPurpose { get; set; } = "Maintenance";
    public string ContextType { get; set; } = "incident";
    public string ContextId { get; set; } = string.Empty;
    public int CallerId { get; set; }
    public List<int> ParticipantIds { get; set; } = new();
    public string CallPriority { get; set; } = "PriorityResident";
    public int BuildingId { get; set; }
    public int RoomId { get; set; }
    public string RoomCode { get; set; } = string.Empty;
    public int InitiatorUserId { get; set; }
    public string InitiatorName { get; set; } = string.Empty;
    public string InitiatorRole { get; set; } = "CuDan";
    public int? ReceiverUserId { get; set; }
    public string? ReceiverName { get; set; }
    public int? TargetUserId { get; set; }
    public long? SocialRoomId { get; set; }
    public string TargetRole { get; set; } = "QuanLy";
    public string CallMode { get; set; } = "Video";
    public string Status { get; set; } = "Ringing";
    public string? ChannelToken { get; set; }
    public string? SecureChannelGroup { get; set; }
    public DateTime InitiatedAtUtc { get; set; }
    public DateTime? ConnectedAtUtc { get; set; }
    public DateTime? EndedAtUtc { get; set; }
    public int DurationSeconds { get; set; }
    public string? EndReason { get; set; }
}

public class CallHistoryItemDto
{
    public string MaCuocGoi { get; set; } = string.Empty;
    public string ContextType { get; set; } = "incident";
    public string ContextId { get; set; } = string.Empty;
    public int? CallerId { get; set; }
    public List<int> ParticipantIds { get; set; } = new();
    public string NguoiGoi { get; set; } = string.Empty;
    public string VaiTroNguoiGoi { get; set; } = "CuDan";
    public string NguoiNhan { get; set; } = string.Empty;
    public string VaiTroNguoiNhan { get; set; } = "QuanLy";
    public string LoaiCuocGoi { get; set; } = "Video";
    public string NoiDungTraoDoi { get; set; } = string.Empty;
    public int ThoiLuongGiay { get; set; }
    public string TrangThai { get; set; } = "Đã kết nối";
    public DateTime ThoiDiem { get; set; }
}

public class ServiceOperationResult<T>
{
    public bool Success { get; set; }
    public int HttpStatus { get; set; } = 200;
    public string ErrorCode { get; set; } = string.Empty;
    public string Message { get; set; } = string.Empty;
    public T? Data { get; set; }
    public int? RetryAfterSeconds { get; set; }
    public DateTime? BlockedUntilUtc { get; set; }
    public int? WarningCount { get; set; }
    public int? ViolationThreshold { get; set; }
    public string? ActiveSessionId { get; set; }

    public static ServiceOperationResult<T> Ok(T data, string message = "Thành công", int status = 200) => new()
    {
        Success = true,
        HttpStatus = status,
        Message = message,
        Data = data
    };

    public static ServiceOperationResult<T> Fail(
        int httpStatus,
        string errorCode,
        string message,
        int? retryAfterSeconds = null,
        DateTime? blockedUntilUtc = null,
        int? warningCount = null,
        int? violationThreshold = null,
        string? activeSessionId = null) => new()
    {
        Success = false,
        HttpStatus = httpStatus,
        ErrorCode = errorCode,
        Message = message,
        RetryAfterSeconds = retryAfterSeconds,
        BlockedUntilUtc = blockedUntilUtc,
        WarningCount = warningCount,
        ViolationThreshold = violationThreshold,
        ActiveSessionId = activeSessionId
    };
}
