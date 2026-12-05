# LodgeLedger TZ — Supabase backend starter

This starter is integrated into the LodgeLedger TZ project. Its ordered SQL migrations are intended for a fresh Supabase project. No live project was changed.

## Setup (VS Code PowerShell)
Install Docker Desktop and Supabase CLI (see https://supabase.com/docs/guides/local-development). From the project root run `supabase init` if no config.toml exists, then `supabase start` and `supabase db reset`. The reset destroys local database data; do not use on a production database. Seed runs locally. For hosted projects use `supabase link --project-ref YOUR_REF` and `supabase db push` after review. Do not seed production.

Create users in Supabase Authentication dashboard. Assign profiles using the SQL editor as administrator, replacing the UUID with the actual Auth user ID:

```sql
insert into public.profiles(user_id,role,lodge_id)
select 'YOUR-AUTH-USER-UUID'::uuid,'RECEPTIONIST',id from public.lodges where license_no='DEMO-001';
-- Owner: use LODGE_OWNER instead, with a different user UUID.
insert into public.profiles(user_id,role,region,council,ward)
values ('YOUR-COUNCIL-USER-UUID','COUNCIL_OFFICER','Dar es Salaam','Kinondoni','Sinza');
insert into public.profiles(user_id,role,region)
values ('YOUR-TRA-USER-UUID','TRA_OFFICER','Dar es Salaam');
```

Use only the publishable/anon key in frontend. Never expose service role keys. Public signup is disabled in local configuration. Use server-assigned profiles, not editable user metadata. RLS controls lodge and geographic scope; owner name and phone columns are not granted to Data API users.

## RPC contract
`check_in` accepts p_room, p_name, p_phone, p_id_type, p_id_number, p_residence, p_nationality, p_purpose, p_nights, p_request (UUID idempotency key). Returns stay UUID.
`record_payment` accepts p_stay, p_amount (integer TZS), p_method, p_request. Returns payment UUID.
`check_out` accepts p_stay. `mark_clean` accepts p_room.
`dashboard` accepts p_from and p_to ISO timestamps (exclusive end). Returns authorized aggregate rows. Booked turnover and booked nights are attributed to check-in date, not accrued revenue. Cash collected includes all payment methods.
`submit_return` accepts p_lodge, p_period (first day of month), p_turnover. Creates internal declaration only, not government submission.

## Verification
Run `psql` against the local database with `-v ON_ERROR_STOP=1 -f supabase/tests/security.sql` as postgres. Use the database URL shown by `supabase status`. Add authenticated cross-role tests before production. Run database advisors and review grants. The Supabase CLI is available in this environment, but Docker/PostgreSQL are unavailable, so migrations and SQL tests have NOT been executed. Migration filenames were assigned manually.

## Scope and limitations
Core transactional starter: 11 tables, 6 public RPCs, private authorization helper, 6 fictional lodges and 60 rooms. The frontend is wired for Supabase password authentication, profile role assignment, room listing, guest check-in, payments, checkout, cleaning, lodge directories and aggregate dashboards. Other operations remain demo-only or unimplemented. No official tax rates, EFD, GePG, Edge Functions, refunds, reservations, fiscal receipts, audit notice issuance, realtime subscriptions or production deployment. Guest ID fields are access-restricted but not field-encrypted. Owner receives stay/payment records without direct guest identity access. Council and TRA receive aggregate occupancy via dashboard. Further jurisdiction modeling, statutory verification, privacy review, retention, receipt generation, and complete authorization tests are required. Do not use real guest data until these gaps are resolved.
