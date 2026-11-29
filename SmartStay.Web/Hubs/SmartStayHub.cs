using System.Collections.Concurrent;
using System.Text.Json;
using System.Security.Cryptography;
using System.Text;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.SignalR;
using SmartStay.Web.Dtos;
using SmartStay.Web.Models;
using SmartStay.Web.Services;

namespace SmartStay.Web.Hubs;

public class CallPresenceEntry
{
    public string ClientId { get; set; } = string.Empty;
    public int UserId { get; set; }
    public string ConnectionId { get; set; } = string.Empty;
    public string Role { get; set; } = "CuDan";
    public string DisplayName { get; set; } = "Người dùng";
    public string RoomCode { get; set; } = string.Empty;
    public DateTime LastSeenUtc { get; set; } = DateTime.UtcNow;
}

public class CallSignalPacket
{
    public long Seq { get; set; }
    public string CallId { get; set; } = string.Empty;
    public string SignalType { get; set; } = string.Empty; // initiate_call, call_accepted, call_rejected, call_ended, webrtc_offer, webrtc_answer, webrtc_ice
    public string FromClientId { get; set; } = string.Empty;
    public int FromUserId { get; set; }
    public string FromName { get; set; } = string.Empty;
    public string FromRole { get; set; } = "CuDan";
    public string FromRoom { get; set; } = string.Empty;
    public string TargetClientId { get; set; } = string.Empty;
    public string TargetRole { get; set; } = string.Empty;
    public string TargetName { get; set; } = string.Empty;
    public string CallMode { get; set; } = "Video";
    public object? Payload { get; set; }
    public DateTime CreatedAt { get; set; } = DateTime.UtcNow;
}

public static class CallSignalingEngine
{
    private static long _seqCounter = DateTimeOffset.UtcNow.ToUnixTimeMilliseconds();
    private static readonly ConcurrentQueue<CallSignalPacket> _signals = new();
    private static readonly ConcurrentDictionary<string, CallPresenceEntry> _presenceByClient = new(StringComparer.OrdinalIgnoreCase);
    private static readonly ConcurrentDictionary<string, List<CallSignalPacket>> _sessionHandshakeCache = new(StringComparer.OrdinalIgnoreCase);

    public static string NormalizeRole(string? rawRole)
    {
        var r = (rawRole ?? string.Empty).Trim().ToLowerInvariant();
        if (r.Contains("admin") || r.Contains("quản trị") || r.Contains("quan tri")) return "Admin";
        if (r.Contains("quanly") || r.Contains("quản lý") || r.Contains("quan ly")) return "QuanLy";
        if (r.Contains("kythuat") || r.Contains("kỹ thuật") || r.Contains("ky thuat")) return "KyThuat";
        return "CuDan";
    }

    public static void UpsertPresence(string? clientId, string? role, string? displayName, string? roomCode, string? connectionId = null, int userId = 0)
    {
        if (string.IsNullOrWhiteSpace(clientId)) return;
        var normRole = NormalizeRole(role);
        _presenceByClient.AddOrUpdate(
            clientId.Trim(),
            _ => new CallPresenceEntry
            {
                ClientId = clientId.Trim(),
                UserId = userId,
                ConnectionId = connectionId ?? string.Empty,
                Role = normRole,
                DisplayName = string.IsNullOrWhiteSpace(displayName) ? normRole : displayName.Trim(),
                RoomCode = roomCode?.Trim() ?? string.Empty,
                LastSeenUtc = DateTime.UtcNow
            },
            (_, existing) =>
            {
                existing.Role = normRole;
                if (userId > 0) existing.UserId = userId;
                if (!string.IsNullOrWhiteSpace(displayName)) existing.DisplayName = displayName.Trim();
                if (!string.IsNullOrWhiteSpace(roomCode)) existing.RoomCode = roomCode.Trim();
                if (!string.IsNullOrWhiteSpace(connectionId)) existing.ConnectionId = connectionId;
                existing.LastSeenUtc = DateTime.UtcNow;
                return existing;
            });
        PruneStalePresence();
    }

