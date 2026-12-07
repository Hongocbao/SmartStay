using System;
using System.Collections.Generic;
using System.Net.Http;
using System.Text;
using System.Text.Json;
using System.Text.RegularExpressions;
using System.Threading;
using System.Threading.Tasks;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.Logging;
using SmartStay.Web.Dtos;

namespace SmartStay.Web.Services;

public interface IMeterOcrService
{
    Task<(int HttpStatus, MeterOcrResultDto Result)> AnalyzeBase64Async(
        string? imageBase64,
        string? meterType,
        int? previousReading,
        CancellationToken ct = default);

    Task<(int HttpStatus, MeterOcrResultDto Result)> AnalyzeBytesAsync(
        byte[] imageBytes,
        string mimeType,
        string? meterType,
        int? previousReading,
        CancellationToken ct = default);
}

public sealed class MeterOcrService : IMeterOcrService
{
    public const double MinAutoFillConfidence = 0.75;
    private const int MaxImageBytes = 10 * 1024 * 1024; // 10 MB

    private static readonly HttpClient _defaultHttp = new() { Timeout = TimeSpan.FromSeconds(30) };

    private readonly IConfiguration _config;
    private readonly ILogger<MeterOcrService> _logger;
    private readonly HttpClient _http;

    public MeterOcrService(
        IConfiguration config,
        ILogger<MeterOcrService> logger,
        HttpClient? httpClient = null)
    {
        _config = config;
        _logger = logger;
        _http = httpClient ?? _defaultHttp;
    }

    public static string NormalizeMeterType(string? rawType) =>
        string.Equals((rawType ?? string.Empty).Trim(), "water", StringComparison.OrdinalIgnoreCase)
            ? "water"
            : "electric";

    public Task<(int HttpStatus, MeterOcrResultDto Result)> AnalyzeBase64Async(
        string? imageBase64,
        string? meterType,
        int? previousReading,
        CancellationToken ct = default)
    {
        var cleanType = NormalizeMeterType(meterType);
        if (string.IsNullOrWhiteSpace(imageBase64))
        {
            return Task.FromResult((400, FailureResult(
                cleanType,
                previousReading,
                "INVALID_IMAGE",
                "Thiếu dữ liệu ảnh đồng hồ để nhận diện. Vui lòng chụp hoặc chọn lại ảnh.")));
        }

        var rawDataUrl = imageBase64.Trim();
        var mimeType = "image/jpeg";
        var pureBase64 = rawDataUrl;

        var dataUrlMatch = Regex.Match(
            rawDataUrl,
            @"^data:(image\/[a-zA-Z0-9.+-]+);base64,(.+)$",
            RegexOptions.Singleline);
        if (dataUrlMatch.Success)
        {
            mimeType = dataUrlMatch.Groups[1].Value.ToLowerInvariant();
            pureBase64 = dataUrlMatch.Groups[2].Value.Trim();
        }

        byte[] bytes;
        try
        {
            bytes = Convert.FromBase64String(pureBase64);
        }
        catch (FormatException ex)
        {
            _logger.LogWarning(ex, "Invalid Base64 image sent to MeterOcrService.");
            return Task.FromResult((400, FailureResult(
                cleanType,
                previousReading,
                "INVALID_BASE64",
                "Định dạng dữ liệu ảnh không hợp lệ. Vui lòng chụp hoặc tải lại ảnh đồng hồ.")));
        }

        return AnalyzeBytesAsync(bytes, mimeType, cleanType, previousReading, ct);
    }

