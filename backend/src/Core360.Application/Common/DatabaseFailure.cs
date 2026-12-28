using System.Data.Common;

namespace Core360.Application.Common;

public static class DatabaseFailure
{
    /// <summary>
    /// True when the database could not do its work – unreachable, restarting, overloaded, deadlocked, cancelled, read-only or not
    /// migrated – as opposed to refusing the data. The same request can succeed later, so it must not be reported as invalid.
    /// </summary>
    public static bool IsTemporary(Exception exception)
    {
        for (var e = exception; e is not null; e = e.InnerException)
        {
            // SQLSTATE classes: connection, transaction state, rollback, schema, resources, object state, operator intervention, system, internal.
            if (e is DbException db && (db.IsTransient || db.SqlState?[..2] is "08" or "25" or "40" or "42" or "53" or "55" or "57" or "58" or "XX"))
            {
                return true;
            }
        }

        return false;
    }
}