    public static void RemoveConnection(string connectionId)
    {
        if (string.IsNullOrWhiteSpace(connectionId)) return;
        foreach (var kv in _presenceByClient)
        {
            if (kv.Value.ConnectionId == connectionId)
            {
                kv.Value.ConnectionId = string.Empty;
            }
        }
    }

    private static void PruneStalePresence()
    {
        var cutoff = DateTime.UtcNow.AddSeconds(-90);
        foreach (var kv in _presenceByClient)
        {
            if (kv.Value.LastSeenUtc < cutoff)
            {
                _presenceByClient.TryRemove(kv.Key, out _);
            }
        }
    }

    public static List<CallPresenceEntry> GetOnlinePeers(string? excludeClientId = null, string? requesterRole = null)
    {
        PruneStalePresence();
        var normRequester = NormalizeRole(requesterRole);
        var isStaff = normRequester is "Admin" or "QuanLy" or "KyThuat";

        return _presenceByClient.Values
            .Where(p => string.IsNullOrWhiteSpace(excludeClientId) || !string.Equals(p.ClientId, excludeClientId, StringComparison.OrdinalIgnoreCase))
            .Where(p => isStaff || p.Role is "Admin" or "QuanLy" or "KyThuat")
            .OrderByDescending(p => p.LastSeenUtc)
            .ToList();
    }

    public static long CurrentSeq => Interlocked.Read(ref _seqCounter);

    public static CallSignalPacket EnqueueSignal(CallSignalPacket packet)
    {
        packet.Seq = Interlocked.Increment(ref _seqCounter);
        packet.CreatedAt = DateTime.UtcNow;
        packet.FromRole = NormalizeRole(packet.FromRole);
        if (!string.IsNullOrWhiteSpace(packet.TargetRole))
        {
            packet.TargetRole = NormalizeRole(packet.TargetRole);
        }
        if (string.IsNullOrWhiteSpace(packet.CallId))
        {
            packet.CallId = $"CALL-{packet.Seq}";
        }

        _signals.Enqueue(packet);
        while (_signals.Count > 2000)
        {
            _signals.TryDequeue(out _);
        }

        if (!string.IsNullOrWhiteSpace(packet.CallId))
        {
            var list = _sessionHandshakeCache.GetOrAdd(packet.CallId, _ => new List<CallSignalPacket>());
            lock (list)
            {
                list.Add(packet);
                if (list.Count > 200)
                {
                    list.RemoveAt(0);
                }
            }
            if (_sessionHandshakeCache.Count > 100)
            {
                var oldestKey = _sessionHandshakeCache.Keys.FirstOrDefault();
                if (oldestKey != null) _sessionHandshakeCache.TryRemove(oldestKey, out _);
            }
        }
        return packet;
    }

    public static List<CallSignalPacket> GetSessionHandshakes(string callId, string? excludeClientId = null)
    {
        if (string.IsNullOrWhiteSpace(callId)) return new List<CallSignalPacket>();
        if (_sessionHandshakeCache.TryGetValue(callId, out var list))
        {
            lock (list)
            {
                return list
                    .Where(s => string.IsNullOrWhiteSpace(excludeClientId) || !string.Equals(s.FromClientId, excludeClientId, StringComparison.OrdinalIgnoreCase))
                    .OrderBy(s => s.Seq)
                    .ToList();
            }
        }
        return new List<CallSignalPacket>();
    }

    public static List<CallSignalPacket> PollSignals(string clientId, string? myRole, long sinceSeq)
    {
        var normalizedMyRole = NormalizeRole(myRole);
        var effectiveSince = sinceSeq <= 0
            ? Math.Max(0, CurrentSeq - 50)
            : sinceSeq;

        return _signals
            .Where(s => s.Seq > effectiveSince)
            .Where(s => sinceSeq > 0 || s.CreatedAt >= DateTime.UtcNow.AddSeconds(-45))
            .Where(s => !string.Equals(s.FromClientId, clientId, StringComparison.OrdinalIgnoreCase))
            .Where(s =>
                (!string.IsNullOrWhiteSpace(s.TargetClientId) &&
                 string.Equals(s.TargetClientId, clientId, StringComparison.OrdinalIgnoreCase))
                || (!string.IsNullOrWhiteSpace(s.TargetRole) &&
                    string.Equals(s.TargetRole, normalizedMyRole, StringComparison.OrdinalIgnoreCase)))
            .OrderBy(s => s.Seq)
            .ToList();
    }

