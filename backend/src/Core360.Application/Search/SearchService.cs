using System.Reflection;
using Core360.Application.Common;
using Core360.Application.Entities;
using Core360.Domain.Common;
using Microsoft.EntityFrameworkCore;

namespace Core360.Application.Search;

public sealed record SearchHit(string EntityType, string Resource, string Module, Guid Id, string Title, string? Snippet, DateTime UpdatedAtUtc);

public sealed record SearchGroup(string EntityType, string Resource, string Module, IReadOnlyList<SearchHit> Hits);

/// <summary>Global search across every registered entity, grouped by category.</summary>
public sealed class SearchService(IAppDbContext db)
{
    private static readonly MethodInfo SearchMethod = typeof(SearchService).GetMethod(nameof(SearchTypedAsync), BindingFlags.NonPublic | BindingFlags.Instance)!;

    public async Task<IReadOnlyList<SearchGroup>> SearchAsync(string term, string[]? modules, string[]? entityTypes, int perType, CancellationToken ct)
    {
        term = term.Trim();
        if (term.Length < 2)
        {
            throw ValidationAppException.Single("q", "Search term must be at least 2 characters.");
        }

        perType = Math.Clamp(perType, 1, 25);
        var groups = new List<SearchGroup>();
        foreach (var d in EntityRegistry.All.Where(d => d.SearchFields.Length > 0))
        {
            if (modules is { Length: > 0 } && !modules.Contains(d.Module, StringComparer.OrdinalIgnoreCase))
            {
                continue;
            }

            if (entityTypes is { Length: > 0 } && !entityTypes.Contains(d.EntityType, StringComparer.OrdinalIgnoreCase) && !entityTypes.Contains(d.Resource, StringComparer.OrdinalIgnoreCase))
            {
                continue;
            }

            var hits = await (Task<List<SearchHit>>)SearchMethod.MakeGenericMethod(d.ClrType).Invoke(this, [d, term, perType, ct])!;
            if (hits.Count > 0)
            {
                groups.Add(new SearchGroup(d.EntityType, d.Resource, d.Module, hits));
            }
        }

        return groups;
    }

    private async Task<List<SearchHit>> SearchTypedAsync<T>(EntityDescriptor d, string term, int take, CancellationToken ct) where T : UserOwnedEntity
    {
        var rows = await db.Set<T>().AsNoTracking().Where(e => !e.IsDeleted)
            .Where(EntityQueryService.BuildSearchPredicate<T>(d.SearchFields, term))
            .OrderByDescending(e => e.UpdatedAtUtc).Take(take).ToListAsync(ct);

        return rows.Select(r =>
        {
            var texts = d.SearchFields.Select(f => typeof(T).GetProperty(f)?.GetValue(r) as string).ToList();
            var title = texts.FirstOrDefault(t => !string.IsNullOrWhiteSpace(t)) ?? d.EntityType;
            var snippet = texts.Skip(1).FirstOrDefault(t => t?.Contains(term, StringComparison.OrdinalIgnoreCase) == true);
            return new SearchHit(d.EntityType, d.Resource, d.Module, r.Id, Truncate(title, 120), snippet is null ? null : Truncate(snippet, 200), r.UpdatedAtUtc);
        }).ToList();
    }

    private static string Truncate(string s, int max) => s.Length <= max ? s : s[..(max - 1)] + "…";
}
