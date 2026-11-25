using Core360.Application.Documents;

namespace Core360.Infrastructure.Storage;

/// <summary>
/// Stores blobs under {root}/{userId}/{random}. Keys never contain user input, and every read verifies that the
/// key belongs to the requesting user, so one user can never address another user's files.
/// </summary>
public sealed class FileSystemBlobStore(string root) : IBlobStore
{
    private readonly string _root = Path.GetFullPath(root);

    public async Task<string> SaveAsync(Guid userId, Stream content, CancellationToken ct)
    {
        var dir = Path.Combine(_root, userId.ToString("N"));
        Directory.CreateDirectory(dir);
        var name = Guid.NewGuid().ToString("N");
        await using (var file = new FileStream(Path.Combine(dir, name), FileMode.CreateNew, FileAccess.Write, FileShare.None, 81920, useAsync: true))
        {
            await content.CopyToAsync(file, ct);
        }

        return $"{userId:N}/{name}";
    }

    public Task<Stream?> OpenReadAsync(Guid userId, string key, CancellationToken ct)
    {
        var path = Resolve(userId, key);
        return Task.FromResult<Stream?>(path is not null && File.Exists(path)
            ? new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.Read, 81920, useAsync: true)
            : null);
    }

    public Task DeleteAsync(Guid userId, string key, CancellationToken ct)
    {
        var path = Resolve(userId, key);
        if (path is not null && File.Exists(path))
        {
            File.Delete(path);
        }

        return Task.CompletedTask;
    }

    public Task DeleteAllAsync(Guid userId, CancellationToken ct)
    {
        var dir = Path.Combine(_root, userId.ToString("N"));
        if (Directory.Exists(dir))
        {
            Directory.Delete(dir, recursive: true);
        }

        return Task.CompletedTask;
    }

    private string? Resolve(Guid userId, string key)
    {
        var parts = key.Split('/');
        if (parts.Length != 2 || parts[0] != userId.ToString("N") || parts[1].Length != 32 || !parts[1].All(Uri.IsHexDigit))
        {
            return null;
        }

        var full = Path.GetFullPath(Path.Combine(_root, parts[0], parts[1]));
        return full.StartsWith(_root, StringComparison.Ordinal) ? full : null;
    }
}
