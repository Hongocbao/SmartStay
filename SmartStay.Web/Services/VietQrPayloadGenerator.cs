using System.Globalization;
using System.Text;
using System.Text.RegularExpressions;
using Microsoft.AspNetCore.WebUtilities;
using QRCoder;

namespace SmartStay.Web.Services;

/// <summary>
/// Sinh chuỗi payload VietQR chuẩn EMVCo / NAPAS 247 (kèm mã kiểm lỗi CRC-16/CCITT-FALSE)
/// và dựng ảnh PNG QR trực tiếp bằng QRCoder (thuần managed C#, không phụ thuộc libgdiplus/SVG).
/// </summary>
public static class VietQrPayloadGenerator
{
    private const string NapasGuid = "A000000727";
    private const string NapasAccountServiceCode = "QRIBFTTA";
    private const string CurrencyVnd = "704";
    private const string CountryVn = "VN";

    private static readonly Regex VietQrImagePathRegex = new(
        @"^/image/(?<bin>[A-Za-z0-9]+)-(?<acc>[A-Za-z0-9_]+)-(?<tpl>[A-Za-z0-9_-]+)\.(?:png|jpg|jpeg|svg|webp)$",
        RegexOptions.IgnoreCase | RegexOptions.Compiled);

    private static readonly Dictionary<string, string> BankShortCodeToBin = new(StringComparer.OrdinalIgnoreCase)
    {
        ["MB"] = "970422",
        ["MBBANK"] = "970422",
        ["VCB"] = "970436",
        ["VIETCOMBANK"] = "970436",
        ["ICB"] = "970415",
        ["VTB"] = "970415",
        ["VIETINBANK"] = "970415",
        ["TCB"] = "970407",
        ["TECHCOMBANK"] = "970407",
        ["BIDV"] = "970418",
        ["ACB"] = "970416",
        ["VPB"] = "970432",
        ["VPBANK"] = "970432",
        ["TPB"] = "970423",
        ["TPBANK"] = "970423",
        ["SACOMBANK"] = "970403",
        ["STB"] = "970403",
        ["AGRIBANK"] = "970405",
        ["OCB"] = "970448",
        ["MSB"] = "970426",
        ["VIB"] = "970441",
        ["SHB"] = "970443",
        ["HDBANK"] = "970437"
    };

    private static string Tlv(string tag, string value)
    {
        if (string.IsNullOrEmpty(value)) return string.Empty;
        return $"{tag}{value.Length:D2}{value}";
    }

    public static string NormalizeBankBin(string? rawBin)
    {
        var trimmed = (rawBin ?? string.Empty).Trim();
        if (string.IsNullOrEmpty(trimmed)) return "970422";
        if (BankShortCodeToBin.TryGetValue(trimmed, out var mapped))
            return mapped;

        var digits = new string(trimmed.Where(char.IsDigit).ToArray());
        return digits.Length >= 6 ? digits[..6] : "970422";
    }

    public static string NormalizeAccountNumber(string? rawAccount)
    {
        if (string.IsNullOrWhiteSpace(rawAccount)) return string.Empty;
        return new string(rawAccount.Trim().Where(c => char.IsLetterOrDigit(c)).ToArray());
    }

    public static string NormalizeAddInfo(string? rawInfo, int maxLength = 50)
    {
        if (string.IsNullOrWhiteSpace(rawInfo)) return string.Empty;

        var formD = rawInfo.Trim().Normalize(NormalizationForm.FormD);
        var sb = new StringBuilder(formD.Length);
        foreach (var ch in formD)
        {
            var cat = CharUnicodeInfo.GetUnicodeCategory(ch);
            if (cat == UnicodeCategory.NonSpacingMark) continue;
            var mapped = ch switch
            {
                'Đ' => 'D',
                'đ' => 'd',
                _ => ch
            };
            if ((mapped >= 'A' && mapped <= 'Z')
                || (mapped >= 'a' && mapped <= 'z')
                || (mapped >= '0' && mapped <= '9')
                || mapped == ' ' || mapped == '-' || mapped == '.' || mapped == '_' || mapped == '/')
            {
                sb.Append(mapped);
            }
            else if (char.IsWhiteSpace(mapped))
            {
                sb.Append(' ');
            }
        }

        var collapsed = Regex.Replace(sb.ToString(), @"\s+", " ").Trim();
        if (collapsed.Length > maxLength)
            collapsed = collapsed[..maxLength].TrimEnd();
        return collapsed;
    }

