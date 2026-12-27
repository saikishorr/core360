using System.Security.Cryptography;
using Core360.Application.Common;
using Core360.Domain.Platform;
using Microsoft.EntityFrameworkCore;

namespace Core360.Application.Documents;

/// <summary>Binary storage for documents and attachments. Keys are always scoped to the owning user.</summary>
public interface IBlobStore
{
    /// <summary>Stores the stream and returns an opaque key.</summary>
    Task<string> SaveAsync(Guid userId, Stream content, CancellationToken ct);

    Task<Stream?> OpenReadAsync(Guid userId, string key, CancellationToken ct);

    Task DeleteAsync(Guid userId, string key, CancellationToken ct);

    Task DeleteAllAsync(Guid userId, CancellationToken ct);
}

public sealed class DocumentOptions
{
    public long MaxBytes { get; set; } = 25 * 1024 * 1024;

    /// <summary>Allowed MIME types. Executables and HTML are deliberately excluded.</summary>
    public string[] AllowedContentTypes { get; set; } =
    [
        "application/pdf", "image/jpeg", "image/png", "image/webp", "image/heic", "text/plain", "text/csv",
        "application/msword", "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
        "application/vnd.ms-excel", "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
        "application/vnd.openxmlformats-officedocument.presentationml.presentation", "application/zip",
    ];
}

public sealed record DocumentContent(Stream Stream, string FileName, string ContentType);

/// <summary>Upload/download of document binaries. The metadata record is synchronised like any other entity.</summary>
public sealed class DocumentService(IAppDbContext db, ICurrentUser currentUser, IClock clock, IBlobStore blobs, IAuditLogger audit, DocumentOptions options)
{
    public async Task<Document> UploadAsync(Guid documentId, Stream content, string contentType, CancellationToken ct)
    {
        var userId = currentUser.RequireUserId();
        var doc = await db.Set<Document>().FirstOrDefaultAsync(d => d.Id == documentId && !d.IsDeleted, ct)
            ?? throw new NotFoundException("Create the document record before uploading its file.");

        var type = contentType.Split(';')[0].Trim().ToLowerInvariant();
        if (!options.AllowedContentTypes.Contains(type))
        {
            throw ValidationAppException.Single("file", $"File type '{type}' is not allowed.");
        }

        // Buffer through a size-limited, hashing copy so oversize uploads are rejected without storing them.
        await using var buffer = new MemoryStream();
        using var sha = IncrementalHash.CreateHash(HashAlgorithmName.SHA256);
        var chunk = new byte[81920];
        int read;
        while ((read = await content.ReadAsync(chunk, ct)) > 0)
        {
            if (buffer.Length + read > options.MaxBytes)
            {
                throw ValidationAppException.Single("file", $"Files must be at most {options.MaxBytes / (1024 * 1024)} MB.");
            }

            sha.AppendData(chunk, 0, read);
            await buffer.WriteAsync(chunk.AsMemory(0, read), ct);
        }

        if (buffer.Length == 0)
        {
            throw ValidationAppException.Single("file", "The file is empty.");
        }

        buffer.Position = 0;
        var previousKey = doc.StorageKey;
        doc.StorageKey = await blobs.SaveAsync(userId, buffer, ct);
        doc.Sha256 = Convert.ToHexString(sha.GetHashAndReset()).ToLowerInvariant();
        doc.SizeBytes = buffer.Length;
        doc.ContentType = type;
        doc.Version++;
        doc.UpdatedAtUtc = clock.UtcNow;
        db.SyncChanges.Add(new SyncChange
        {
            UserId = userId,
            EntityType = nameof(Document),
            EntityId = doc.Id,
            Version = doc.Version,
            ChangedAtUtc = doc.UpdatedAtUtc,
        });
        audit.Record("document.upload", userId, nameof(Document), doc.Id);
        await db.SaveChangesAsync(ct);

        if (previousKey is not null)
        {
            await blobs.DeleteAsync(userId, previousKey, ct);
        }

        return doc;
    }

    public async Task<DocumentContent> DownloadAsync(Guid documentId, CancellationToken ct)
    {
        var userId = currentUser.RequireUserId();
        var doc = await db.Set<Document>().AsNoTracking().FirstOrDefaultAsync(d => d.Id == documentId && !d.IsDeleted, ct)
            ?? throw new NotFoundException();
        if (doc.StorageKey is null)
        {
            throw new NotFoundException("This document has no uploaded file yet.");
        }

        var stream = await blobs.OpenReadAsync(userId, doc.StorageKey, ct) ?? throw new NotFoundException("The stored file is missing.");

        // The record is client-editable, so its type is checked again here.
        var type = options.AllowedContentTypes.Contains(doc.ContentType) ? doc.ContentType : "application/octet-stream";
        return new DocumentContent(stream, string.IsNullOrWhiteSpace(doc.FileName) ? $"{doc.Id}" : doc.FileName, type);
    }
}
