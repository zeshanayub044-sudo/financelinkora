# Linkora Finance

Linkora Finance is a multi-organization accounting workspace. The new frontend target is **Vue 3 + TypeScript + Vite**, with **Supabase Auth, PostgreSQL, Row Level Security and database-enforced accounting RPCs**. Production hosting is planned through GitHub Pages at `https://finance.linkorasolution.com`.

## Approved backend

- Supabase project: `fisndfcdwkwnngbimvsb`
- API URL: `https://fisndfcdwkwnngbimvsb.supabase.co`
- Project status: active and healthy (verified during the migration)
- The browser uses only the Supabase publishable key. Never expose a service-role key, database password, or privileged secret in Vite variables or browser code.
- Organization isolation, journal balancing, approval separation, posting, reversals and period checks must remain enforced by PostgreSQL/RLS/RPCs. UI checks are not authorization.

The new project was initially empty. The existing SQL migrations have been applied in sequence and the hosted schema was checked: 31 public tables, all with RLS enabled. Internal trigger function execution has been restricted for `anon` and `authenticated`. Security Advisor still reports application `SECURITY DEFINER` functions that require individual review; do not disable them wholesale because the accounting workflow calls them.

## Run locally

Requirements: Node.js 22+ and pnpm 10+.

```bash
pnpm install --no-frozen-lockfile
cp .env.example .env.local
```

Set the approved project's public configuration in `.env.local`:

```env
VITE_SUPABASE_URL=https://fisndfcdwkwnngbimvsb.supabase.co
VITE_SUPABASE_PUBLISHABLE_KEY=YOUR_SUPABASE_PUBLISHABLE_KEY
```

Then:

```bash
pnpm dev
```

Vite runs at `http://localhost:5173`.

## Build and checks

```bash
pnpm typecheck
pnpm lint
pnpm test
pnpm build
```

The production build is Vue/Vite. The legacy Next.js/React source and component tests are temporarily retained as migration reference until all specialist workflows have been ported and the old runtime can be removed safely.

## GitHub Pages deployment

The workflow `.github/workflows/vue-deploy.yml` builds and deploys the `dist` folder when changes are pushed to `main`.

Before merging the migration pull request:

1. In GitHub repository **Settings → Secrets and variables → Actions → Variables**, add:
   - `VITE_SUPABASE_URL` = `https://fisndfcdwkwnngbimvsb.supabase.co`
   - `VITE_SUPABASE_PUBLISHABLE_KEY` = the publishable key for this project.
2. In **Settings → Pages**, select **GitHub Actions** as the build and deployment source.
3. Keep `finance.linkorasolution.com` as the custom domain. The deployment artifact includes `public/CNAME`.
4. Confirm DNS for `finance.linkorasolution.com` points to GitHub Pages and enable HTTPS after GitHub verifies the domain. Do not add Cloudflare to this deployment.
5. In Supabase **Authentication → URL Configuration**, set Site URL to `https://finance.linkorasolution.com` and allow the production and local redirect URLs, including `https://finance.linkorasolution.com/**`, `http://localhost:5173/**`, and the password-reset route.

The Vite publishable key is public by design and is embedded in the built browser bundle. Data safety depends on correctly configured RLS and database functions, not on hiding this key.

## Current Vue migration scope

The initial Vue shell includes:
- Supabase email/password sign-in, signup, password recovery and session gating.
- Organization membership selection and organization setup through `create_organization`.
- Dashboard summary and recent entries.
- Chart of accounts, journal listing and draft creation.
- Maker-checker submission, queue, approval, rejection and posting through database RPCs.
- General ledger, trial balance, accounting periods and audit log read views.
- Initial read-only views for customers, suppliers, invoices, payments, budgets, projects and departments.

Specialist workflows still to port and test include invoice/bill editing and payment correction, bank statement import/reconciliation, tax, payroll, fixed assets and disposals, recurring transactions, cash-flow and other financial reports, receipt attachments, member management, and detailed journal editing/reversal screens. Until these are ported, do not treat the Vue frontend as full feature parity or as ready for production accounting.

## Accounting safety

- Do not insert demo balances, fake journal entries or synthetic users into the live project.
- Do not bypass maker-checker approval or post entries from client-side calculations.
- Monetary amounts remain decimal strings through the RPC boundary; avoid JavaScript floating-point arithmetic for accounting totals.
- Posted entries are immutable; corrections use the database reversal workflow.
- Test migrations and accounting workflows against the isolated local Supabase stack before production changes.
