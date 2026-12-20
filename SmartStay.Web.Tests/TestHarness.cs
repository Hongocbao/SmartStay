using System.Security.Claims;
using Microsoft.AspNetCore.SignalR;
using Microsoft.Data.Sqlite;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.Logging.Abstractions;
using Microsoft.Extensions.Options;
using SmartStay.Web.Data;
using SmartStay.Web.Hubs;
using SmartStay.Web.Models;
using SmartStay.Web.Services;

namespace SmartStay.Web.Tests;

/// <summary>Ghi lại mọi sự kiện SignalR được phát để kiểm tra phạm vi nhận (chống làm phiền).</summary>
public sealed class RecordingHubContext : IHubContext<SmartStayHub>
{
    public List<(string Group, string Method)> Sent { get; } = new();
    public IHubClients Clients { get; }
    public IGroupManager Groups { get; } = new NullGroups();

    public RecordingHubContext() => Clients = new RecordingClients(this);

    private sealed class NullGroups : IGroupManager
    {
        public Task AddToGroupAsync(string connectionId, string groupName, CancellationToken cancellationToken = default) => Task.CompletedTask;
        public Task RemoveFromGroupAsync(string connectionId, string groupName, CancellationToken cancellationToken = default) => Task.CompletedTask;
    }

    private sealed class Proxy(RecordingHubContext owner, string group) : IClientProxy
    {
        public Task SendCoreAsync(string method, object?[] args, CancellationToken cancellationToken = default)
        {
            owner.Sent.Add((group, method));
            return Task.CompletedTask;
        }
    }

    private sealed class RecordingClients(RecordingHubContext owner) : IHubClients
    {
        public IClientProxy All => new Proxy(owner, "*");
        public IClientProxy AllExcept(IReadOnlyList<string> excludedConnectionIds) => new Proxy(owner, "*");
        public IClientProxy Client(string connectionId) => new Proxy(owner, "conn:" + connectionId);
        public IClientProxy Clients(IReadOnlyList<string> connectionIds) => new Proxy(owner, "conns");
        public IClientProxy Group(string groupName) => new Proxy(owner, groupName);
        public IClientProxy GroupExcept(string groupName, IReadOnlyList<string> excludedConnectionIds) => new Proxy(owner, groupName);
        public IClientProxy Groups(IReadOnlyList<string> groupNames) => new Proxy(owner, "groups");
        public IClientProxy User(string userId) => new Proxy(owner, "user:" + userId);
        public IClientProxy Users(IReadOnlyList<string> userIds) => new Proxy(owner, "users");
    }
}

/// <summary>Môi trường DB SQLite in-memory + dữ liệu mẫu 2 tòa nhà, 4 vai trò, 3 cư dân + 1 khách chưa có hợp đồng.</summary>
public sealed class TestEnv : IDisposable
{
    public const int OptionsCooldownSeconds = 60;
    private readonly SqliteConnection _conn;
    public RecordingHubContext Hub { get; } = new();
    public IncidentCallSecurityOptions Options { get; } = new()
    {
        ChannelTokenSecret = "unit-test-secret-unit-test-secret-1234",
        CallCooldownSeconds = OptionsCooldownSeconds,
        MaxCallsPerWindow = 3,
        ViolationThresholdToAutoBlock = 3,
        IncidentCreateCooldownSeconds = 20,
        MaxIncidentsPerWindow = 5
    };

    public int AdminId, ManagerAId, ManagerBId, ResidentA, ResidentB, GuestProspect;
    public int BuildingA, BuildingB, RoomA, RoomB, CuDanAId, CuDanBId;

    public TestEnv()
    {
        _conn = new SqliteConnection("DataSource=:memory:");
        _conn.Open();
        using var db = NewDb();
        db.Database.EnsureCreated();
        Seed(db);
    }

    public SmartStayDbContext NewDb()
    {
        var opts = new DbContextOptionsBuilder<SmartStayDbContext>().UseSqlite(_conn).Options;
        return new SqliteTestDbContext(opts);
    }

    /// <summary>SQLite không hỗ trợ default/computed SQL kiểu SQL Server (getdate()...) → gỡ bỏ chỉ cho môi trường test.</summary>
    private sealed class SqliteTestDbContext(DbContextOptions<SmartStayDbContext> options) : SmartStayDbContext(options)
    {
        protected override void OnModelCreating(Microsoft.EntityFrameworkCore.ModelBuilder modelBuilder)
        {
            base.OnModelCreating(modelBuilder);
            foreach (var entity in modelBuilder.Model.GetEntityTypes())
            {
                foreach (var prop in entity.GetProperties())
                {
                    prop.SetDefaultValueSql(null);
                    prop.SetComputedColumnSql(null);
                }
                foreach (var check in entity.GetCheckConstraints().ToList())
                    entity.RemoveCheckConstraint(check.ModelName);
                foreach (var index in entity.GetIndexes())
                {
                    if (!string.IsNullOrEmpty(index.GetFilter()))
                    {
                        index.IsUnique = false;
                        index.SetFilter(null);
                    }
                }
            }
        }
    }