    /// <summary>
    /// Tính CRC-16/CCITT-FALSE (polynomial 0x1021, init 0xFFFF, no reflection, xorOut 0x0000)
    /// theo tiêu chuẩn EMVCo Merchant-Presented QR Code.
    /// </summary>
    public static string ComputeCrc16CcittFalse(string input)
    {
        var bytes = Encoding.UTF8.GetBytes(input ?? string.Empty);
        ushort crc = 0xFFFF;
        foreach (var b in bytes)
        {
            crc ^= (ushort)(b << 8);
            for (var i = 0; i < 8; i++)
            {
                crc = (crc & 0x8000) != 0
                    ? (ushort)((crc << 1) ^ 0x1021)
                    : (ushort)(crc << 1);
            }
        }
        return crc.ToString("X4", CultureInfo.InvariantCulture);
    }

    /// <summary>
    /// Sinh chuỗi EMVCo / VietQR NAPAS 247 chuẩn quốc gia để ứng dụng ngân hàng VN quét trực tiếp.
    /// </summary>
    public static string BuildEmvCoPayload(
        string? bankBin,
        string? accountNumber,
        decimal? amount = null,
        string? addInfo = null)
    {
        var cleanBin = NormalizeBankBin(bankBin);
        var cleanAccount = NormalizeAccountNumber(accountNumber);
        if (string.IsNullOrEmpty(cleanAccount))
            return string.Empty;

        var roundedAmount = amount.HasValue && amount.Value >= 1m
            ? Math.Round(amount.Value, 0, MidpointRounding.AwayFromZero)
            : (decimal?)null;

        var beneficiaryOrg = Tlv("00", cleanBin) + Tlv("01", cleanAccount);
        var consumerAccountInfo = Tlv("00", NapasGuid)
            + Tlv("01", beneficiaryOrg)
            + Tlv("02", NapasAccountServiceCode);

        var sb = new StringBuilder();
        sb.Append(Tlv("00", "01")); // Payload Format Indicator
        sb.Append(Tlv("01", roundedAmount.HasValue ? "12" : "11")); // 12 = Dynamic, 11 = Static
        sb.Append(Tlv("38", consumerAccountInfo)); // NAPAS VietQR
        sb.Append(Tlv("53", CurrencyVnd)); // VND
        if (roundedAmount.HasValue)
        {
            sb.Append(Tlv("54", roundedAmount.Value.ToString("0", CultureInfo.InvariantCulture)));
        }
        sb.Append(Tlv("58", CountryVn));

        var cleanInfo = NormalizeAddInfo(addInfo);
        if (!string.IsNullOrEmpty(cleanInfo))
        {
            sb.Append(Tlv("62", Tlv("08", cleanInfo)));
        }

        sb.Append("6304");
        var crc = ComputeCrc16CcittFalse(sb.ToString());
        sb.Append(crc);
        return sb.ToString();
    }

    public static bool TryExtractParamsFromVietQrUri(
        Uri? uri,
        out string bankBin,
        out string accountNumber,
        out decimal? amount,
        out string? addInfo)
    {
        bankBin = string.Empty;
        accountNumber = string.Empty;
        amount = null;
        addInfo = null;

        if (uri == null) return false;
        var match = VietQrImagePathRegex.Match(uri.AbsolutePath);
        if (!match.Success) return false;

        bankBin = NormalizeBankBin(match.Groups["bin"].Value);
        accountNumber = NormalizeAccountNumber(match.Groups["acc"].Value);
        if (string.IsNullOrEmpty(accountNumber)) return false;

        if (!string.IsNullOrEmpty(uri.Query))
        {
            var qs = QueryHelpers.ParseQuery(uri.Query);
            if (qs.TryGetValue("amount", out var rawAmount)
                && decimal.TryParse(rawAmount.ToString(), NumberStyles.Number, CultureInfo.InvariantCulture, out var parsedAmount)
                && parsedAmount > 0)
            {
                amount = parsedAmount;
            }
            if (qs.TryGetValue("addInfo", out var rawInfo) && !string.IsNullOrWhiteSpace(rawInfo))
            {
                addInfo = rawInfo.ToString();
            }
        }

        return true;
    }

    /// <summary>
    /// Dựng ảnh PNG QR chuẩn sắc nét (pure C# bằng QRCoder.PngByteQRCode, không phụ thuộc thư viện native).
    /// </summary>
    public static byte[] RenderPngBytes(string payload, int pixelsPerModule = 10)
    {
        if (string.IsNullOrWhiteSpace(payload))
            throw new ArgumentException("QR payload không được rỗng.", nameof(payload));

        var safePixels = Math.Clamp(pixelsPerModule, 4, 20);
        using var generator = new QRCodeGenerator();
        using var qrData = generator.CreateQrCode(payload, QRCodeGenerator.ECCLevel.M);
        var pngQr = new PngByteQRCode(qrData);
        return pngQr.GetGraphic(safePixels, drawQuietZones: true);
    }
}
