using System.Reflection;
using System.Text.Json;
using Core360.Application.Common;
using Core360.Application.Entities;
using Core360.Domain.Common;
using Microsoft.EntityFrameworkCore;

namespace Core360.Application.Sync;

public enum SyncOperation { Upsert, Delete }

public sealed record SyncMutation(Guid MutationId, string EntityType, Guid EntityId, SyncOperation Operation, long? BaseVersion, JsonElement? Payload);

public sealed record SyncPushRequest(string? DeviceId, IReadOnlyList<SyncMutation> Mutations);

public sealed record SyncMutationResult(
    Guid MutationId,
    string EntityType,
    Guid EntityId,
    WriteStatus Status,
    long? Version,
    object? ServerRecord,
    string? Message,
    IReadOnlyDictionary<string, string[]>? Errors);

public sealed record SyncPushResponse(IReadOnlyList<SyncMutationResult> Results, long Cursor);

public sealed record SyncRecord(string EntityType, Guid EntityId, long Version, bool IsDeleted, object? Record);

public sealed record SyncPullResponse(IReadOnlyList<SyncRecord> Changes, long NextCursor, bool HasMore);

/// <summary>
/// Offline-first synchronisation. Push applies client mutations in order through <see cref="EntityWriteService"/>;
/// pull returns the latest state of every record changed after a server cursor.
/// </summary>
public sealed class SyncService(IAppDbContext db, ICurrentUser currentUser, EntityWriteService writer)
{
    public const int MaxPushBatch = 500;
    public const int MaxPullBatch = 1000;

    private static readonly MethodInfo LoadMethod =
        typeof(SyncService).GetMethod(nameof(LoadTypedAsync), BindingFlags.NonPublic | BindingFlags.Instance)!;

    public async Task<SyncPushResponse> PushAsync(SyncPushRequest request, CancellationToken ct)
    {
        var userId = currentUser.RequireUserId();
        if (request.Mutations.Count > MaxPushBatch)
        {
            throw ValidationAppException.Single("mutations", $"At most {MaxPushBatch} mutations may be pushed per request.");
        }

        var results = new List<SyncMutationResult>(request.Mutations.Count);
        foreach (var mutation in request.Mutations)
        {
            var descriptor = EntityRegistry.FindByEntityType(mutation.EntityType);
            if (descriptor is null)
            {
                results.Add(new SyncMutationResult(mutation.MutationId, mutation.EntityType, mutation.EntityId, WriteStatus.Rejected, null, null, "Unknown entity type.", null));
                continue;
            }

            var result = await writer.ExecuteAsync(
                new WriteCommand(descriptor, mutation.EntityId, mutation.Payload, mutation.Operation == SyncOperation.Delete, mutation.BaseVersion, mutation.MutationId, ClientRunsHooks: true),
                ct);

            var serverRecord = result.Status == WriteStatus.Conflict ? result.Record : null;
            results.Add(new SyncMutationResult(mutation.MutationId, mutation.EntityType, result.EntityId, result.Status, result.Version, serverRecord, result.Message, result.Errors));
        }

        var cursor = await db.SyncChanges.Where(c => c.UserId == userId).MaxAsync(c => (long?)c.Sequence, ct) ?? 0;
        return new SyncPushResponse(results, cursor);
    }

    public async Task<SyncPullResponse> PullAsync(long cursor, int limit, CancellationToken ct)
    {
        var userId = currentUser.RequireUserId();
        limit = Math.Clamp(limit, 1, MaxPullBatch);

        var changes = await db.SyncChanges.AsNoTracking()
            .Where(c => c.UserId == userId && c.Sequence > cursor)
            .OrderBy(c => c.Sequence)
            .Take(limit + 1)
            .ToListAsync(ct);

        var hasMore = changes.Count > limit;
        if (hasMore)
        {
            changes.RemoveAt(changes.Count - 1);
        }

        var nextCursor = changes.Count == 0 ? cursor : changes[^1].Sequence;

        // Only the latest state of each record matters; keep the registry order so parents arrive before children.
        var latest = changes.GroupBy(c => (c.EntityType, c.EntityId)).Select(g => g.Last()).ToList();
        var records = new List<SyncRecord>(latest.Count);
        foreach (var descriptor in EntityRegistry.All)
        {
            var ids = latest.Where(c => c.EntityType == descriptor.EntityType).Select(c => c.EntityId).ToList();
            if (ids.Count == 0)
            {
                continue;
            }

            var loaded = await (Task<List<UserOwnedEntity>>)LoadMethod.MakeGenericMethod(descriptor.ClrType).Invoke(this, [ids, ct])!;
            records.AddRange(loaded.Select(e => new SyncRecord(descriptor.EntityType, e.Id, e.Version, e.IsDeleted, e)));
        }

        return new SyncPullResponse(records, nextCursor, hasMore);
    }

    private async Task<List<UserOwnedEntity>> LoadTypedAsync<T>(List<Guid> ids, CancellationToken ct) where T : UserOwnedEntity =>
        (await db.Set<T>().AsNoTracking().Where(e => ids.Contains(e.Id)).ToListAsync(ct)).Cast<UserOwnedEntity>().ToList();
}
