using System.Net.Mail;
using System.Security.Cryptography;
using System.Text;
using Core360.Application.Common;
using Core360.Domain.Common;
using Core360.Domain.FinTrack;
using Core360.Domain.Identity;
using Microsoft.AspNetCore.Identity;
using Microsoft.EntityFrameworkCore;

namespace Core360.Application.Auth;

/// <param name="SeedDefaults">False when the client already created default categories offline (local-only mode).</param>
public sealed record RegisterRequest(string Email, string Password, string DisplayName, string? TimeZone, string? DeviceName, bool SeedDefaults = true);

public sealed record LoginRequest(string Email, string Password, string? DeviceName);

public sealed record RefreshRequest(string RefreshToken);

public sealed record ChangePasswordRequest(string CurrentPassword, string NewPassword);

public sealed record DeleteAccountRequest(string Password);

public sealed record UserDto(Guid Id, string Email, string DisplayName, string TimeZone, string Currency, bool EmailVerified, DateTime CreatedAtUtc);

public sealed record AuthResponse(string AccessToken, DateTime AccessTokenExpiresAtUtc, string RefreshToken, DateTime RefreshTokenExpiresAtUtc, UserDto User);

public sealed record AccessToken(string Token, DateTime ExpiresAtUtc);

public interface ITokenService
{
    AccessToken CreateAccessToken(User user);

    TimeSpan RefreshTokenLifetime { get; }
}

public sealed class AuthOptions
{
    public int MaxFailedLogins { get; set; } = 5;

    public int LockoutMinutes { get; set; } = 15;

    public int MinPasswordLength { get; set; } = 8;
}

