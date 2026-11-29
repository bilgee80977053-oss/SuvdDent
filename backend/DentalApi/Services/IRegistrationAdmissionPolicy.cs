namespace DentalApi.Services;

// The deployed API does not register an admission policy. A separate synthetic
// fixture can explicitly narrow allowed registrations before any account write.
public interface IRegistrationAdmissionPolicy
{
    string RejectionMessage { get; }
    bool Permits(string? phone, string? email, string? verificationMethod, int clinicId);
}
