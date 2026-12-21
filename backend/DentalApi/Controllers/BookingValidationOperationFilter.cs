using System.ComponentModel.DataAnnotations;
using Microsoft.AspNetCore.Mvc;
using Microsoft.OpenApi;
using Swashbuckle.AspNetCore.SwaggerGen;

namespace DentalApi.Controllers;

internal sealed class BookingValidationOperationFilter : IOperationFilter
{
    public void Apply(OpenApiOperation operation, OperationFilterContext context)
    {
        if (!context.MethodInfo.IsDefined(typeof(BookingValidationMessageAttribute), false))
            return;

        // MVC adds field errors to the problem document. Service validation returns only a message.
        operation.Responses!["400"] = new OpenApiResponse
        {
            Description = "Invalid booking request",
            Content = new Dictionary<string, OpenApiMediaType>
            {
                ["application/json"] = MediaType<BookingValidationError>(),
                ["application/problem+json"] = MediaType<BookingValidationProblem>()
            }
        };

        OpenApiMediaType MediaType<T>() => new()
        {
            Schema = context.SchemaGenerator.GenerateSchema(typeof(T), context.SchemaRepository)
        };
    }

    private sealed record BookingValidationError([property: Required] string Message);

    private sealed class BookingValidationProblem : ValidationProblemDetails
    {
        [Required]
        public required string Message { get; init; }
    }
}