public sealed class AuthService(
    IAppDbContext db,
    ITokenService tokens,
    IPasswordHasher<User> hasher,
    IClock clock,
    IAuditLogger audit,
    AuthOptions options)
{
    public async Task<AuthResponse> RegisterAsync(RegisterRequest request, CancellationToken ct)
    {
        var errors = new Dictionary<string, string[]>();
        var email = request.Email?.Trim() ?? string.Empty;
        if (!IsValidEmail(email))
        {
            errors["email"] = ["A valid email address is required."];
        }

        var passwordErrors = ValidatePassword(request.Password);
        if (passwordErrors.Length > 0)
        {
            errors["password"] = passwordErrors;
        }

        var displayName = request.DisplayName?.Trim() ?? string.Empty;
        if (displayName.Length is 0 or > 100)
        {
            errors["displayName"] = ["Display name is required (max 100 characters)."];
        }

        var timeZone = string.IsNullOrWhiteSpace(request.TimeZone) ? TimeZoneHelper.DefaultTimeZone : request.TimeZone.Trim();
        if (!TimeZoneInfo.TryFindSystemTimeZoneById(timeZone, out _))
        {
            errors["timeZone"] = ["Unknown time zone."];
        }

        if (errors.Count > 0)
        {
            throw new ValidationAppException(errors);
        }

        var normalized = email.ToUpperInvariant();
        if (await db.Users.AnyAsync(u => u.NormalizedEmail == normalized, ct))
        {
            throw ValidationAppException.Single("email", "An account with this email already exists.");
        }

        var now = clock.UtcNow;
        var user = new User
        {
            Email = email,
            NormalizedEmail = normalized,
            DisplayName = displayName,
            TimeZone = timeZone,
            CreatedAtUtc = now,
            UpdatedAtUtc = now,
        };
        user.PasswordHash = hasher.HashPassword(user, request.Password);
        user.Preferences = new UserPreferences { UserId = user.Id, UpdatedAtUtc = now, Version = 1 };
        db.Users.Add(user);
        if (request.SeedDefaults)
        {
            DefaultData.SeedFor(user.Id, now, db);
        }
        audit.Record("auth.register", user.Id);

        var response = await IssueAsync(user, Guid.NewGuid(), request.DeviceName, ct);
        await db.SaveChangesAsync(ct);
        return response;
    }

    public async Task<AuthResponse> LoginAsync(LoginRequest request, CancellationToken ct)
    {
        var normalized = (request.Email ?? string.Empty).Trim().ToUpperInvariant();
        var user = await db.Users.FirstOrDefaultAsync(u => u.NormalizedEmail == normalized, ct);
        var now = clock.UtcNow;

        if (user is null)
        {
            // Hash anyway to keep response timing similar for unknown accounts.
            hasher.HashPassword(new User(), request.Password ?? string.Empty);
            throw new UnauthorizedAppException("Invalid email or password.");
        }

        if (user.LockoutEndUtc is { } lockout && lockout > now)
        {
            audit.Record("auth.login.locked", user.Id);
            await db.SaveChangesAsync(ct);
            throw new UnauthorizedAppException("Too many failed attempts. Try again later.");
        }

        var verification = hasher.VerifyHashedPassword(user, user.PasswordHash, request.Password ?? string.Empty);
        if (verification == PasswordVerificationResult.Failed)
        {
            user.FailedLoginCount++;
            if (user.FailedLoginCount >= options.MaxFailedLogins)
            {
                user.LockoutEndUtc = now.AddMinutes(options.LockoutMinutes);
                user.FailedLoginCount = 0;
            }

            audit.Record("auth.login.failed", user.Id);
            await db.SaveChangesAsync(ct);
            throw new UnauthorizedAppException("Invalid email or password.");
        }

        if (verification == PasswordVerificationResult.SuccessRehashNeeded)
        {
            user.PasswordHash = hasher.HashPassword(user, request.Password!);
        }

        user.FailedLoginCount = 0;
        user.LockoutEndUtc = null;
        user.LastLoginAtUtc = now;
        audit.Record("auth.login", user.Id);
        var response = await IssueAsync(user, Guid.NewGuid(), request.DeviceName, ct);
        await db.SaveChangesAsync(ct);
        return response;
    }

    /// <summary>
    /// Rotates the refresh token. Presenting an already-rotated token is treated as theft: the whole token family
    /// is revoked and the user must sign in again.
    /// </summary>
    public async Task<AuthResponse> RefreshAsync(RefreshRequest request, CancellationToken ct)
    {
        var hash = Hash(request.RefreshToken ?? string.Empty);
        var now = clock.UtcNow;
        var token = await db.RefreshTokens.FirstOrDefaultAsync(t => t.TokenHash == hash, ct)
            ?? throw new UnauthorizedAppException("Invalid refresh token.");

        if (token.RevokedAtUtc is not null)
        {
            if (token.ReplacedByTokenId is not null)
            {
                await RevokeFamilyAsync(token.FamilyId, "reuse_detected", now, ct);
                audit.Record("auth.refresh.reuse_detected", token.UserId);
                await db.SaveChangesAsync(ct);
            }

            throw new UnauthorizedAppException("Invalid refresh token.");
        }

        if (token.ExpiresAtUtc <= now)
        {
            throw new UnauthorizedAppException("Refresh token expired.");
        }

        var user = await db.Users.FirstOrDefaultAsync(u => u.Id == token.UserId, ct)
            ?? throw new UnauthorizedAppException("Invalid refresh token.");

        var response = await IssueAsync(user, token.FamilyId, token.DeviceName, ct);
        var replacement = db.RefreshTokens.Local.Single(t => t.TokenHash == Hash(response.RefreshToken));

        // Claim the old token with a conditional update: of two simultaneous requests only one can rotate it.
        await using var transaction = await db.Database.BeginTransactionAsync(ct);
        var claimed = await db.RefreshTokens.Where(t => t.Id == token.Id && t.RevokedAtUtc == null).ExecuteUpdateAsync(
            s => s.SetProperty(t => t.RevokedAtUtc, now).SetProperty(t => t.RevokedReason, "rotated").SetProperty(t => t.ReplacedByTokenId, replacement.Id), ct);
        if (claimed == 0)
        {
            db.ChangeTracker.Clear(); // drops the unsaved replacement
            await RevokeFamilyAsync(token.FamilyId, "reuse_detected", now, ct);
            audit.Record("auth.refresh.reuse_detected", token.UserId);
        }

        await db.SaveChangesAsync(ct);
        await transaction.CommitAsync(ct);
        return claimed == 0 ? throw new UnauthorizedAppException("Invalid refresh token.") : response;
    }

    public async Task LogoutAsync(RefreshRequest request, Guid userId, CancellationToken ct)
    {
        var hash = Hash(request.RefreshToken ?? string.Empty);
        var token = await db.RefreshTokens.FirstOrDefaultAsync(t => t.TokenHash == hash && t.UserId == userId, ct);
        if (token is not null)
        {
            await RevokeFamilyAsync(token.FamilyId, "logout", clock.UtcNow, ct);
        }

        audit.Record("auth.logout", userId);
        await db.SaveChangesAsync(ct);
    }

    /// <summary>Ends every session of the account (access and refresh tokens) and returns a new one for the calling device.</summary>
    public async Task<AuthResponse> ChangePasswordAsync(Guid userId, ChangePasswordRequest request, CancellationToken ct)
    {
        var user = await db.Users.FirstAsync(u => u.Id == userId, ct);
        if (hasher.VerifyHashedPassword(user, user.PasswordHash, request.CurrentPassword ?? string.Empty) == PasswordVerificationResult.Failed)
        {
            throw ValidationAppException.Single("currentPassword", "Current password is incorrect.");
        }

        var errors = ValidatePassword(request.NewPassword);
        if (errors.Length > 0)
        {
            throw new ValidationAppException(new Dictionary<string, string[]> { ["newPassword"] = errors });
        }

        var now = clock.UtcNow;
        user.PasswordHash = hasher.HashPassword(user, request.NewPassword);
        user.SecurityStamp = Guid.NewGuid().ToString("N");
        user.UpdatedAtUtc = now;
        await db.RefreshTokens.Where(t => t.UserId == userId && t.RevokedAtUtc == null)
            .ForEachAsync(t => { t.RevokedAtUtc = now; t.RevokedReason = "password_changed"; }, ct);
        audit.Record("auth.password_changed", userId);
        var response = await IssueAsync(user, Guid.NewGuid(), null, ct);
        await db.SaveChangesAsync(ct);
        return response;
    }

    /// <summary>False once the account is deleted or its credentials changed after the access token was issued.</summary>
    public async Task<bool> IsSessionValidAsync(Guid userId, string securityStamp, CancellationToken ct) =>
        await db.Users.AnyAsync(u => u.Id == userId && u.SecurityStamp == securityStamp, ct);

    public async Task<UserDto> GetUserAsync(Guid userId, CancellationToken ct) =>
        ToDto(await db.Users.AsNoTracking().FirstOrDefaultAsync(u => u.Id == userId, ct) ?? throw new NotFoundException());

    public string[] ValidatePassword(string? password)
    {
        var errors = new List<string>();
        if (string.IsNullOrEmpty(password) || password.Length < options.MinPasswordLength)
        {
            errors.Add($"Password must be at least {options.MinPasswordLength} characters.");
        }
        else
        {
            if (password.Length > 128)
            {
                errors.Add("Password must be at most 128 characters.");
            }

            if (!password.Any(char.IsLetter) || !password.Any(char.IsDigit))
            {
                errors.Add("Password must contain letters and numbers.");
            }
        }

        return errors.ToArray();
    }

    public static UserDto ToDto(User u) => new(u.Id, u.Email, u.DisplayName, u.TimeZone, u.Currency, u.EmailVerified, u.CreatedAtUtc);

    public static string Hash(string token) => Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(token)));

    private Task<AuthResponse> IssueAsync(User user, Guid familyId, string? deviceName, CancellationToken ct)
    {
        var now = clock.UtcNow;
        var raw = Base64Url(RandomNumberGenerator.GetBytes(48));
        var refresh = new RefreshToken
        {
            UserId = user.Id,
            TokenHash = Hash(raw),
            FamilyId = familyId,
            CreatedAtUtc = now,
            ExpiresAtUtc = now.Add(tokens.RefreshTokenLifetime),
            DeviceName = deviceName?.Length > 100 ? deviceName[..100] : deviceName,
        };
        db.RefreshTokens.Add(refresh);
        var access = tokens.CreateAccessToken(user);
        return Task.FromResult(new AuthResponse(access.Token, access.ExpiresAtUtc, raw, refresh.ExpiresAtUtc, ToDto(user)));
    }

    private async Task RevokeFamilyAsync(Guid familyId, string reason, DateTime now, CancellationToken ct) =>
        await db.RefreshTokens.Where(t => t.FamilyId == familyId && t.RevokedAtUtc == null)
            .ForEachAsync(t => { t.RevokedAtUtc = now; t.RevokedReason = reason; }, ct);

    private static string Base64Url(byte[] bytes) => Convert.ToBase64String(bytes).TrimEnd('=').Replace('+', '-').Replace('/', '_');

    private static bool IsValidEmail(string email)
    {
        if (email.Length is < 3 or > 254)
        {
            return false;
        }

        try
        {
            return new MailAddress(email).Address == email && email.Contains('.', StringComparison.Ordinal);
        }
        catch (FormatException)
        {
            return false;
        }
    }
}

