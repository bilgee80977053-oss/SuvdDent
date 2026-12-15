using Microsoft.AspNetCore.Mvc.Filters;

namespace DentalApi.Controllers;

// Protect authentication responses without changing either client's wire format.
// A result filter also covers automatic MVC validation responses.
[AttributeUsage(AttributeTargets.Class)]
internal sealed class NoStoreAuthResponseAttribute : Attribute, IAlwaysRunResultFilter
{
    public void OnResultExecuting(ResultExecutingContext context) =>
        context.HttpContext.Response.Headers.CacheControl = "no-store";

    public void OnResultExecuted(ResultExecutedContext context) { }
}
