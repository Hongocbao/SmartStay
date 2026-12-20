using System.Net;
using System.Text.RegularExpressions;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Extensions.Caching.Memory;
using SmartStay.Web.Services;

namespace SmartStay.Web.Controllers;

/// <summary>
/// Proxy ảnh VietQR an toàn cho Web Admin và Flutter Web CanvasKit (khắc phục CORS/CORP và redirect .png -> .svg từ img.vietqr.io).
/// - Chỉ allowlist tuyệt đối host https://img.vietqr.io/image/... trên mọi bước chuyển hướng (tối đa 3 hop) để chống SSRF.
/// - Nếu upstream trả ảnh raster (PNG/JPEG/WebP): stream trực tiếp kèm CORS header.
/// - Nếu upstream chuyển hướng sang SVG (image/svg+xml): trả SVG cho trình duyệt hỗ trợ SVG (Web Admin &lt;img&gt;),
///   và tự dựng ảnh PNG chuẩn EMVCo/NAPAS 247 (CRC-16/CCITT-FALSE) bằng QRCoder cho Flutter Web CanvasKit / format=png.
/// </summary>
[ApiController]
[AllowAnonymous]
[Route("api/vietqr")]
public sealed class VietQrProxyApiController : ControllerBase
{
    private const string AllowedHost = "img.vietqr.io";
    private const int MaxImageBytes = 2 * 1024 * 1024; // 2 MB
    private const int MaxRedirects = 3;
    private static readonly TimeSpan CacheDuration = TimeSpan.FromMinutes(10);
    private static readonly Regex SafeSegmentRegex = new(@"^[A-Za-z0-9_-]{1,40}$", RegexOptions.Compiled);

    private static readonly HttpClient DefaultUpstreamHttp = new(new HttpClientHandler
    {
        AllowAutoRedirect = false,
        AutomaticDecompression = DecompressionMethods.GZip | DecompressionMethods.Deflate
    })
    {
        Timeout = TimeSpan.FromSeconds(10)
    };

    private readonly IMemoryCache _cache;
    private readonly HttpClient _http;
    private readonly ILogger<VietQrProxyApiController> _logger;

    private sealed record CachedQrImage(byte[] Bytes, string ContentType, string Source);

    public VietQrProxyApiController(
        IMemoryCache cache,
        ILogger<VietQrProxyApiController> logger,
        HttpClient? httpClient = null)
    {
        _cache = cache;
        _logger = logger;
        _http = httpClient ?? DefaultUpstreamHttp;
    }

    public static bool TryValidateVietQrUri(string? rawUrl, out Uri? safeUri, out string? error)
    {
        safeUri = null;
        error = null;

        if (string.IsNullOrWhiteSpace(rawUrl))
        {
            error = "Thiếu đường dẫn ảnh VietQR.";
            return false;
        }

        var trimmed = rawUrl.Trim();
        if (trimmed.Length > 1024)
        {
            error = "Đường dẫn VietQR vượt quá độ dài cho phép.";
            return false;
        }

        if (trimmed.Any(char.IsControl))
        {
            error = "Đường dẫn VietQR chứa ký tự không hợp lệ.";
            return false;
        }

        if (!Uri.TryCreate(trimmed, UriKind.Absolute, out var uri))
        {
            error = "Đường dẫn VietQR không đúng định dạng URL.";
            return false;
        }

        if (!string.Equals(uri.Scheme, Uri.UriSchemeHttps, StringComparison.OrdinalIgnoreCase))
        {
            error = "Chỉ cho phép giao thức HTTPS tới img.vietqr.io.";
            return false;
        }

        if (!string.Equals(uri.Host, AllowedHost, StringComparison.OrdinalIgnoreCase)
            || !uri.IsDefaultPort
            || !string.IsNullOrEmpty(uri.UserInfo))
        {
            error = "Host không nằm trong danh sách cho phép (chỉ chấp nhận img.vietqr.io).";
            return false;
        }

        var path = uri.AbsolutePath;
        if (!path.StartsWith("/image/", StringComparison.OrdinalIgnoreCase)
            || path.Contains("..", StringComparison.Ordinal)
            || path.Contains('\\', StringComparison.Ordinal))
        {
            error = "Đường dẫn ảnh VietQR không hợp lệ (phải bắt đầu bằng /image/).";
            return false;
        }

        safeUri = uri;
        return true;
    }

