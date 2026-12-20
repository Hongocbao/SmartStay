using System.Net;
using System.Text.RegularExpressions;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Extensions.Caching.Memory;

namespace SmartStay.Web.Controllers;

/// <summary>
/// Proxy ảnh VietQR an toàn cho Flutter Web CanvasKit (khắc phục CORS/CORP khi tải ảnh từ img.vietqr.io).
/// Chỉ allowlist tuyệt đối host https://img.vietqr.io/image/... để chống SSRF.
/// </summary>
[ApiController]
[AllowAnonymous]
[Route("api/vietqr")]
public sealed class VietQrProxyApiController : ControllerBase
{
    private const string AllowedHost = "img.vietqr.io";
    private const int MaxImageBytes = 2 * 1024 * 1024; // 2 MB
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

    private sealed record CachedQrImage(byte[] Bytes, string ContentType);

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

    [HttpGet("image")]
    public async Task<IActionResult> GetImage(
        [FromQuery] string? url = null,
        [FromQuery] string? bin = null,
        [FromQuery] string? account = null,
        [FromQuery] string? template = "compact2",
        [FromQuery] decimal? amount = null,
        [FromQuery] string? addInfo = null,
        [FromQuery] string? accountName = null,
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

        var cacheKey = $"vietqr-img:{safeUri.AbsoluteUri}";
        if (_cache.TryGetValue(cacheKey, out CachedQrImage? cached) && cached != null)
        {
            ApplyCorsAndCacheHeaders();
            return File(cached.Bytes, cached.ContentType);
        }

        try
        {
            using var reqMsg = new HttpRequestMessage(HttpMethod.Get, safeUri);
            reqMsg.Headers.Accept.ParseAdd("image/png,image/jpeg,image/webp,image/*;q=0.8");

            using var resp = await _http.SendAsync(reqMsg, HttpCompletionOption.ResponseHeadersRead, ct);
            if ((int)resp.StatusCode >= 300 && (int)resp.StatusCode < 400)
            {
                _logger.LogWarning("VietQR proxy blocked upstream redirect ({Status}) for {Url}", (int)resp.StatusCode, safeUri.AbsolutePath);
                return StatusCode(StatusCodes.Status502BadGateway, new
                {
                    success = false,
                    message = "Không cho phép chuyển hướng ra ngoài img.vietqr.io."
                });
            }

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

            _cache.Set(cacheKey, new CachedQrImage(bytes, contentType), new MemoryCacheEntryOptions
            {
                AbsoluteExpirationRelativeToNow = CacheDuration,
                Size = 1
            });

            ApplyCorsAndCacheHeaders();
            return File(bytes, contentType);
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

    private void ApplyCorsAndCacheHeaders()
    {
        if (Response?.Headers == null) return;
        Response.Headers["Access-Control-Allow-Origin"] = "*";
        Response.Headers["Cross-Origin-Resource-Policy"] = "cross-origin";
        Response.Headers["Cache-Control"] = "public, max-age=600";
        Response.Headers["X-Content-Type-Options"] = "nosniff";
    }
}
