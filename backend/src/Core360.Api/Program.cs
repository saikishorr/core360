using System.Security.Claims;
using System.Threading.RateLimiting;
using Core360.Api;
using Core360.Api.Infrastructure;
using Core360.Application;
using Core360.Application.Auth;
using Core360.Application.Common;
using Core360.Infrastructure;
using Core360.Infrastructure.Persistence;
using Core360.Infrastructure.Security;
using Microsoft.AspNetCore.Authentication.JwtBearer;
using Microsoft.AspNetCore.Diagnostics.HealthChecks;
using Microsoft.AspNetCore.HttpOverrides;
using Microsoft.AspNetCore.Mvc;
using Microsoft.EntityFrameworkCore;
using Microsoft.IdentityModel.Tokens;
using Microsoft.OpenApi.Models;

var builder = WebApplication.CreateBuilder(args);

builder.WebHost.ConfigureKestrel(o => o.AddServerHeader = false); // callers need not know the server software

builder.Logging.ClearProviders();
builder.Logging.AddJsonConsole(o => o.IncludeScopes = true);

builder.Services.AddHttpContextAccessor();
builder.Services.AddScoped<ICurrentUser, HttpCurrentUser>();
builder.Services.AddApplication();
builder.Services.AddInfrastructure(builder.Configuration, configureDatabase: !builder.Environment.IsEnvironment("Testing"));

builder.Services.AddControllers()
    .AddJsonOptions(o =>
    {
        JsonDefaults.Configure(o.JsonSerializerOptions);
        o.AllowInputFormatterExceptionMessages = false; // they contain internal type names
    })
    .ConfigureApiBehaviorOptions(o => o.InvalidModelStateResponseFactory = InvalidModelStateResponse.Create);

builder.Services.AddAuthentication(JwtBearerDefaults.AuthenticationScheme).AddJwtBearer();
builder.Services.AddOptions<JwtBearerOptions>(JwtBearerDefaults.AuthenticationScheme).Configure<JwtOptions>((o, jwt) =>
{
    o.MapInboundClaims = false;
    o.TokenValidationParameters = new TokenValidationParameters
    {
        ValidateIssuer = true,
        ValidIssuer = jwt.Issuer,
        ValidateAudience = true,
        ValidAudience = jwt.Audience,
        ValidateIssuerSigningKey = true,
        IssuerSigningKey = jwt.Key(),
        ValidateLifetime = true,
        ClockSkew = TimeSpan.FromSeconds(30),
        NameClaimType = "sub",
    };
    o.Events = new JwtBearerEvents
    {
        // A valid signature is not enough: password changes and account deletion end the session at once.
        OnTokenValidated = async ctx =>
        {
            var auth = ctx.HttpContext.RequestServices.GetRequiredService<AuthService>();
            if (!Guid.TryParse(ctx.Principal?.FindFirstValue("sub"), out var userId)
                || ctx.Principal?.FindFirstValue("sstamp") is not { } stamp
                || !await auth.IsSessionValidAsync(userId, stamp, ctx.HttpContext.RequestAborted))
            {
                ctx.Fail("The session is no longer valid.");
            }
        },
    };
});
builder.Services.AddAuthorization();

builder.Services.AddRateLimiter(o =>
{
    o.RejectionStatusCode = StatusCodes.Status429TooManyRequests;
    var limits = builder.Configuration.GetSection("RateLimits");

    // Credential endpoints: limited per client IP to slow down brute force attacks.
    o.AddPolicy(RateLimitPolicies.Auth, ctx => RateLimitPartition.GetFixedWindowLimiter(
        ctx.Connection.RemoteIpAddress?.ToString() ?? "unknown",
        _ => new FixedWindowRateLimiterOptions { PermitLimit = limits.GetValue("AuthPerMinute", 10), Window = TimeSpan.FromMinutes(1) }));
    o.AddPolicy(RateLimitPolicies.Heavy, ctx => RateLimitPartition.GetFixedWindowLimiter(
        ctx.User.FindFirstValue("sub") ?? ctx.Connection.RemoteIpAddress?.ToString() ?? "unknown",
        _ => new FixedWindowRateLimiterOptions { PermitLimit = limits.GetValue("HeavyPerMinute", 30), Window = TimeSpan.FromMinutes(1) }));
    o.GlobalLimiter = PartitionedRateLimiter.Create<HttpContext, string>(ctx => RateLimitPartition.GetFixedWindowLimiter(
        ctx.User.FindFirstValue("sub") ?? ctx.Connection.RemoteIpAddress?.ToString() ?? "unknown",
        _ => new FixedWindowRateLimiterOptions { PermitLimit = limits.GetValue("GlobalPerMinute", 600), Window = TimeSpan.FromMinutes(1) }));
});

