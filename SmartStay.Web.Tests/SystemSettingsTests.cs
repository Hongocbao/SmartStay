using System.Net;
using System.Net.Http;
using System.Reflection;
using System.Security.Claims;
using System.Text.Json;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Http;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.Logging.Abstractions;
using SmartStay.Web.Controllers;
using SmartStay.Web.Models;
using SmartStay.Web.Services;
using Xunit;

namespace SmartStay.Web.Tests;

[CollectionDefinition("GeminiEnvSensitive", DisableParallelization = true)]
public sealed class GeminiEnvSensitiveCollection { }

[Collection("GeminiEnvSensitive")]
public class SystemSettingsTests
{
    private sealed class RecordingHttpMessageHandler(Func<HttpRequestMessage, HttpResponseMessage> handler) : HttpMessageHandler
    {
        public List<(HttpMethod Method, Uri? RequestUri)> Requests { get; } = new();

        protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken cancellationToken)
        {
            Requests.Add((request.Method, request.RequestUri));
            return Task.FromResult(handler(request));
        }
    }

    private static HeThongApiController CreateController(
        TestEnv env,
        SmartStay.Web.Data.SmartStayDbContext db,
        int userId,
        string role = "Admin",
        Dictionary<string, string?>? configValues = null,
        HttpClient? httpClient = null)
    {
        var cfg = new ConfigurationBuilder()
            .AddInMemoryCollection(configValues ?? new Dictionary<string, string?>())
            .Build();
        return CreateController(env, db, userId, role, cfg, httpClient);
    }

    private static HeThongApiController CreateController(
        TestEnv env,
        SmartStay.Web.Data.SmartStayDbContext db,
        int userId,
        string role,
        IConfiguration cfg,
        HttpClient? httpClient = null)
    {
        var ctrl = new HeThongApiController(db, cfg, NullLogger<HeThongApiController>.Instance, env.Hub, httpClient)
        {
            ControllerContext = new ControllerContext
            {
                HttpContext = new DefaultHttpContext
                {
                    User = new ClaimsPrincipal(new ClaimsIdentity(new[]
                    {
                        new Claim(ClaimTypes.NameIdentifier, userId.ToString()),
                        new Claim(ClaimTypes.Role, role)
                    }, "test"))
                }
            }
        };
        return ctrl;
    }

    [Fact]
    public async Task PutAndGetSystemConfig_PersistsAllFourTabsToDatabase()
    {
        using var env = new TestEnv();

        // 1. Save full 4-tab configuration
        using (var dbWrite = env.NewDb())
        {
            var ctrl = CreateController(env, dbWrite, env.AdminId, "Admin");
            var res = await ctrl.UpdateSystemConfig(new UpdateSystemConfigDto
            {
                BuildingName = "SmartStay Tower Bình Thạnh",
                BuildingAddress = "123 Ung Văn Khiêm, Bình Thạnh, TP.HCM",
                Hotline = "0909 888 777",
                MeterClosingDay = 25,
                DueDays = 7,
                BankBin = "970436",
                AccountNumber = "0123456789",
                AccountHolder = "cong ty tnhh smartstay",
                ElectricPrices = new List<decimal> { 1850, 1950, 2250, 2850 },
                WaterPrices = new List<decimal> { 7200, 13200, 16200 },
                FixedServiceFee = 250000m,
                SlaUrgentHours = 1,
                SlaHighHours = 6,
                SlaMediumHours = 18,
                SlaLowHours = 48,
                AllowSelfRegister = false,
                ChatMaxImageMb = 15
            });

            var ok = Assert.IsType<OkObjectResult>(res);
            var json = JsonSerializer.Serialize(ok.Value);
            Assert.Contains("\"success\":true", json);
        }

        // 2. Read back in a fresh DbContext (simulating F5 / server restart)
        using (var dbRead = env.NewDb())
        {
            var ctrl = CreateController(env, dbRead, env.ManagerAId, "QuanLy");
            var res = await ctrl.GetSystemConfig();
            var ok = Assert.IsType<OkObjectResult>(res);
            using var doc = JsonDocument.Parse(JsonSerializer.Serialize(ok.Value));
            var root = doc.RootElement;

            Assert.Equal("SmartStay Tower Bình Thạnh", root.GetProperty("buildingName").GetString());
            Assert.Equal("123 Ung Văn Khiêm, Bình Thạnh, TP.HCM", root.GetProperty("buildingAddress").GetString());
            Assert.Equal("0909 888 777", root.GetProperty("hotline").GetString());
            Assert.Equal(25, root.GetProperty("meterClosingDay").GetInt32());
            Assert.Equal(7, root.GetProperty("soNgayHanThanhToan").GetInt32());

            Assert.Equal("970436", root.GetProperty("maNganHang").GetString());
            Assert.Equal("0123456789", root.GetProperty("soTaiKhoanNganHang").GetString());
            Assert.Equal("CONG TY TNHH SMARTSTAY", root.GetProperty("tenChuTaiKhoan").GetString());
            Assert.Equal(250000m, root.GetProperty("fixedServiceFee").GetDecimal());

            var eTiers = root.GetProperty("electricTiers").EnumerateArray().ToList();
            Assert.Equal(4, eTiers.Count);
            Assert.Equal(1850m, eTiers[0].GetProperty("donGia").GetDecimal());
            Assert.Equal(2850m, eTiers[3].GetProperty("donGia").GetDecimal());

            var wTiers = root.GetProperty("waterTiers").EnumerateArray().ToList();
            Assert.Equal(3, wTiers.Count);
            Assert.Equal(7200m, wTiers[0].GetProperty("donGia").GetDecimal());
            Assert.Equal(16200m, wTiers[2].GetProperty("donGia").GetDecimal());

            Assert.Equal(1, root.GetProperty("slaUrgentHours").GetInt32());
            Assert.Equal(6, root.GetProperty("slaHighHours").GetInt32());
            Assert.Equal(18, root.GetProperty("slaMediumHours").GetInt32());
            Assert.Equal(48, root.GetProperty("slaLowHours").GetInt32());
            Assert.False(root.GetProperty("allowSelfRegister").GetBoolean());
            Assert.Equal(15, root.GetProperty("chatMaxImageMb").GetInt32());
        }
    }

    [Fact]
    public async Task HealthCheck_ReturnsFourServicesAndNeverExposesSecrets()
    {
        using var env = new TestEnv();
        using var db = env.NewDb();

        const string fakeServiceKey = "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.SUPER_SECRET_TEST_KEY";
        const string fakeGeminiKey = "AIzaSyFAKE_SECRET_GEMINI_KEY_123456789";

        var ctrl = CreateController(env, db, env.AdminId, "Admin", new Dictionary<string, string?>
        {
            ["Supabase:Url"] = "",
            ["Supabase:ServiceRoleKey"] = fakeServiceKey,
            ["Gemini:ApiKey"] = fakeGeminiKey
        });

        var res = await ctrl.HealthCheck(CancellationToken.None);
        var ok = Assert.IsType<OkObjectResult>(res);
        var json = JsonSerializer.Serialize(ok.Value);

        // Must NEVER leak raw secrets
        Assert.DoesNotContain(fakeServiceKey, json);
        Assert.DoesNotContain(fakeGeminiKey, json);
        Assert.DoesNotContain("AIzaSy", json);

        using var doc = JsonDocument.Parse(json);
        var services = doc.RootElement.GetProperty("services").EnumerateArray().ToList();
        Assert.Equal(4, services.Count);

        var keys = services.Select(s => s.GetProperty("key").GetString()).ToList();
        Assert.Contains("postgres", keys);
        Assert.Contains("storage", keys);
        Assert.Contains("signalr", keys);
        Assert.Contains("gemini", keys);

        // PostgreSQL (in-memory SQLite in test) and SignalR HubContext must be online
        var pg = services.First(s => s.GetProperty("key").GetString() == "postgres");
        Assert.True(pg.GetProperty("online").GetBoolean());
        var sr = services.First(s => s.GetProperty("key").GetString() == "signalr");
        Assert.True(sr.GetProperty("online").GetBoolean());
    }

    [Fact]
    public async Task HealthCheck_EmptyGeminiApiKeyInAppSettings_FallsBackToEnvironmentVariableAndMatchesBootstrap()
    {
        using var env = new TestEnv();
        using var db = env.NewDb();

        const string fakeVertexKey = "AQ.FAKE_VERTEX_EXPRESS_KEY_FOR_UNIT_TEST_ONLY";
        var prevGeminiEnv = Environment.GetEnvironmentVariable("GEMINI_API_KEY");
        var prevGoogleEnv = Environment.GetEnvironmentVariable("GOOGLE_API_KEY");

        try
        {
            Environment.SetEnvironmentVariable("GEMINI_API_KEY", fakeVertexKey);
            Environment.SetEnvironmentVariable("GOOGLE_API_KEY", null);

            // Giả lập đúng appsettings.json thực tế có chuỗi rỗng "" cho cả Gemini:ApiKey và GEMINI_API_KEY
            var cfg = new ConfigurationBuilder()
                .AddInMemoryCollection(new Dictionary<string, string?>
                {
                    ["GEMINI_API_KEY"] = "",
                    ["Gemini:ApiKey"] = "",
                    ["Supabase:Url"] = ""
                })
                .Build();

            // Google API gateway root HEAD trả 404 (< 500 -> cổng sẵn sàng, không tốn quota)
            var handler = new RecordingHttpMessageHandler(_ => new HttpResponseMessage(HttpStatusCode.NotFound));
            using var mockHttp = new HttpClient(handler);

            var ctrl = CreateController(env, db, env.AdminId, "Admin", cfg, mockHttp);
            var res = await ctrl.HealthCheck(CancellationToken.None);
            var ok = Assert.IsType<OkObjectResult>(res);
            var json = JsonSerializer.Serialize(ok.Value);

            // Không bao giờ lộ raw API key trong response JSON hay URL probe
            Assert.DoesNotContain(fakeVertexKey, json);
            Assert.DoesNotContain("AQ.FAKE", json);

            using var doc = JsonDocument.Parse(json);
            var services = doc.RootElement.GetProperty("services").EnumerateArray().ToList();
            var gemini = services.First(s => s.GetProperty("key").GetString() == "gemini");

            Assert.True(gemini.GetProperty("online").GetBoolean());
            Assert.Contains("Vertex AI / Gemini", gemini.GetProperty("detail").GetString());

            // Đảm bảo probe đúng host Vertex AI (aiplatform.googleapis.com) cho khóa AQ. và không gửi key trên URL
            Assert.Single(handler.Requests);
            Assert.Equal(HttpMethod.Head, handler.Requests[0].Method);
            Assert.Equal("https://aiplatform.googleapis.com/", handler.Requests[0].RequestUri?.AbsoluteUri);
            Assert.True(string.IsNullOrEmpty(handler.Requests[0].RequestUri?.Query));

            // Đảm bảo AiCopilotService.GetBootstrapAsync dùng chung logic -> llmOnline khớp health-check
            var ai = new AiCopilotService(
                db,
                env.NewService(db),
                new DashboardSummaryService(db, NullLogger<DashboardSummaryService>.Instance),
                cfg,
                NullLogger<AiCopilotService>.Instance);
            var bootstrap = await ai.GetBootstrapAsync(TestEnv.Principal(env.AdminId));
            Assert.NotNull(bootstrap);
            Assert.True(bootstrap!.LlmOnline);
            Assert.Equal("gemini-2.5-flash", bootstrap.LlmModel);
        }
        finally
        {
            Environment.SetEnvironmentVariable("GEMINI_API_KEY", prevGeminiEnv);
            Environment.SetEnvironmentVariable("GOOGLE_API_KEY", prevGoogleEnv);
        }
    }

    [Fact]
    public async Task HealthCheck_WithStandardAiStudioKeyInEnv_ProbesGenerativeLanguageHostAndReturnsOnline()
    {
        using var env = new TestEnv();
        using var db = env.NewDb();

        const string fakeStudioKey = "AIzaSyFAKE_STUDIO_KEY_FOR_UNIT_TEST_ONLY";
        var prevGeminiEnv = Environment.GetEnvironmentVariable("GEMINI_API_KEY");
        var prevGoogleEnv = Environment.GetEnvironmentVariable("GOOGLE_API_KEY");

        try
        {
            Environment.SetEnvironmentVariable("GEMINI_API_KEY", fakeStudioKey);
            Environment.SetEnvironmentVariable("GOOGLE_API_KEY", null);

            var cfg = new ConfigurationBuilder()
                .AddInMemoryCollection(new Dictionary<string, string?>
                {
                    ["Gemini:ApiKey"] = "",
                    ["Supabase:Url"] = ""
                })
                .Build();

            var handler = new RecordingHttpMessageHandler(_ => new HttpResponseMessage(HttpStatusCode.NotFound));
            using var mockHttp = new HttpClient(handler);

            var ctrl = CreateController(env, db, env.AdminId, "Admin", cfg, mockHttp);
            var res = await ctrl.HealthCheck(CancellationToken.None);
            var ok = Assert.IsType<OkObjectResult>(res);
            var json = JsonSerializer.Serialize(ok.Value);

            Assert.DoesNotContain(fakeStudioKey, json);
            Assert.DoesNotContain("AIzaSy", json);

            using var doc = JsonDocument.Parse(json);
            var gemini = doc.RootElement.GetProperty("services")
                .EnumerateArray()
                .First(s => s.GetProperty("key").GetString() == "gemini");

            Assert.True(gemini.GetProperty("online").GetBoolean());
            Assert.Single(handler.Requests);
            Assert.Equal("https://generativelanguage.googleapis.com/", handler.Requests[0].RequestUri?.AbsoluteUri);
        }
        finally
        {
            Environment.SetEnvironmentVariable("GEMINI_API_KEY", prevGeminiEnv);
            Environment.SetEnvironmentVariable("GOOGLE_API_KEY", prevGoogleEnv);
        }
    }

    [Fact]
    public void HeThongRoutesAndRbac_SupportCauHinhIndexAndAdminQuanLyOnly()
    {
        // Controller-level Authorize
        var mvcAuth = typeof(HeThongController).GetCustomAttribute<AuthorizeAttribute>();
        Assert.NotNull(mvcAuth);
        Assert.Equal("Admin,QuanLy", mvcAuth!.Roles);

        // Action-level routes for /CauHinh/Index, /CauHinh, /HeThong/CauHinh
        var action = typeof(HeThongController).GetMethod(nameof(HeThongController.CauHinh));
        Assert.NotNull(action);
        var templates = action!.GetCustomAttributes<HttpGetAttribute>()
            .Select(a => a.Template)
            .ToList();
        Assert.Contains("/CauHinh/Index", templates);
        Assert.Contains("/CauHinh", templates);
        Assert.Contains("/HeThong/CauHinh", templates);

        // API write & health-check endpoints require Admin,QuanLy
        var putAuth = typeof(HeThongApiController)
            .GetMethod(nameof(HeThongApiController.UpdateSystemConfig))!
            .GetCustomAttribute<AuthorizeAttribute>();
        Assert.Equal("Admin,QuanLy", putAuth?.Roles);

        var healthAuth = typeof(HeThongApiController)
            .GetMethod(nameof(HeThongApiController.HealthCheck))!
            .GetCustomAttribute<AuthorizeAttribute>();
        Assert.Equal("Admin,QuanLy", healthAuth?.Roles);
    }

    [Fact]
    public void AccountRegisterRoutes_AllowAnonymousAndSupportCuDanRegister()
    {
        var methods = typeof(AccountController).GetMethods()
            .Where(m => m.Name == nameof(AccountController.Register))
            .ToList();

        Assert.Equal(2, methods.Count);
        foreach (var m in methods)
        {
            Assert.NotNull(m.GetCustomAttribute<AllowAnonymousAttribute>());
        }

        var getTemplates = methods
            .SelectMany(m => m.GetCustomAttributes<HttpGetAttribute>())
            .Select(a => a.Template)
            .ToList();
        Assert.Contains("/Account/CuDanRegister", getTemplates);
        Assert.Contains("/Account/Register", getTemplates);

        var postTemplates = methods
            .SelectMany(m => m.GetCustomAttributes<HttpPostAttribute>())
            .Select(a => a.Template)
            .ToList();
        Assert.Contains("/Account/CuDanRegister", postTemplates);
        Assert.Contains("/Account/Register", postTemplates);
    }

    [Fact]
    public async Task AccountLogin_BlocksCuDanOnStaffOnlyWebPortal_AndRedirectsCuDanLogin()
    {
        var prevEnv = Environment.GetEnvironmentVariable("SMARTSTAY_ENABLE_WEB_RESIDENT_PORTAL");
        try
        {
            Environment.SetEnvironmentVariable("SMARTSTAY_ENABLE_WEB_RESIDENT_PORTAL", null);
            Assert.True(AccountController.IsStaffOnlyWebPortal);

            using var env = new TestEnv();
            using var db = env.NewDb();
            var ctrl = new AccountController(db, NullLogger<AccountController>.Instance);
            var httpContext = new DefaultHttpContext();
            httpContext.Request.Headers["X-Requested-With"] = "XMLHttpRequest";
            ctrl.ControllerContext = new ControllerContext { HttpContext = httpContext };

            // 1. Cư dân cố đăng nhập Web Admin (AJAX) -> trả 403 + residentPortalUrl
            var loginRes = await ctrl.Login(new LoginViewModel
            {
                TenDangNhap = "2380600133",
                MatKhau = "123456",
                VaiTro = "Auto"
            });

            var objRes = Assert.IsType<ObjectResult>(loginRes);
            Assert.Equal(StatusCodes.Status403Forbidden, objRes.StatusCode);
            var payload = System.Text.Json.JsonSerializer.Serialize(objRes.Value);
            Assert.Contains("isResidentPortalRedirect", payload);
            Assert.Contains("smartstay-client-rp4w.onrender.com", payload);

            // 2. GET /Account/CuDanLogin -> tự chuyển sang Cổng Cư dân
            var cuDanLoginRes = ctrl.CuDanLogin();
            var redirectRes = Assert.IsType<RedirectResult>(cuDanLoginRes);
            Assert.Equal(AccountController.ResidentPortalUrl, redirectRes.Url);

            // 3. GET /Account/Register -> mặc định vai trò nội bộ QuanLy khi tách cổng
            var regRes = Assert.IsType<ViewResult>(ctrl.Register());
            var regModel = Assert.IsType<CuDanRegisterViewModel>(regRes.Model);
            Assert.Equal("QuanLy", regModel.VaiTro);

            // 4. Có thể mở lại cổng Cư dân trên Web Admin qua biến môi trường (không xóa source code)
            Environment.SetEnvironmentVariable("SMARTSTAY_ENABLE_WEB_RESIDENT_PORTAL", "true");
            Assert.False(AccountController.IsStaffOnlyWebPortal);
        }
        finally
        {
            Environment.SetEnvironmentVariable("SMARTSTAY_ENABLE_WEB_RESIDENT_PORTAL", prevEnv);
        }
    }
}