    [HttpGet("payload")]
    public IActionResult GetPayload(
        [FromQuery] string? bin = null,
        [FromQuery] string? account = null,
        [FromQuery] decimal? amount = null,
        [FromQuery] string? addInfo = null)
    {
        var cleanBin = VietQrPayloadGenerator.NormalizeBankBin(bin);
        var cleanAcc = VietQrPayloadGenerator.NormalizeAccountNumber(account);
        if (string.IsNullOrEmpty(cleanAcc))
        {
            return BadRequest(new
            {
                success = false,
                errorCode = "INVALID_VIETQR_PARAMS",
                message = "Thiếu số tài khoản ngân hàng hợp lệ để tạo mã VietQR EMVCo."
            });
        }

        var payload = VietQrPayloadGenerator.BuildEmvCoPayload(cleanBin, cleanAcc, amount, addInfo);
        ApplyCorsAndCacheHeaders();
        return Ok(new
        {
            success = true,
            bankBin = cleanBin,
            accountNumber = cleanAcc,
            amount = amount.HasValue && amount.Value >= 1m ? Math.Round(amount.Value, 0, MidpointRounding.AwayFromZero) : (decimal?)null,
            addInfo = VietQrPayloadGenerator.NormalizeAddInfo(addInfo),
            payload
        });
    }

