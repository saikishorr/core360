namespace Core360.Domain.Common;

/// <summary>Base type for every persisted entity. Ids are GUIDs so that clients can create records offline.</summary>
public abstract class Entity
{
    public Guid Id { get; set; } = Guid.NewGuid();
}

/// <summary>
/// Base type for all records owned by a single user. Every user-owned record is versioned and
/// soft-deletable so it can be synchronised safely between devices.
/// </summary>
public abstract class UserOwnedEntity : Entity
{
    public Guid UserId { get; set; }

    public DateTime CreatedAtUtc { get; set; }

    public DateTime UpdatedAtUtc { get; set; }

    /// <summary>Monotonic record version. Incremented by the server on every accepted change.</summary>
    public long Version { get; set; }

    public bool IsDeleted { get; set; }

    public DateTime? DeletedAtUtc { get; set; }
}

/// <summary>Marks entities that can be linked to an arbitrary record in another module.</summary>
public interface ILinkable
{
    string? LinkedEntityType { get; set; }

    Guid? LinkedEntityId { get; set; }
}

/// <summary>Monetary values are stored as integer minor units (paise for INR). Never floating point.</summary>
public static class Money
{
    public const string DefaultCurrency = "INR";

    public static long FromMajor(decimal major) => (long)decimal.Round(major * 100m, 0, MidpointRounding.AwayFromZero);

    public static decimal ToMajor(long minor) => minor / 100m;
}
