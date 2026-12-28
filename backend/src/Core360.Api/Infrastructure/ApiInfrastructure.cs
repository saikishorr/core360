using System.IdentityModel.Tokens.Jwt;
using System.Security.Claims;
using System.Text.Json;
using Core360.Application.Common;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Extensions.Diagnostics.HealthChecks;

namespace Core360.Api.Infrastructure;

public sealed class HttpCurrentUser(IHttpContextAccessor accessor) : ICurrentUser
{
    public Guid? UserId
    {
        get
        {
            var user = accessor.HttpContext?.User;
            var sub = user?.FindFirstValue(JwtRegisteredClaimNames.Sub) ?? user?.FindFirstValue(ClaimTypes.NameIdentifier);
            return Guid.TryParse(sub, out var id) ? id : null;
        }
    }

    public string? IpAddress => accessor.HttpContext?.Connection.RemoteIpAddress?.ToString();
}

/// <summary>
/// Centralised exception handling. Maps application exceptions to HTTP status codes with the standard envelope.
/// Unexpected errors are logged with the trace id only – never request bodies, which may hold financial data.
/// </summary>
public sealed class ExceptionHandlingMiddleware(RequestDelegate next, ILogger<ExceptionHandlingMiddleware> logger, IHostEnvironment env)
{
    public async Task InvokeAsync(HttpContext context)
    {
        try
        {
            await next(context);
        }
        catch (Exception ex) when (!context.Response.HasStarted)
        {
            var (status, error) = ex switch
            {
                ValidationAppException v => (StatusCodes.Status400BadRequest, new ApiError(v.Code, v.Message, v.Errors)),
                NotFoundException n => (StatusCodes.Status404NotFound, new ApiError(n.Code, n.Message)),
                UnauthorizedAppException u => (StatusCodes.Status401Unauthorized, new ApiError(u.Code, u.Message)),
                ForbiddenAppException f => (StatusCodes.Status403Forbidden, new ApiError(f.Code, f.Message)),
                ConflictException c => (StatusCodes.Status409Conflict, new ApiError(c.Code, c.Message, null, c.Current)),
                FeatureDisabledException d => (StatusCodes.Status501NotImplemented, new ApiError(d.Code, d.Message)),
                BadHttpRequestException { StatusCode: StatusCodes.Status413PayloadTooLarge } => (StatusCodes.Status413PayloadTooLarge, new ApiError("too_large", "The request is too large.")),
                BadHttpRequestException b => (StatusCodes.Status400BadRequest, new ApiError("bad_request", b.Message)),
                JsonException => (StatusCodes.Status400BadRequest, new ApiError("bad_request", "The request body is not valid JSON.")),
                OperationCanceledException => (499, new ApiError("cancelled", "The request was cancelled.")),
                _ when DatabaseFailure.IsTemporary(ex) => (StatusCodes.Status503ServiceUnavailable, new ApiError("unavailable", "The server is temporarily unavailable. Please try again shortly.")),
                _ => (StatusCodes.Status500InternalServerError, new ApiError("server_error", env.IsDevelopment() ? ex.Message : "An unexpected error occurred.")),
            };

            if (status >= 500)
            {
                logger.LogError(ex, "Unhandled exception for {Method} {Path} (trace {TraceId})", context.Request.Method, context.Request.Path, context.TraceIdentifier);
            }

            context.Response.StatusCode = status;
            await context.Response.WriteAsJsonAsync(new ApiResponse<object>(false, null, error, new { traceId = context.TraceIdentifier }), JsonDefaults.Options);
        }
    }
}

/// <summary>Reports only healthy or unhealthy: the endpoint is public, so it must not describe the database.</summary>
public sealed class DatabaseHealthCheck(IAppDbContext db) : IHealthCheck
{
    public async Task<HealthCheckResult> CheckHealthAsync(HealthCheckContext context, CancellationToken cancellationToken = default) =>
        await db.Database.CanConnectAsync(cancellationToken) ? HealthCheckResult.Healthy() : HealthCheckResult.Unhealthy();
}

/// <summary>Hardening headers for every response, including errors. The API serves personal data only, so nothing may be cached or framed.</summary>
public sealed class SecurityHeadersMiddleware(RequestDelegate next)
{
    public Task InvokeAsync(HttpContext context)
    {
        var headers = context.Response.Headers;
        headers.XContentTypeOptions = "nosniff";
        headers.XFrameOptions = "DENY";
        headers["Referrer-Policy"] = "no-referrer";
        headers.CacheControl = "no-store";
        if (!context.Request.Path.StartsWithSegments("/swagger")) // Swagger UI needs its own scripts and styles
        {
            headers.ContentSecurityPolicy = "default-src 'none'; frame-ancestors 'none'";
        }

        return next(context);
    }
}

[ApiController]
[Produces("application/json")]
public abstract class ApiControllerBase : ControllerBase
{
    protected ActionResult<ApiResponse<T>> Ok<T>(T data, object? meta = null) => base.Ok(ApiResponse<T>.Ok(data, meta));

    protected static ApiResponse<T> Envelope<T>(T data, object? meta = null) => ApiResponse<T>.Ok(data, meta);
}

public static class InvalidModelStateResponse
{
    /// <summary>Formats automatic [ApiController] model validation failures with the standard envelope.</summary>
    public static IActionResult Create(ActionContext context)
    {
        var errors = context.ModelState.Where(kv => kv.Value?.Errors.Count > 0)
            .ToDictionary(kv => JsonNamingPolicy.CamelCase.ConvertName(kv.Key.TrimStart('$', '.')), kv => kv.Value!.Errors.Select(e => string.IsNullOrEmpty(e.ErrorMessage) ? "Invalid value." : e.ErrorMessage).ToArray());
        return new BadRequestObjectResult(new ApiResponse<object>(false, null, new ApiError("validation_failed", "One or more validation errors occurred.", errors)));
    }
}