    public static async Task BroadcastPacketAsync(IHubClients<IClientProxy> clients, CallSignalPacket packet)
    {
        var eventName = packet.SignalType switch
        {
            "initiate_call" => "IncomingCall",
            "call_accepted" => "CallAccepted",
            "call_rejected" => "CallRejected",
            "call_ended" => "CallEnded",
            "webrtc_offer" or "webrtc_answer" or "webrtc_ice" => "ReceiveWebRtcSignal",
            _ => "ReceiveCallSignal"
        };

        if (!string.IsNullOrWhiteSpace(packet.TargetClientId))
        {
            await clients.Group($"client_{packet.TargetClientId}").SendAsync("ReceiveCallSignal", packet);
            await clients.Group($"client_{packet.TargetClientId}").SendAsync(eventName, packet);
            if (!string.IsNullOrWhiteSpace(packet.TargetRole))
            {
                await clients.Group($"role_{packet.TargetRole}").SendAsync("ReceiveCallSignal", packet);
                await clients.Group($"role_{packet.TargetRole}").SendAsync(eventName, packet);
            }
        }
        else if (!string.IsNullOrWhiteSpace(packet.TargetRole))
        {
            await clients.Group($"role_{packet.TargetRole}").SendAsync("ReceiveCallSignal", packet);
            await clients.Group($"role_{packet.TargetRole}").SendAsync(eventName, packet);
        }
        else
        {
            // An toàn: không bao giờ phát tán tín hiệu cuộc gọi tới Clients.All; mặc định chỉ chuyển về Ban Quản Lý
            await clients.Group("role_QuanLy").SendAsync("ReceiveCallSignal", packet);
            await clients.Group("role_QuanLy").SendAsync(eventName, packet);
        }
    }
}

[Authorize]
public class SmartStayHub : Hub
{
    private const int MaxSecureSignalPayloadBytes = 24 * 1024;

    private readonly IIncidentCallSecurityService _securityService;

    public SmartStayHub(IIncidentCallSecurityService securityService)
    {
        _securityService = securityService;
    }

    private static string ComputeGroupHash(string sessionId, string channelToken)
    {
        var digest = SHA256.HashData(Encoding.UTF8.GetBytes($"{sessionId.Trim()}:{channelToken.Trim()}"));
        return Convert.ToHexString(digest).ToLowerInvariant()[..24];
    }

    public override async Task OnConnectedAsync()
    {
        var user = Context.User != null ? await _securityService.ResolveUserContextAsync(Context.User) : null;
        if (user == null)
        {
            Context.Abort();
            return;
        }

        await Groups.AddToGroupAsync(Context.ConnectionId, $"user_{user.UserId}");
        await Groups.AddToGroupAsync(Context.ConnectionId, $"role_{user.Role}");

        if (user.IsStaff)
        {
            if (user.IsAdmin)
            {
                await Groups.AddToGroupAsync(Context.ConnectionId, "duty_global_admin");
            }
            if (user.ManagedBuildingId.HasValue)
            {
                await Groups.AddToGroupAsync(Context.ConnectionId, $"duty_building_{user.ManagedBuildingId.Value}");
                await Groups.AddToGroupAsync(Context.ConnectionId, $"duty_building_{user.ManagedBuildingId.Value}_{user.Role}");
            }
        }

        await base.OnConnectedAsync();
    }

