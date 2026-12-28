using System.Reflection;
using System.Text.Json;
using Core360.Application.Common;
using Core360.Application.Validation;
using Core360.Domain.Common;
using Core360.Domain.Platform;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.DependencyInjection;

namespace Core360.Application.Entities;

public enum WriteStatus { Applied, Duplicate, Conflict, Rejected }

public sealed record WriteResult(
    WriteStatus Status,
    Guid EntityId,
    long? Version,
    object? Record = null,
    string? Message = null,
    IReadOnlyDictionary<string, string[]>? Errors = null);

/// <param name="ClientRunsHooks">True for sync clients, which apply cross-module automation locally (offline) and push the results;
/// the server then skips its hooks so records are never created twice.</param>
public sealed record WriteCommand(EntityDescriptor Descriptor, Guid EntityId, JsonElement? Payload, bool Delete, long? BaseVersion, Guid? MutationId, bool ClientRunsHooks = false);

/// <summary>
/// The only path through which user-owned records are created, changed or deleted, used by both the REST API and
/// the sync protocol. Guarantees: user isolation, optimistic concurrency, idempotent retries, soft deletes,
/// server-side validation and an append-only change feed.
/// </summary>
public sealed class EntityWriteService(IAppDbContext db, ICurrentUser currentUser, IClock clock, IServiceProvider services)
{
    private static readonly MethodInfo ExecuteMethod =
        typeof(EntityWriteService).GetMethod(nameof(ExecuteTypedAsync), BindingFlags.NonPublic | BindingFlags.Instance)!;

    private static readonly HashSet<string> SystemProperties =
        [nameof(UserOwnedEntity.Id), nameof(UserOwnedEntity.UserId), nameof(UserOwnedEntity.CreatedAtUtc), nameof(UserOwnedEntity.UpdatedAtUtc),
         nameof(UserOwnedEntity.Version), nameof(UserOwnedEntity.IsDeleted), nameof(UserOwnedEntity.DeletedAtUtc)];

    /// <summary>Fields only the server may set (e.g. blob storage pointers), per entity type.</summary>
    private static readonly Dictionary<Type, HashSet<string>> ServerManaged = new()
    {
        [typeof(Document)] = [nameof(Document.StorageKey), nameof(Document.Sha256), nameof(Document.SizeBytes)],
    };

    /// <summary>Executes one write and commits it. Validation errors become a Rejected result rather than an exception.</summary>
    public async Task<WriteResult> ExecuteAsync(WriteCommand command, CancellationToken ct)
    {
        try
        {
            var task = (Task<WriteResult>)ExecuteMethod.MakeGenericMethod(command.Descriptor.ClrType).Invoke(this, [command, ct])!;
            var result = await task;
            if (result.Status == WriteStatus.Applied)
            {
                await db.SaveChangesAsync(ct);
            }

            return result;
        }
        catch (ValidationAppException ex)
        {
            ResetTracker();
            return new WriteResult(WriteStatus.Rejected, command.EntityId, null, null, ex.Message, ex.Errors);
        }
        catch (DbUpdateConcurrencyException)
        {
            ResetTracker();
            return new WriteResult(WriteStatus.Conflict, command.EntityId, null, null, "The record was modified concurrently. Pull the latest version and retry.");
        }
        catch (DbUpdateException ex) when (!DatabaseFailure.IsTemporary(ex)) // a temporary failure fails the request, so the client retries it
        {
            ResetTracker();
            return new WriteResult(WriteStatus.Rejected, command.EntityId, null, null, "The change violates a data integrity rule (for example a duplicate record).");
        }
        catch (JsonException ex)
        {
            ResetTracker();
            return new WriteResult(WriteStatus.Rejected, command.EntityId, null, null, $"Invalid value for '{ex.Path?.TrimStart('$', '.')}'."); // the exception text names internal types
        }
    }

    private void ResetTracker() => db.ChangeTracker.Clear();

