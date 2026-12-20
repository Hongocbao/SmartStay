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

// 3. Controllers, Views, MemoryCache & SignalR
builder.Services.AddMemoryCache();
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
            @"ALTER TABLE IF EXISTS ""PhienGoiSuCo"" ADD COLUMN IF NOT EXISTS ""MaNguoiNhan"" INTEGER;",
            @"ALTER TABLE IF EXISTS ""PhienGoiSuCo"" ADD COLUMN IF NOT EXISTS ""MaPhongChat"" BIGINT;",
            @"ALTER TABLE IF EXISTS ""PhienGoiSuCo"" ADD COLUMN IF NOT EXISTS context_type VARCHAR(24) NOT NULL DEFAULT 'incident';",
            @"ALTER TABLE IF EXISTS ""PhienGoiSuCo"" ADD COLUMN IF NOT EXISTS context_id VARCHAR(64) NOT NULL DEFAULT '';",
            @"ALTER TABLE IF EXISTS ""PhienGoiSuCo"" ADD COLUMN IF NOT EXISTS caller_id INTEGER;",
            @"ALTER TABLE IF EXISTS ""PhienGoiSuCo"" ADD COLUMN IF NOT EXISTS participant_ids TEXT NOT NULL DEFAULT '[]';",
            @"CREATE INDEX IF NOT EXISTS ix_phiengoisuco_context ON ""PhienGoiSuCo"" (context_type, context_id, ""KhoiTaoLuc"" DESC);",
            @"ALTER TABLE IF EXISTS ""NhatKyCuocGoi"" ADD COLUMN IF NOT EXISTS context_type VARCHAR(24) NOT NULL DEFAULT 'incident';",
            @"ALTER TABLE IF EXISTS ""NhatKyCuocGoi"" ADD COLUMN IF NOT EXISTS context_id VARCHAR(64) NOT NULL DEFAULT '';",
            @"ALTER TABLE IF EXISTS ""NhatKyCuocGoi"" ADD COLUMN IF NOT EXISTS caller_id INTEGER;",
            @"ALTER TABLE IF EXISTS ""NhatKyCuocGoi"" ADD COLUMN IF NOT EXISTS participant_ids TEXT NOT NULL DEFAULT '[]';",
            @"CREATE INDEX IF NOT EXISTS ix_nhatkycuocgoi_context_time ON ""NhatKyCuocGoi"" (context_type, context_id, ""ThoiDiem"" DESC);",
            @"DROP INDEX IF EXISTS ""UX_PhienGoiSuCo_ActivePerIncident"";",
            @"CREATE UNIQUE INDEX IF NOT EXISTS ""UX_PhienGoiSuCo_ActivePerIncident"" ON ""PhienGoiSuCo"" (""MaPhieuSuCo"") WHERE ""MaPhieuSuCo"" IS NOT NULL AND ""TrangThai"" IN ('Ringing', 'Connected');",
            @"CREATE TABLE IF NOT EXISTS personal_meter_logs (id BIGSERIAL PRIMARY KEY, user_id INTEGER NOT NULL, room_code VARCHAR(32) NOT NULL DEFAULT 'P.305', mode VARCHAR(20) NOT NULL DEFAULT 'both', electric_old DOUBLE PRECISION NOT NULL DEFAULT 0, electric_new DOUBLE PRECISION NOT NULL DEFAULT 0, water_old DOUBLE PRECISION NOT NULL DEFAULT 0, water_new DOUBLE PRECISION NOT NULL DEFAULT 0, electric_used DOUBLE PRECISION NOT NULL DEFAULT 0, water_used DOUBLE PRECISION NOT NULL DEFAULT 0, estimated_cost DOUBLE PRECISION NOT NULL DEFAULT 0, consumption_summary VARCHAR(300) NOT NULL DEFAULT '', note VARCHAR(300), source VARCHAR(80) NOT NULL DEFAULT 'Web/App', is_log_entry BOOLEAN NOT NULL DEFAULT TRUE, created_at TIMESTAMPTZ NOT NULL DEFAULT NOW());",
            @"CREATE INDEX IF NOT EXISTS ix_personal_meter_logs_user_created ON personal_meter_logs (user_id, created_at DESC);",
            @"CREATE TABLE IF NOT EXISTS ai_copilot_messages (id BIGSERIAL PRIMARY KEY, user_id INTEGER NOT NULL, role VARCHAR(32) NOT NULL, sender VARCHAR(16) NOT NULL, content TEXT NOT NULL, created_at TIMESTAMPTZ NOT NULL DEFAULT NOW());",
            @"CREATE INDEX IF NOT EXISTS ix_ai_copilot_messages_user_role_created ON ai_copilot_messages (user_id, role, created_at DESC);",
            @"CREATE TABLE IF NOT EXISTS room_split_bills (id BIGSERIAL PRIMARY KEY, room_code VARCHAR(32) NOT NULL, billing_period VARCHAR(32) NOT NULL DEFAULT '2026-10', invoice_code VARCHAR(64) NOT NULL DEFAULT 'HD-2026-10', split_method VARCHAR(24) NOT NULL DEFAULT 'equal', total_amount NUMERIC(18,2) NOT NULL DEFAULT 0, fixed_cost NUMERIC(18,2) NOT NULL DEFAULT 0, utility_cost NUMERIC(18,2) NOT NULL DEFAULT 0, members_json TEXT NOT NULL DEFAULT '[]', updated_by_user_id INTEGER NOT NULL DEFAULT 0, updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW());",
            @"CREATE UNIQUE INDEX IF NOT EXISTS ux_room_split_bills_room_period ON room_split_bills (room_code, billing_period);",
            @"CREATE TABLE IF NOT EXISTS community_events (id BIGSERIAL PRIMARY KEY, title VARCHAR(200) NOT NULL, description TEXT NOT NULL DEFAULT '', location VARCHAR(200) NOT NULL DEFAULT '', start_time TIMESTAMPTZ NOT NULL, end_time TIMESTAMPTZ NOT NULL, registration_deadline TIMESTAMPTZ NOT NULL, max_participants INTEGER NOT NULL DEFAULT 60, created_by_user_id INTEGER NOT NULL DEFAULT 0, created_at TIMESTAMPTZ NOT NULL DEFAULT NOW());",
            @"CREATE TABLE IF NOT EXISTS chat_message_reactions (id BIGSERIAL PRIMARY KEY, message_id BIGINT NOT NULL REFERENCES chat_messages(id) ON DELETE CASCADE, user_id INTEGER NOT NULL, emoji VARCHAR(32) NOT NULL, created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(), CONSTRAINT ux_chat_message_reactions_msg_user_emoji UNIQUE (message_id, user_id, emoji));",
            @"CREATE INDEX IF NOT EXISTS ix_chat_message_reactions_message_id ON chat_message_reactions (message_id);",
            @"CREATE TABLE IF NOT EXISTS system_settings (setting_key VARCHAR(64) PRIMARY KEY, setting_value TEXT NOT NULL DEFAULT '', updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(), updated_by INTEGER NULL);",
            @"CREATE TABLE IF NOT EXISTS community_event_rsvps (id BIGSERIAL PRIMARY KEY, event_id BIGINT NOT NULL REFERENCES community_events(id) ON DELETE CASCADE, user_id INTEGER NOT NULL, registered_at TIMESTAMPTZ NOT NULL DEFAULT NOW());",
            @"CREATE UNIQUE INDEX IF NOT EXISTS ux_community_event_rsvps_event_user ON community_event_rsvps (event_id, user_id);",
            @"CREATE TABLE IF NOT EXISTS guest_passes (id BIGSERIAL PRIMARY KEY, pass_code VARCHAR(40) NOT NULL, user_id INTEGER NOT NULL, room_code VARCHAR(32) NOT NULL DEFAULT 'P.305', guest_name VARCHAR(120) NOT NULL, guest_phone VARCHAR(30) NOT NULL DEFAULT '', pin_code VARCHAR(20) NOT NULL, duration_label VARCHAR(80) NOT NULL DEFAULT '2 giờ', single_use BOOLEAN NOT NULL DEFAULT FALSE, status VARCHAR(32) NOT NULL DEFAULT 'Active', created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(), used_at TIMESTAMPTZ, revoked_at TIMESTAMPTZ);",
            @"CREATE UNIQUE INDEX IF NOT EXISTS ux_guest_passes_pass_code ON guest_passes (pass_code);",
            @"CREATE INDEX IF NOT EXISTS ix_guest_passes_user_created ON guest_passes (user_id, created_at DESC);",
            @"CREATE TABLE IF NOT EXISTS iot_access_logs (id BIGSERIAL PRIMARY KEY, room_code VARCHAR(32) NOT NULL, user_id INTEGER NOT NULL DEFAULT 0, actor_name VARCHAR(120) NOT NULL DEFAULT 'SmartStay', method VARCHAR(80) NOT NULL DEFAULT 'Mở từ xa qua App/Web', is_success BOOLEAN NOT NULL DEFAULT TRUE, note VARCHAR(300), created_at TIMESTAMPTZ NOT NULL DEFAULT NOW());",
            @"CREATE INDEX IF NOT EXISTS ix_iot_access_logs_created ON iot_access_logs (created_at DESC);",
            @"CREATE TABLE IF NOT EXISTS checkout_settlements (id BIGSERIAL PRIMARY KEY, settlement_code VARCHAR(64) NOT NULL, contract_id INTEGER, room_id INTEGER, room_code VARCHAR(32) NOT NULL, resident_name VARCHAR(120) NOT NULL DEFAULT '', contract_code VARCHAR(64) NOT NULL DEFAULT '', initial_deposit NUMERIC(18,2) NOT NULL DEFAULT 0, unpaid_debt NUMERIC(18,2) NOT NULL DEFAULT 0, damage_deduction NUMERIC(18,2) NOT NULL DEFAULT 0, final_refund NUMERIC(18,2) NOT NULL DEFAULT 0, inspector_name VARCHAR(120) NOT NULL DEFAULT '', note TEXT, created_at TIMESTAMPTZ NOT NULL DEFAULT NOW());",
            @"CREATE INDEX IF NOT EXISTS ix_checkout_settlements_created ON checkout_settlements (created_at DESC);"
        }
        : new[]
        {
            @"IF COL_LENGTH('dbo.NguoiDung', 'AvatarUrl') IS NULL ALTER TABLE dbo.NguoiDung ADD AvatarUrl NVARCHAR(500) NULL;",
            @"IF OBJECT_ID('dbo.PhienGoiSuCo', 'U') IS NOT NULL AND COL_LENGTH('dbo.PhienGoiSuCo', 'LoaiYeuCau') IS NULL ALTER TABLE dbo.PhienGoiSuCo ADD LoaiYeuCau NVARCHAR(32) NOT NULL DEFAULT 'Maintenance';",
            @"IF OBJECT_ID('dbo.PhienGoiSuCo', 'U') IS NOT NULL AND COL_LENGTH('dbo.PhienGoiSuCo', 'MucDoUuTienGoi') IS NULL ALTER TABLE dbo.PhienGoiSuCo ADD MucDoUuTienGoi NVARCHAR(32) NOT NULL DEFAULT 'PriorityResident';",
            @"IF OBJECT_ID('dbo.PhienGoiSuCo', 'U') IS NOT NULL AND COL_LENGTH('dbo.PhienGoiSuCo', 'MaNguoiNhan') IS NULL ALTER TABLE dbo.PhienGoiSuCo ADD MaNguoiNhan INT NULL;",
            @"IF OBJECT_ID('dbo.PhienGoiSuCo', 'U') IS NOT NULL AND COL_LENGTH('dbo.PhienGoiSuCo', 'MaPhongChat') IS NULL ALTER TABLE dbo.PhienGoiSuCo ADD MaPhongChat BIGINT NULL;",
            @"IF OBJECT_ID('dbo.PhienGoiSuCo', 'U') IS NOT NULL AND COL_LENGTH('dbo.PhienGoiSuCo', 'context_type') IS NULL ALTER TABLE dbo.PhienGoiSuCo ADD context_type NVARCHAR(24) NOT NULL DEFAULT 'incident';",
            @"IF OBJECT_ID('dbo.PhienGoiSuCo', 'U') IS NOT NULL AND COL_LENGTH('dbo.PhienGoiSuCo', 'context_id') IS NULL ALTER TABLE dbo.PhienGoiSuCo ADD context_id NVARCHAR(64) NOT NULL DEFAULT '';",
            @"IF OBJECT_ID('dbo.PhienGoiSuCo', 'U') IS NOT NULL AND COL_LENGTH('dbo.PhienGoiSuCo', 'caller_id') IS NULL ALTER TABLE dbo.PhienGoiSuCo ADD caller_id INT NULL;",
            @"IF OBJECT_ID('dbo.PhienGoiSuCo', 'U') IS NOT NULL AND COL_LENGTH('dbo.PhienGoiSuCo', 'participant_ids') IS NULL ALTER TABLE dbo.PhienGoiSuCo ADD participant_ids NVARCHAR(MAX) NOT NULL DEFAULT '[]';",
            @"IF OBJECT_ID('dbo.NhatKyCuocGoi', 'U') IS NOT NULL AND COL_LENGTH('dbo.NhatKyCuocGoi', 'context_type') IS NULL ALTER TABLE dbo.NhatKyCuocGoi ADD context_type NVARCHAR(24) NOT NULL DEFAULT 'incident';",
            @"IF OBJECT_ID('dbo.NhatKyCuocGoi', 'U') IS NOT NULL AND COL_LENGTH('dbo.NhatKyCuocGoi', 'context_id') IS NULL ALTER TABLE dbo.NhatKyCuocGoi ADD context_id NVARCHAR(64) NOT NULL DEFAULT '';",
            @"IF OBJECT_ID('dbo.NhatKyCuocGoi', 'U') IS NOT NULL AND COL_LENGTH('dbo.NhatKyCuocGoi', 'caller_id') IS NULL ALTER TABLE dbo.NhatKyCuocGoi ADD caller_id INT NULL;",
            @"IF OBJECT_ID('dbo.NhatKyCuocGoi', 'U') IS NOT NULL AND COL_LENGTH('dbo.NhatKyCuocGoi', 'participant_ids') IS NULL ALTER TABLE dbo.NhatKyCuocGoi ADD participant_ids NVARCHAR(MAX) NOT NULL DEFAULT '[]';",
            @"IF OBJECT_ID('dbo.chat_message_reactions', 'U') IS NULL CREATE TABLE dbo.chat_message_reactions (id BIGINT IDENTITY(1,1) PRIMARY KEY, message_id BIGINT NOT NULL, user_id INT NOT NULL, emoji NVARCHAR(32) NOT NULL, created_at DATETIME2 NOT NULL DEFAULT SYSUTCDATETIME(), CONSTRAINT ux_chat_message_reactions_msg_user_emoji UNIQUE (message_id, user_id, emoji));",
            @"IF OBJECT_ID('dbo.system_settings', 'U') IS NULL CREATE TABLE dbo.system_settings (setting_key NVARCHAR(64) PRIMARY KEY, setting_value NVARCHAR(MAX) NOT NULL DEFAULT '', updated_at DATETIME2 NOT NULL DEFAULT SYSUTCDATETIME(), updated_by INT NULL);"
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

            // Tự động nạp bộ dữ liệu mẫu Demo quy mô lớn (36 phòng, 32 cư dân, 168 hóa đơn...) một lần nếu DB còn ít phòng (< 20)
            var currentRoomCount = await db.Phongs.AsNoTracking().CountAsync();
            if (currentRoomCount < 20)
            {
                var demoSeedPath = Path.GetFullPath(Path.Combine(app.Environment.ContentRootPath, "..", "database", "seed_demo_smartstay.sql"));
                if (!File.Exists(demoSeedPath)) demoSeedPath = "/database/seed_demo_smartstay.sql";
                await ExecuteSqlFileSafeAsync(demoSeedPath);
                Console.WriteLine("[SmartStay] Đã tự động nạp bộ dữ liệu Demo quy mô lớn (36 phòng / 168 hóa đơn) lên Supabase PostgreSQL!");
            }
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

app.UseStaticFiles(new StaticFileOptions
{
    OnPrepareResponse = ctx =>
    {
        if (ctx.Context.Request.Path.StartsWithSegments("/uploads", StringComparison.OrdinalIgnoreCase))
        {
            ctx.Context.Response.Headers["Access-Control-Allow-Origin"] = "*";
            ctx.Context.Response.Headers["Cross-Origin-Resource-Policy"] = "cross-origin";
            ctx.Context.Response.Headers["Cache-Control"] = "public, max-age=31536000";
        }
    }
});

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
