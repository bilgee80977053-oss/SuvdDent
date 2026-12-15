using System.Net;
using System.Net.Http.Headers;
using System.Net.Http.Json;
using System.Text.Json;
using Xunit;

namespace DentalApi.IntegrationTests;

public sealed class AuthResponseCacheTests
{
    [Fact]
    public async Task Clinic_login_and_authenticated_identity_are_not_cacheable()
    {
        using var app = new DentalApiFactory();
        using var client = app.CreateTestClient();
        await app.SeedAsync();

        using var login = await client.PostAsJsonAsync("/api/auth/login", new
        {
            identifier = "user11@example.invalid", password = DentalApiFactory.Password, clinicId = 101
        });
        Assert.Equal(HttpStatusCode.OK, login.StatusCode);
        using var payload = JsonDocument.Parse(await login.Content.ReadAsStringAsync());
        Assert.Equal(new[] { "clinicId", "fullName", "role", "token", "userId" },
            payload.RootElement.EnumerateObject().Select(p => p.Name).OrderBy(n => n, StringComparer.Ordinal));
        Assert.True(login.Headers.CacheControl?.NoStore == true);

        client.DefaultRequestHeaders.Authorization =
            new AuthenticationHeaderValue("Bearer", payload.RootElement.GetProperty("token").GetString());
        using var identity = await client.GetAsync("/api/auth/me");
        Assert.Equal(HttpStatusCode.OK, identity.StatusCode);
        Assert.True(identity.Headers.CacheControl?.NoStore == true);
    }

    [Theory]
    [InlineData("/api/auth/register")]
    [InlineData("/api/platform/auth/register")]
    public async Task Framework_validation_preserves_problem_details_and_disables_caching(string path)
    {
        using var app = new DentalApiFactory();
        using var client = app.CreateTestClient();
        using var response = await client.PostAsJsonAsync(path, new { });
        Assert.Equal(HttpStatusCode.BadRequest, response.StatusCode);
        Assert.Equal("application/problem+json", response.Content.Headers.ContentType?.MediaType);
        using var payload = JsonDocument.Parse(await response.Content.ReadAsStringAsync());
        Assert.Equal(JsonValueKind.Object, payload.RootElement.GetProperty("errors").ValueKind);
        Assert.True(response.Headers.CacheControl?.NoStore == true);
    }

    [Fact]
    public async Task Explicit_registration_validation_preserves_legacy_error_and_disables_caching()
    {
        using var app = new DentalApiFactory();
        using var client = app.CreateTestClient();
        using var response = await client.PostAsJsonAsync("/api/auth/register", new
        {
            fullName = "Synthetic test", email = "not-an-address",
            password = DentalApiFactory.Password, clinicId = 101
        });
        Assert.Equal(HttpStatusCode.BadRequest, response.StatusCode);
        using var payload = JsonDocument.Parse(await response.Content.ReadAsStringAsync());
        Assert.Equal("Имэйл хаяг буруу", payload.RootElement.GetProperty("error").GetString());
        Assert.False(payload.RootElement.TryGetProperty("errors", out _));
        Assert.True(response.Headers.CacheControl?.NoStore == true);
    }
}
