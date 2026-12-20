using System;
using System.Collections.Generic;

namespace SmartStay.Web.Dtos;

public sealed class AiSelectedEntityDto
{
    public string? Type { get; set; } // room | invoice | incident | booking | contract
    public string? Code { get; set; } // P.305 | HD-... | SC-... | DKP-...
    public string? Label { get; set; }
}

public sealed class AiVisibleMetricDto
{
    public string? Label { get; set; }
    public string? Value { get; set; }
}

public sealed class AiPageContextDto
{
    public string? Route { get; set; }
    public string? PageTitle { get; set; }
    public string? ActiveTab { get; set; }
    public Dictionary<string, string>? ActiveFilters { get; set; }
    public AiSelectedEntityDto? SelectedEntity { get; set; }
    public List<AiVisibleMetricDto>? VisibleMetrics { get; set; }
    public bool? SharePageContext { get; set; } = true;
    public string? Mode { get; set; } // auto | deep | quick
    public List<string>? Mentions { get; set; }
    public string? Model { get; set; } // optional quick model preference: auto | flash | pro
}

public sealed class AiCopilotChatRequestDto
{
    public string? TinNhan { get; set; }
    public string? ImageBase64 { get; set; }
    public AiPageContextDto? PageContext { get; set; }
    // Top-level convenience mirrors (optional; PageContext takes precedence if both absent)
    public bool? SharePageContext { get; set; }
    public string? Mode { get; set; }
    public List<string>? Mentions { get; set; }
    // Các trường legacy giữ lại để tương thích ngược; server tuyệt đối KHÔNG tin VaiTro/SoPhong từ client.
    public string? VaiTro { get; set; }
    public string? SoPhong { get; set; }
}

public sealed class AiCopilotMetricDto
{
    public string Label { get; set; } = string.Empty;
    public string Value { get; set; } = string.Empty;
    public string Tone { get; set; } = "neutral"; // neutral | primary | success | warning | danger
}

public sealed class AiCopilotCardDto
{
    public string Title { get; set; } = string.Empty;
    public string Type { get; set; } = "metrics"; // metrics | table | list
    public List<AiCopilotMetricDto>? Metrics { get; set; }
    public List<string>? Columns { get; set; }
    public List<List<string>>? Rows { get; set; }
    public List<string>? Items { get; set; }
}

public sealed class AiCopilotPendingActionDto
{
    public string ActionId { get; set; } = string.Empty;
    public string ToolName { get; set; } = string.Empty;
    public string Title { get; set; } = string.Empty;
    public string Description { get; set; } = string.Empty;
    public string ConfirmLabel { get; set; } = "Xác nhận thực thi";
    public Dictionary<string, string> Params { get; set; } = new();
}

public sealed class AiCopilotHistoryItemDto
{
    public string Role { get; set; } = "user"; // user | assistant
    public string Content { get; set; } = string.Empty;
    public DateTime TimestampUtc { get; set; } = DateTime.UtcNow;
    public List<AiCopilotCardDto>? Cards { get; set; }
}

public sealed class AiCopilotBootstrapDto
{
    public int UserId { get; set; }
    public string Role { get; set; } = "CuDan"; // Admin | QuanLy | KyThuat | CuDan
    public string RoleLabel { get; set; } = "Cư Dân";
    public string FullName { get; set; } = string.Empty;
    public string RoomCode { get; set; } = string.Empty;
    public string Greeting { get; set; } = string.Empty;
    public List<string> QuickChips { get; set; } = new();
    public List<AiCopilotHistoryItemDto> History { get; set; } = new();
    public bool LlmOnline { get; set; }
    public string LlmModel { get; set; } = string.Empty;
}

public sealed class AiCopilotChatResponseDto
{
    public bool Success { get; set; } = true;
    public string TraLoi { get; set; } = string.Empty;
    public string VaiTro { get; set; } = "CuDan";
    public string RoleLabel { get; set; } = "Cư Dân";
    public string Phong { get; set; } = string.Empty;
    public string Provider { get; set; } = "SmartStay Copilot + Supabase RAG";
    public string AppliedMode { get; set; } = "auto";
    public string? SharedPageTitle { get; set; }
    public bool FallbackUsed { get; set; }
    public List<AiCopilotCardDto> Cards { get; set; } = new();
    public AiCopilotPendingActionDto? PendingAction { get; set; }
    public List<string> QuickChips { get; set; } = new();
    public DateTime ThoiGian { get; set; } = DateTime.UtcNow;
}

public sealed class AiCopilotActionConfirmResponseDto
{
    public bool Success { get; set; }
    public string Message { get; set; } = string.Empty;
    public string TraLoi { get; set; } = string.Empty;
    public string ToolName { get; set; } = string.Empty;
    public AiCopilotCardDto? Card { get; set; }
    public DateTime ThoiGian { get; set; } = DateTime.UtcNow;
}
