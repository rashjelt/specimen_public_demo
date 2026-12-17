# Supabase

Database schema is managed with the Supabase CLI (installed as a dev
dependency). Migrations live in `supabase/migrations/` and are version
controlled.

## One-time setup

```bash
npx supabase login                 # opens browser, stores a token
npx supabase link --project-ref <your-project-ref>   # from the dashboard URL
```

## Workflow

```bash
npx supabase migration new <name>  # create an empty timestamped migration
# ...edit the SQL...
npx supabase db push               # apply pending migrations to the linked project
```

Every table gets Row Level Security restricted to the single user id.
`supabase/tests/` runs the SQL in PGlite (`npm test`).
