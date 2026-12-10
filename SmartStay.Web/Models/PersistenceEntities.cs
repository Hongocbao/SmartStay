using System;

namespace SmartStay.Web.Models;

/// <summary>Sổ theo dõi chỉ số điện nước cá nhân (Riêng tư tuyệt đối theo UserId, KHÔNG gửi Admin).</summary>
public sealed class PersonalMeterLog
{
    public long Id { get; set; }
    public int UserId { get; set; }
    public string RoomCode { get; set; } = string.Empty;
    public string Mode { get; set; } = "both"; // electric | water | both
    public double ElectricOld { get; set; }
    public double ElectricNew { get; set; }
    public double WaterOld { get; set; }
    public double WaterNew { get; set; }
    public double ElectricUsed { get; set; }
    public double WaterUsed { get; set; }
    public double EstimatedCost { get; set; }
    public string ConsumptionSummary { get; set; } = string.Empty;
    public string? Note { get; set; }
    public string Source { get; set; } = "Web/App";
    public bool IsLogEntry { get; set; } = true;
    public DateTime CreatedAt { get; set; } = DateTime.UtcNow;
}

/// <summary>Lịch sử hội thoại AI Copilot bền vững theo (UserId, Role).</summary>
public sealed class AiCopilotMessage
{
    public long Id { get; set; }
    public int UserId { get; set; }
    public string Role { get; set; } = "CuDan";
    public string Sender { get; set; } = "user"; // user | assistant
    public string Content { get; set; } = string.Empty;
    public DateTime CreatedAt { get; set; } = DateTime.UtcNow;
}

/// <summary>Trạng thái chia tiền phòng ở ghép & tiến độ nộp từng thành viên.</summary>
public sealed class RoomSplitBill
{
    public long Id { get; set; }
    public string RoomCode { get; set; } = string.Empty;
    public string BillingPeriod { get; set; } = string.Empty;
    public string InvoiceCode { get; set; } = string.Empty;
    public string SplitMethod { get; set; } = "equal"; // equal | days | custom
    public decimal TotalAmount { get; set; }
    public decimal FixedCost { get; set; }
    public decimal UtilityCost { get; set; }
    public string MembersJson { get; set; } = "[]";
    public int UpdatedByUserId { get; set; }
    public DateTime UpdatedAt { get; set; } = DateTime.UtcNow;
}

/// <summary>Sự kiện cộng đồng nội khu SmartStay.</summary>
public sealed class CommunityEvent
{
    public long Id { get; set; }
    public string Title { get; set; } = string.Empty;
    public string Description { get; set; } = string.Empty;
    public string Location { get; set; } = string.Empty;
    public DateTime StartTime { get; set; } = DateTime.UtcNow.AddDays(5);
    public DateTime EndTime { get; set; } = DateTime.UtcNow.AddDays(5).AddHours(3);
    public DateTime RegistrationDeadline { get; set; } = DateTime.UtcNow.AddDays(4);
    public int MaxParticipants { get; set; } = 60;
    public int CreatedByUserId { get; set; }
    public DateTime CreatedAt { get; set; } = DateTime.UtcNow;
}

/// <summary>Lượt đăng ký tham gia sự kiện cộng đồng (RSVP).</summary>
public sealed class CommunityEventRsvp
{
    public long Id { get; set; }
    public long EventId { get; set; }
    public int UserId { get; set; }
    public DateTime RegisteredAt { get; set; } = DateTime.UtcNow;
}

/// <summary>Vé khách vãng lai (Guest Pass QR) gắn chính chủ cư dân.</summary>
public sealed class GuestPassRecord
{
    public long Id { get; set; }
    public string PassCode { get; set; } = string.Empty;
    public int UserId { get; set; }
    public string RoomCode { get; set; } = string.Empty;
    public string GuestName { get; set; } = string.Empty;
    public string GuestPhone { get; set; } = string.Empty;
    public string PinCode { get; set; } = string.Empty;
    public string DurationLabel { get; set; } = "2 giờ";
    public bool SingleUse { get; set; }
    public string Status { get; set; } = "Active"; // Active | Used | Revoked
    public DateTime CreatedAt { get; set; } = DateTime.UtcNow;
    public DateTime? UsedAt { get; set; }
    public DateTime? RevokedAt { get; set; }
}

/// <summary>Nhật ký mở khóa thông minh IoT từ xa.</summary>
public sealed class IotAccessLog
{
    public long Id { get; set; }
    public string RoomCode { get; set; } = string.Empty;
    public int UserId { get; set; }
    public string ActorName { get; set; } = string.Empty;
    public string Method { get; set; } = "Mở từ xa qua App/Web";
    public bool IsSuccess { get; set; } = true;
    public string? Note { get; set; }
    public DateTime CreatedAt { get; set; } = DateTime.UtcNow;
}

/// <summary>Biên bản thanh lý Check-out hợp đồng thuê phòng.</summary>
public sealed class CheckoutSettlement
{
    public long Id { get; set; }
    public string SettlementCode { get; set; } = string.Empty;
    public int? ContractId { get; set; }
    public int? RoomId { get; set; }
    public string RoomCode { get; set; } = string.Empty;
    public string ResidentName { get; set; } = string.Empty;
    public string ContractCode { get; set; } = string.Empty;
    public decimal InitialDeposit { get; set; }
    public decimal UnpaidDebt { get; set; }
    public decimal DamageDeduction { get; set; }
    public decimal FinalRefund { get; set; }
    public string InspectorName { get; set; } = string.Empty;
    public string? Note { get; set; }
    public DateTime CreatedAt { get; set; } = DateTime.UtcNow;
}