    private async Task<WriteResult> ExecuteTypedAsync<T>(WriteCommand command, CancellationToken ct) where T : UserOwnedEntity
    {
        var userId = currentUser.RequireUserId();
        var now = clock.UtcNow;

        // Idempotency: a retried mutation that was already applied returns the original outcome.
        if (command.MutationId is { } mutationId)
        {
            var applied = await db.SyncChanges.AsNoTracking()
                .FirstOrDefaultAsync(c => c.UserId == userId && c.ClientMutationId == mutationId, ct);
            if (applied is not null)
            {
                return new WriteResult(WriteStatus.Duplicate, applied.EntityId, applied.Version);
            }
        }

        // Look up ignoring the user filter so that an id owned by someone else cannot be hijacked.
        var existing = await db.Set<T>().IgnoreQueryFilters().FirstOrDefaultAsync(e => e.Id == command.EntityId, ct);
        if (existing is not null && existing.UserId != userId)
        {
            return new WriteResult(WriteStatus.Rejected, command.EntityId, null, null, "Record id is not available.");
        }

        var errors = new ValidationErrors();
        var context = new WriteContext(db, userId, now, errors, command.ClientRunsHooks);

        if (command.Delete)
        {
            if (existing is null)
            {
                return new WriteResult(WriteStatus.Rejected, command.EntityId, null, null, "Record not found.");
            }

            if (existing.IsDeleted)
            {
                return new WriteResult(WriteStatus.Duplicate, existing.Id, existing.Version);
            }

            if (command.BaseVersion is { } bv && bv != existing.Version)
            {
                return Conflict(existing);
            }

            var beforeDelete = Clone(existing);
            existing.IsDeleted = true;
            existing.DeletedAtUtc = now;
            Touch(existing, now);
            AppendChange(existing, command.MutationId, now);

            // Hooks see deletions too (e.g. removing a shift removes its generated routine blocks).
            if (!command.ClientRunsHooks)
            {
                foreach (var hook in services.GetServices<IEntityWriteHook<T>>())
                {
                    await hook.OnWritingAsync(existing, beforeDelete, context, ct);
                }

                AddSideEffects(context, userId, now);
            }

            return new WriteResult(WriteStatus.Applied, existing.Id, existing.Version, existing);
        }

        if (command.Payload is not { } payload || payload.ValueKind != JsonValueKind.Object)
        {
            return new WriteResult(WriteStatus.Rejected, command.EntityId, null, null, "A JSON object payload is required.");
        }

        var incoming = payload.Deserialize<T>(JsonDefaults.Options) ?? throw new JsonException("Payload could not be read.");
        incoming.Id = command.EntityId;
        incoming.UserId = userId;
        Normalize(incoming);

        T target;
        T? previous = null;
        if (!command.Descriptor.ClientWritable && existing is null)
        {
            return new WriteResult(WriteStatus.Rejected, command.EntityId, null, null, $"{command.Descriptor.EntityType} records are generated by the server.");
        }

        if (existing is null)
        {
            if (command.BaseVersion is > 0)
            {
                return new WriteResult(WriteStatus.Conflict, command.EntityId, null, null, "The record no longer exists on the server.");
            }

            target = incoming;
            ResetServerManaged(target);
            target.CreatedAtUtc = now;
            target.UpdatedAtUtc = now;
            target.Version = 1;
            target.IsDeleted = false;
            target.DeletedAtUtc = null;
        }
        else
        {
            if (existing.IsDeleted)
            {
                // A client that has seen the deletion (base version = deleted version) may restore the record explicitly.
                if (command.BaseVersion != existing.Version)
                {
                    return new WriteResult(WriteStatus.Conflict, existing.Id, existing.Version, Snapshot(existing), "The record was deleted on another device.");
                }

                existing.IsDeleted = false;
                existing.DeletedAtUtc = null;
            }

            if (command.BaseVersion is not { } baseVersion || baseVersion != existing.Version)
            {
                // Never silently overwrite: the client must resolve against the server copy.
                return Conflict(existing);
            }

            previous = Clone(existing);
            CopyEditable(incoming, existing, command.Descriptor.ClientWritable ? null : ClientEditableOnServerRecords);
            target = existing;
        }

        await ValidateCommonAsync(target, context, ct);
        foreach (var validator in services.GetServices<IEntityValidator<T>>())
        {
            await validator.ValidateAsync(target, previous, context, ct);
        }

        errors.ThrowIfAny();

        if (!command.ClientRunsHooks)
        {
            foreach (var hook in services.GetServices<IEntityWriteHook<T>>())
            {
                await hook.OnWritingAsync(target, previous, context, ct);
            }
        }

        errors.ThrowIfAny();

        if (existing is null)
        {
            db.Set<T>().Add(target);
            AppendChange(target, command.MutationId, now);
        }
        else
        {
            Touch(target, now);
            AppendChange(target, command.MutationId, now);
        }

        AddSideEffects(context, userId, now);
        return new WriteResult(WriteStatus.Applied, target.Id, target.Version, target);
    }

