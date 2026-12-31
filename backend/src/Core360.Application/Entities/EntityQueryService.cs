using System.Linq.Expressions;
using System.Reflection;
using Core360.Application.Common;
using Core360.Domain.Common;
using Microsoft.EntityFrameworkCore;

namespace Core360.Application.Entities;

public sealed record ListQuery(
    int Page = 1,
    int PageSize = 50,
    string? Search = null,
    DateTime? UpdatedSince = null,
    bool IncludeDeleted = false,
    string? SortBy = null,
    bool Descending = true);

/// <summary>Read side for the generic resource endpoints. User isolation is enforced by the DbContext query filter.</summary>
public sealed class EntityQueryService(IAppDbContext db)
{
    public const int MaxPageSize = 200;

    private static readonly MethodInfo ListMethod =
        typeof(EntityQueryService).GetMethod(nameof(ListTypedAsync), BindingFlags.NonPublic | BindingFlags.Instance)!;

    private static readonly MethodInfo GetMethod =
        typeof(EntityQueryService).GetMethod(nameof(GetTypedAsync), BindingFlags.NonPublic | BindingFlags.Instance)!;

    public Task<PagedResult<object>> ListAsync(EntityDescriptor descriptor, ListQuery query, CancellationToken ct) =>
        (Task<PagedResult<object>>)ListMethod.MakeGenericMethod(descriptor.ClrType).Invoke(this, [descriptor, query, ct])!;

    public Task<object?> GetAsync(EntityDescriptor descriptor, Guid id, CancellationToken ct) =>
        (Task<object?>)GetMethod.MakeGenericMethod(descriptor.ClrType).Invoke(this, [id, ct])!;

    private async Task<object?> GetTypedAsync<T>(Guid id, CancellationToken ct) where T : UserOwnedEntity =>
        await db.Set<T>().AsNoTracking().FirstOrDefaultAsync(e => e.Id == id && !e.IsDeleted, ct);

    private async Task<PagedResult<object>> ListTypedAsync<T>(EntityDescriptor descriptor, ListQuery query, CancellationToken ct) where T : UserOwnedEntity
    {
        var page = Math.Max(1, query.Page);
        var pageSize = Math.Clamp(query.PageSize, 1, MaxPageSize);

        IQueryable<T> q = db.Set<T>().AsNoTracking();
        if (!query.IncludeDeleted)
        {
            q = q.Where(e => !e.IsDeleted);
        }

        if (query.UpdatedSince is { } since)
        {
            q = q.Where(e => e.UpdatedAtUtc > since);
        }

        if (!string.IsNullOrWhiteSpace(query.Search))
        {
            q = q.Where(BuildSearchPredicate<T>(descriptor.SearchFields, query.Search.Trim()));
        }

        q = ApplySort(q, query.SortBy, query.Descending);

        var total = await q.CountAsync(ct);
        var items = await q.Skip((int)Math.Min((page - 1L) * pageSize, int.MaxValue)).Take(pageSize).ToListAsync(ct);
        return new PagedResult<object>(items.Cast<object>().ToList(), page, pageSize, total);
    }

    /// <summary>Case-insensitive OR across the descriptor's text fields; translated to SQL by EF.</summary>
    public static Expression<Func<T, bool>> BuildSearchPredicate<T>(IEnumerable<string> fields, string term)
    {
        var parameter = Expression.Parameter(typeof(T), "e");
        // Read from an object, so EF sends the word as a parameter. As a constant, every new word would compile a query per type again.
        var search = new { Term = term.ToLowerInvariant() };
        var lowered = Expression.Property(Expression.Constant(search), nameof(search.Term));
        var toLower = typeof(string).GetMethod(nameof(string.ToLower), Type.EmptyTypes)!;
        var contains = typeof(string).GetMethod(nameof(string.Contains), [typeof(string)])!;

        Expression? body = null;
        foreach (var field in fields)
        {
            var prop = typeof(T).GetProperty(field);
            if (prop?.PropertyType != typeof(string))
            {
                continue;
            }

            var member = Expression.Property(parameter, prop);
            var notNull = Expression.NotEqual(member, Expression.Constant(null, typeof(string)));
            var match = Expression.Call(Expression.Call(member, toLower), contains, lowered);
            var clause = Expression.AndAlso(notNull, match);
            body = body is null ? clause : Expression.OrElse(body, clause);
        }

        return Expression.Lambda<Func<T, bool>>(body ?? Expression.Constant(false), parameter);
    }

    private static IQueryable<T> ApplySort<T>(IQueryable<T> q, string? sortBy, bool descending) where T : UserOwnedEntity
    {
        var prop = string.IsNullOrWhiteSpace(sortBy)
            ? null
            : typeof(T).GetProperties().FirstOrDefault(p => string.Equals(p.Name, sortBy, StringComparison.OrdinalIgnoreCase));
        prop ??= typeof(T).GetProperty(nameof(UserOwnedEntity.UpdatedAtUtc))!;

        var parameter = Expression.Parameter(typeof(T), "e");
        var lambda = Expression.Lambda(Expression.Property(parameter, prop), parameter);
        var method = descending ? nameof(Queryable.OrderByDescending) : nameof(Queryable.OrderBy);
        var call = Expression.Call(typeof(Queryable), method, [typeof(T), prop.PropertyType], q.Expression, Expression.Quote(lambda));
        var ordered = (IOrderedQueryable<T>)q.Provider.CreateQuery<T>(call);
        return ordered.ThenBy(e => e.Id);
    }
}
