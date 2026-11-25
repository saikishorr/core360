using Core360.Application.Common;
using Core360.Domain.Common;

namespace Core360.Application.Validation;

public sealed class ValidationErrors
{
    private readonly Dictionary<string, List<string>> _errors = new(StringComparer.OrdinalIgnoreCase);

    public bool HasErrors => _errors.Count > 0;

    public void Add(string field, string message)
    {
        var key = ToCamel(field);
        if (!_errors.TryGetValue(key, out var list))
        {
            _errors[key] = list = [];
        }

        list.Add(message);
    }

    public void When(bool condition, string field, string message)
    {
        if (condition)
        {
            Add(field, message);
        }
    }

    public void ThrowIfAny()
    {
        if (HasErrors)
        {
            throw new ValidationAppException(_errors.ToDictionary(k => k.Key, v => v.Value.ToArray()));
        }
    }

    private static string ToCamel(string s) => string.IsNullOrEmpty(s) ? s : char.ToLowerInvariant(s[0]) + s[1..];
}

/// <summary>Context handed to entity validators and write hooks.</summary>
public sealed class WriteContext(IAppDbContext db, Guid userId, DateTime nowUtc, ValidationErrors errors, bool clientRunsHooks = false)
{
    /// <summary>True for sync pushes: the device already ran its automation and the change reflects it.</summary>
    public bool ClientRunsHooks { get; } = clientRunsHooks;

    public IAppDbContext Db { get; } = db;

    public Guid UserId { get; } = userId;

    public DateTime NowUtc { get; } = nowUtc;

    public ValidationErrors Errors { get; } = errors;

    /// <summary>Related records created by hooks; they go through the same versioning and change feed.</summary>
    public List<UserOwnedEntity> SideEffects { get; } = [];
}

/// <summary>Business validation for a specific entity type. <paramref name="previous"/> is null on create.</summary>
public interface IEntityValidator<in T> where T : UserOwnedEntity
{
    Task ValidateAsync(T entity, T? previous, WriteContext context, CancellationToken ct);
}

/// <summary>Cross-module reactions to a validated write (e.g. stage history, interview preparation tasks).</summary>
public interface IEntityWriteHook<in T> where T : UserOwnedEntity
{
    Task OnWritingAsync(T entity, T? previous, WriteContext context, CancellationToken ct);
}