    [HttpGet("image")]
    public async Task<IActionResult> GetImage(
        [FromQuery] string? url = null,
        [FromQuery] string? bin = null,
        [FromQuery] string? account = null,
        [FromQuery] string? template = "compact2",
        [FromQuery] decimal? amount = null,
        [FromQuery] string? addInfo = null,
        [FromQuery] string? accountName = null,
        [FromQuery] string? format = null,
        CancellationToken ct = default)
    {
        string? targetUrl = url;
        if (string.IsNullOrWhiteSpace(targetUrl))
        {
            var cleanBin = (bin ?? string.Empty).Trim();
            var cleanAcc = (account ?? string.Empty).Trim();
            var cleanTpl = string.IsNullOrWhiteSpace(template) ? "compact2" : template.Trim();

            if (!SafeSegmentRegex.IsMatch(cleanBin) || !SafeSegmentRegex.IsMatch(cleanAcc) || !SafeSegmentRegex.IsMatch(cleanTpl))
            {
                return BadRequest(new
                {
                    success = false,
                    errorCode = "INVALID_VIETQR_PARAMS",
                    message = "Cần truyền url hợp lệ (https://img.vietqr.io/image/...) hoặc cặp tham số bin & account hợp lệ."
                });
            }

            var qs = new List<string>();
            if (amount.HasValue && amount.Value > 0)
                qs.Add($"amount={Math.Round(amount.Value)}");
            if (!string.IsNullOrWhiteSpace(addInfo))
                qs.Add($"addInfo={Uri.EscapeDataString(addInfo.Trim())}");
            if (!string.IsNullOrWhiteSpace(accountName))
                qs.Add($"accountName={Uri.EscapeDataString(accountName.Trim())}");

            targetUrl = $"https://{AllowedHost}/image/{cleanBin}-{cleanAcc}-{cleanTpl}.png"
                + (qs.Count > 0 ? "?" + string.Join("&", qs) : string.Empty);
        }

        if (!TryValidateVietQrUri(targetUrl, out var safeUri, out var validationError) || safeUri == null)
        {
            return BadRequest(new
            {
                success = false,
                errorCode = "SSRF_BLOCKED",
                message = validationError ?? "URL không được phép truy cập qua VietQR proxy."
            });
        }

        var wantPng = string.Equals(format, "png", StringComparison.OrdinalIgnoreCase);
        var wantSvg = string.Equals(format, "svg", StringComparison.OrdinalIgnoreCase);
        var acceptHeader = Request?.Headers.Accept.ToString() ?? string.Empty;
        var clientAcceptsSvg = wantSvg
            || (!wantPng && acceptHeader.Contains("image/svg+xml", StringComparison.OrdinalIgnoreCase));

        var variantKey = clientAcceptsSvg ? "svg-ok" : "raster";
        var cacheKey = $"vietqr-img:{variantKey}:{safeUri.AbsoluteUri}";
        if (_cache.TryGetValue(cacheKey, out CachedQrImage? cached) && cached != null)
        {
            ApplyCorsAndCacheHeaders(cached.Source);
            return File(cached.Bytes, cached.ContentType);
        }

        try
        {
            var currentUri = safeUri;
            HttpResponseMessage? resp = null;

            for (var hop = 0; hop <= MaxRedirects; hop++)
            {
                using var reqMsg = new HttpRequestMessage(HttpMethod.Get, currentUri);
                reqMsg.Headers.Accept.ParseAdd("image/png,image/jpeg,image/webp,image/svg+xml,image/*;q=0.8");

                var currentResp = await _http.SendAsync(reqMsg, HttpCompletionOption.ResponseHeadersRead, ct);
                var statusCode = (int)currentResp.StatusCode;
                if (statusCode >= 300 && statusCode < 400)
                {
                    var location = currentResp.Headers.Location;
                    currentResp.Dispose();

                    if (location == null || !Uri.TryCreate(currentUri, location, out var nextUri))
                    {
                        _logger.LogWarning("VietQR proxy blocked malformed upstream redirect ({Status}) for {Path}", statusCode, currentUri.AbsolutePath);
                        return StatusCode(StatusCodes.Status502BadGateway, new
                        {
                            success = false,
                            errorCode = "SSRF_REDIRECT_BLOCKED",
                            message = "Không cho phép chuyển hướng không hợp lệ từ img.vietqr.io."
                        });
                    }

                    if (!TryValidateVietQrUri(nextUri.AbsoluteUri, out var validatedNext, out _) || validatedNext == null)
                    {
                        _logger.LogWarning("VietQR proxy blocked off-host redirect ({Status}) to {Host}", statusCode, nextUri.Host);
                        return StatusCode(StatusCodes.Status502BadGateway, new
                        {
                            success = false,
                            errorCode = "SSRF_REDIRECT_BLOCKED",
                            message = "Không cho phép chuyển hướng ra ngoài img.vietqr.io."
                        });
                    }

                    if (hop == MaxRedirects)
                    {
                        _logger.LogWarning("VietQR proxy exceeded max redirects ({MaxRedirects}) for {Path}", MaxRedirects, safeUri.AbsolutePath);
                        return StatusCode(StatusCodes.Status502BadGateway, new
                        {
                            success = false,
                            errorCode = "TOO_MANY_REDIRECTS",
                            message = "Quá số lần chuyển hướng cho phép từ img.vietqr.io."
                        });
                    }

                    currentUri = validatedNext;
                    continue;
                }

                resp = currentResp;
                break;
            }

            if (resp == null)
            {
                return StatusCode(StatusCodes.Status502BadGateway, new
                {
                    success = false,
                    message = "Không nhận được phản hồi hợp lệ từ img.vietqr.io."
                });
            }

            using (resp)
            {
                if (!resp.IsSuccessStatusCode)
                {
                    return StatusCode(StatusCodes.Status502BadGateway, new
                    {
                        success = false,
                        message = $"Không tải được ảnh VietQR từ img.vietqr.io (HTTP {(int)resp.StatusCode})."
                    });
                }

                var contentType = resp.Content.Headers.ContentType?.MediaType ?? "image/png";
                if (!contentType.StartsWith("image/", StringComparison.OrdinalIgnoreCase))
                {
                    return StatusCode(StatusCodes.Status502BadGateway, new
                    {
                        success = false,
                        message = "Phản hồi từ img.vietqr.io không phải định dạng hình ảnh."
                    });
                }

                // Nếu upstream trả SVG nhưng client (VD Flutter Web CanvasKit Image.network hoặc ?format=png) cần ảnh PNG raster,
                // sinh trực tiếp PNG VietQR chuẩn EMVCo / NAPAS 247 (CRC-16/CCITT-FALSE) bằng QRCoder.
                if (contentType.Equals("image/svg+xml", StringComparison.OrdinalIgnoreCase) && !clientAcceptsSvg)
                {
                    if (TryBuildEmvCoPng(safeUri, bin, account, amount, addInfo, out var emvPngBytes))
                    {
                        _cache.Set(cacheKey, new CachedQrImage(emvPngBytes, "image/png", "emvco-png"), new MemoryCacheEntryOptions
                        {
                            AbsoluteExpirationRelativeToNow = CacheDuration,
                            Size = 1
                        });
                        ApplyCorsAndCacheHeaders("emvco-png");
                        return File(emvPngBytes, "image/png");
                    }
                }

                if (resp.Content.Headers.ContentLength is > MaxImageBytes)
                {
                    return StatusCode(StatusCodes.Status502BadGateway, new
                    {
                        success = false,
                        message = "Ảnh VietQR vượt quá dung lượng cho phép."
                    });
                }

                await using var stream = await resp.Content.ReadAsStreamAsync(ct);
                using var ms = new MemoryStream();
                var buffer = new byte[16 * 1024];
                int read;
                while ((read = await stream.ReadAsync(buffer, ct)) > 0)
                {
                    if (ms.Length + read > MaxImageBytes)
                    {
                        return StatusCode(StatusCodes.Status502BadGateway, new
                        {
                            success = false,
                            message = "Ảnh VietQR vượt quá dung lượng cho phép."
                        });
                    }
                    ms.Write(buffer, 0, read);
                }

                var bytes = ms.ToArray();
                if (bytes.Length == 0)
                {
                    return StatusCode(StatusCodes.Status502BadGateway, new
                    {
                        success = false,
                        message = "Ảnh VietQR rỗng."
                    });
                }

                var source = contentType.Equals("image/svg+xml", StringComparison.OrdinalIgnoreCase)
                    ? "vietqr-svg"
                    : "vietqr-upstream";
                _cache.Set(cacheKey, new CachedQrImage(bytes, contentType, source), new MemoryCacheEntryOptions
                {
                    AbsoluteExpirationRelativeToNow = CacheDuration,
                    Size = 1
                });

                ApplyCorsAndCacheHeaders(source);
                return File(bytes, contentType);
            }
        }
        catch (OperationCanceledException) when (!ct.IsCancellationRequested)
        {
            return StatusCode(StatusCodes.Status504GatewayTimeout, new
            {
                success = false,
                message = "Quá thời gian tải ảnh VietQR từ img.vietqr.io."
            });
        }
        catch (Exception ex)
        {
            _logger.LogWarning(ex, "VietQR proxy failed to fetch {Path}", safeUri.AbsolutePath);
            return StatusCode(StatusCodes.Status502BadGateway, new
            {
                success = false,
                message = "Lỗi kết nối tới img.vietqr.io."
            });
        }
    }

