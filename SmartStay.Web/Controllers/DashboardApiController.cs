using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using SmartStay.Web.Services;

namespace SmartStay.Web.Controllers;

[ApiController]
[Authorize(Roles = "Admin,QuanLy,KyThuat")]
[Route("api/dashboard")]
public class DashboardApiController : ControllerBase
{
    private readonly IDashboardSummaryService _summaryService;
    private readonly ILogger<DashboardApiController> _logger;

    public DashboardApiController(IDashboardSummaryService summaryService, ILogger<DashboardApiController> logger)
    {
        _summaryService = summaryService;
        _logger = logger;
    }

    [HttpGet("summary")]
    public async Task<IActionResult> GetSummary([FromQuery] string? building = "all", CancellationToken ct = default)
    {
        try
        {
            var data = await _summaryService.GetSummaryAsync(building, ct);
            return Ok(data);
        }
        catch (Exception ex)
        {
            _logger.LogError(ex, "Lỗi truy vấn thống kê Dashboard từ CSDL (building={Building}).", building);
            return StatusCode(503, new { success = false, message = "Không thể truy vấn số liệu Dashboard từ cơ sở dữ liệu." });
        }
    }
}
