using System.Globalization;

namespace DentalApi.SchoolFixture;

internal sealed class AcademicPorts
{
    private AcademicPorts(int api, int web)
    {
        Api = api;
        Web = web;
    }

    internal int Api { get; }
    internal int Web { get; }

    internal static AcademicPorts Parse(string[] args)
    {
        if (args is ["serve-memory"])
            return new(5018, 7357);

        if (args is ["serve-memory", var firstFlag, var firstValue, var secondFlag, var secondValue] &&
            ((firstFlag == "--api-port" && secondFlag == "--web-port") ||
             (firstFlag == "--web-port" && secondFlag == "--api-port")) &&
            TryPort(firstValue, out var first) && TryPort(secondValue, out var second) &&
            first != second)
            return firstFlag == "--api-port" ? new(first, second) : new(second, first);

        throw new InvalidOperationException(
            "Usage: serve-memory [--api-port N --web-port M]. Supply both distinct ports in 1024..65535 or neither.");
    }

    internal static AcademicPorts ParseMobileDemo(string[] args)
    {
        if (args is ["serve-mobile-demo", "--api-port", var value] && TryPort(value, out var api))
            return new(api, 0);

        throw new InvalidOperationException("Usage: serve-mobile-demo --api-port <1024..65535>.");
    }

    private static bool TryPort(string value, out int port) =>
        int.TryParse(value, NumberStyles.None, CultureInfo.InvariantCulture, out port) &&
        port is >= 1024 and <= 65535;
}