    public async Task<(int HttpStatus, MeterOcrResultDto Result)> AnalyzeBytesAsync(
        byte[] imageBytes,
        string mimeType,
        string? meterType,
        int? previousReading,
        CancellationToken ct = default)
    {
        var cleanType = NormalizeMeterType(meterType);

        if (imageBytes == null || imageBytes.Length < 64)
        {
            return (400, FailureResult(
                cleanType,
                previousReading,
                "IMAGE_TOO_SMALL",
                "Tệp ảnh quá nhỏ hoặc bị hỏng. Vui lòng chụp lại ảnh rõ nét mặt đồng hồ."));
        }

        if (imageBytes.Length > MaxImageBytes)
        {
            return (413, FailureResult(
                cleanType,
                previousReading,
                "IMAGE_TOO_LARGE",
                "Dung lượng ảnh vượt quá giới hạn 10MB. Vui lòng giảm độ phân giải hoặc chụp gần hơn."));
        }

        var safeMime = NormalizeMimeType(mimeType, imageBytes);
        var apiKey = ResolveGeminiApiKey();
        if (string.IsNullOrWhiteSpace(apiKey))
        {
            _logger.LogError("GEMINI_API_KEY is missing — refusing to return simulated meter readings.");
            return (503, FailureResult(
                cleanType,
                previousReading,
                "AI_NOT_CONFIGURED",
                "Dịch vụ AI Vision chưa được cấu hình trên máy chủ. Không thể đọc ảnh tự động — vui lòng nhập chỉ số thủ công tại ô 'Tùy chỉnh chỉ số'."));
        }

        var pureBase64 = Convert.ToBase64String(imageBytes);
        var prompt = BuildStrictPrompt(cleanType);
        var payload = BuildGeminiPayload(prompt, safeMime, pureBase64);
        var payloadJson = JsonSerializer.Serialize(payload);

        var endpoints = BuildGeminiEndpoints(apiKey.Trim());
        string? geminiBody = null;
        string usedModel = "Gemini Vision";
        int lastUpstreamStatus = 0;

        foreach (var (modelLabel, endpointUrl) in endpoints)
        {
            try
            {
                using var content = new StringContent(payloadJson, Encoding.UTF8, "application/json");
                using var response = await _http.PostAsync(endpointUrl, content, ct);
                lastUpstreamStatus = (int)response.StatusCode;
                if (response.IsSuccessStatusCode)
                {
                    geminiBody = await response.Content.ReadAsStringAsync(ct);
                    usedModel = modelLabel;
                    break;
                }

                var errSnippet = await response.Content.ReadAsStringAsync(ct);
                _logger.LogWarning(
                    "Gemini Vision endpoint {Model} returned HTTP {Status}: {Snippet}",
                    modelLabel,
                    lastUpstreamStatus,
                    errSnippet.Length > 300 ? errSnippet[..300] : errSnippet);
            }
            catch (TaskCanceledException ex) when (!ct.IsCancellationRequested)
            {
                _logger.LogWarning(ex, "Gemini Vision timeout on {Model}.", modelLabel);
            }
            catch (Exception ex)
            {
                _logger.LogWarning(ex, "Gemini Vision request failed on {Model}.", modelLabel);
            }
        }

        if (string.IsNullOrWhiteSpace(geminiBody))
        {
            return (503, FailureResult(
                cleanType,
                previousReading,
                "AI_UNAVAILABLE",
                "Không thể kết nối tới dịch vụ AI Vision lúc này. Vui lòng thử chụp lại sau ít giây hoặc nhập chỉ số thủ công tại ô 'Tùy chỉnh chỉ số'."));
        }

        try
        {
            var rawJson = ExtractGeminiTextJson(geminiBody);
            if (string.IsNullOrWhiteSpace(rawJson))
            {
                return (200, FailureResult(
                    cleanType,
                    previousReading,
                    "UNREADABLE_IMAGE",
                    "AI Vision không thể đọc được chữ số trên ảnh. Vui lòng chụp rõ, thẳng mặt số đồng hồ hoặc nhập tay tại ô 'Tùy chỉnh chỉ số'.",
                    provider: usedModel));
            }

            var parsed = ParseAndValidateGeminiJson(rawJson, cleanType, previousReading, usedModel);
            return (200, parsed);
        }
        catch (Exception ex)
        {
            _logger.LogWarning(ex, "Failed to parse Gemini Vision JSON response.");
            return (200, FailureResult(
                cleanType,
                previousReading,
                "PARSE_ERROR",
                "Không thể phân tích kết quả từ AI Vision cho ảnh này. Vui lòng chụp lại gần mặt số hơn hoặc nhập chỉ số thủ công tại ô 'Tùy chỉnh chỉ số'.",
                provider: usedModel));
        }
    }

