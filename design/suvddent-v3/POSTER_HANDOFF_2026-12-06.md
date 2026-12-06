# SuvdDent 3.0 — academic poster handoff / 2026-12-06

## Verified public preview
- User-confirmed target URL: https://suvddent-v3-preview.onrender.com/
- User reports OTP, booking, rescheduling, and cancellation work in the preview.
- Render deploy `dep-dcagmlh7lnhs73bftbsg` / commit `eb57c2e`: Live as confirmed through Render connector.
- Do not replace preview link with the older stable Render URL.

## QR
- Generated QR targets the EXACT preview URL `https://suvddent-v3-preview.onrender.com/`
- Python OpenCV QRCodeDetector successfully decoded its PNG and matched exact target (PASS).
- QR files generated as `SuvdDent_V3_QR.png` (720x720, 300 DPI) and `SuvdDent_V3_QR.svg`.
- Canva media asset ID for new QR: `MAHc75Drx3k`.
- Physical printed QR scan remains not verified; do not mark PASS.

## Academic poster deliverables created in current work session
- `SuvdDent_V3_A3_Academic.pdf` (vector Cyrillic text, A3 portrait)
- `SuvdDent_V3_A3_300DPI.png` (3508 x 4961)
- `SuvdDent_V3_Delivery.zip`, containing PDF, PNG, QR files, and build script
- These are in the assistant's conversation artifacts and **NOT yet committed as binary files to GitHub**.
- Poster reference screenshots were cropped from a previous poster raster, **not freshly exported from the Figma source**. Replace with source-resolution exports before claiming print-quality screenshots.

## Canva status
- Original editable Canva design: https://www.canva.com/d/1wVhExRMmat80pM
- New Canva design generation on Dec 6 failed with `quota_exceeded`. No new Canva design was created or committed. Do not falsely describe the Canva source as finalized.
- Both original academic logos and preview QR must be used in the updated final editable Canva source.
- QR target must be the preview URL.

## Restrictions
- Do not touch production DB, main, or stable Live.
- Do not commit credentials or tokens.
