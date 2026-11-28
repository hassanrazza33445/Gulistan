# Launch readiness — Gulistan

The Supabase project was reported INACTIVE on 28 November 2026. The changes in schema.sql are source changes only, not an applied migration. Do not enable production config until the database is restored, schema reviewed/applied and integration/security tests pass. Never expose service-role keys. Existing demo data is browser-local and has not been migrated.

Live points redemption now requires a verified Supabase phone identity; customer OTP UI/provider is still pending. Payment receipts are intended to be private, with signed URLs for admins. Tracking response is restricted and requires a complete phone match; stronger guest verification and rate limits are still required. Production launch also requires actual payment details, cancellation/restock reconciliation, payment status workflow, customer consent/policies, and device testing.

Re-test: duplicate request IDs; concurrent stock and coupon limits; bundle component stock; private receipt access; invalid/empty/short phone; verified phone redemption; admin permissions; all guest checkout paths; Android/iOS back, search and PWA install. Do not claim production readiness until these pass.