    public override async Task OnDisconnectedAsync(Exception? exception)
    {
        CallSignalingEngine.RemoveConnection(Context.ConnectionId);
        await Clients.Group("duty_global_admin").SendAsync("OnlinePeersUpdated", CallSignalingEngine.GetOnlinePeers(requesterRole: "Admin"));
        await base.OnDisconnectedAsync(exception);
    }

    /// <summary>
    /// Tham gia kênh WebRTC riêng tư của phiên gọi sau khi server kiểm tra quyền & ChannelToken.
    /// </summary>
    public async Task JoinCallSession(string sessionId, string channelToken)
    {
        var user = Context.User != null ? await _securityService.ResolveUserContextAsync(Context.User) : null;
        if (user == null)
            throw new HubException("Phiên đăng nhập không hợp lệ.");

        var allowed = await _securityService.ValidateHubSessionAccessAsync(user.UserId, sessionId, channelToken);
        if (!allowed)
        {
            await _securityService.RecordAuditAsync(
                user.UserId,
                IncidentCallAuditActions.CallSignalRejected,
                "PhienGoiSuCo",
                sessionId,
                null,
                new { reason = "JoinCallSessionDenied" },
                Context.GetHttpContext()?.Connection.RemoteIpAddress?.ToString());
            throw new HubException("Bạn không có quyền hoặc token kênh gọi không hợp lệ.");
        }

        var groupName = $"call_ch_{ComputeGroupHash(sessionId, channelToken)}";
        await Groups.AddToGroupAsync(Context.ConnectionId, groupName);
        await Clients.OthersInGroup(groupName).SendAsync("CallParticipantJoined", new
        {
            sessionId,
            userId = user.UserId,
            fullName = user.FullName,
            role = user.Role,
            joinedAtUtc = DateTime.UtcNow
        });
    }

    /// <summary>
    /// Gửi tín hiệu WebRTC (offer/answer/ice) trong kênh bảo mật đã cấp token, không lộ room công khai.
    /// </summary>
    public async Task SendSecureCallSignal(SecureHubSignalDto req)
    {
        var user = Context.User != null ? await _securityService.ResolveUserContextAsync(Context.User) : null;
        if (user == null)
            throw new HubException("Phiên đăng nhập không hợp lệ.");

        var signalType = (req.SignalType ?? string.Empty).Trim().ToLowerInvariant();
        if (signalType is not ("webrtc_offer" or "webrtc_answer" or "webrtc_ice"))
            throw new HubException("Loại tín hiệu cuộc gọi không hợp lệ.");
        if (JsonSerializer.SerializeToUtf8Bytes(req.Payload).Length > MaxSecureSignalPayloadBytes)
            throw new HubException("Tín hiệu cuộc gọi vượt quá giới hạn kích thước.");
        var allowed = await _securityService.ValidateHubSessionAccessAsync(user.UserId, req.SessionId, req.ChannelToken);
        if (!allowed)
        {
            await _securityService.RecordAuditAsync(
                user.UserId,
                IncidentCallAuditActions.CallSignalRejected,
                "PhienGoiSuCo",
                req.SessionId,
                null,
                new { reason = "SendSecureCallSignalDenied", req.SignalType },
                Context.GetHttpContext()?.Connection.RemoteIpAddress?.ToString());
            throw new HubException("Không được phép gửi tín hiệu trên phiên gọi này.");
        }

        if (!await _securityService.TryAcquireSignalPermitAsync(user.UserId))
        {
            await _securityService.RecordAuditAsync(user.UserId, IncidentCallAuditActions.CallSignalRejected,
                "PhienGoiSuCo", req.SessionId, null,
                new { reason = "SignalRateLimited", signalType },
                Context.GetHttpContext()?.Connection.RemoteIpAddress?.ToString());
            throw new HubException("Bạn đang gửi tín hiệu quá nhanh. Vui lòng thử lại sau.");
        }

        var groupName = $"call_ch_{ComputeGroupHash(req.SessionId, req.ChannelToken)}";
        await Clients.OthersInGroup(groupName).SendAsync("ReceiveSecureCallSignal", new
        {
            sessionId = req.SessionId,
            signalType,
            fromUserId = user.UserId,
            fromName = user.FullName,
            fromRole = user.Role,
            payload = req.Payload,
            sentAtUtc = DateTime.UtcNow
        });
    }

