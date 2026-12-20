using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.Authorization;

namespace SmartStay.Web.Controllers;

[Authorize(Roles = "Admin,QuanLy,KyThuat")]
public class PhongController : Controller
{
    [Authorize(Roles = "Admin,QuanLy,KyThuat")]
    public IActionResult SoDo()
    {
        var isTechReadOnly = User.IsInRole("KyThuat")
            && !User.IsInRole("Admin")
            && !User.IsInRole("QuanLy");
        ViewBag.IsTechReadOnly = isTechReadOnly;
        ViewData["Title"] = isTechReadOnly
            ? "Thiết bị theo Phòng (Chế độ chỉ xem - Kỹ thuật)"
            : "Sơ đồ Phòng trực quan (Room Matrix)";
        return View();
    }

    [Authorize(Roles = "Admin,QuanLy")]
    public IActionResult QuanLyDangPhong()
    {
        ViewData["Title"] = "Quản Lý Đăng Phòng, Video Tour & Duyệt Thuê";
        return View();
    }
}
