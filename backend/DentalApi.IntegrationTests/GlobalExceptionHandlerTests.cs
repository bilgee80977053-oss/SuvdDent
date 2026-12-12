using System.Text.Json;
using DentalApi.Services;
using Microsoft.AspNetCore.Http;
using Microsoft.Extensions.Logging;
using Xunit;

namespace DentalApi.IntegrationTests;

public sealed class GlobalExceptionHandlerTests
{
    [Fact]
    public async Task UnhandledExceptionReturnsProblemJsonWithoutSensitiveDetails()
    {
        const string sensitiveMessage = "Sensitive-example-medical-note";
        var logger = new CapturingLogger();
        var handler = new GlobalExceptionHandler(logger);
        var context = new DefaultHttpContext();
        context.Request.Path = "/api/Patients/me";
        context.TraceIdentifier = "synthetic-trace-id";
        context.Response.Body = new MemoryStream();

        Assert.True(await handler.TryHandleAsync(context,
            new InvalidOperationException(sensitiveMessage), CancellationToken.None));

        Assert.Equal(500, context.Response.StatusCode);
        Assert.Equal("application/problem+json", context.Response.ContentType);
        context.Response.Body.Position = 0;
        using var document = await JsonDocument.ParseAsync(context.Response.Body);
        Assert.Equal(500, document.RootElement.GetProperty("status").GetInt32());
        Assert.Equal("/api/Patients/me", document.RootElement.GetProperty("instance").GetString());
        Assert.Equal("synthetic-trace-id", document.RootElement.GetProperty("traceId").GetString());

        context.Response.Body.Position = 0;
        using var reader = new StreamReader(context.Response.Body);
        var text = await reader.ReadToEndAsync();
        Assert.DoesNotContain(sensitiveMessage, text);
        Assert.DoesNotContain("InvalidOperationException", text);
        Assert.DoesNotContain("stackTrace", text, StringComparison.OrdinalIgnoreCase);

        var entry = Assert.Single(logger.Entries);
        Assert.Equal(LogLevel.Error, entry.Level);
        Assert.Null(entry.Exception);
        Assert.DoesNotContain(sensitiveMessage, entry.Message);
        Assert.Equal(
            new[] { "ExceptionType", "TraceId", "{OriginalFormat}" },
            entry.Fields.Select(field => field.Key).Order(StringComparer.Ordinal));
        var fields = entry.Fields.ToDictionary(field => field.Key, field => field.Value);
        Assert.Equal(nameof(InvalidOperationException), Assert.IsType<string>(fields["ExceptionType"]));
        Assert.Equal(context.TraceIdentifier, Assert.IsType<string>(fields["TraceId"]));
        Assert.All(entry.Fields, field => Assert.DoesNotContain(sensitiveMessage, field.Value?.ToString() ?? ""));
    }

    private sealed record LogEntry(LogLevel Level, Exception? Exception, string Message,
        IReadOnlyList<KeyValuePair<string, object?>> Fields);

    private sealed class CapturingLogger : ILogger<GlobalExceptionHandler>
    {
        public List<LogEntry> Entries { get; } = [];

        public IDisposable? BeginScope<TState>(TState state) where TState : notnull => null;

        public bool IsEnabled(LogLevel logLevel) => true;

        public void Log<TState>(LogLevel logLevel, EventId eventId, TState state, Exception? exception,
            Func<TState, Exception?, string> formatter)
        {
            var fields = Assert.IsAssignableFrom<IEnumerable<KeyValuePair<string, object?>>>(state);
            Entries.Add(new LogEntry(logLevel, exception, formatter(state, exception), fields.ToArray()));
        }
    }
}
