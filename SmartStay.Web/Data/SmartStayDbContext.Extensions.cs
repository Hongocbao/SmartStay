using Microsoft.EntityFrameworkCore;
using SmartStay.Web.Models;

namespace SmartStay.Web.Data;

public partial class SmartStayDbContext
{
    public virtual DbSet<ChoDoCuTin> ChoDoCuTins { get; set; }
    public virtual DbSet<ChoDoCuDanhGia> ChoDoCuDanhGias { get; set; }
    public virtual DbSet<VeKhachVangLai> VeKhachVangLais { get; set; }
    public virtual DbSet<ChiaTienPhong> ChiaTienPhongs { get; set; }
    public virtual DbSet<ChiSoTuKiemTra> ChiSoTuKiemTras { get; set; }
    public virtual DbSet<NhatKyCuocGoi> NhatKyCuocGois { get; set; }
    public virtual DbSet<PhongMedia> PhongMedias { get; set; }
    public virtual DbSet<PhieuDangKyPhong> PhieuDangKyPhongs { get; set; }
    public virtual DbSet<HoSoSuCoBaoMat> HoSoSuCoBaoMats { get; set; }
    public virtual DbSet<PhienGoiSuCo> PhienGoiSuCos { get; set; }
    public virtual DbSet<PhienGoiTinHieu> PhienGoiTinHieus { get; set; }
    public virtual DbSet<NguoiDungTrongPhienGoiHoatDong> NguoiDungTrongPhienGoiHoatDongs { get; set; }
    public virtual DbSet<GioiHanTinHieuCuocGoi> GioiHanTinHieuCuocGois { get; set; }
    public virtual DbSet<TrangThaiHanCheCuocGoi> TrangThaiHanCheCuocGois { get; set; }