    private static bool TryBuildEmvCoPng(
        Uri safeUri,
        string? queryBin,
        string? queryAccount,
        decimal? queryAmount,
        string? queryAddInfo,
        out byte[] pngBytes)
    {
        pngBytes = Array.Empty<byte>();

        string resolvedBin = string.Empty;
        string resolvedAccount = string.Empty;
        decimal? resolvedAmount = queryAmount;
        string? resolvedInfo = queryAddInfo;

        if (!string.IsNullOrWhiteSpace(queryBin) && !string.IsNullOrWhiteSpace(queryAccount))
        {
            resolvedBin = VietQrPayloadGenerator.NormalizeBankBin(queryBin);
            resolvedAccount = VietQrPayloadGenerator.NormalizeAccountNumber(queryAccount);
        }
        else if (VietQrPayloadGenerator.TryExtractParamsFromVietQrUri(
                     safeUri,
                     out var parsedBin,
                     out var parsedAcc,
                     out var parsedAmt,
                     out var parsedInfo))
        {
            resolvedBin = parsedBin;
            resolvedAccount = parsedAcc;
            resolvedAmount ??= parsedAmt;
            resolvedInfo ??= parsedInfo;
        }

        if (string.IsNullOrEmpty(resolvedAccount))
            return false;

        var payload = VietQrPayloadGenerator.BuildEmvCoPayload(resolvedBin, resolvedAccount, resolvedAmount, resolvedInfo);
        if (string.IsNullOrEmpty(payload))
            return false;

        pngBytes = VietQrPayloadGenerator.RenderPngBytes(payload, pixelsPerModule: 10);
        return pngBytes.Length > 0;
    }

    private void ApplyCorsAndCacheHeaders(string? qrSource = null)
    {
        if (Response?.Headers == null) return;
        Response.Headers["Access-Control-Allow-Origin"] = "*";
        Response.Headers["Cross-Origin-Resource-Policy"] = "cross-origin";
        Response.Headers["Cache-Control"] = "public, max-age=600";
        Response.Headers["X-Content-Type-Options"] = "nosniff";
        if (!string.IsNullOrWhiteSpace(qrSource))
        {
            Response.Headers["X-SmartStay-Qr-Source"] = qrSource;
        }
    }
}
