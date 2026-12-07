# Local database seed

From the repository root, run `pnpm db:start` to initialize a fresh local Supabase database. To reload the seed in an existing local database, run `pnpm db:reset --local`. Reset discards local data and reapplies migrations before loading the seed. Run `pnpm exec supabase test db --local` to verify the seed and run the database regression suite.

The seed adds the synthetic **Demo Workshop** organization and one customer with an `example.invalid` address. The fixture is for local database inspection. It creates no sign-in accounts or memberships. Fixed IDs make reapplying the SQL safe without overwriting local edits.

Previously, `config.toml` enabled seeding and pointed to `./seed.sql`, but the repository did not contain that file. Supabase reported `no files matched pattern: supabase/seed.sql` and started with no development rows. CI now leaves seeding enabled and checks that the fixture exists.
