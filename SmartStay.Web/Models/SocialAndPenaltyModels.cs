using System;
using System.Collections.Generic;

namespace SmartStay.Web.Models;

public class Friendship
{
    public long Id { get; set; }
    public int RequesterId { get; set; }
    public int AddresseeId { get; set; }
    public string Status { get; set; } = "pending"; // pending | accepted | rejected | blocked
    public int? BlockedById { get; set; }
    public DateTime CreatedAt { get; set; } = DateTime.UtcNow;
    public DateTime UpdatedAt { get; set; } = DateTime.UtcNow;

    public virtual NguoiDung? Requester { get; set; }
    public virtual NguoiDung? Addressee { get; set; }
}

public class ChatRoom
{
    public long Id { get; set; }
    public string RoomType { get; set; } = "direct"; // direct | group
    public string? Name { get; set; }
    public string? AvatarUrl { get; set; }
    public string? DirectKey { get; set; }
    public int CreatedBy { get; set; }
    public DateTime CreatedAt { get; set; } = DateTime.UtcNow;
    public DateTime UpdatedAt { get; set; } = DateTime.UtcNow;

    public virtual ICollection<ChatRoomMember> Members { get; set; } = new List<ChatRoomMember>();
    public virtual ICollection<ChatMessage> Messages { get; set; } = new List<ChatMessage>();
}

public class ChatRoomMember
{
    public long RoomId { get; set; }
    public int UserId { get; set; }
    public string Role { get; set; } = "member"; // owner | member
    public DateTime JoinedAt { get; set; } = DateTime.UtcNow;
    public DateTime? LastReadAt { get; set; }

    public virtual ChatRoom? Room { get; set; }
    public virtual NguoiDung? User { get; set; }
}

public class ChatMessage
{
    public long Id { get; set; }
    public long RoomId { get; set; }
    public int SenderId { get; set; }
    public string MessageType { get; set; } = "text"; // text | image | call | system
    public string? Content { get; set; }
    public string? MediaUrl { get; set; }
    public DateTime CreatedAt { get; set; } = DateTime.UtcNow;

    public virtual ChatRoom? Room { get; set; }
    public virtual NguoiDung? Sender { get; set; }
    public virtual ICollection<ChatMessageReaction> Reactions { get; set; } = new List<ChatMessageReaction>();
}

public class ChatMessageReaction
{
    public long Id { get; set; }
    public long MessageId { get; set; }
    public int UserId { get; set; }
    public string Emoji { get; set; } = string.Empty;
    public DateTime CreatedAt { get; set; } = DateTime.UtcNow;

    public virtual ChatMessage? Message { get; set; }
}

public class UserSpamPenalty
{
    public long Id { get; set; }
    public int UserId { get; set; }
    public string Scope { get; set; } = "all"; // chat | call | all
    public string DurationPreset { get; set; } = "1h"; // 1h | 6h | 24h | 3d | 7d | custom | permanent
    public int? CustomHours { get; set; }
    public bool IsPermanent { get; set; }
    public DateTime? LockedUntil { get; set; }
    public string Reason { get; set; } = string.Empty;
    public int IssuedBy { get; set; }
    public DateTime IssuedAt { get; set; } = DateTime.UtcNow;
    public DateTime? RevokedAt { get; set; }
    public int? RevokedBy { get; set; }
    public string? RevokeNote { get; set; }
    public int? IncidentId { get; set; }

    public virtual NguoiDung? User { get; set; }
    public virtual NguoiDung? IssuedByUser { get; set; }
    public virtual NguoiDung? RevokedByUser { get; set; }
}

public class SystemSetting
{
    public string SettingKey { get; set; } = string.Empty;
    public string SettingValue { get; set; } = string.Empty;
    public DateTime UpdatedAt { get; set; } = DateTime.UtcNow;
    public int? UpdatedBy { get; set; }
}