    public IncidentCallSecurityService NewService(SmartStayDbContext db) =>
        new(db, Hub, Microsoft.Extensions.Options.Options.Create(Options),
            new ConfigurationBuilder().Build(), NullLogger<IncidentCallSecurityService>.Instance);

    public static ClaimsPrincipal Principal(int userId) =>
        new(new ClaimsIdentity(new[] { new Claim(ClaimTypes.NameIdentifier, userId.ToString()) }, "test"));

    private void Seed(SmartStayDbContext db)
    {
        var now = DateTime.UtcNow;
        var rAdmin = new VaiTro { TenVaiTro = "Admin" };
        var rManager = new VaiTro { TenVaiTro = "QuanLy" };
        var rResident = new VaiTro { TenVaiTro = "CuDan" };
        db.VaiTros.AddRange(rAdmin, rManager, rResident);
        var a = new ToaNha { TenToaNha = "Tòa A", TongSoTang = 5, DangHoatDong = true };
        var b = new ToaNha { TenToaNha = "Tòa B", TongSoTang = 5, DangHoatDong = true };
        db.ToaNhas.AddRange(a, b);
        var lp = new LoaiPhong { TenLoaiPhong = "Studio", GiaCoBan = 3000000, SucChua = 2 };
        db.LoaiPhongs.Add(lp);
        db.DanhMucSuCos.Add(new DanhMucSuCo { TenDanhMuc = "Điện" });
        db.SaveChanges();

        NguoiDung U(string name, VaiTro role) => new()
        {
            TenDangNhap = name, HoTen = name, MaBamMatKhau = "x", MaVaiTro = role.MaVaiTro,
            DangHoatDong = true, ThoiDiemTao = now
        };
        var admin = U("admin", rAdmin); var mgrA = U("mgrA", rManager); var mgrB = U("mgrB", rManager);
        var resA = U("resA", rResident); var resB = U("resB", rResident); var guest = U("guest", rResident);
        db.NguoiDungs.AddRange(admin, mgrA, mgrB, resA, resB, guest);
        var roomA = new Phong { MaToaNha = a.MaToaNha, MaLoaiPhong = lp.MaLoaiPhong, KyHieuPhong = "A.101", SoTang = 1, SucChua = 2, GiaThue = 3000000, TrangThai = "Đang ở" };
        var roomB = new Phong { MaToaNha = b.MaToaNha, MaLoaiPhong = lp.MaLoaiPhong, KyHieuPhong = "B.101", SoTang = 1, SucChua = 2, GiaThue = 3000000, TrangThai = "Đang ở" };
        db.Phongs.AddRange(roomA, roomB);
        db.SaveChanges();

        var cdA = new CuDan { MaNguoiDung = resA.MaNguoiDung, SoCanCuoc = "111111111" };
        var cdB = new CuDan { MaNguoiDung = resB.MaNguoiDung, SoCanCuoc = "222222222" };
        var cdG = new CuDan { MaNguoiDung = guest.MaNguoiDung, SoCanCuoc = "333333333" };
        db.CuDans.AddRange(cdA, cdB, cdG);
        db.SaveChanges();

        HopDong H(string no, Phong room) => new()
        {
            SoHopDong = no, MaPhong = room.MaPhong, NgayBatDau = DateOnly.FromDateTime(now.AddMonths(-1)),
            NgayKetThuc = DateOnly.FromDateTime(now.AddMonths(11)), TienThueHangThang = 3000000, TienDatCoc = 3000000,
            TrangThai = "Đang hiệu lực", NguoiTao = admin.MaNguoiDung, ThoiDiemTao = now
        };
        var hA = H("HD-A", roomA); var hB = H("HD-B", roomB);
        db.HopDongs.AddRange(hA, hB);
        db.SaveChanges();
        db.CuDanHopDongs.AddRange(
            new CuDanHopDong { MaHopDong = hA.MaHopDong, MaCuDan = cdA.MaCuDan, LaDaiDien = true },
            new CuDanHopDong { MaHopDong = hB.MaHopDong, MaCuDan = cdB.MaCuDan, LaDaiDien = true });
        // Quản lý A phụ trách Tòa A; Quản lý B phụ trách Tòa B (cách ly đa tòa nhà)
        db.TrangThaiHanCheCuocGois.AddRange(
            new TrangThaiHanCheCuocGoi { MaNguoiDung = mgrA.MaNguoiDung, MaToaNhaQuanLy = a.MaToaNha, CapNhatLuc = now },
            new TrangThaiHanCheCuocGoi { MaNguoiDung = mgrB.MaNguoiDung, MaToaNhaQuanLy = b.MaToaNha, CapNhatLuc = now });
        db.SaveChanges();

        AdminId = admin.MaNguoiDung; ManagerAId = mgrA.MaNguoiDung; ManagerBId = mgrB.MaNguoiDung;
        ResidentA = resA.MaNguoiDung; ResidentB = resB.MaNguoiDung; GuestProspect = guest.MaNguoiDung;
        BuildingA = a.MaToaNha; BuildingB = b.MaToaNha; RoomA = roomA.MaPhong; RoomB = roomB.MaPhong;
        CuDanAId = cdA.MaCuDan; CuDanBId = cdB.MaCuDan;
    }

    public void Dispose() => _conn.Dispose();
}
