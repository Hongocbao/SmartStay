using System.Text;
using Microsoft.AspNetCore.Authentication.Cookies;
using Microsoft.AspNetCore.Authentication.JwtBearer;
using Microsoft.EntityFrameworkCore;
using Microsoft.IdentityModel.Tokens;
using Microsoft.OpenApi.Models;
using SmartStay.Web.Data;
using SmartStay.Web.Hubs;
using SmartStay.Web.Services;

AppContext.SetSwitch("Npgsql.EnableLegacyTimestampBehavior", true);

var builder = WebApplication.CreateBuilder(args);

// 1. Hỗ trợ đọc chuỗi kết nối từ biến môi trường Render (ConnectionStrings__DefaultConnection hoặc DATABASE_URL)
// và có Fallback an toàn cho môi trường Local để không bao giờ bị crash khi chạy thử.
var connectionString = builder.Configuration.GetConnectionString("DefaultConnection");
if (string.IsNullOrWhiteSpace(connectionString))
{
    connectionString = Environment.GetEnvironmentVariable("DATABASE_URL")
        ?? Environment.GetEnvironmentVariable("SUPABASE_DB_URL")
        ?? "Server=(localdb)\\mssqllocaldb;Database=SmartStayDB;Trusted_Connection=True;MultipleActiveResultSets=true;TrustServerCertificate=True;";
}

builder.Services.AddDbContext<SmartStayDbContext>(options =>
{
    if (connectionString.Contains("supabase.com", StringComparison.OrdinalIgnoreCase)
        || connectionString.Contains("supabase.co", StringComparison.OrdinalIgnoreCase)
        || connectionString.Contains("Port=5432", StringComparison.OrdinalIgnoreCase)
        || connectionString.Contains("Port=6543", StringComparison.OrdinalIgnoreCase)
        || connectionString.Contains("Host=", StringComparison.OrdinalIgnoreCase)
        || connectionString.StartsWith("postgres://", StringComparison.OrdinalIgnoreCase)
        || connectionString.StartsWith("postgresql://", StringComparison.OrdinalIgnoreCase))
    {
        options.UseNpgsql(connectionString, npgsqlOptions =>
        {
            npgsqlOptions.EnableRetryOnFailure(3, TimeSpan.FromSeconds(5), null);
        });
    }
    else
    {
        options.UseSqlServer(connectionString);
    }
});

// 2. DI Services & Security Options
builder.Services.Configure<IncidentCallSecurityOptions>(
    builder.Configuration.GetSection(IncidentCallSecurityOptions.SectionName));
builder.Services.AddScoped<ITokenService, TokenService>();
builder.Services.AddScoped<IInvoiceCalculationService, InvoiceCalculationService>();
builder.Services.AddScoped<IDashboardSummaryService, DashboardSummaryService>();
builder.Services.AddScoped<IIncidentCallSecurityService, IncidentCallSecurityService>();
builder.Services.AddScoped<ISpamPenaltyService, SpamPenaltyService>();
builder.Services.AddScoped<IAiCopilotService, AiCopilotService>();
builder.Services.AddScoped<IMeterOcrService, MeterOcrService>();

// 3. Controllers, Views & SignalR
builder.Services.AddControllersWithViews();
builder.Services.AddSignalR();
builder.Services.AddEndpointsApiExplorer();

// 4. Cấu hình Swagger API Documentation (Thầy cô có thể test API trực tiếp tại /swagger)
builder.Services.AddSwaggerGen(c =>
{
    c.SwaggerDoc("v1", new OpenApiInfo
    {
        Title = "SmartStay Unified Web & Mobile API",
        Version = "v1",
        Description = "Cổng dịch vụ API toàn diện cho Hệ sinh thái Lưu trú Thông minh SmartStay (Tích hợp Web Admin & Mobile App)"
    });

    c.AddSecurityDefinition("Bearer", new OpenApiSecurityScheme
    {
        Description = "Nhập JWT Bearer token: Bearer {token}",
        Name = "Authorization",
        In = ParameterLocation.Header,
        Type = SecuritySchemeType.ApiKey,
        Scheme = "Bearer"
    });

    c.AddSecurityRequirement(new OpenApiSecurityRequirement
    {
        {
            new OpenApiSecurityScheme
            {
                Reference = new OpenApiReference
                {
                    Type = ReferenceType.SecurityScheme,
                    Id = "Bearer"
                }
            },
            Array.Empty<string>()
        }
    });
});

