# LodgeLedger TZ

Production-oriented React/TypeScript hospitality and compliance SaaS prototype for Tanzania.

## Local demonstration

```powershell
npm install
npm run dev
```

Demo accounts are enabled in Vite development mode or with explicit `VITE_DEMO_MODE=true`. To keep the established Node startup path, copy `.env.example` to `.env.local`, run `npm run build`, then `node server.mjs`. If there is no production build yet, `node server.mjs` starts Vite middleware for local development. Set `PORT=8091` if port 8080 is already occupied.

## Supabase local setup

Docker Desktop and the Supabase CLI are required for the local Supabase stack:

```powershell
supabase start
supabase db reset
```

`db reset` drops and recreates the local database; never use it against production data. The seed contains fictional lodges and rooms only. Public signup is disabled in local Supabase configuration. Create test accounts in Supabase Auth, then assign each user's portal role and lodge or jurisdiction in the SQL editor using the examples in [supabase/README.md](./supabase/README.md).

For frontend Auth, set `VITE_SUPABASE_URL` and `VITE_SUPABASE_PUBLISHABLE_KEY` in `.env.local`. Never use a secret/service-role key in the browser. The frontend reads the role from `public.profiles` after Supabase Auth and uses database RPCs for check-in, payment, checkout and room cleaning. RLS remains authoritative.

The supplied example client is illustrative; the application client is [src/lib/supabase.ts](./src/lib/supabase.ts).

## Development

```powershell
npm run dev
npm run test
npm run typecheck
npm run build
npm run test:e2e
```

## Demonstration boundaries

- Quick demo logins are development-only synthetic accounts.
- Data is fictional and stored locally in browser storage.
- Government, mobile-money and fiscalization integrations are not connected.
- No official control numbers, VAT determinations or tax submissions are generated.
- Municipal levies and tax calculations are explicitly labelled as estimates or assumptions.
- Supabase credentials and official institutional authorization are required for production integrations.
- The supplied starter schema currently covers only its core 11 tables and six RPCs. It is not the full operational schema or production authorization test suite.
- Migrations and `supabase/tests/security.sql` have not been executed here because Docker/PostgreSQL are unavailable.
