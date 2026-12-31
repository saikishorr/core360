using Core360.Domain.Common;

namespace Core360.UnitTests;

/// <summary>Shared vectors with mobile/test/learning_architecture_test.dart and mobile/test/personal_insights_test.dart.</summary>
public class LifeDatesTests
{
    [Theory]
    [InlineData("2023-02-22", true, "2026-02-10", "2026-02-22")]
    [InlineData("2023-02-05", true, "2026-02-10", "2027-02-05")]
    [InlineData("2024-02-29", true, "2026-02-10", "2026-02-28")]
    [InlineData("2024-02-29", true, "2027-03-01", "2028-02-29")]
    [InlineData("2023-01-02", true, "2026-12-30", "2027-01-02")]
    [InlineData("2026-02-10", false, "2026-02-10", "2026-02-10")]
    [InlineData("2026-02-09", false, "2026-02-10", null)]
    [InlineData("2028-05-01", true, "2026-02-10", "2028-05-01")]
    public void Next_occurrence(string first, bool yearly, string today, string? expected) =>
        Assert.Equal(expected is null ? null : DateOnly.Parse(expected), LifeDates.Next(DateOnly.Parse(first), yearly, DateOnly.Parse(today)));
}