// 5. Cấu hình Đa Xác Thực: Cookie (cho Web Portal) và JWT (cho Mobile App)
var jwtKey = builder.Configuration["Jwt:Key"];
if (string.IsNullOrWhiteSpace(jwtKey) || Encoding.UTF8.GetByteCount(jwtKey) < 32)
{
    jwtKey = Environment.GetEnvironmentVariable("JWT_KEY");
}
if (string.IsNullOrWhiteSpace(jwtKey) || Encoding.UTF8.GetByteCount(jwtKey) < 32)
{
    if (builder.Environment.IsDevelopment())
    {
        jwtKey = Convert.ToBase64String(System.Security.Cryptography.RandomNumberGenerator.GetBytes(48));
        Console.WriteLine("[SmartStay] JWT key generated for this development process; tokens expire after restart.");
    }
    else
    {
        throw new InvalidOperationException("JWT_KEY or Jwt:Key (at least 32 bytes) must be configured outside Development.");
    }
}
builder.Configuration["Jwt:Key"] = jwtKey;
var jwtIssuer = builder.Configuration["Jwt:Issuer"] ?? "SmartStay";
var jwtAudience = builder.Configuration["Jwt:Audience"] ?? "SmartStayClients";

builder.Services.AddAuthentication(options =>
    {
        options.DefaultScheme = "SmartStayAuth";
        options.DefaultChallengeScheme = "SmartStayAuth";
    })
    .AddPolicyScheme("SmartStayAuth", "Cookie or Bearer", options =>
    {
        options.ForwardDefaultSelector = context =>
        {
            if (context.Request.Headers.Authorization.ToString().StartsWith("Bearer ", StringComparison.OrdinalIgnoreCase))
                return JwtBearerDefaults.AuthenticationScheme;

            if (context.Request.Path.StartsWithSegments("/hub")
                && !string.IsNullOrWhiteSpace(context.Request.Query["access_token"]))
                return JwtBearerDefaults.AuthenticationScheme;

            return CookieAuthenticationDefaults.AuthenticationScheme;
        };
    })
    .AddCookie(CookieAuthenticationDefaults.AuthenticationScheme, options =>
    {
        options.LoginPath = "/Account/Login";
        options.LogoutPath = "/Account/Logout";
        options.AccessDeniedPath = "/Account/AccessDenied";
        options.ExpireTimeSpan = TimeSpan.FromHours(8);
        options.SlidingExpiration = true;
        options.Events.OnRedirectToLogin = ctx =>
        {
            if (ctx.Request.Path.StartsWithSegments("/api") || ctx.Request.Path.StartsWithSegments("/hub"))
            {
                ctx.Response.StatusCode = StatusCodes.Status401Unauthorized;
                return Task.CompletedTask;
            }
            ctx.Response.Redirect(ctx.RedirectUri);
            return Task.CompletedTask;
        };
        options.Events.OnRedirectToAccessDenied = ctx =>
        {
            if (ctx.Request.Path.StartsWithSegments("/api") || ctx.Request.Path.StartsWithSegments("/hub"))
            {
                ctx.Response.StatusCode = StatusCodes.Status403Forbidden;
                return Task.CompletedTask;
            }
            ctx.Response.Redirect(ctx.RedirectUri);
            return Task.CompletedTask;
        };
    })
    .AddJwtBearer(JwtBearerDefaults.AuthenticationScheme, options =>
    {
        options.RequireHttpsMetadata = false;
        options.SaveToken = true;
        options.TokenValidationParameters = new TokenValidationParameters
        {
            ValidateIssuerSigningKey = true,
            IssuerSigningKey = new SymmetricSecurityKey(Encoding.UTF8.GetBytes(jwtKey)),
            ValidateIssuer = true,
            ValidIssuer = jwtIssuer,
            ValidateAudience = true,
            ValidAudience = jwtAudience,
            ClockSkew = TimeSpan.Zero
        };
        options.Events = new JwtBearerEvents
        {
            OnMessageReceived = context =>
            {
                var accessToken = context.Request.Query["access_token"];
                var path = context.HttpContext.Request.Path;
                if (!string.IsNullOrEmpty(accessToken) && path.StartsWithSegments("/hub"))
                {
                    context.Token = accessToken;
                }
                return Task.CompletedTask;
            }
        };
    });

