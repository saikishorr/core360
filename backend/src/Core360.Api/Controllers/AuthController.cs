using Core360.Api.Infrastructure;
using Core360.Application.Account;
using Core360.Application.Auth;
using Core360.Application.Common;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.RateLimiting;

namespace Core360.Api.Controllers;

[Route("api/v1/auth")]
[EnableRateLimiting(RateLimitPolicies.Auth)]
public sealed class AuthController(AuthService auth, ICurrentUser currentUser) : ApiControllerBase
{
    [HttpPost("register")]
    [AllowAnonymous]
    public async Task<ActionResult<ApiResponse<AuthResponse>>> Register(RegisterRequest request, CancellationToken ct) =>
        Ok(await auth.RegisterAsync(request, ct));

    [HttpPost("login")]
    [AllowAnonymous]
    public async Task<ActionResult<ApiResponse<AuthResponse>>> Login(LoginRequest request, CancellationToken ct) =>
        Ok(await auth.LoginAsync(request, ct));

    [HttpPost("refresh")]
    [AllowAnonymous]
    public async Task<ActionResult<ApiResponse<AuthResponse>>> Refresh(RefreshRequest request, CancellationToken ct) =>
        Ok(await auth.RefreshAsync(request, ct));

    [HttpPost("logout")]
    [Authorize]
    public async Task<ActionResult<ApiResponse<bool>>> Logout(RefreshRequest request, CancellationToken ct)
    {
        await auth.LogoutAsync(request, currentUser.RequireUserId(), ct);
        return Ok(true);
    }

    /// <summary>Signs out every device; the response holds new tokens for the calling one.</summary>
    [HttpPost("change-password")]
    [Authorize]
    public async Task<ActionResult<ApiResponse<AuthResponse>>> ChangePassword(ChangePasswordRequest request, CancellationToken ct) =>
        Ok(await auth.ChangePasswordAsync(currentUser.RequireUserId(), request, ct));

    /// <summary>Email verification and password recovery need an email provider; they are disabled until one is configured.</summary>
    [HttpPost("forgot-password")]
    [AllowAnonymous]
    public ActionResult ForgotPassword() => throw new FeatureDisabledException("Password recovery requires account email services, which are not enabled on this server.");

    [HttpGet("me")]
    [Authorize]
    public async Task<ActionResult<ApiResponse<UserDto>>> Me(CancellationToken ct) =>
        Ok(await auth.GetUserAsync(currentUser.RequireUserId(), ct));
}

[Route("api/v1/account")]
[Authorize]
public sealed class AccountController(AccountService account) : ApiControllerBase
{
    [HttpPut("profile")]
    public async Task<ActionResult<ApiResponse<UserDto>>> UpdateProfile(UpdateProfileRequest request, CancellationToken ct) =>
        Ok(await account.UpdateProfileAsync(request, ct));

    [HttpGet("preferences")]
    public async Task<ActionResult<ApiResponse<PreferencesDto>>> GetPreferences(CancellationToken ct) =>
        Ok(await account.GetPreferencesAsync(ct));

    [HttpPut("preferences")]
    public async Task<ActionResult<ApiResponse<PreferencesDto>>> UpdatePreferences(PreferencesDto request, CancellationToken ct) =>
        Ok(await account.UpdatePreferencesAsync(request, ct));

    /// <summary>Downloads every record you own as a single JSON file.</summary>
    [HttpGet("export")]
    [EnableRateLimiting(RateLimitPolicies.Heavy)]
    public async Task Export(CancellationToken ct)
    {
        Response.ContentType = "application/json";
        Response.Headers.ContentDisposition = $"attachment; filename=core360-export-{DateTime.UtcNow:yyyyMMdd}.json";
        await account.ExportAsync(Response.Body, ct);
    }

    /// <summary>Permanently deletes the account and all data. Irreversible.</summary>
    [HttpPost("delete")]
    [EnableRateLimiting(RateLimitPolicies.Auth)]
    public async Task<ActionResult<ApiResponse<bool>>> Delete(DeleteAccountRequest request, CancellationToken ct)
    {
        await account.DeleteAccountAsync(request, ct);
        return Ok(true);
    }
}