    /// <summary>
    /// Parse JSON trả về từ Gemini Vision và áp dụng tầng kiểm tra hợp lệ (Layer 3):
    /// - Chuẩn hóa confidence về [0.0, 1.0].
    /// - Không cho phép tự điền nếu isReadable == false hoặc confidence &lt; 0.75.
    /// - Đối chiếu chỉ số kỳ trước (báo lỗi rõ ràng nếu chỉ số mới &lt; chỉ số cũ, không tính số âm).
    /// </summary>
    public static MeterOcrResultDto ParseAndValidateGeminiJson(
        string jsonText,
        string requestedMeterType,
        int? previousReading,
        string provider = "Gemini Vision")
    {
        var cleanType = NormalizeMeterType(requestedMeterType);
        var cleaned = Regex.Replace(jsonText ?? string.Empty, @"^```(?:json)?\s*|\s*```$", string.Empty, RegexOptions.IgnoreCase).Trim();

        using var doc = JsonDocument.Parse(cleaned);
        var root = doc.RootElement;

        var isReadable = root.TryGetProperty("isReadable", out var irEl) && irEl.ValueKind == JsonValueKind.True;

        var detectedType = root.TryGetProperty("meterType", out var mtEl) && mtEl.ValueKind == JsonValueKind.String
            ? mtEl.GetString()
            : null;
        var meterType = string.Equals(detectedType, "water", StringComparison.OrdinalIgnoreCase)
            ? "water"
            : string.Equals(detectedType, "electric", StringComparison.OrdinalIgnoreCase)
                ? "electric"
                : cleanType;

        int? integerValue = ReadNullableInt(root, "integerValue");
        int? decimalDigit = ReadNullableInt(root, "decimalDigit");
        if (decimalDigit.HasValue && (decimalDigit.Value < 0 || decimalDigit.Value > 9))
        {
            // Nếu AI trả về nhiều hơn 1 chữ số thập phân (vd 45 cho .45), chỉ lấy chữ số đầu tiên
            var digitsStr = Math.Abs(decimalDigit.Value).ToString();
            decimalDigit = digitsStr.Length > 0 ? digitsStr[0] - '0' : null;
        }

        var rawText = root.TryGetProperty("rawText", out var rtEl) && rtEl.ValueKind == JsonValueKind.String
            ? (rtEl.GetString() ?? string.Empty).Trim()
            : string.Empty;

        var confidence = ReadNormalizedConfidence(root, "confidence");
        var warning = root.TryGetProperty("warning", out var wEl) && wEl.ValueKind == JsonValueKind.String
            ? wEl.GetString()?.Trim()
            : null;
        if (string.IsNullOrWhiteSpace(warning)) warning = null;

        var meterStyle = root.TryGetProperty("meterStyle", out var msEl) && msEl.ValueKind == JsonValueKind.String
            ? msEl.GetString()?.Trim()
            : null;
        var rotationDegrees = ReadNullableInt(root, "rotationDegrees");

        return ApplyValidationRules(new MeterOcrResultDto
        {
            IsReadable = isReadable,
            MeterType = meterType,
            IntegerValue = integerValue,
            DecimalDigit = decimalDigit,
            RawText = rawText,
            Confidence = confidence,
            Warning = warning,
            Provider = provider,
            MeterStyle = meterStyle,
            RotationDegrees = rotationDegrees,
            PreviousReading = previousReading
        });
    }

    public static MeterOcrResultDto ApplyValidationRules(MeterOcrResultDto result)
    {
        result.MeterType = NormalizeMeterType(result.MeterType);
        result.Confidence = Math.Round(Math.Clamp(result.Confidence, 0.0, 1.0), 4);

        var unit = result.MeterType == "water" ? "m³" : "kWh";

        // Kiểm tra giá trị phần nguyên hợp lệ
        if (!result.IsReadable || !result.IntegerValue.HasValue || result.IntegerValue.Value < 0)
        {
            result.IsReadable = false;
            result.IntegerValue = null;
            result.Success = false;
            result.CanAutoFill = false;
            result.Consumption = null;
            result.ErrorCode = "UNREADABLE_IMAGE";
            result.Warning ??= "Ảnh bị mờ, lóa sáng, bị che khuất hoặc không rõ mặt số đồng hồ. Vui lòng chụp lại rõ nét hơn hoặc tự nhập chỉ số tại ô 'Tùy chỉnh chỉ số'.";
            result.ValidationError = result.Warning;
            return result;
        }

        // Kiểm tra ngưỡng độ tin cậy tối thiểu >= 0.75
        if (result.Confidence < MinAutoFillConfidence)
        {
            result.Success = true;
            result.CanAutoFill = false;
            result.ErrorCode = "LOW_CONFIDENCE";
            var pct = Math.Round(result.Confidence * 100.0, 1);
            var lowMsg = $"Độ tin cậy AI thấp ({pct}% < 75%). Hệ thống KHÔNG tự điền vào ô tính tiền — vui lòng chụp lại rõ mặt số hoặc tự nhập tại ô 'Tùy chỉnh chỉ số'.";
            result.Warning = string.IsNullOrWhiteSpace(result.Warning)
                ? lowMsg
                : $"{result.Warning} ({lowMsg})";
            result.ValidationError = lowMsg;
        }

        // Đối chiếu với chỉ số kỳ trước (không cho phép tính số âm)
        if (result.PreviousReading.HasValue)
        {
            var prev = result.PreviousReading.Value;
            var current = result.IntegerValue.Value;
            if (current < prev)
            {
                result.IsLessThanPrevious = true;
                result.CanAutoFill = false;
                result.Consumption = null;
                result.Success = true;
                result.ErrorCode = "READING_BELOW_PREVIOUS";
                var errMsg = $"Chỉ số mới AI đọc được ({current} {unit}) nhỏ hơn chỉ số kỳ trước ({prev} {unit}). Đồng hồ chạy lũy kế một chiều, không thể tính ra số âm — vui lòng kiểm tra lại ảnh hoặc đối chiếu chỉ số kỳ trước!";
                result.ValidationError = errMsg;
                result.Warning = string.IsNullOrWhiteSpace(result.Warning)
                    ? errMsg
                    : $"{errMsg} | Lưu ý AI: {result.Warning}";
                return result;
            }

            result.IsLessThanPrevious = false;
            result.Consumption = current - prev;
        }

        if (result.Confidence >= MinAutoFillConfidence && !result.IsLessThanPrevious)
        {
            result.Success = true;
            result.CanAutoFill = true;
            result.ErrorCode = null;
        }

        return result;
    }