    public async Task RegisterCallClient(string clientId, string role, string displayName, string? roomCode = null)
    {
        var user = Context.User != null ? await _securityService.ResolveUserContextAsync(Context.User) : null;
        if (user == null)
            throw new HubException("Yêu cầu đăng nhập hợp lệ.");

        // Luôn dùng vai trò và thông tin thật từ DB/Claims, chống giả mạo role
        CallSignalingEngine.UpsertPresence(clientId, user.Role, user.FullName, user.ActiveRoomCode ?? roomCode, Context.ConnectionId, user.UserId);
        await Clients.Caller.SendAsync("OnlinePeersUpdated", CallSignalingEngine.GetOnlinePeers(clientId, user.Role));
        await Clients.Group("duty_global_admin").SendAsync("OnlinePeersUpdated", CallSignalingEngine.GetOnlinePeers(requesterRole: "Admin"));
    }

    public async Task DispatchCallSignal(CallSignalPacket packet)
    {
        await _securityService.RecordAuditAsync(
            Context.UserIdentifier != null && int.TryParse(Context.UserIdentifier, out var userId) ? userId : null,
            IncidentCallAuditActions.CallSignalRejected,
            "PhienGoiSuCo",
            packet?.CallId,
            null,
            new { reason = "LegacyCallSignalingDisabled" },
            Context.GetHttpContext()?.Connection.RemoteIpAddress?.ToString());
        throw new HubException("Luồng gọi cũ đã đóng. Hãy gọi qua Incident/CallSession.");
    }

    public Task InitiateCall(CallSignalPacket packet)
    {
        packet.SignalType = "initiate_call";
        return DispatchCallSignal(packet);
    }

    public Task AnswerCall(CallSignalPacket packet)
    {
        packet.SignalType = "call_accepted";
        return DispatchCallSignal(packet);
    }

    public Task RejectCall(CallSignalPacket packet)
    {
        packet.SignalType = "call_rejected";
        return DispatchCallSignal(packet);
    }

    public Task EndCall(CallSignalPacket packet)
    {
        packet.SignalType = "call_ended";
        return DispatchCallSignal(packet);
    }

    public Task SendWebRtcSignal(CallSignalPacket packet)
    {
        if (string.IsNullOrWhiteSpace(packet.SignalType))
        {
            packet.SignalType = "webrtc_offer";
        }
        return DispatchCallSignal(packet);
    }

    // Real-time broadcast cho sơ đồ phòng (Room Matrix) - chỉ nhân sự quản lý
    [Authorize(Roles = "Admin")]
    public async Task BroadcastRoomStatusChanged(int roomId, string newStatus)
    {
        await Clients.Group("duty_global_admin").SendAsync("RoomStatusChanged", new { RoomId = roomId, Status = newStatus });
    }

    // Real-time broadcast khi Admin cập nhật giá, ảnh/video tour hoặc trạng thái phòng cho thuê
    [Authorize(Roles = "Admin")]
    public async Task BroadcastRoomListingUpdated(string roomCode, decimal rentPrice, string status, string message)
    {
        await Clients.All.SendAsync("RoomListingUpdated", new
        {
            RoomCode = roomCode,
            RentPrice = rentPrice,
            Status = status,
            Message = message,
            UpdatedAt = DateTime.UtcNow
        });
    }

    // Real-time broadcast cho bảng Kanban Sự cố - chỉ nhân sự quản lý
    [Authorize(Roles = "Admin")]
    public async Task BroadcastTicketUpdated(int ticketId, string newStatus, string? technicianName)
    {
        await Clients.Group("duty_global_admin").SendAsync("TicketUpdated", new
        {
            TicketId = ticketId,
            Status = newStatus,
            TechnicianName = technicianName,
            UpdatedAt = DateTime.UtcNow
        });
    }
}
