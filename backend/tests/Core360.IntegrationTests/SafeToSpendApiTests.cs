using System.Net;

namespace Core360.IntegrationTests;

[Collection(ApiCollection.Name)]
public sealed class SafeToSpendApiTests(ApiFactory factory)
{
    private static DateOnly Today() => DateOnly.FromDateTime(TimeZoneInfo.ConvertTimeFromUtc(DateTime.UtcNow, TimeZoneInfo.FindSystemTimeZoneById("Asia/Kolkata")));

    [Fact]
    public async Task Safe_to_spend_needs_a_payday_and_counts_income_spending_and_recharges()
    {
        var (c, _) = await factory.RegisterAsync();
        var notSet = await (await c.GetAsync("/api/v1/finance/safe-to-spend")).ReadDataAsync();
        Assert.False(notSet.GetProperty("configured").GetBoolean());

        var today = Today();
        // Payday today: the cycle rolls over and starts today.
        await c.PostJsonAsync("/api/v1/planning-profiles", new { sleepTargetMinutes = 480, paydayDayOfMonth = today.Day });
        var accounts = await (await c.GetAsync("/api/v1/accounts")).ReadDataAsync();
        var cash = accounts[0].GetProperty("id").GetGuid();
        var bank = (await (await c.PostJsonAsync("/api/v1/accounts", new { name = "Bank", accountType = "bank", openingBalanceMinor = 0, openingDate = "2026-01-01" })).ReadDataAsync()).GetProperty("id").GetGuid();
        var cats = await (await c.GetAsync("/api/v1/categories?pageSize=100")).ReadDataAsync();
        Guid Find(string name) => cats.EnumerateArray().First(x => x.GetProperty("name").GetString() == name).GetProperty("id").GetGuid();
        var now = DateTime.UtcNow;
        await c.PostJsonAsync("/api/v1/transactions", new { transactionType = "income", amountMinor = 50_000_00, accountId = bank, categoryId = Find("Salary"), occurredAtUtc = now });
        await c.PostJsonAsync("/api/v1/transactions", new { transactionType = "expense", amountMinor = 1_000_00, accountId = cash, categoryId = Find("Food & Dining"), occurredAtUtc = now });
        await c.PostJsonAsync("/api/v1/transactions", new { transactionType = "transfer", amountMinor = 10_000_00, accountId = bank, toAccountId = cash, occurredAtUtc = now });

        // Recharge: next due is predicted from the last recharge + validity, whatever the client sent.
        var recharge = await (await c.PostJsonAsync("/api/v1/subscriptions", new
        {
            name = "Mobile plan", kind = "recharge", amountMinor = 299_00, billingCycle = "monthly", status = "active",
            validityDays = 28, lastPaidOn = today.AddDays(-27), nextRenewalDate = today.AddDays(90),
        })).ReadDataAsync();
        Assert.Equal(today.AddDays(1).ToString("yyyy-MM-dd"), recharge.GetProperty("nextRenewalDate").GetString());
        Assert.Equal(HttpStatusCode.BadRequest, (await c.PostJsonAsync("/api/v1/subscriptions", new
        {
            name = "Bad", kind = "recharge", amountMinor = 100, billingCycle = "monthly", status = "active", validityDays = 0, nextRenewalDate = today,
        })).StatusCode);

        var res = (await (await c.GetAsync("/api/v1/finance/safe-to-spend")).ReadDataAsync()).GetProperty("result");
        Assert.Equal(today.ToString("yyyy-MM-dd"), res.GetProperty("cycleStart").GetString());
        var daysLeft = res.GetProperty("daysLeft").GetInt32();
        Assert.InRange(daysLeft, 28, 31);
        Assert.Equal(50_000_00, res.GetProperty("incomeMinor").GetInt64());
        Assert.Equal(1_000_00, res.GetProperty("spentTodayMinor").GetInt64());
        var recharges = daysLeft > 29 ? 2 : 1; // due tomorrow, then again 28 days later if still before payday
        Assert.Equal(299_00 * recharges, res.GetProperty("committedMinor").GetInt64()); // the transfer is not spending
        var available = 50_000_00 - 299_00 * recharges;
        Assert.Equal(available, res.GetProperty("availableMinor").GetInt64());
        Assert.Equal(available / daysLeft - 1_000_00, res.GetProperty("safeTodayMinor").GetInt64());
        Assert.Equal("recharge", res.GetProperty("upcoming")[0].GetProperty("kind").GetString());

        var profileId = (await (await c.GetAsync("/api/v1/planning-profiles")).ReadDataAsync())[0].GetProperty("id").GetString();
        Assert.Equal(HttpStatusCode.BadRequest, (await c.PutJsonAsync($"/api/v1/planning-profiles/{profileId}", new { sleepTargetMinutes = 480, paydayDayOfMonth = 32, version = 1 })).StatusCode);
    }
}