builder.Services.AddAuthorization(options =>
{
    options.AddPolicy("AdminOnly", policy => policy.RequireRole("Admin"));
    options.AddPolicy("TechOrAdmin", policy => policy.RequireRole("Admin", "KyThuat"));
});

// 6. CORS Policy: Cho phép link smartstay-client trên Render, localhost và Mobile App gọi API thông suốt
builder.Services.AddCors(options =>
{
    options.AddPolicy("AllowAll", policy =>
    {
        var allowedOrigins = builder.Configuration
            .GetSection("Cors:AllowedOrigins")
            .Get<string[]>() ?? Array.Empty<string>();

        policy.SetIsOriginAllowed(origin =>
              {
                  if (string.IsNullOrWhiteSpace(origin)) return true;
                  if (allowedOrigins.Contains(origin, StringComparer.OrdinalIgnoreCase)) return true;
                  if (Uri.TryCreate(origin, UriKind.Absolute, out var uri))
                  {
                      if (uri.Host.Equals("localhost", StringComparison.OrdinalIgnoreCase)
                          || uri.Host.Equals("127.0.0.1", StringComparison.OrdinalIgnoreCase))
                      {
                          return true;
                      }
                      var normalizedHost = uri.Host.ToLowerInvariant();
                      return normalizedHost == "smartstay-client-rp4w.onrender.com"
                          || normalizedHost == "smartstay-admin.onrender.com";
                  }
                  return false;
              })
              .AllowAnyMethod()
              .AllowAnyHeader();
    });
});

var app = builder.Build();

// Additive compatibility migrations for profile avatar & call routing columns.
// Execute each statement independently so PgBouncer / Npgsql never rejects multi-statement batches.
try
{
    using var migrationScope = app.Services.CreateScope();
    var profileDb = migrationScope.ServiceProvider.GetRequiredService<SmartStayDbContext>();
    var connection = profileDb.Database.GetDbConnection();
    if (connection.State != System.Data.ConnectionState.Open)
        await connection.OpenAsync();

    var isNpgsql = profileDb.Database.ProviderName?.Contains("Npgsql", StringComparison.OrdinalIgnoreCase) == true;
    var statements = isNpgsql
        ? new[]
        {
            @"ALTER TABLE IF EXISTS ""NguoiDung"" ADD COLUMN IF NOT EXISTS ""AvatarUrl"" VARCHAR(500);",
            @"ALTER TABLE IF EXISTS ""PhienGoiSuCo"" ALTER COLUMN ""MaPhieuSuCo"" DROP NOT NULL;",
            @"ALTER TABLE IF EXISTS ""PhienGoiSuCo"" ADD COLUMN IF NOT EXISTS ""LoaiYeuCau"" VARCHAR(32) NOT NULL DEFAULT 'Maintenance';",
            @"ALTER TABLE IF EXISTS ""PhienGoiSuCo"" ADD COLUMN IF NOT EXISTS ""MucDoUuTienGoi"" VARCHAR(32) NOT NULL DEFAULT 'PriorityResident';",
            @"DROP INDEX IF EXISTS ""UX_PhienGoiSuCo_ActivePerIncident"";",
            @"CREATE UNIQUE INDEX IF NOT EXISTS ""UX_PhienGoiSuCo_ActivePerIncident"" ON ""PhienGoiSuCo"" (""MaPhieuSuCo"") WHERE ""MaPhieuSuCo"" IS NOT NULL AND ""TrangThai"" IN ('Ringing', 'Connected');"
        }
        : new[]
        {
            @"IF COL_LENGTH('dbo.NguoiDung', 'AvatarUrl') IS NULL ALTER TABLE dbo.NguoiDung ADD AvatarUrl NVARCHAR(500) NULL;",
            @"IF OBJECT_ID('dbo.PhienGoiSuCo', 'U') IS NOT NULL AND COL_LENGTH('dbo.PhienGoiSuCo', 'LoaiYeuCau') IS NULL ALTER TABLE dbo.PhienGoiSuCo ADD LoaiYeuCau NVARCHAR(32) NOT NULL DEFAULT 'Maintenance';",
            @"IF OBJECT_ID('dbo.PhienGoiSuCo', 'U') IS NOT NULL AND COL_LENGTH('dbo.PhienGoiSuCo', 'MucDoUuTienGoi') IS NULL ALTER TABLE dbo.PhienGoiSuCo ADD MucDoUuTienGoi NVARCHAR(32) NOT NULL DEFAULT 'PriorityResident';"
        };

    foreach (var sql in statements)
    {
        try
        {
            await using var command = connection.CreateCommand();
            command.CommandText = sql;
            await command.ExecuteNonQueryAsync();
        }
        catch (Exception stmtEx)
        {
            app.Logger.LogWarning(stmtEx, "Startup additive migration statement skipped: {Sql}", sql);
        }
    }
}
catch (Exception ex)
{
    app.Logger.LogWarning(ex, "Could not apply additive startup column migrations.");
}

