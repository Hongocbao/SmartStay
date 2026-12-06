using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;

namespace SmartStay.Web.Controllers;

[Authorize(Roles = "Admin,QuanLy")]
public class SpamPenaltyController : Controller
{
    public IActionResult Index()
    {
        ViewData["Title"] = "Quản Lý Xử Phạt & Khóa Spam";
        return View();
    }
}
