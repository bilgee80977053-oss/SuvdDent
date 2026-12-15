# Production readiness — 18-module evidence model

Status: **NO-GO**. Replaces no historical score. The 2026-11-28 assessment
covered a different product scope. Do not reuse 22.25% as today's expanded score.
[Module register](PRODUCT_EXPANSION.md) supplies scope and prerequisites;
[quality baseline](ENTERPRISE_QUALITY.md) supplies mandatory non-scoring gates.

| # | Module | Weight | Current evidence boundary |
|---|---|---:|---|
| 1 | Patient Portal | 6 | Own profile/booking only; device, delegated access and acceptance open |
| 2 | Clinic & Staff | 7 | Staff directory/invitation slice; lifecycle, permissions and MFA open |
| 3 | Electronic Dental Health Records | 12 | Synthetic encounter/immutable notes; approved clinical workflow and audit reason open |
| 4 | Odontogram | 6 | Structured tooth/procedure groundwork; chart acceptance open |
| 5 | Medical Timeline | 4 | Gated period-history groundwork; full visibility and review open |
| 6 | Treatment Planning | 7 | Treatment primitives; approved plan lifecycle open |
| 7 | Clinical Documents | 4 | Not evidenced |
| 8 | Digital Consent | 4 | Not evidenced |
| 9 | Smart Scheduling | 10 | Existing synthetic booking/rollback; operational scope and acceptance open |
| 10 | Waiting List | 3 | Not evidenced |
| 11 | Billing & Invoicing | 8 | Nonfinal estimate/draft only |
| 12 | Payments & Refunds | 7 | Synthetic ledger behavior only; no approved settlement or refunds |
| 13 | Inventory | 4 | Not evidenced |
| 14 | BI Dashboard | 3 | Not evidenced |
| 15 | Multi-Clinic | 7 | Separate tenants tested; shared membership and policy open |
| 16 | Notifications | 4 | Outbox and synthetic transport; provider/retention/placement acceptance open |
| 17 | Multilingual | 2 | Mongolian copy; full coverage/device and accessibility evidence open |
| 18 | Human-supervised AI | 2 | Not evidenced; clinical governance prerequisite |

Weights total **100**; they are risk/operational-impact planning weights,
not effort shares. Each module contributes weight × highest evidenced level:
0 = no accepted dossier; 25% = requirements and reviewed design accepted;
50% = implementation with module-level integration evidence; 75% = release
candidate passes security/recovery/compatibility evidence for its scope; 100% =
authorized clinic acceptance of the same candidate, including mandatory operational
gates. All levels are cumulative; artifact counts do not add points and a
partial feature does not promote a whole module. Separate functional (workflow
acceptance) and quality gate evidence on exact SHA to avoid double-counting.
Current evidence does not establish a comparable expanded readiness percentage:
several module scopes, clinical/privacy decisions and exact acceptance evidence
are incomplete. Do not interpret lack of score as zero working features.

All six quality targets remain independently gated: monthly availability,
p95, critical branch coverage, high/critical security findings, RPO and RTO.
Real financial, clinical, data-processing and legal decisions require qualified
review and authority. Scope and estimate Phase B–D module-by-module after the
foundation and policy contracts, rather than extrapolating an old person-hours
figure. Record the Phase A estimate separately.