    private static MeterOcrResultDto FailureResult(
        string meterType,
        int? previousReading,
        string errorCode,
        string warning,
        string provider = "Gemini Vision") => new()
        {
            IsReadable = false,
            MeterType = meterType,
            IntegerValue = null,
            DecimalDigit = null,
            RawText = string.Empty,
            Confidence = 0.0,
            Warning = warning,
            Success = false,
            CanAutoFill = false,
            IsLessThanPrevious = false,
            PreviousReading = previousReading,
            Consumption = null,
            ValidationError = warning,
            ErrorCode = errorCode,
            Provider = provider
        };

    private string? ResolveGeminiApiKey() =>
        _config["GEMINI_API_KEY"]
        ?? _config["Gemini:ApiKey"]
        ?? Environment.GetEnvironmentVariable("GEMINI_API_KEY")
        ?? Environment.GetEnvironmentVariable("GOOGLE_API_KEY");

    private static string NormalizeMimeType(string? mimeType, byte[] bytes)
    {
        if (bytes.Length >= 4)
        {
            if (bytes[0] == 0x89 && bytes[1] == 0x50 && bytes[2] == 0x4E && bytes[3] == 0x47)
                return "image/png";
            if (bytes[0] == 0xFF && bytes[1] == 0xD8 && bytes[2] == 0xFF)
                return "image/jpeg";
            if (bytes[0] == 0x52 && bytes[1] == 0x49 && bytes[2] == 0x46 && bytes[3] == 0x46 &&
                bytes.Length >= 12 && bytes[8] == 0x57 && bytes[9] == 0x45 && bytes[10] == 0x42 && bytes[11] == 0x50)
                return "image/webp";
        }
        var clean = (mimeType ?? "image/jpeg").Trim().ToLowerInvariant();
        return clean.StartsWith("image/", StringComparison.Ordinal) ? clean : "image/jpeg";
    }

    private static List<(string Label, string Url)> BuildGeminiEndpoints(string apiKey)
    {
        var encoded = Uri.EscapeDataString(apiKey);
        var models = new[]
        {
            ("Gemini 2.5 Flash Vision", "gemini-2.5-flash"),
            ("Gemini 2.0 Flash Vision", "gemini-2.0-flash")
        };

        var list = new List<(string, string)>();
        var isVertexExpress = apiKey.StartsWith("AQ.", StringComparison.OrdinalIgnoreCase);
        foreach (var (label, model) in models)
        {
            var gLang = $"https://generativelanguage.googleapis.com/v1beta/models/{model}:generateContent?key={encoded}";
            var aiPlat = $"https://aiplatform.googleapis.com/v1/publishers/google/models/{model}:generateContent?key={encoded}";
            if (isVertexExpress)
            {
                list.Add((label, aiPlat));
                list.Add((label, gLang));
            }
            else
            {
                list.Add((label, gLang));
                list.Add((label, aiPlat));
            }
        }
        return list;
    }