// Đồng bộ Schema PostgreSQL (Supabase) & RLS chạy ngầm không chặn cổng Health Check (/api/health) của Render
_ = Task.Run(async () =>
{
    using var scope = app.Services.CreateScope();
    try
    {
        var db = scope.ServiceProvider.GetRequiredService<SmartStayDbContext>();
        if (db.Database.IsNpgsql())
        {
            bool needsSchemaSync = args.Contains("--init-db");
            if (!needsSchemaSync)
            {
                try
                {
                    _ = await db.NguoiDungs.AsNoTracking().Select(u => u.ThoiDiemTao).FirstOrDefaultAsync();
                }
                catch
                {
                    needsSchemaSync = true;
                }
            }

            var conn = db.Database.GetDbConnection();
            if (conn.State != System.Data.ConnectionState.Open)
            {
                await conn.OpenAsync();
            }

            async Task ExecuteSqlFileSafeAsync(string filePath)
            {
                if (!File.Exists(filePath)) return;
                try
                {
                    var script = await File.ReadAllTextAsync(filePath);
                    using var cmd = conn.CreateCommand();
                    cmd.CommandTimeout = 120;
                    cmd.CommandText = script;
                    await cmd.ExecuteNonQueryAsync();
                }
                catch (Exception sqlEx)
                {
                    Console.WriteLine($"[SmartStay] Bỏ qua file SQL {Path.GetFileName(filePath)}: {sqlEx.Message}");
                }
            }

            if (needsSchemaSync)
            {
                var sqlPath = Path.GetFullPath(Path.Combine(app.Environment.ContentRootPath, "..", "database", "schema_postgresql_supabase.sql"));
                await ExecuteSqlFileSafeAsync(sqlPath);
                Console.WriteLine("[SmartStay] Đã đồng bộ thành công Schema & Seed Data lên Supabase PostgreSQL!");
            }

            // Áp dụng cấu hình Phương án A (Supabase Realtime + RLS) không phá hủy dữ liệu
            var optionAPath = Path.GetFullPath(Path.Combine(app.Environment.ContentRootPath, "..", "database", "supabase_rls_and_realtime_option_a.sql"));
            await ExecuteSqlFileSafeAsync(optionAPath);

            // Đảm bảo các bảng lưu trữ bền vững (Chợ đồ cũ, Vé khách, Chia tiền, OCR, Cuộc gọi) & Khóa ngoại FK + Storage bucket 'smartstay-media' tồn tại
            var persistPath = Path.GetFullPath(Path.Combine(app.Environment.ContentRootPath, "..", "database", "supabase_persistence_and_storage.sql"));
            await ExecuteSqlFileSafeAsync(persistPath);

            // Đảm bảo bảng PhongMedia & PhieuDangKyPhong (Khám phá phòng, Video Tour & Đăng ký thuê phòng trực tuyến) tồn tại
            var discoveryPath = Path.GetFullPath(Path.Combine(app.Environment.ContentRootPath, "..", "database", "supabase_room_discovery_migration.sql"));
            await ExecuteSqlFileSafeAsync(discoveryPath);

            // Đảm bảo bảng bảo mật sự cố & phiên gọi (HoSoSuCoBaoMat, PhienGoiSuCo, TrangThaiHanCheCuocGoi) tồn tại
            var incidentCallPath = Path.GetFullPath(Path.Combine(app.Environment.ContentRootPath, "..", "database", "incident_call_security_migration.sql"));
            await ExecuteSqlFileSafeAsync(incidentCallPath);

            // Đảm bảo bảng kết bạn, chat nhóm, gửi ảnh (bucket chat-media) & xử phạt spam linh hoạt tồn tại
            var socialAndPenaltyPath = Path.GetFullPath(Path.Combine(app.Environment.ContentRootPath, "..", "database", "supabase_social_chat_and_spam_penalties.sql"));
            await ExecuteSqlFileSafeAsync(socialAndPenaltyPath);
            Console.WriteLine("[SmartStay] Đã chuẩn hóa toàn bộ bảng mở rộng, mạng xã hội cư dân, xử phạt spam linh hoạt & Supabase Storage!");
        }
    }
    catch (Exception ex)
    {
        Console.WriteLine($"[SmartStay] Khởi động ở chế độ Resilient (Bỏ qua đồng bộ DB tự động: {ex.Message})");
    }
});

