using System.Text.Json;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.OpenApi;
using Swashbuckle.AspNetCore.Swagger;
using Xunit;

namespace DentalApi.IntegrationTests;

internal static class ClinicalReadContract
{
    public static void AssertMatches<T>(IServiceProvider services, string route, JsonElement body)
    {
        using var scope = services.CreateScope();
        var document = scope.ServiceProvider.GetRequiredService<ISwaggerProvider>().GetSwagger("v1");
        var ok = document.Paths["/api/clinical/appointments/" + route].Operations![HttpMethod.Get].Responses!["200"];
        var schema = Assert.IsType<OpenApiSchemaReference>(ok.Content!["application/json"].Schema);
        Assert.Equal(typeof(T).Name, schema.Reference.Id);
        var definitions = document.Components!.Schemas!;
        var fields = definitions[typeof(T).Name].Properties!;
        Assert.Equal(fields.Keys.Order(StringComparer.Ordinal), Names(body));
        if (body.TryGetProperty("items", out var items) && items.GetArrayLength() > 0)
        {
            var item = Assert.IsType<OpenApiSchemaReference>(fields["items"].Items);
            Assert.Equal(definitions[item.Reference.Id!].Properties!.Keys.Order(StringComparer.Ordinal), Names(items[0]));
        }

        static IEnumerable<string> Names(JsonElement value) =>
            value.EnumerateObject().Select(field => field.Name).Order(StringComparer.Ordinal);
    }
}
