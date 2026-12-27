using System.IdentityModel.Tokens.Jwt;
using System.Security.Claims;
using System.Text;
using Core360.Application.Auth;
using Core360.Application.Common;
using Core360.Domain.Identity;
using Microsoft.IdentityModel.Tokens;

namespace Core360.Infrastructure.Security;

public sealed class JwtOptions
{
    public const string Section = "Jwt";

    public string Issuer { get; set; } = "core360";

    public string Audience { get; set; } = "core360-clients";

    /// <summary>HMAC-SHA256 signing key. Must be at least 32 bytes and supplied via environment/secret store.</summary>
    public string SigningKey { get; set; } = string.Empty;

    public int AccessTokenMinutes { get; set; } = 15;

    public int RefreshTokenDays { get; set; } = 30;

    public void Validate()
    {
        if (Encoding.UTF8.GetByteCount(SigningKey) < 32)
        {
            throw new InvalidOperationException("Jwt:SigningKey must be configured with at least 32 bytes (set the Jwt__SigningKey environment variable).");
        }

        // The example value is public, so anyone could forge tokens with it.
        if (SigningKey.StartsWith("change-me", StringComparison.OrdinalIgnoreCase))
        {
            throw new InvalidOperationException("Jwt:SigningKey still has the example value. Generate a random one, e.g. with: openssl rand -base64 48");
        }
    }

    public SymmetricSecurityKey Key() => new(Encoding.UTF8.GetBytes(SigningKey));
}

public sealed class JwtTokenService(JwtOptions options, IClock clock) : ITokenService
{
    public TimeSpan RefreshTokenLifetime => TimeSpan.FromDays(options.RefreshTokenDays);

    public AccessToken CreateAccessToken(User user)
    {
        var now = clock.UtcNow;
        var expires = now.AddMinutes(options.AccessTokenMinutes);
        var claims = new[]
        {
            new Claim(JwtRegisteredClaimNames.Sub, user.Id.ToString()),
            new Claim(JwtRegisteredClaimNames.Jti, Guid.NewGuid().ToString("N")),
            new Claim("sstamp", user.SecurityStamp),
        };
        var token = new JwtSecurityToken(
            options.Issuer,
            options.Audience,
            claims,
            notBefore: now,
            expires: expires,
            signingCredentials: new SigningCredentials(options.Key(), SecurityAlgorithms.HmacSha256));
        return new AccessToken(new JwtSecurityTokenHandler().WriteToken(token), expires);
    }
}
