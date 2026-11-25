using System.Reflection;
using System.Text.Json;
using Core360.Application.Auth;
using Core360.Application.Common;
using Core360.Application.Documents;
using Core360.Application.Entities;
using Core360.Domain.Common;
using Core360.Domain.Identity;
using Microsoft.AspNetCore.Identity;
using Microsoft.EntityFrameworkCore;

namespace Core360.Application.Account;

public sealed record UpdateProfileRequest(string? DisplayName, string? TimeZone, string? Currency);

public sealed record PreferencesDto(
    ThemePreference Theme,
    string DashboardLayoutJson,
    string NotificationSettingsJson,
    TimeOnly? QuietHoursStart,
    TimeOnly? QuietHoursEnd,
    int WeekStartsOn,
    bool IntelligenceEnabled,
    long Version);

/// <summary>Profile, preferences, data export and account deletion.</summary>
public sealed class AccountService(IAppDbContext db, ICurrentUser currentUser, IClock clock, IAuditLogger audit, IPasswordHasher<User> hasher, IBlobStore blobs)
{
    private static readonly string[] SupportedCurrencies = ["INR"];

    public async Task<UserDto> UpdateProfileAsync(UpdateProfileRequest request, CancellationToken ct)
    {
        var userId = currentUser.RequireUserId();
        var user = await db.Users.FirstAsync(u => u.Id == userId, ct);
        var errors = new Dictionary<string, string[]>();

        if (request.DisplayName is { } name)
        {
            name = name.Trim();
            if (name.Length is 0 or > 100)
            {
                errors["displayName"] = ["Display name is required (max 100 characters)."];
            }
            else
            {
                user.DisplayName = name;
            }
        }

        if (request.TimeZone is { } tz)
        {
            if (!TimeZoneInfo.TryFindSystemTimeZoneById(tz, out _))
            {
                errors["timeZone"] = ["Unknown time zone."];
            }
            else
            {
                user.TimeZone = tz;
            }
        }

        if (request.Currency is { } currency)
        {
            if (!SupportedCurrencies.Contains(currency))
            {
                errors["currency"] = ["Only INR is supported in this release."];
            }
            else
            {
                user.Currency = currency;
            }
        }

        if (errors.Count > 0)
        {
            throw new ValidationAppException(errors);
        }

        user.UpdatedAtUtc = clock.UtcNow;
        await db.SaveChangesAsync(ct);
        return AuthService.ToDto(user);
    }

    public async Task<PreferencesDto> GetPreferencesAsync(CancellationToken ct) => ToDto(await LoadPreferencesAsync(ct));

    public async Task<PreferencesDto> UpdatePreferencesAsync(PreferencesDto request, CancellationToken ct)
    {
        var prefs = await LoadPreferencesAsync(ct);
        if (request.Version != prefs.Version)
        {
            throw new ConflictException("Preferences were changed on another device.", ToDto(prefs));
        }

        var errors = new Dictionary<string, string[]>();
        if (!IsJson(request.DashboardLayoutJson, JsonValueKind.Array) || request.DashboardLayoutJson.Length > 20000)
        {
            errors["dashboardLayoutJson"] = ["Must be a JSON array."];
        }

        if (!IsJson(request.NotificationSettingsJson, JsonValueKind.Object) || request.NotificationSettingsJson.Length > 20000)
        {
            errors["notificationSettingsJson"] = ["Must be a JSON object."];
        }

        if (request.WeekStartsOn is < 1 or > 7)
        {
            errors["weekStartsOn"] = ["Must be an ISO weekday 1-7."];
        }

        if (errors.Count > 0)
        {
            throw new ValidationAppException(errors);
        }

        prefs.Theme = request.Theme;
        prefs.DashboardLayoutJson = request.DashboardLayoutJson;
        prefs.NotificationSettingsJson = request.NotificationSettingsJson;
        prefs.QuietHoursStart = request.QuietHoursStart;
        prefs.QuietHoursEnd = request.QuietHoursEnd;
        prefs.WeekStartsOn = request.WeekStartsOn;
        prefs.IntelligenceEnabled = request.IntelligenceEnabled;
        prefs.Version++;
        prefs.UpdatedAtUtc = clock.UtcNow;
        await db.SaveChangesAsync(ct);
        return ToDto(prefs);
    }

