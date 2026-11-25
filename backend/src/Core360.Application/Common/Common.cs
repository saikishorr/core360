using System.Text.Json;
using System.Text.Json.Serialization;
using Core360.Domain.Identity;
using Core360.Domain.Platform;
using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.ChangeTracking;
using Microsoft.EntityFrameworkCore.Metadata;

namespace Core360.Application.Common;

public abstract class AppException(string code, string message) : Exception(message)
{
    public string Code { get; } = code;
}

public sealed class NotFoundException(string message = "The requested resource was not found.") : AppException("not_found", message);

public sealed class UnauthorizedAppException(string message = "Authentication failed.") : AppException("unauthorized", message);

public sealed class ForbiddenAppException(string message = "You do not have access to this resource.") : AppException("forbidden", message);

public sealed class FeatureDisabledException(string message) : AppException("feature_disabled", message);

public sealed class ConflictException(string message, object? current = null) : AppException("conflict", message)
{
    public object? Current { get; } = current;
}

public sealed class ValidationAppException(IReadOnlyDictionary<string, string[]> errors)
    : AppException("validation_failed", "One or more validation errors occurred.")
{
    public IReadOnlyDictionary<string, string[]> Errors { get; } = errors;

    public static ValidationAppException Single(string field, string message) => new(new Dictionary<string, string[]> { [field] = [message] });
}

/// <summary>Consistent envelope for every API response.</summary>
public sealed record ApiResponse<T>(bool Success, T? Data, ApiError? Error = null, object? Meta = null)
{
    public static ApiResponse<T> Ok(T data, object? meta = null) => new(true, data, null, meta);
}

public sealed record ApiError(string Code, string Message, IReadOnlyDictionary<string, string[]>? Details = null, object? Current = null);

public sealed record PagedResult<T>(IReadOnlyList<T> Items, int Page, int PageSize, int TotalCount)
{
    public int TotalPages => PageSize == 0 ? 0 : (int)Math.Ceiling(TotalCount / (double)PageSize);
}

public interface IClock
{
    DateTime UtcNow { get; }
}

public sealed class SystemClock : IClock
{
    public DateTime UtcNow => DateTime.UtcNow;
}

public interface ICurrentUser
{
    Guid? UserId { get; }

    string? IpAddress { get; }

    Guid RequireUserId() => UserId ?? throw new UnauthorizedAppException();
}

public interface IAppDbContext
{
    DbSet<User> Users { get; }

    DbSet<UserPreferences> UserPreferences { get; }

    DbSet<RefreshToken> RefreshTokens { get; }

    DbSet<AuditLog> AuditLogs { get; }

    DbSet<SyncChange> SyncChanges { get; }

    DbSet<TEntity> Set<TEntity>() where TEntity : class;

    IModel Model { get; }

    ChangeTracker ChangeTracker { get; }

    Microsoft.EntityFrameworkCore.Infrastructure.DatabaseFacade Database { get; }

    EntityEntry<TEntity> Entry<TEntity>(TEntity entity) where TEntity : class;

    Task<int> SaveChangesAsync(CancellationToken cancellationToken = default);
}

public static class JsonDefaults
{
    /// <summary>Shared serializer settings so API, sync payloads and exports are identical.</summary>
    public static readonly JsonSerializerOptions Options = Create();

    public static JsonSerializerOptions Create()
    {
        var options = new JsonSerializerOptions(JsonSerializerDefaults.Web)
        {
            DefaultIgnoreCondition = JsonIgnoreCondition.Never,
        };
        Configure(options);
        return options;
    }

    public static void Configure(JsonSerializerOptions options)
    {
        options.PropertyNamingPolicy = JsonNamingPolicy.CamelCase;
        options.Converters.Add(new JsonStringEnumConverter(JsonNamingPolicy.CamelCase));
        options.Converters.Add(new UtcDateTimeConverter());
    }
}

/// <summary>Always emits ISO-8601 UTC ("Z") and normalises incoming values to UTC.</summary>
public sealed class UtcDateTimeConverter : JsonConverter<DateTime>
{
    public override DateTime Read(ref Utf8JsonReader reader, Type typeToConvert, JsonSerializerOptions options)
    {
        var value = reader.GetDateTime();
        return value.Kind switch
        {
            DateTimeKind.Utc => value,
            DateTimeKind.Local => value.ToUniversalTime(),
            _ => DateTime.SpecifyKind(value, DateTimeKind.Utc),
        };
    }

    public override void Write(Utf8JsonWriter writer, DateTime value, JsonSerializerOptions options) =>
        writer.WriteStringValue(DateTime.SpecifyKind(value.Kind == DateTimeKind.Local ? value.ToUniversalTime() : value, DateTimeKind.Utc).ToString("yyyy-MM-dd'T'HH:mm:ss.fff'Z'"));
}

public interface IAuditLogger
{
    /// <summary>Queues an audit entry; it is persisted with the next SaveChanges.</summary>
    void Record(string action, Guid? userId, string? entityType = null, Guid? entityId = null, string? details = null);
}

public sealed class AuditLogger(IAppDbContext db, IClock clock, ICurrentUser currentUser) : IAuditLogger
{
    public void Record(string action, Guid? userId, string? entityType = null, Guid? entityId = null, string? details = null) =>
        db.AuditLogs.Add(new AuditLog
        {
            Action = action,
            UserId = userId,
            EntityType = entityType,
            EntityId = entityId,
            Details = details,
            IpAddress = currentUser.IpAddress,
            OccurredAtUtc = clock.UtcNow,
        });
}
