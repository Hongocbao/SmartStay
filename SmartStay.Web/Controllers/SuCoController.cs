using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.Authorization;
using Microsoft.Extensions.Configuration;

namespace SmartStay.Web.Controllers;

[Authorize(Roles = "Admin,QuanLy,KyThuat")]
public class SuCoController : Controller
{
    private readonly IConfiguration _configuration;

    public SuCoController(IConfiguration configuration)
    {
        _configuration = configuration;
    }

    public IActionResult Kanban()
    {
        ViewData["Title"] = "Điều phối Sự cố & Bảo trì kỹ thuật (Bảng Kanban)";
        var supabaseUrl = _configuration["Supabase:Url"]
            ?? Environment.GetEnvironmentVariable("SUPABASE_URL")
            ?? "https://odasdzyuriucofavonjl.supabase.co";
        ViewData["IncidentMediaOrigin"] = Uri.TryCreate(supabaseUrl, UriKind.Absolute, out var mediaUri)
            ? mediaUri.GetLeftPart(UriPartial.Authority)
            : string.Empty;
        return View();
    }
}
