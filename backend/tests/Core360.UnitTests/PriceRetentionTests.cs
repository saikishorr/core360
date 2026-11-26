using Core360.Domain.Common;
using Core360.Domain.FinTrack;

namespace Core360.UnitTests;

public class PriceRetentionTests
{
    [Fact]
    public void Keeps_recent_days_month_ends_and_all_manual_prices()
    {
        var inst = Guid.NewGuid();
        var today = new DateOnly(2026, 11, 26);
        PricePoint P(string date, string source = "amfi") => new() { Id = Guid.NewGuid(), InstrumentId = inst, PriceDate = DateOnly.Parse(date), Source = source, PriceE4 = 1 };
        var points = new[]
        {
            P("2025-10-23"), P("2025-10-22"), // within 400 days (cutoff 2025-10-22) – kept
            P("2025-10-21"), P("2025-10-20"), P("2025-10-01"), // October 2025 before the cutoff: keep only the 21st
            P("2025-09-30"), P("2025-09-29"), P("2025-09-01"), // keep the 30th
            P("2024-02-15", "manual"), P("2024-02-14", "import"), P("2024-02-13"), // manual/import never pruned; lone month point kept
            new PricePoint { Id = Guid.NewGuid(), InstrumentId = inst, PriceDate = new(2025, 9, 2), Source = "amfi", IsDeleted = true },
        };
        var pruned = PriceRetention.ToPrune(points, today).Select(p => p.PriceDate.ToString("yyyy-MM-dd")).OrderBy(x => x).ToList();
        Assert.Equal(["2025-09-01", "2025-09-29", "2025-10-01", "2025-10-20"], pruned);
        Assert.Empty(PriceRetention.ToPrune([P("2025-09-01", "groww"), P("2025-09-02", "amfi")], today)); // per source
    }
}
