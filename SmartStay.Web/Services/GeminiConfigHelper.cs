using System;
using Microsoft.Extensions.Configuration;

namespace SmartStay.Web.Services;

/// <summary>
/// Nguồn cấu hình duy nhất cho Gemini / Vertex AI Express API key, model và endpoint
/// dùng chung giữa <see cref="AiCopilotService"/>, <see cref="MeterOcrService"/> và Health Check.
/// Tránh lỗi chuỗi rỗng ("") trong appsettings.json làm đoản mạch toán tử ??.
/// </summary>
public static class GeminiConfigHelper
{
    public const string DefaultPrimaryModel = "gemini-2.5-flash";
    public const string VertexExpressHost = "https://aiplatform.googleapis.com";
    public const string GenerativeLanguageHost = "https://generativelanguage.googleapis.com";

    public static string? FirstNonEmpty(params string?[] candidates)
    {
        foreach (var candidate in candidates)
        {
            if (!string.IsNullOrWhiteSpace(candidate))
                return candidate.Trim();
        }
        return null;
    }

    public static string? ResolveApiKey(IConfiguration config)
    {
        var candidates = new[]
        {
            config["GEMINI_API_KEY"],
            config["Gemini:ApiKey"],
            config["GOOGLE_API_KEY"],
            Environment.GetEnvironmentVariable("GEMINI_API_KEY"),
            Environment.GetEnvironmentVariable("GOOGLE_API_KEY")
        };

        foreach (var candidate in candidates)
        {
            if (string.IsNullOrWhiteSpace(candidate))
                continue;

            var trimmed = candidate.Trim();
            if (trimmed.StartsWith("YOUR_", StringComparison.OrdinalIgnoreCase))
                continue;

            return trimmed;
        }

        return null;
    }

    public static bool IsVertexExpressKey(string? apiKey) =>
        !string.IsNullOrWhiteSpace(apiKey)
        && apiKey.Trim().StartsWith("AQ.", StringComparison.OrdinalIgnoreCase);

    public static string ResolvePrimaryModel(IConfiguration config) =>
        FirstNonEmpty(
            config["GEMINI_MODEL"],
            config["Gemini:Model"],
            Environment.GetEnvironmentVariable("GEMINI_MODEL"))
        ?? DefaultPrimaryModel;

    public static string? ResolveDeepModel(IConfiguration config) =>
        FirstNonEmpty(
            config["GEMINI_DEEP_MODEL"],
            config["Gemini:DeepModel"],
            Environment.GetEnvironmentVariable("GEMINI_DEEP_MODEL"));

    public static string GetHealthProbeEndpoint(string apiKey) =>
        IsVertexExpressKey(apiKey)
            ? VertexExpressHost
            : GenerativeLanguageHost;

    public static string BuildGenerateContentEndpoint(string apiKey, string model)
    {
        var trimmedKey = apiKey.Trim();
        var escapedKey = Uri.EscapeDataString(trimmedKey);
        return IsVertexExpressKey(trimmedKey)
            ? $"{VertexExpressHost}/v1/publishers/google/models/{model}:generateContent?key={escapedKey}"
            : $"{GenerativeLanguageHost}/v1beta/models/{model}:generateContent?key={escapedKey}";
    }
}