/// <summary>Editable starter data created for every new user. Users can rename, archive or delete all of it.</summary>
public static class DefaultData
{
    public static readonly (string Name, CategoryKind Kind, string Icon, string Color)[] Categories =
    [
        ("Salary", CategoryKind.Income, "work", "#10B981"),
        ("Freelance", CategoryKind.Income, "laptop", "#14B8A6"),
        ("Bonus & Incentives", CategoryKind.Income, "star", "#22C55E"),
        ("Interest", CategoryKind.Income, "percent", "#84CC16"),
        ("Other Income", CategoryKind.Income, "add", "#06B6D4"),
        ("Food & Dining", CategoryKind.Expense, "restaurant", "#F97316"),
        ("Groceries", CategoryKind.Expense, "shopping_cart", "#F59E0B"),
        ("Rent & Housing", CategoryKind.Expense, "home", "#EF4444"),
        ("Utilities & Bills", CategoryKind.Expense, "bolt", "#EAB308"),
        ("Transport & Fuel", CategoryKind.Expense, "directions_car", "#3B82F6"),
        ("Shopping", CategoryKind.Expense, "shopping_bag", "#EC4899"),
        ("Health", CategoryKind.Expense, "favorite", "#F43F5E"),
        ("Education & Learning", CategoryKind.Expense, "school", "#8B5CF6"),
        ("Entertainment", CategoryKind.Expense, "movie", "#A855F7"),
        ("Subscriptions", CategoryKind.Expense, "autorenew", "#6366F1"),
        ("EMI & Loans", CategoryKind.Expense, "account_balance", "#64748B"),
        ("Insurance", CategoryKind.Expense, "shield", "#0EA5E9"),
        ("Travel", CategoryKind.Expense, "flight", "#06B6D4"),
        ("Family & Gifts", CategoryKind.Expense, "redeem", "#D946EF"),
        ("Other Expenses", CategoryKind.Expense, "more_horiz", "#94A3B8"),
    ];

    public static void SeedFor(Guid userId, DateTime now, IAppDbContext db)
    {
        foreach (var (name, kind, icon, color) in Categories)
        {
            Add(new FinancialCategory { Name = name, Kind = kind, Icon = icon, ColorHex = color });
        }

        Add(new FinancialAccount { Name = "Cash", AccountType = AccountType.Cash, OpeningDate = DateOnly.FromDateTime(now), Icon = "payments", ColorHex = "#10B981" });

        void Add(UserOwnedEntity entity)
        {
            entity.UserId = userId;
            entity.CreatedAtUtc = now;
            entity.UpdatedAtUtc = now;
            entity.Version = 1;
            db.Entry(entity).State = EntityState.Added;
            db.SyncChanges.Add(new Domain.Platform.SyncChange
            {
                UserId = userId,
                EntityType = entity.GetType().Name,
                EntityId = entity.Id,
                Version = 1,
                ChangedAtUtc = now,
            });
        }
    }
}
