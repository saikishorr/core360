using Core360.Domain.Common;
using Core360.Domain.LifeOS;
namespace Core360.UnitTests;
public class WorkoutHabitTests
{
    // Same vectors and UUID as mobile/test/workout_habits_test.dart.
    [Theory]
    [InlineData(0, 10, false, "daily", true)]
    [InlineData(1, 10, false, "weekly", true)]
    [InlineData(2, 32, false, "monthly", false)]
    [InlineData(0, 9, false, "daily", false)]
    [InlineData(0, 32, true, "daily", false)]
    public void Eligibility_matches_device(int mask, int minutes, bool archived, string frequency, bool expected)
    {
        var habit = new Habit { AutoCompleteSource = HabitAutoCompleteSource.Workout, AutoCompleteMinMinutes = 10,
            StartDate = new(2026, 11, 1), DaysOfWeekMask = mask, IsArchived = archived, Frequency = Enum.Parse<HabitFrequency>(frequency, true) };
        Assert.Equal(expected, WorkoutHabitRules.Eligible(habit, new(2026, 11, 30), minutes));
        Assert.Equal(Guid.Parse("b8b2da21-517a-5c89-ae5c-2b8f070c3d47"), WorkoutHabitRules.LogId(Guid.Parse("11111111-1111-4111-8111-111111111111"), new(2026, 11, 30)));
    }
}
