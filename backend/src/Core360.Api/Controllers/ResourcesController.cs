using System.Text.Json;
using Core360.Api.Infrastructure;
using Core360.Application.Common;
using Core360.Application.Entities;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;

namespace Core360.Api.Controllers;

/// <summary>
/// Generic CRUD for every registered entity (see GET /api/v1/resources for the list). All writes run through the
/// same validation, versioning and change-feed pipeline as the sync protocol.
/// </summary>
[Route("api/v1")]
[Authorize]
public sealed class ResourcesController(EntityQueryService queries, EntityWriteService writer) : ApiControllerBase
{
    public sealed record ResourceInfo(string Resource, string EntityType, string Module, bool ClientWritable, string[] SearchFields);

    [HttpGet("resources")]
    [AllowAnonymous]
    public ActionResult<ApiResponse<IEnumerable<ResourceInfo>>> Resources() =>
        Ok(EntityRegistry.All.Select(d => new ResourceInfo(d.Resource, d.EntityType, d.Module, d.ClientWritable, d.SearchFields)));

    /// <summary>Paged list with optional search, incremental (updatedSince) and sorting.</summary>
    [HttpGet("{resource}")]
    public async Task<ActionResult<ApiResponse<IReadOnlyList<object>>>> List(
        string resource,
        [FromQuery] int page = 1,
        [FromQuery] int pageSize = 50,
        [FromQuery(Name = "q")] string? search = null,
        [FromQuery] DateTime? updatedSince = null,
        [FromQuery] bool includeDeleted = false,
        [FromQuery] string? sortBy = null,
        [FromQuery] bool desc = true,
        CancellationToken ct = default)
    {
        var result = await queries.ListAsync(Resolve(resource), new ListQuery(page, pageSize, search, updatedSince?.ToUniversalTime(), includeDeleted, sortBy, desc), ct);
        return Ok(result.Items, new { result.Page, result.PageSize, result.TotalCount, result.TotalPages });
    }

    [HttpGet("{resource}/{id:guid}")]
    public async Task<ActionResult<ApiResponse<object>>> Get(string resource, Guid id, CancellationToken ct) =>
        Ok(await queries.GetAsync(Resolve(resource), id, ct) ?? throw new NotFoundException());

    /// <summary>Create. The client may supply its own GUID "id" (offline creation); otherwise one is generated.</summary>
    [HttpPost("{resource}")]
    public async Task<ActionResult<ApiResponse<object>>> Create(string resource, [FromBody] JsonElement body, [FromHeader(Name = "Idempotency-Key")] Guid? idempotencyKey, CancellationToken ct)
    {
        RequireObject(body);
        var id = Guid.NewGuid();
        if (body.TryGetProperty("id", out var idProp) && idProp.ValueKind != JsonValueKind.Null)
        {
            if (idProp.ValueKind != JsonValueKind.String)
            {
                throw ValidationAppException.Single("id", "The id must be a GUID.");
            }

            id = idProp.TryGetGuid(out var given) ? given : id;
        }

        var result = await writer.ExecuteAsync(new WriteCommand(Resolve(resource), id, body, false, null, idempotencyKey), ct);
        return Map(result, StatusCodes.Status201Created);
    }

    /// <summary>Full update. Requires the "version" the client last saw (optimistic concurrency).</summary>
    [HttpPut("{resource}/{id:guid}")]
    public async Task<ActionResult<ApiResponse<object>>> Update(string resource, Guid id, [FromBody] JsonElement body, [FromHeader(Name = "Idempotency-Key")] Guid? idempotencyKey, CancellationToken ct)
    {
        RequireObject(body);
        if (!body.TryGetProperty("version", out var v) || v.ValueKind != JsonValueKind.Number || !v.TryGetInt64(out var version))
        {
            throw ValidationAppException.Single("version", "The current record version is required.");
        }

        var result = await writer.ExecuteAsync(new WriteCommand(Resolve(resource), id, body, false, version, idempotencyKey), ct);
        return Map(result, StatusCodes.Status200OK);
    }

    /// <summary>Soft delete. Pass ?version= to guard against deleting a record changed elsewhere.</summary>
    [HttpDelete("{resource}/{id:guid}")]
    public async Task<ActionResult<ApiResponse<object>>> Delete(string resource, Guid id, [FromQuery] long? version, CancellationToken ct)
    {
        var result = await writer.ExecuteAsync(new WriteCommand(Resolve(resource), id, null, true, version, null), ct);
        return Map(result, StatusCodes.Status200OK);
    }

    private static void RequireObject(JsonElement body)
    {
        if (body.ValueKind != JsonValueKind.Object)
        {
            throw ValidationAppException.Single("request", "A JSON object is required.");
        }
    }

    private static EntityDescriptor Resolve(string resource) =>
        EntityRegistry.FindByResource(resource) ?? throw new NotFoundException($"Unknown resource '{resource}'.");

    private ActionResult<ApiResponse<object>> Map(WriteResult result, int successStatus) => result.Status switch
    {
        WriteStatus.Applied or WriteStatus.Duplicate => StatusCode(successStatus, Envelope<object>(result.Record ?? new { id = result.EntityId, version = result.Version })),
        WriteStatus.Conflict => throw new ConflictException(result.Message ?? "Conflict.", result.Record),
        WriteStatus.Rejected when result.Errors is not null => throw new ValidationAppException(result.Errors),
        WriteStatus.Rejected when result.Message == "Record not found." => throw new NotFoundException(),
        _ => throw ValidationAppException.Single("request", result.Message ?? "The change was rejected."),
    };
}
