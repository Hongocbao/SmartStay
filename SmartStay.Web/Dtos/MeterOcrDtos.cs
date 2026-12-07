using System.Text.Json.Serialization;

namespace SmartStay.Web.Dtos;

/// <summary>Yêu cầu đọc chỉ số công tơ điện/nước bằng Gemini Vision (Base64).</summary>
public sealed class OcrReadMeterRequestDto
{
    public string? ImageBase64 { get; set; }
    public string? MeterType { get; set; } // "electric" | "water"
    public int? PreviousReading { get; set; }
}

/// <summary>
/// Kết quả OCR công tơ điện/nước chuẩn hóa trả về từ Backend.
/// Luôn chứa đầy đủ các trường chuẩn:
/// { isReadable, meterType, integerValue, decimalDigit, rawText, confidence, warning }
/// kèm metadata xác thực tầng nghiệp vụ trước khi tính tiền.
/// </summary>
public sealed class MeterOcrResultDto
{
    [JsonPropertyName("isReadable")]
    public bool IsReadable { get; set; }

    [JsonPropertyName("meterType")]
    public string MeterType { get; set; } = "electric";

    [JsonPropertyName("integerValue")]
    public int? IntegerValue { get; set; }

    [JsonPropertyName("decimalDigit")]
    public int? DecimalDigit { get; set; }

    [JsonPropertyName("rawText")]
    public string RawText { get; set; } = string.Empty;

    /// <summary>Độ tin cậy thực tế chuẩn hóa trong khoảng [0.0, 1.0].</summary>
    [JsonPropertyName("confidence")]
    public double Confidence { get; set; }

    [JsonPropertyName("warning")]
    public string? Warning { get; set; }

    // --- Tầng xác thực & trạng thái API ---

    [JsonPropertyName("success")]
    public bool Success { get; set; }

    /// <summary>
    /// Chỉ true khi isReadable == true, integerValue != null, confidence >= 0.75
    /// và không nhỏ hơn chỉ số kỳ trước.
    /// </summary>
    [JsonPropertyName("canAutoFill")]
    public bool CanAutoFill { get; set; }

    [JsonPropertyName("isLessThanPrevious")]
    public bool IsLessThanPrevious { get; set; }

    [JsonPropertyName("previousReading")]
    public int? PreviousReading { get; set; }

    [JsonPropertyName("consumption")]
    public int? Consumption { get; set; }

    [JsonPropertyName("validationError")]
    public string? ValidationError { get; set; }

    [JsonPropertyName("errorCode")]
    public string? ErrorCode { get; set; }

    [JsonPropertyName("provider")]
    public string Provider { get; set; } = "Gemini Vision";

    [JsonPropertyName("meterStyle")]
    public string? MeterStyle { get; set; }

    [JsonPropertyName("rotationDegrees")]
    public int? RotationDegrees { get; set; }
}