    partial void OnModelCreatingPartial(ModelBuilder modelBuilder)
    {
        modelBuilder.Entity<ChoDoCuTin>(entity =>
        {
            entity.ToTable("ChoDoCuTin");
            entity.HasKey(e => e.MaTin);
            entity.Property(e => e.MaTin).HasMaxLength(64);
            entity.Property(e => e.GiaBan).HasColumnType("decimal(18, 2)");
            entity.Property(e => e.GiaGoc).HasColumnType("decimal(18, 2)");

            entity.HasOne(d => d.MaPhongNavigation)
                .WithMany()
                .HasForeignKey(d => d.MaPhong)
                .OnDelete(DeleteBehavior.SetNull)
                .HasConstraintName("FK_ChoDoCuTin_Phong");

            entity.HasOne(d => d.MaCuDanBanNavigation)
                .WithMany()
                .HasForeignKey(d => d.MaCuDanBan)
                .OnDelete(DeleteBehavior.SetNull)
                .HasConstraintName("FK_ChoDoCuTin_CuDanBan");

            entity.HasOne(d => d.MaCuDanGiuChoNavigation)
                .WithMany()
                .HasForeignKey(d => d.MaCuDanGiuCho)
                .OnDelete(DeleteBehavior.SetNull)
                .HasConstraintName("FK_ChoDoCuTin_CuDanGiuCho");
        });

        modelBuilder.Entity<ChoDoCuDanhGia>(entity =>
        {
            entity.ToTable("ChoDoCuDanhGia");
            entity.HasKey(e => e.Id);
            entity.Property(e => e.MaTin).HasMaxLength(64);

            entity.HasOne(d => d.MaTinNavigation)
                .WithMany(p => p.ChoDoCuDanhGias)
                .HasForeignKey(d => d.MaTin)
                .OnDelete(DeleteBehavior.Cascade)
                .HasConstraintName("FK_ChoDoCuDanhGia_ChoDoCuTin");

            entity.HasOne(d => d.MaCuDanNavigation)
                .WithMany()
                .HasForeignKey(d => d.MaCuDan)
                .OnDelete(DeleteBehavior.SetNull)
                .HasConstraintName("FK_ChoDoCuDanhGia_CuDan");

            entity.HasOne(d => d.MaPhongNavigation)
                .WithMany()
                .HasForeignKey(d => d.MaPhong)
                .OnDelete(DeleteBehavior.SetNull)
                .HasConstraintName("FK_ChoDoCuDanhGia_Phong");
        });

        modelBuilder.Entity<VeKhachVangLai>(entity =>
        {
            entity.ToTable("VeKhachVangLai");
            entity.HasKey(e => e.MaVe);
            entity.Property(e => e.MaVe).HasMaxLength(64);

            entity.HasOne(d => d.MaPhongNavigation)
                .WithMany()
                .HasForeignKey(d => d.MaPhong)
                .OnDelete(DeleteBehavior.Cascade)
                .HasConstraintName("FK_VeKhachVangLai_Phong");

            entity.HasOne(d => d.MaCuDanNavigation)
                .WithMany()
                .HasForeignKey(d => d.MaCuDan)
                .OnDelete(DeleteBehavior.SetNull)
                .HasConstraintName("FK_VeKhachVangLai_CuDan");
        });

        modelBuilder.Entity<ChiaTienPhong>(entity =>
        {
            entity.ToTable("ChiaTienPhong");
            entity.HasKey(e => e.MaChia);
            entity.Property(e => e.MaChia).HasMaxLength(64);
            entity.Property(e => e.TongTien).HasColumnType("decimal(18, 2)");
            entity.Property(e => e.MoiNguoi).HasColumnType("decimal(18, 2)");

            entity.HasOne(d => d.MaPhongNavigation)
                .WithMany()
                .HasForeignKey(d => d.MaPhong)
                .OnDelete(DeleteBehavior.Cascade)
                .HasConstraintName("FK_ChiaTienPhong_Phong");

            entity.HasOne(d => d.MaHoaDonNavigation)
                .WithMany()
                .HasForeignKey(d => d.MaHoaDon)
                .OnDelete(DeleteBehavior.SetNull)
                .HasConstraintName("FK_ChiaTienPhong_HoaDon");

            entity.HasOne(d => d.MaCuDanTaoNavigation)
                .WithMany()
                .HasForeignKey(d => d.MaCuDanTao)
                .OnDelete(DeleteBehavior.SetNull)
                .HasConstraintName("FK_ChiaTienPhong_CuDan");
        });

        modelBuilder.Entity<ChiSoTuKiemTra>(entity =>
        {
            entity.ToTable("ChiSoTuKiemTra");
            entity.HasKey(e => e.Id);

            entity.HasOne(d => d.MaPhongNavigation)
                .WithMany()
                .HasForeignKey(d => d.MaPhong)
                .OnDelete(DeleteBehavior.Cascade)
                .HasConstraintName("FK_ChiSoTuKiemTra_Phong");

            entity.HasOne(d => d.MaCuDanNavigation)
                .WithMany()
                .HasForeignKey(d => d.MaCuDan)
                .OnDelete(DeleteBehavior.SetNull)
                .HasConstraintName("FK_ChiSoTuKiemTra_CuDan");

            entity.HasOne(d => d.MaChiSoChinhThucNavigation)
                .WithMany()
                .HasForeignKey(d => d.MaChiSoChinhThuc)
                .OnDelete(DeleteBehavior.SetNull)
                .HasConstraintName("FK_ChiSoTuKiemTra_ChiSoSuDung");
        });

        modelBuilder.Entity<NhatKyCuocGoi>(entity =>
        {
            entity.ToTable("NhatKyCuocGoi");
            entity.HasKey(e => e.MaCuocGoi);
            entity.Property(e => e.MaCuocGoi).HasMaxLength(64);
            entity.Property(e => e.ContextType).HasColumnName("context_type").HasMaxLength(24);
            entity.Property(e => e.ContextId).HasColumnName("context_id").HasMaxLength(64);
            entity.Property(e => e.CallerId).HasColumnName("caller_id");
            entity.Property(e => e.ParticipantIds).HasColumnName("participant_ids");

            entity.HasOne(d => d.MaNguoiGoiNavigation)
                .WithMany()
                .HasForeignKey(d => d.MaNguoiGoi)
                .OnDelete(DeleteBehavior.SetNull)
                .HasConstraintName("FK_NhatKyCuocGoi_NguoiGoi");

            entity.HasOne(d => d.MaNguoiNhanNavigation)
                .WithMany()
                .HasForeignKey(d => d.MaNguoiNhan)
                .OnDelete(DeleteBehavior.SetNull)
                .HasConstraintName("FK_NhatKyCuocGoi_NguoiNhan");

            entity.HasOne(d => d.MaCuDanNavigation)
                .WithMany()
                .HasForeignKey(d => d.MaCuDan)
                .OnDelete(DeleteBehavior.SetNull)
                .HasConstraintName("FK_NhatKyCuocGoi_CuDan");

            entity.HasOne(d => d.MaPhongNavigation)
                .WithMany()
                .HasForeignKey(d => d.MaPhong)
                .OnDelete(DeleteBehavior.SetNull)
                .HasConstraintName("FK_NhatKyCuocGoi_Phong");
        });

        modelBuilder.Entity<CauHinhToChuc>(entity =>
        {
            entity.HasOne(d => d.MaToaNhaMacDinhNavigation)
                .WithMany()
                .HasForeignKey(d => d.MaToaNhaMacDinh)
                .OnDelete(DeleteBehavior.SetNull)
                .HasConstraintName("FK_CauHinhToChuc_ToaNha");

            entity.HasOne(d => d.NguoiCapNhatNavigation)
                .WithMany()
                .HasForeignKey(d => d.NguoiCapNhat)
                .OnDelete(DeleteBehavior.SetNull)
                .HasConstraintName("FK_CauHinhToChuc_NguoiDung");
        });

        modelBuilder.Entity<TriThucAiRag>(entity =>
        {
            entity.HasOne(d => d.MaToaNhaNavigation)
                .WithMany()
                .HasForeignKey(d => d.MaToaNha)
                .OnDelete(DeleteBehavior.SetNull)
                .HasConstraintName("FK_TriThucAiRAG_ToaNha");

            entity.HasOne(d => d.NguoiCapNhatNavigation)
                .WithMany()
                .HasForeignKey(d => d.NguoiCapNhat)
                .OnDelete(DeleteBehavior.SetNull)
                .HasConstraintName("FK_TriThucAiRAG_NguoiDung");
        });

        modelBuilder.Entity<LichSuGiaoDichVi>(entity =>
        {
            entity.HasOne(d => d.MaHoaDonLienQuanNavigation)
                .WithMany()
                .HasForeignKey(d => d.MaHoaDonLienQuan)
                .OnDelete(DeleteBehavior.SetNull)
                .HasConstraintName("FK_LSVi_HoaDon");
        });

        modelBuilder.Entity<PhongMedia>(entity =>
        {
            entity.ToTable("PhongMedia");
            entity.HasKey(e => e.Id);
            entity.Property(e => e.KyHieuPhong).HasMaxLength(32);
            entity.Property(e => e.LoaiMedia).HasMaxLength(16);

            entity.HasOne(d => d.MaPhongNavigation)
                .WithMany()
                .HasForeignKey(d => d.MaPhong)
                .OnDelete(DeleteBehavior.Cascade)
                .HasConstraintName("FK_PhongMedia_Phong");
        });

        modelBuilder.Entity<PhieuDangKyPhong>(entity =>
        {
            entity.ToTable("PhieuDangKyPhong");
            entity.HasKey(e => e.MaPhieu);
            entity.Property(e => e.MaPhieu).HasMaxLength(64);
            entity.Property(e => e.KyHieuPhong).HasMaxLength(32);
            entity.Property(e => e.LoaiYeuCau).HasMaxLength(32);
            entity.Property(e => e.SoDienThoai).HasMaxLength(32);
            entity.Property(e => e.SoCanCuoc).HasMaxLength(32);
            entity.Property(e => e.TrangThai).HasMaxLength(32);

            entity.HasOne(d => d.MaPhongNavigation)
                .WithMany()
                .HasForeignKey(d => d.MaPhong)
                .OnDelete(DeleteBehavior.Cascade)
                .HasConstraintName("FK_PhieuDangKyPhong_Phong");

            entity.HasOne(d => d.MaCuDanNavigation)
                .WithMany()
                .HasForeignKey(d => d.MaCuDan)
                .OnDelete(DeleteBehavior.SetNull)
                .HasConstraintName("FK_PhieuDangKyPhong_CuDan");

            entity.HasOne(d => d.MaHopDongTaoNavigation)
                .WithMany()
                .HasForeignKey(d => d.MaHopDongTao)
                .OnDelete(DeleteBehavior.SetNull)
                .HasConstraintName("FK_PhieuDangKyPhong_HopDong");
        });

        modelBuilder.Entity<BacGium>(entity =>
        {
            entity.ToTable("BacGia");
        });

        modelBuilder.Entity<ThanhToan>(entity =>
        {
            entity.Property(e => e.TrangThai).HasMaxLength(20);
        });

        modelBuilder.Entity<HoSoSuCoBaoMat>(entity =>
        {
            entity.ToTable("HoSoSuCoBaoMat");
            entity.HasKey(e => e.MaPhieuSuCo);
            entity.Property(e => e.MaPhieuSuCo).ValueGeneratedNever();
            entity.Property(e => e.MucDoNghiemTrong).HasMaxLength(20);
            entity.Property(e => e.TrangThaiChuan).HasMaxLength(20);
            entity.Property(e => e.LyDoDanhDau).HasMaxLength(300);

            entity.HasOne(d => d.MaPhieuSuCoNavigation)
                .WithOne()
                .HasForeignKey<HoSoSuCoBaoMat>(d => d.MaPhieuSuCo)
                .OnDelete(DeleteBehavior.Cascade)
                .HasConstraintName("FK_HoSoSuCoBaoMat_PhieuSuCo");

            entity.HasOne(d => d.MaToaNhaNavigation)
                .WithMany()
                .HasForeignKey(d => d.MaToaNha)
                .OnDelete(DeleteBehavior.Cascade)
                .HasConstraintName("FK_HoSoSuCoBaoMat_ToaNha");

            entity.HasOne(d => d.DanhDauSpamBoiNavigation)
                .WithMany()
                .HasForeignKey(d => d.DanhDauSpamBoi)
                .OnDelete(DeleteBehavior.SetNull)
                .HasConstraintName("FK_HoSoSuCoBaoMat_NguoiDanhDau");
        });

        modelBuilder.Entity<PhienGoiSuCo>(entity =>
        {
            entity.ToTable("PhienGoiSuCo");
            entity.HasKey(e => e.MaPhienGoi);
            entity.Property(e => e.MaPhienGoi).HasMaxLength(64);
            entity.Property(e => e.VaiTroMucTieu).HasMaxLength(32);
            entity.Property(e => e.LoaiCuocGoi).HasMaxLength(20);
            entity.Property(e => e.LoaiYeuCau).HasMaxLength(32);
            entity.Property(e => e.ContextType).HasColumnName("context_type").HasMaxLength(24);
            entity.Property(e => e.ContextId).HasColumnName("context_id").HasMaxLength(64);
            entity.Property(e => e.CallerId).HasColumnName("caller_id");
            entity.Property(e => e.ParticipantIds).HasColumnName("participant_ids");
            entity.Property(e => e.MucDoUuTienGoi).HasMaxLength(32);
            entity.Property(e => e.ChannelToken).HasMaxLength(128);
            entity.Property(e => e.ChannelGroupHash).HasMaxLength(64);
            entity.Property(e => e.TrangThai).HasMaxLength(32);
            entity.Property(e => e.LyDoKetThuc).HasMaxLength(250);
            entity.Property(e => e.DiaChiIpKhoiTao).HasMaxLength(45);

            entity.HasOne(d => d.MaPhieuSuCoNavigation)
                .WithMany()
                .HasForeignKey(d => d.MaPhieuSuCo)
                .IsRequired(false)
                .OnDelete(DeleteBehavior.Cascade)
                .HasConstraintName("FK_PhienGoiSuCo_PhieuSuCo");

            entity.HasOne(d => d.MaToaNhaNavigation)
                .WithMany()
                .HasForeignKey(d => d.MaToaNha)
                .OnDelete(DeleteBehavior.Cascade)
                .HasConstraintName("FK_PhienGoiSuCo_ToaNha");

            entity.HasOne(d => d.MaPhongNavigation)
                .WithMany()
                .HasForeignKey(d => d.MaPhong)
                .OnDelete(DeleteBehavior.Cascade)
                .HasConstraintName("FK_PhienGoiSuCo_Phong");

            entity.HasOne(d => d.MaNguoiKhoiTaoNavigation)
                .WithMany()
                .HasForeignKey(d => d.MaNguoiKhoiTao)
                .OnDelete(DeleteBehavior.Cascade)
                .HasConstraintName("FK_PhienGoiSuCo_NguoiKhoiTao");

            entity.HasOne(d => d.MaNguoiTiepNhanNavigation)
                .WithMany()
                .HasForeignKey(d => d.MaNguoiTiepNhan)
                .OnDelete(DeleteBehavior.SetNull)
                .HasConstraintName("FK_PhienGoiSuCo_NguoiTiepNhan");
        });

        modelBuilder.Entity<PhienGoiTinHieu>(entity =>
        {
            entity.ToTable("PhienGoiTinHieu");
            entity.HasKey(e => e.MaTinHieu);
            entity.Property(e => e.MaTinHieu).ValueGeneratedOnAdd();
            entity.Property(e => e.MaPhienGoi).HasMaxLength(64);
            entity.Property(e => e.LoaiTinHieu).HasMaxLength(20);
            entity.Property(e => e.PayloadJson).HasColumnType("text");
            entity.HasIndex(e => new { e.MaPhienGoi, e.MaTinHieu });

            entity.HasOne(d => d.MaPhienGoiNavigation)
                .WithMany()
                .HasForeignKey(d => d.MaPhienGoi)
                .OnDelete(DeleteBehavior.Cascade)
                .HasConstraintName("FK_PhienGoiTinHieu_PhienGoiSuCo");
            entity.HasOne(d => d.MaNguoiGuiNavigation)
                .WithMany()
                .HasForeignKey(d => d.MaNguoiGui)
                .OnDelete(DeleteBehavior.Cascade)
                .HasConstraintName("FK_PhienGoiTinHieu_NguoiGui");
        });

        modelBuilder.Entity<NguoiDungTrongPhienGoiHoatDong>(entity =>
        {
            entity.ToTable("NguoiDungTrongPhienGoiHoatDong");
            entity.HasKey(e => e.MaNguoiDung);
            entity.Property(e => e.MaPhienGoi).HasMaxLength(64);
            entity.HasIndex(e => e.MaPhienGoi);
            entity.HasOne<NguoiDung>()
                .WithMany()
                .HasForeignKey(e => e.MaNguoiDung)
                .OnDelete(DeleteBehavior.Cascade);
            entity.HasOne<PhienGoiSuCo>()
                .WithMany()
                .HasForeignKey(e => e.MaPhienGoi)
                .OnDelete(DeleteBehavior.Cascade);
        });

        modelBuilder.Entity<GioiHanTinHieuCuocGoi>(entity =>
        {
            entity.ToTable("GioiHanTinHieuCuocGoi");
            entity.HasKey(e => e.MaNguoiDung);
            entity.HasOne<NguoiDung>()
                .WithMany()
                .HasForeignKey(e => e.MaNguoiDung)
                .OnDelete(DeleteBehavior.Cascade);
        });

        modelBuilder.Entity<TrangThaiHanCheCuocGoi>(entity =>
        {
            entity.ToTable("TrangThaiHanCheCuocGoi");
            entity.HasKey(e => e.MaNguoiDung);
            entity.Property(e => e.MaNguoiDung).ValueGeneratedNever();
            entity.Property(e => e.LyDoHanChe).HasMaxLength(300);

            entity.HasOne(d => d.MaNguoiDungNavigation)
                .WithOne()
                .HasForeignKey<TrangThaiHanCheCuocGoi>(d => d.MaNguoiDung)
                .OnDelete(DeleteBehavior.Cascade)
                .HasConstraintName("FK_HanCheCuocGoi_NguoiDung");

            entity.HasOne(d => d.MaToaNhaQuanLyNavigation)
                .WithMany()
                .HasForeignKey(d => d.MaToaNhaQuanLy)
                .OnDelete(DeleteBehavior.SetNull)
                .HasConstraintName("FK_HanCheCuocGoi_ToaNha");

            entity.HasOne(d => d.CapNhatBoiNavigation)
                .WithMany()
                .HasForeignKey(d => d.CapNhatBoi)
                .OnDelete(DeleteBehavior.SetNull)
                .HasConstraintName("FK_HanCheCuocGoi_CapNhatBoi");
        });
    }
}
