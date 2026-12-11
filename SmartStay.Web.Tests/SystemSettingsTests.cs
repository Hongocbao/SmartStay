using System.Reflection;
using System.Security.Claims;
using System.Text.Json;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Http;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.Logging.Abstractions;
using SmartStay.Web.Controllers;
using Xunit;

namespace SmartStay.Web.Tests;

public class SystemSettingsTests
{
    private static HeThongApiController CreateController(
        TestEnv env,
        SmartStay.Web.Data.SmartStayDbContext db,
        int userId,
        string role = "Admin",
        Dictionary<string, string?>? configValues = null)
    {
        var cfg = new ConfigurationBuilder()
            .AddInMemoryCollection(configValues ?? new Dictionary<string, string?>())
            .Build();
        var ctrl = new HeThongApiController(db, cfg, NullLogger<HeThongApiController>.Instance, env.Hub)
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
}
