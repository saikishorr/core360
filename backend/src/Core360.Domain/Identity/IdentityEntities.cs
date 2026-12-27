using Core360.Domain.Common;

namespace Core360.Domain.Identity;

public sealed class User : Entity
{
    public string Email { get; set; } = string.Empty;

    /// <summary>Upper-invariant email used for unique lookups.</summary>
    public string NormalizedEmail { get; set; } = string.Empty;

    public string PasswordHash { get; set; } = string.Empty;

    public string DisplayName { get; set; } = string.Empty;

    public bool EmailVerified { get; set; }

    public string TimeZone { get; set; } = "Asia/Kolkata";

    public string Currency { get; set; } = Money.DefaultCurrency;

    /// <summary>Rotated whenever credentials change; invalidates outstanding access tokens ("sstamp" claim) and refresh tokens.</summary>
    public string SecurityStamp { get; set; } = Guid.NewGuid().ToString("N");

    public int FailedLoginCount { get; set; }

    public DateTime? LockoutEndUtc { get; set; }

    public DateTime CreatedAtUtc { get; set; }

    public DateTime UpdatedAtUtc { get; set; }

    public DateTime? LastLoginAtUtc { get; set; }

    public UserPreferences? Preferences { get; set; }
}

public enum ThemePreference { System, Light, Dark }

public sealed class UserPreferences : Entity
{
    public Guid UserId { get; set; }

    public ThemePreference Theme { get; set; } = ThemePreference.System;

    /// <summary>JSON array describing dashboard widget order and visibility.</summary>
    public string DashboardLayoutJson { get; set; } = "[]";

    /// <summary>JSON object of per-category notification settings.</summary>
    public string NotificationSettingsJson { get; set; } = "{}";

    public TimeOnly? QuietHoursStart { get; set; }

    public TimeOnly? QuietHoursEnd { get; set; }

    public int WeekStartsOn { get; set; } = 1; // ISO: Monday

    public bool IntelligenceEnabled { get; set; } = true;

    public long Version { get; set; }

    public DateTime UpdatedAtUtc { get; set; }
}

public sealed class RefreshToken : Entity
{
    public Guid UserId { get; set; }

    /// <summary>SHA-256 of the opaque token. The raw token is never stored.</summary>
    public string TokenHash { get; set; } = string.Empty;

    /// <summary>All tokens descending from one login share a family. Reuse of a rotated token revokes the family.</summary>
    public Guid FamilyId { get; set; }

    public DateTime CreatedAtUtc { get; set; }

    public DateTime ExpiresAtUtc { get; set; }

    public DateTime? RevokedAtUtc { get; set; }

    public string? RevokedReason { get; set; }

    public Guid? ReplacedByTokenId { get; set; }

    public string? DeviceName { get; set; }

    public bool IsActive(DateTime nowUtc) => RevokedAtUtc is null && ExpiresAtUtc > nowUtc;
}

public sealed class AuditLog : Entity
{
    public Guid? UserId { get; set; }

    public string Action { get; set; } = string.Empty;

    public string? EntityType { get; set; }

    public Guid? EntityId { get; set; }

    public DateTime OccurredAtUtc { get; set; }

    public string? IpAddress { get; set; }

    /// <summary>Non-sensitive context only. Never financial values, credentials or tokens.</summary>
    public string? Details { get; set; }
}