    private void AddSideEffects(WriteContext context, Guid userId, DateTime now)
    {
        foreach (var sideEffect in context.SideEffects)
        {
            sideEffect.UserId = userId;
            sideEffect.CreatedAtUtc = now;
            sideEffect.UpdatedAtUtc = now;
            sideEffect.Version = 1;
            db.Entry(sideEffect).State = EntityState.Added;
            AppendChange(sideEffect, null, now);
        }
    }

    /// <summary>On server-generated records clients may only change these fields (e.g. accept or dismiss an insight).</summary>
    private static readonly HashSet<string> ClientEditableOnServerRecords = ["Status"];

    private WriteResult Conflict<T>(T existing) where T : UserOwnedEntity =>
        new(WriteStatus.Conflict, existing.Id, existing.Version, Snapshot(existing), "The record has changed on the server since it was last synchronised.");

    private object Snapshot<T>(T entity) where T : UserOwnedEntity => Clone(entity);

    private static void Touch(UserOwnedEntity entity, DateTime now)
    {
        entity.UpdatedAtUtc = now;
        entity.Version += 1;
    }

    private void AppendChange(UserOwnedEntity entity, Guid? mutationId, DateTime now) =>
        db.SyncChanges.Add(new SyncChange
        {
            UserId = entity.UserId,
            EntityType = entity.GetType().Name,
            EntityId = entity.Id,
            Version = entity.Version,
            IsDeleted = entity.IsDeleted,
            ClientMutationId = mutationId,
            ChangedAtUtc = now,
        });

    private void CopyEditable<T>(T source, T target, HashSet<string>? allowList) where T : UserOwnedEntity
    {
        var entityType = db.Model.FindEntityType(typeof(T))!;
        foreach (var property in entityType.GetProperties())
        {
            if (property.PropertyInfo is null || SystemProperties.Contains(property.Name) || (allowList is not null && !allowList.Contains(property.Name))
                || (ServerManaged.TryGetValue(typeof(T), out var managed) && managed.Contains(property.Name)))
            {
                continue;
            }

            property.PropertyInfo.SetValue(target, property.PropertyInfo.GetValue(source));
        }
    }

    private static void ResetServerManaged<T>(T entity)
    {
        if (!ServerManaged.TryGetValue(typeof(T), out var managed))
        {
            return;
        }

        var blank = Activator.CreateInstance<T>();
        foreach (var name in managed)
        {
            var prop = typeof(T).GetProperty(name)!;
            prop.SetValue(entity, prop.GetValue(blank));
        }
    }

    private T Clone<T>(T entity) where T : UserOwnedEntity
    {
        var copy = (T)Activator.CreateInstance(typeof(T))!;
        foreach (var property in db.Model.FindEntityType(typeof(T))!.GetProperties())
        {
            property.PropertyInfo?.SetValue(copy, property.PropertyInfo.GetValue(entity));
        }

        return copy;
    }

    /// <summary>Trims strings and lower-cases tag lists so that searches and comparisons are consistent.</summary>
    private static void Normalize<T>(T entity)
    {
        foreach (var prop in typeof(T).GetProperties().Where(p => p.PropertyType == typeof(string) && p.CanWrite))
        {
            if (prop.GetValue(entity) is not string value)
            {
                continue;
            }

            value = value.Trim();
            if (prop.Name == "Tags")
            {
                value = string.Join(',', value.Split(',', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries)
                    .Select(t => t.ToLowerInvariant()).Distinct());
            }

            var isNullable = new NullabilityInfoContext().Create(prop).WriteState == NullabilityState.Nullable;
            prop.SetValue(entity, value.Length == 0 && isNullable ? null : value);
        }
    }