    private static string BuildStrictPrompt(string meterType)
    {
        var commonRules =
            "BẮT BUỘC TUÂN THỦ CÁC QUY TẮC SAU:\n" +
            "1. XỬ LÝ GÓC XOAY ẢNH: Ảnh người dùng tải lên có thể bị xoay dọc 90°, ngược 180° hoặc xoay 270°. " +
            "Hãy TỰ NHẬN DIỆN hướng chữ trên mặt đồng hồ (như 'm³', 'kWh', tên hãng, chiều chữ số), tưởng tượng xoay ảnh về đúng chiều đứng thuận mắt (0°) rồi mới đọc dãy số từ TRÁI sang PHẢI, ghi góc cần xoay vào rotationDegrees (0, 90, 180 hoặc 270).\n" +
            "2. XỬ LÝ MẶT KÍNH MỜ / Ố / ĐỌNG SƯƠNG: Quan sát kỹ từng bánh xe số dưới lớp kính ố mờ, tránh nhầm 0/8/6/9/3/5. Nếu một chữ số bị mờ hoàn toàn, bóng loáng hoặc đang lửng giữa hai số khiến không chắc chắn -> đặt confidence < 0.70 (hoặc isReadable = false) và ghi rõ cảnh báo bằng tiếng Việt trong warning. TUYỆT ĐỐI KHÔNG ĐOÁN ĐẠI HOẶC BỊA SỐ.\n" +
            "3. CHỈ TRẢ VỀ JSON ĐÚNG SCHEMA:\n" +
            "{\"isReadable\": bool, \"meterType\": \"electric\"|\"water\", \"integerValue\": int|null, \"decimalDigit\": int|null, \"rawText\": string, \"confidence\": number (0.0 đến 1.0), \"warning\": string|null, \"meterStyle\": string|null, \"rotationDegrees\": int|null}.\n";

        if (meterType == "water")
        {
            return
                "Bạn là chuyên gia AI Vision đọc ĐỒNG HỒ NƯỚC tại Việt Nam (đồng hồ cơ học mặt kính tròn/vuông đơn vị m³).\n" +
                commonRules +
                "4. PHÂN BIỆT NGHIÊM NGẶT CHỮ SỐ MÀU ĐEN VÀ CHỮ SỐ MÀU ĐỎ (CỰC KỲ QUAN TRỌNG):\n" +
                "   - Đồng hồ nước cơ học thường có 4 ô nền ĐEN (hoặc chữ đen) bên trái biểu diễn phần nguyên m³ dùng để tính tiền, và 1 ô (hoặc 2-3 ô) nền ĐỎ (hoặc chữ đỏ) bên phải biểu diễn phần thập phân (0.1 m³, 0.01 m³...).\n" +
                "   - Ví dụ: dãy bánh xe hiển thị [0][0][9][2] màu ĐEN và [4] màu ĐỎ -> integerValue PHẢI LÀ 92 (tuyệt đối KHÔNG phải 924!), decimalDigit PHẢI LÀ 4, rawText là \"0092.4\".\n" +
                "   - Ví dụ: dãy bánh xe hiển thị [0][1][2][8] màu ĐEN và [5] màu ĐỎ -> integerValue = 128, decimalDigit = 5, rawText = \"0128.5\".\n" +
                "   - TUYỆT ĐỐI KHÔNG GỘP chữ số màu ĐỎ vào integerValue.\n" +
                "   - Bỏ qua hoàn toàn các mặt kim quay tròn màu đỏ x0.1, x0.01, x0.001, chữ 'm³', 'DN15', 'PN16', 'Q3', năm sản xuất, số serial trên vành đồng hồ.\n" +
                "   - Nếu ảnh không phải đồng hồ nước hoặc mặt kính quá mờ không đọc chắc chắn các số đen -> isReadable = false, integerValue = null, decimalDigit = null, confidence = 0.0, warning mô tả rõ nguyên nhân bằng tiếng Việt.";
        }

        return
            "Bạn là chuyên gia AI Vision đọc CÔNG TƠ ĐIỆN tại Việt Nam (công tơ điện tử EVN màn hình LCD 7 đoạn hoặc công tơ điện cơ 1 pha/3 pha đơn vị kWh).\n" +
            commonRules +
            "4. PHÂN BIỆT PHẦN NGUYÊN VÀ PHẦN THẬP PHÂN (CỰC KỲ QUAN TRỌNG):\n" +
            "   - Với công tơ điện cơ: thường có 5 ô màu ĐEN (phần nguyên kWh) và 1 ô màu ĐỎ cuối cùng (0.1 kWh). Chỉ lấy phần màu ĐEN cho integerValue, lấy chữ số đỏ cho decimalDigit. TUYỆT ĐỐI KHÔNG GỘP số đỏ vào integerValue.\n" +
            "   - Với công tơ điện tử LCD EVN: đọc đúng chỉ số tổng kWh (thường có dấu chấm thập phân, VD '01548.5' -> integerValue = 1548, decimalDigit = 5, rawText = \"01548.5\"). Nếu không có số thập phân (VD '01548') -> integerValue = 1548, decimalDigit = null.\n" +
            "   - TUYỆT ĐỐI bỏ qua các thông số phụ: điện áp (220V), dòng điện (5(20)A, 10(40)A), tần số (50Hz), mã sản phẩm/serial, mã vạch, ngày giờ, mã OBIS (1.8.0).\n" +
            "   - Nếu ảnh không phải công tơ điện hoặc màn hình/bánh xe quá mờ/lóa không đọc chắc chắn -> isReadable = false, integerValue = null, decimalDigit = null, confidence = 0.0, warning mô tả rõ nguyên nhân bằng tiếng Việt.";
    }

