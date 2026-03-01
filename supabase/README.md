## Local Supabase

1. Start Docker.
2. Run `npm run supabase:start` from the repo root.
3. Run `npm run supabase:reset` once to apply the migration.
4. Copy the local API URL and anon key from `npx --yes supabase status`.
5. Put them into `apps/windows/.env` based on `apps/windows/.env.example`.

## Auth Providers

- Google is the primary provider for every language.
- Apple is enabled as a secondary provider.
- Email uses Supabase magic links.
- Yandex is intentionally left as a UI placeholder. To make it real, add an OAuth bridge or an external IdP in front of Supabase.