    /// <summary>Streams every record owned by the user as one JSON document (portable backup / data export).</summary>
    public async Task ExportAsync(Stream output, CancellationToken ct)
    {
        var userId = currentUser.RequireUserId();
        var user = await db.Users.AsNoTracking().FirstAsync(u => u.Id == userId, ct);
        // Serialise section by section into a buffer and copy asynchronously, so large exports never block a thread
        // on the response stream and memory stays bounded by the largest entity set.
        using var buffer = new MemoryStream();
        var writer = new Utf8JsonWriter(buffer, new JsonWriterOptions { Indented = true });
        async Task DrainAsync()
        {
            await writer.FlushAsync(ct);
            buffer.Position = 0;
            await buffer.CopyToAsync(output, ct);
            buffer.SetLength(0);
        }

        writer.WriteStartObject();
        writer.WriteString("format", "core360-export");
        writer.WriteNumber("formatVersion", 1);
        writer.WriteString("exportedAtUtc", clock.UtcNow);
        writer.WritePropertyName("user");
        JsonSerializer.Serialize(writer, AuthService.ToDto(user), JsonDefaults.Options);
        writer.WritePropertyName("preferences");
        JsonSerializer.Serialize(writer, await GetPreferencesAsync(ct), JsonDefaults.Options);
        writer.WriteStartObject("data");
        foreach (var descriptor in EntityRegistry.All)
        {
            writer.WritePropertyName(descriptor.EntityType);
            var rows = await (Task<List<object>>)ExportMethod.MakeGenericMethod(descriptor.ClrType).Invoke(this, [ct])!;
            JsonSerializer.Serialize(writer, rows, JsonDefaults.Options);
            await DrainAsync();
        }

        writer.WriteEndObject();
        writer.WriteEndObject();
        await DrainAsync();
        await writer.DisposeAsync();
        audit.Record("account.export", userId);
        await db.SaveChangesAsync(ct);
    }

    /// <summary>Permanently deletes the user and every owned record (cascade). Requires the password.</summary>
    public async Task DeleteAccountAsync(DeleteAccountRequest request, CancellationToken ct)
    {
        var userId = currentUser.RequireUserId();
        var user = await db.Users.FirstAsync(u => u.Id == userId, ct);
        if (hasher.VerifyHashedPassword(user, user.PasswordHash, request.Password ?? string.Empty) == PasswordVerificationResult.Failed)
        {
            throw ValidationAppException.Single("password", "Password is incorrect.");
        }

        await using var transaction = await db.Database.BeginTransactionAsync(ct);

        // Delete children first (reverse registry order) so provider-specific FK actions never block the delete.
        foreach (var descriptor in EntityRegistry.All.Reverse())
        {
            await (Task)DeleteMethod.MakeGenericMethod(descriptor.ClrType).Invoke(this, [userId, ct])!;
        }

        await db.SyncChanges.Where(c => c.UserId == userId).ExecuteDeleteAsync(ct);
        await db.RefreshTokens.Where(t => t.UserId == userId).ExecuteDeleteAsync(ct);
        await db.UserPreferences.Where(p => p.UserId == userId).ExecuteDeleteAsync(ct);
        await db.AuditLogs.Where(a => a.UserId == userId).ExecuteDeleteAsync(ct);
        await db.Users.Where(u => u.Id == userId).ExecuteDeleteAsync(ct);

        // Keep an anonymous record that a deletion happened (no user id or personal data).
        audit.Record("account.deleted", null);
        await db.SaveChangesAsync(ct);
        await transaction.CommitAsync(ct);
        await blobs.DeleteAllAsync(userId, ct);
    }

    private static readonly MethodInfo ExportMethod = typeof(AccountService).GetMethod(nameof(ExportTypedAsync), BindingFlags.NonPublic | BindingFlags.Instance)!;

    private static readonly MethodInfo DeleteMethod = typeof(AccountService).GetMethod(nameof(DeleteTypedAsync), BindingFlags.NonPublic | BindingFlags.Instance)!;

    private async Task<List<object>> ExportTypedAsync<T>(CancellationToken ct) where T : UserOwnedEntity =>
        (await db.Set<T>().AsNoTracking().Where(e => !e.IsDeleted).ToListAsync(ct)).Cast<object>().ToList();

    private Task DeleteTypedAsync<T>(Guid userId, CancellationToken ct) where T : UserOwnedEntity =>
        db.Set<T>().IgnoreQueryFilters().Where(e => e.UserId == userId).ExecuteDeleteAsync(ct);

    private async Task<UserPreferences> LoadPreferencesAsync(CancellationToken ct)
    {
        var userId = currentUser.RequireUserId();
        var prefs = await db.UserPreferences.FirstOrDefaultAsync(p => p.UserId == userId, ct);
        if (prefs is null)
        {
            prefs = new UserPreferences { UserId = userId, Version = 1, UpdatedAtUtc = clock.UtcNow };
            db.UserPreferences.Add(prefs);
            await db.SaveChangesAsync(ct);
        }

        return prefs;
    }

    private static PreferencesDto ToDto(UserPreferences p) =>
        new(p.Theme, p.DashboardLayoutJson, p.NotificationSettingsJson, p.QuietHoursStart, p.QuietHoursEnd, p.WeekStartsOn, p.IntelligenceEnabled, p.Version);

    private static bool IsJson(string? value, JsonValueKind kind)
    {
        if (string.IsNullOrWhiteSpace(value))
        {
            return false;
        }

        try
        {
            using var doc = JsonDocument.Parse(value);
            return doc.RootElement.ValueKind == kind;
        }
        catch (JsonException)
        {
            return false;
        }
    }
}