    /// <summary>Generic rules derived from the EF model: required text, max lengths, UTC timestamps and FK ownership.</summary>
    private async Task ValidateCommonAsync<T>(T entity, WriteContext context, CancellationToken ct) where T : UserOwnedEntity
    {
        var entityType = db.Model.FindEntityType(typeof(T))!;
        foreach (var property in entityType.GetProperties())
        {
            if (property.PropertyInfo is null || SystemProperties.Contains(property.Name))
            {
                continue;
            }

            var value = property.PropertyInfo.GetValue(entity);
            if (property.ClrType == typeof(string))
            {
                var text = (string?)value;
                if (!property.IsNullable && string.IsNullOrWhiteSpace(text) && property.Name is "Title" or "Name" or "JobTitle" or "RoundName" or "Text" or "CompanyName" or "Role" or "VersionName" or "IssuingOrganization" or "FileName")
                {
                    context.Errors.Add(property.Name, $"{property.Name} is required.");
                }

                if (text is not null && property.GetMaxLength() is { } max && text.Length > max)
                {
                    context.Errors.Add(property.Name, $"{property.Name} must be at most {max} characters.");
                }

                if (text is not null && property.Name.EndsWith("ColorHex", StringComparison.Ordinal) && !IsHexColor(text))
                {
                    context.Errors.Add(property.Name, "Colour must be in #RRGGBB or #AARRGGBB format.");
                }

                if (text is not null && property.Name.EndsWith("Url", StringComparison.Ordinal) && !IsHttpUrl(text))
                {
                    context.Errors.Add(property.Name, "Must be a valid http(s) URL.");
                }
            }
        }

        // Every foreign key must point to a live record owned by the same user.
        foreach (var fk in entityType.GetForeignKeys())
        {
            if (fk.PrincipalEntityType.ClrType == typeof(Domain.Identity.User))
            {
                continue;
            }

            var prop = fk.Properties[0].PropertyInfo!;
            if (prop.GetValue(entity) is not Guid refId)
            {
                continue;
            }

            if (refId == entity.Id && fk.PrincipalEntityType.ClrType == typeof(T))
            {
                context.Errors.Add(prop.Name, "A record cannot reference itself.");
                continue;
            }

            var pending = context.SideEffects.Any(s => s.Id == refId);
            if (!pending && !await ReferenceExistsAsync(fk.PrincipalEntityType.ClrType, refId, context.UserId, ct))
            {
                context.Errors.Add(prop.Name, "Referenced record does not exist.");
            }
        }
    }

    private static readonly MethodInfo ExistsMethod =
        typeof(EntityWriteService).GetMethod(nameof(ExistsTypedAsync), BindingFlags.NonPublic | BindingFlags.Instance)!;

    private Task<bool> ReferenceExistsAsync(Type type, Guid id, Guid userId, CancellationToken ct)
    {
        // Allow references to records added earlier in the same unit of work (e.g. a sync batch).
        if (db.ChangeTracker.Entries().Any(e => e.Entity is UserOwnedEntity o && o.Id == id && o.GetType() == type && e.State == EntityState.Added))
        {
            return Task.FromResult(true);
        }

        return (Task<bool>)ExistsMethod.MakeGenericMethod(type).Invoke(this, [id, userId, ct])!;
    }

    private Task<bool> ExistsTypedAsync<TRef>(Guid id, Guid userId, CancellationToken ct) where TRef : UserOwnedEntity =>
        db.Set<TRef>().IgnoreQueryFilters().AnyAsync(e => e.Id == id && e.UserId == userId && !e.IsDeleted, ct);

    private static bool IsHexColor(string s) =>
        (s.Length is 7 or 9) && s[0] == '#' && s.Skip(1).All(Uri.IsHexDigit);

    private static bool IsHttpUrl(string s) =>
        Uri.TryCreate(s, UriKind.Absolute, out var uri) && (uri.Scheme == Uri.UriSchemeHttps || uri.Scheme == Uri.UriSchemeHttp);
}