builder.Services.AddHealthChecks().AddCheck<DatabaseHealthCheck>("database", timeout: TimeSpan.FromSeconds(5));
builder.Services.Configure<ForwardedHeadersOptions>(o =>
{
    o.ForwardedHeaders = ForwardedHeaders.XForwardedFor | ForwardedHeaders.XForwardedProto;

    // Only a proxy on this host or a private network may state the client address, otherwise callers could spoof it to
    // evade the per-IP limits. Add public proxy ranges with ForwardedHeaders:KnownNetworks (comma-separated CIDRs).
    o.KnownNetworks.Clear();
    o.KnownProxies.Clear();
    var extra = builder.Configuration["ForwardedHeaders:KnownNetworks"]?.Split(',', StringSplitOptions.TrimEntries | StringSplitOptions.RemoveEmptyEntries) ?? [];
    foreach (var cidr in extra.Concat(["127.0.0.0/8", "10.0.0.0/8", "172.16.0.0/12", "192.168.0.0/16", "100.64.0.0/10", "::1/128", "fc00::/7"]))
    {
        var network = System.Net.IPNetwork.Parse(cidr);
        o.KnownNetworks.Add(new Microsoft.AspNetCore.HttpOverrides.IPNetwork(network.BaseAddress, network.PrefixLength));
    }
});

builder.Services.AddEndpointsApiExplorer();
builder.Services.AddSwaggerGen(o =>
{
    o.SwaggerDoc("v1", new OpenApiInfo
    {
        Title = "Core360 – Personal ERP API",
        Version = "v1",
        Description = "Life, Wealth and Career in Sync. All monetary values are integer minor units (paise). All timestamps are UTC.",
    });
    o.AddSecurityDefinition("Bearer", new OpenApiSecurityScheme
    {
        Type = SecuritySchemeType.Http,
        Scheme = "bearer",
        BearerFormat = "JWT",
        Description = "Access token from /api/v1/auth/login",
    });
    o.AddSecurityRequirement(new OpenApiSecurityRequirement
    {
        [new OpenApiSecurityScheme { Reference = new OpenApiReference { Type = ReferenceType.SecurityScheme, Id = "Bearer" } }] = [],
    });
    var xml = Path.Combine(AppContext.BaseDirectory, "Core360.Api.xml");
    if (File.Exists(xml))
    {
        o.IncludeXmlComments(xml);
    }
});

if (!builder.Environment.IsEnvironment("Testing") && builder.Configuration.GetValue("Monitoring:Enabled", true))
{
    builder.Services.AddHostedService<MonitorWorker>();
}

if (builder.Configuration["MarketData:Amfi:Url"] is { Length: > 0 } amfiUrl)
{
    builder.Services.AddSingleton<Core360.Application.Invest.IAmfiFeed>(new Core360.Application.Invest.HttpAmfiFeed(amfiUrl));
}

if (!builder.Environment.IsEnvironment("Testing") && builder.Configuration.GetValue("MarketData:Amfi:Enabled", true))
{
    builder.Services.AddHostedService<NavRefreshWorker>();
}

var app = builder.Build();

app.UseForwardedHeaders();
app.UseMiddleware<SecurityHeadersMiddleware>();
app.UseMiddleware<ExceptionHandlingMiddleware>();

if (!app.Environment.IsDevelopment() && !app.Environment.IsEnvironment("Testing"))
{
    app.UseHsts();
    app.UseHttpsRedirection();
}

if (app.Configuration.GetValue("Swagger:Enabled", app.Environment.IsDevelopment()))
{
    app.UseSwagger();
    app.UseSwaggerUI(o => o.DocumentTitle = "Core360 API");
}

app.UseAuthentication();
app.UseRateLimiter();
app.UseAuthorization();
app.MapControllers();
app.MapHealthChecks("/health", new HealthCheckOptions { Predicate = _ => false }); // the process answers; safe as a restart trigger
app.MapHealthChecks("/health/ready"); // ... and can reach its database

if (app.Configuration.GetValue("Database:MigrateOnStartup", false))
{
    using var scope = app.Services.CreateScope();
    await scope.ServiceProvider.GetRequiredService<AppDbContext>().Database.MigrateAsync();
}

app.Run();

namespace Core360.Api
{
    public static class RateLimitPolicies
    {
        public const string Auth = "auth";
        public const string Heavy = "heavy";
    }

    public partial class Program;
}
