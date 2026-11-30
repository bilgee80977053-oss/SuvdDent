// Forward only audited events with constant values or bounded numeric HTTP status.
// Never echo arbitrary stdout/stderr, provider responses, exception text or request values.
export function cloudMailDiagnostic(line) {
  let match = /^warn: DentalApi\.Services\.GmailApiSession\[8801\] Gmail OAuth refresh rejected \(HTTP ([1-5][0-9]{2}); category (invalid_grant|invalid_client|unauthorized_client|invalid_scope|invalid_request|unclassified)\)\.$/.exec(line);
  if (match) return '[8801] Gmail OAuth refresh rejected: HTTP ' + match[1] + ', ' + match[2];
  match = /^warn: DentalApi\.Services\.GmailApiSession\[8802\] Gmail send rejected \(HTTP ([1-5][0-9]{2})\)\.$/.exec(line);
  if (match) return '[8802] Gmail send rejected: HTTP ' + match[1];
  match = /^warn: DentalApi\.Services\.RegistrationOtpService\[8803\] Registration verification delivery incomplete \(stage (transport|persistence); reason (not_accepted|request_cancelled|deadline|http_transport|failed)\)\.$/.exec(line);
  if (match) return '[8803] Registration OTP ' + match[1] + ': ' + match[2];
  return null;
}