    private static object BuildGeminiPayload(string prompt, string mimeType, string pureBase64) => new
    {
        contents = new[]
        {
            new
            {
                parts = new object[]
                {
                    new { text = prompt },
                    new { inline_data = new { mime_type = mimeType, data = pureBase64 } }
                }
            }
        },
        generationConfig = new
        {
            temperature = 0.0,
            responseMimeType = "application/json",
            responseSchema = new
            {
                type = "OBJECT",
                properties = new Dictionary<string, object>
                {
                    ["isReadable"] = new { type = "BOOLEAN" },
                    ["meterType"] = new { type = "STRING", @enum = new[] { "electric", "water" } },
                    ["integerValue"] = new { type = "INTEGER", nullable = true },
                    ["decimalDigit"] = new { type = "INTEGER", nullable = true },
                    ["rawText"] = new { type = "STRING" },
                    ["confidence"] = new { type = "NUMBER" },
                    ["warning"] = new { type = "STRING", nullable = true },
                    ["meterStyle"] = new { type = "STRING", nullable = true },
                    ["rotationDegrees"] = new { type = "INTEGER", nullable = true }
                },
                required = new[] { "isReadable", "meterType", "integerValue", "decimalDigit", "rawText", "confidence", "warning" }
            }
        }
    };

    private static string? ExtractGeminiTextJson(string geminiBody)
    {
        using var doc = JsonDocument.Parse(geminiBody);
        if (!doc.RootElement.TryGetProperty("candidates", out var candidates) ||
            candidates.ValueKind != JsonValueKind.Array ||
            candidates.GetArrayLength() == 0)
        {
            return null;
        }

        var first = candidates[0];
        if (!first.TryGetProperty("content", out var content) ||
            !content.TryGetProperty("parts", out var parts) ||
            parts.ValueKind != JsonValueKind.Array)
        {
            return null;
        }

        foreach (var part in parts.EnumerateArray())
        {
            if (part.TryGetProperty("text", out var textEl) && textEl.ValueKind == JsonValueKind.String)
            {
                var txt = textEl.GetString();
                if (!string.IsNullOrWhiteSpace(txt)) return txt;
            }
        }

        return null;
    }

    private static int? ReadNullableInt(JsonElement root, string propName)
    {
        if (!root.TryGetProperty(propName, out var el)) return null;
        if (el.ValueKind == JsonValueKind.Number)
        {
            if (el.TryGetInt32(out var iv)) return iv;
            if (el.TryGetDouble(out var dv) && double.IsFinite(dv)) return (int)Math.Truncate(dv);
        }
        if (el.ValueKind == JsonValueKind.String)
        {
            var s = (el.GetString() ?? string.Empty).Trim();
            if (int.TryParse(s, out var parsed)) return parsed;
        }
        return null;
    }

    private static double ReadNormalizedConfidence(JsonElement root, string propName)
    {
        if (!root.TryGetProperty(propName, out var el)) return 0.0;
        double raw = 0.0;
        if (el.ValueKind == JsonValueKind.Number && el.TryGetDouble(out var dv) && double.IsFinite(dv))
        {
            raw = dv;
        }
        else if (el.ValueKind == JsonValueKind.String &&
                 double.TryParse((el.GetString() ?? string.Empty).Trim().TrimEnd('%'), out var ps))
        {
            raw = ps;
        }

        if (raw > 1.0 && raw <= 100.0)
        {
            raw /= 100.0;
        }
        return Math.Clamp(raw, 0.0, 1.0);
    }
}