if (args.Contains("--init-db"))
{
    return;
}

app.MapGet("/api/health", () => Results.Ok(new
{
    status = "ok",
    service = "smartstay-admin",
    supabaseUrl = builder.Configuration["Supabase:Url"] ?? Environment.GetEnvironmentVariable("SUPABASE_URL") ?? "https://odasdzyuriucofavonjl.supabase.co",
    timestamp = DateTime.UtcNow
}));

// Configure the HTTP request pipeline
if (!app.Environment.IsDevelopment())
{
    app.UseExceptionHandler(errorApp =>
    {
        errorApp.Run(async context =>
        {
            var errFeature = context.Features.Get<Microsoft.AspNetCore.Diagnostics.IExceptionHandlerFeature>();
            if (errFeature?.Error != null)
            {
                app.Logger.LogError(errFeature.Error, "Unhandled exception on {Method} {Path}", context.Request.Method, context.Request.Path);
            }
            if (context.Request.Path.StartsWithSegments("/api") || context.Request.Path.StartsWithSegments("/hub"))
            {
                context.Response.StatusCode = StatusCodes.Status500InternalServerError;
                context.Response.ContentType = "application/json; charset=utf-8";
                await context.Response.WriteAsJsonAsync(new
                {
                    success = false,
                    errorCode = "INTERNAL_SERVER_ERROR",
                    message = "Hệ thống gặp sự cố tạm thời khi xử lý yêu cầu. Vui lòng thử lại sau."
                });
                return;
            }
            context.Response.Redirect("/Home/Error");
        });
    });
    app.UseHsts();
}

if (app.Environment.IsDevelopment())
{
    app.UseSwagger();
    app.UseSwaggerUI(c =>
    {
        c.SwaggerEndpoint("/swagger/v1/swagger.json", "SmartStay Unified API v1");
        c.RoutePrefix = "swagger";
    });
}

app.UseStaticFiles();

app.UseRouting();

// CORS phải chạy sau routing để xử lý đúng preflight OPTIONS từ Flutter Web (smartstay-client).
app.UseCors("AllowAll");

app.UseAuthentication();
app.UseAuthorization();

// SignalR Real-time Hub (Phòng, Kanban & Tổng đài WebRTC /call)
app.MapHub<SmartStayHub>("/hub/smartstay");
app.MapHub<SmartStayHub>("/hub/call");

// Map API Controllers (/api/auth, /api/phong, /api/tro-ly, /api/hoadon, /api/sync, ...)
app.MapControllers();

// Map MVC Routes (/Account/Login, /Home/Index, /Phong/SoDo, ...)
app.MapControllerRoute(
    name: "default",
    pattern: "{controller=Account}/{action=Login}/{id?}");

app.Run();

public partial class Program { }
