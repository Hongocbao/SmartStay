using System.Net;
using System.Net.Http;
using System.Text;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.Logging.Abstractions;
using SmartStay.Web.Services;
using Xunit;

namespace SmartStay.Web.Tests;

[Collection("GeminiEnvSensitive")]
public class MeterOcrServiceTests
{
    private sealed class StubHttpMessageHandler(Func<HttpRequestMessage, HttpResponseMessage> handler) : HttpMessageHandler
    {
        protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken cancellationToken)
            => Task.FromResult(handler(request));
    }

    private static byte[] DummyJpegBytes()
    {
        var bytes = new byte[128];
        bytes[0] = 0xFF;
        bytes[1] = 0xD8;
        bytes[2] = 0xFF;
        return bytes;
    }

    [Fact]
    public async Task AnalyzeBytes_WithoutApiKey_Returns503AndNeverSimulatesNumbers()
    {
        var cfg = new ConfigurationBuilder().Build();
        var svc = new MeterOcrService(cfg, NullLogger<MeterOcrService>.Instance);

        var (status, res) = await svc.AnalyzeBytesAsync(DummyJpegBytes(), "image/jpeg", "water", 84);

        Assert.Equal(503, status);
        Assert.False(res.Success);
        Assert.False(res.IsReadable);
        Assert.False(res.CanAutoFill);
        Assert.Null(res.IntegerValue);
        Assert.Null(res.DecimalDigit);
        Assert.Equal(0.0, res.Confidence);
        Assert.Equal("AI_NOT_CONFIGURED", res.ErrorCode);
        Assert.False(string.IsNullOrWhiteSpace(res.Warning));
    }

    [Fact]
    public async Task AnalyzeBytes_RotatedMechanicalWaterMeter_SeparatesBlackIntegerAndRedDecimal()
    {
        var geminiResponse = """
        {
          "candidates": [{
            "content": {
              "parts": [{
                "text": "{\"isReadable\":true,\"meterType\":\"water\",\"integerValue\":92,\"decimalDigit\":4,\"rawText\":\"0092.4\",\"confidence\":0.94,\"warning\":null,\"meterStyle\":\"Đồng hồ nước cơ học\",\"rotationDegrees\":90}"
              }]
            }
          }]
        }
        """;

        var http = new HttpClient(new StubHttpMessageHandler(_ =>
            new HttpResponseMessage(HttpStatusCode.OK)
            {
                Content = new StringContent(geminiResponse, Encoding.UTF8, "application/json")
            }));

        var cfg = new ConfigurationBuilder()
            .AddInMemoryCollection(new Dictionary<string, string?> { ["GEMINI_API_KEY"] = "test-key" })
            .Build();
        var svc = new MeterOcrService(cfg, NullLogger<MeterOcrService>.Instance, http);

        var (status, res) = await svc.AnalyzeBytesAsync(DummyJpegBytes(), "image/jpeg", "water", 84);

        Assert.Equal(200, status);
        Assert.True(res.Success);
        Assert.True(res.IsReadable);
        Assert.True(res.CanAutoFill);
        Assert.Equal("water", res.MeterType);
        Assert.Equal(92, res.IntegerValue); // 4 số đen -> 92, KHÔNG gộp số đỏ 4 thành 924!
        Assert.Equal(4, res.DecimalDigit);
        Assert.Equal("0092.4", res.RawText);
        Assert.Equal(0.94, res.Confidence);
        Assert.Equal(8, res.Consumption); // 92 - 84 = 8 m³
        Assert.Equal(90, res.RotationDegrees);
        Assert.False(res.IsLessThanPrevious);
    }

    [Fact]
    public void ParseAndValidate_LowConfidence_BlocksAutoFillAndWarns()
    {
        var raw = """
        {
          "isReadable": true,
          "meterType": "water",
          "integerValue": 95,
          "decimalDigit": 7,
          "rawText": "0095.7",
          "confidence": 0.62,
          "warning": "Mặt kính bị mờ hơi nước"
        }
        """;

        var res = MeterOcrService.ParseAndValidateGeminiJson(raw, "water", previousReading: 84);

        Assert.True(res.IsReadable);
        Assert.Equal(95, res.IntegerValue);
        Assert.Equal(7, res.DecimalDigit);
        Assert.Equal(0.62, res.Confidence);
        Assert.False(res.CanAutoFill); // < 0.75 -> tuyệt đối không tự điền
        Assert.Equal("LOW_CONFIDENCE", res.ErrorCode);
        Assert.Contains("75%", res.Warning);
    }

    [Fact]
    public void ParseAndValidate_UnreadableImage_ClearsIntegerValueAndBlocksAutoFill()
    {
        var raw = """
        {
          "isReadable": false,
          "meterType": "electric",
          "integerValue": null,
          "decimalDigit": null,
          "rawText": "",
          "confidence": 0.15,
          "warning": "Ảnh bị lóa đèn flash không thấy chữ số"
        }
        """;

        var res = MeterOcrService.ParseAndValidateGeminiJson(raw, "electric", previousReading: 1420);

        Assert.False(res.IsReadable);
        Assert.False(res.CanAutoFill);
        Assert.Null(res.IntegerValue);
        Assert.Equal("UNREADABLE_IMAGE", res.ErrorCode);
        Assert.Contains("lóa đèn flash", res.Warning);
    }

    [Fact]
    public void ParseAndValidate_ReadingBelowPrevious_FlagsErrorAndBlocksNegativeConsumption()
    {
        var raw = """
        {
          "isReadable": true,
          "meterType": "water",
          "integerValue": 70,
          "decimalDigit": 2,
          "rawText": "0070.2",
          "confidence": 0.91,
          "warning": null
        }
        """;

        var res = MeterOcrService.ParseAndValidateGeminiJson(raw, "water", previousReading: 84);

        Assert.True(res.IsReadable);
        Assert.Equal(70, res.IntegerValue);
        Assert.True(res.IsLessThanPrevious);
        Assert.False(res.CanAutoFill);
        Assert.Null(res.Consumption); // KHÔNG tính ra -14!
        Assert.Equal("READING_BELOW_PREVIOUS", res.ErrorCode);
        Assert.Contains("nhỏ hơn chỉ số kỳ trước", res.ValidationError);
    }

    [Fact]
    public async Task AnalyzeBytes_UpstreamError_Returns503FailureNoMockFallback()
    {
        var http = new HttpClient(new StubHttpMessageHandler(_ =>
            new HttpResponseMessage(HttpStatusCode.ServiceUnavailable)
            {
                Content = new StringContent("{\"error\":\"overloaded\"}", Encoding.UTF8, "application/json")
            }));

        var cfg = new ConfigurationBuilder()
            .AddInMemoryCollection(new Dictionary<string, string?> { ["GEMINI_API_KEY"] = "test-key" })
            .Build();
        var svc = new MeterOcrService(cfg, NullLogger<MeterOcrService>.Instance, http);

        var (status, res) = await svc.AnalyzeBytesAsync(DummyJpegBytes(), "image/jpeg", "electric", 1420);

        Assert.Equal(503, status);
        Assert.False(res.Success);
        Assert.False(res.IsReadable);
        Assert.Null(res.IntegerValue);
        Assert.Equal("AI_UNAVAILABLE", res.ErrorCode);
    }
}
