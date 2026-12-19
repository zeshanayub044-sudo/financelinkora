# Linkora Finance

Linkora Finance is a multi-organization accounting workspace built with **Vue 3 + TypeScript + Vite** and **Supabase Auth, PostgreSQL, Row Level Security and database-enforced accounting RPCs**.

Production hosting is configured for GitHub Pages at `https://finance.linkorasolution.com`.

## Approved backend

- Supabase project ref: `fisndfcdwkwnngbimvsb`
- API URL: `https://fisndfcdwkwnngbimvsb.supabase.co`
- The browser uses only the Supabase publishable key. Never expose a service-role key, database password or privileged secret in Vite variables or browser code.
- Organization isolation, journal balancing, approval separation, posting, reversals, periods and document workflows are enforced by PostgreSQL RLS and RPCs. UI checks are not authorization.

The new Supabase project was initially empty and was populated from the repository migration history. The hosted schema was checked: all 31 public tables have RLS enabled. Internal trigger function execution is restricted for `anon` and `authenticated`. Security Advisor findings for application SECURITY DEFINER functions remain subject to individual review; do not blanket-revoke application RPCs used by accounting workflows.

## Local development

Requirements: Node.js 22+ and pnpm 10+.

```bash
pnpm install --no-frozen-lockfile
cp .env.example .env.local
```

Set the approved project's public configuration:

```env
VITE_SUPABASE_URL=https://fisndfcdwkwnngbimvsb.supabase.co
VITE_SUPABASE_PUBLISHABLE_KEY=YOUR_SUPABASE_PUBLISHABLE_KEY
```

Start the app:

```bash
pnpm dev
```

Vite runs at `http://localhost:5173`.

## Checks

```bash
pnpm test
pnpm typecheck
pnpm lint
pnpm build
```

The production runtime and source architecture are Vue/Vite only. There is no Next.js or React application in this branch.

## Vue application modules

- Supabase Auth: login, signup, password recovery and reset, protected routes and organization setup/selection.
- Organization controls: role-aware navigation, membership management and maker-checker policy.
- Accounting foundation: chart of accounts, journal drafts, editing, approvals, posting, rejection and reversal.
- Ledger and reports: general ledger, trial balance, profit and loss, balance sheet, changes in equity, cash flow and financial ratios.
- Sales and purchases: customers, suppliers, invoices, supplier bills, tax codes/activity, payment history and rejected-payment correction.
- Operations: income/expenses, recurring schedules, banking, CSV statement import and reconciliation.
- Planning and dimensions: budgets/variance, departments and projects.
- Specialist workflows: payroll, fixed assets, depreciation and disposals.
- Controls and evidence: accounting periods, fiscal-year close and private journal receipt attachments.

All money amounts cross the RPC boundary as decimal strings. Exact-decimal helpers are used for balancing and report calculations; avoid JavaScript floating-point arithmetic for accounting totals.

## GitHub Pages deployment

The workflow `.github/workflows/vue-deploy.yml` builds and deploys the `dist` folder when changes are pushed to `main`.

Before merging and deploying:

1. In GitHub **Settings → Secrets and variables → Actions → Variables**, add:
   - `VITE_SUPABASE_URL` = `https://fisndfcdwkwnngbimvsb.supabase.co`
   - `VITE_SUPABASE_PUBLISHABLE_KEY` = the publishable key for this project.
2. In **Settings → Pages**, select **GitHub Actions** as the deployment source.
3. Keep `finance.linkorasolution.com` as the custom domain. The build includes `public/CNAME`.
4. Verify DNS points to GitHub Pages and enable HTTPS after GitHub verifies the domain. This deployment does not use Cloudflare.
5. In Supabase **Authentication → URL Configuration**, set the Site URL to `https://finance.linkorasolution.com` and allow `https://finance.linkorasolution.com/**`, `http://localhost:5173/**` and the password-reset route.

The publishable key is public by design and appears in the browser bundle. Data safety depends on RLS and database authorization, not on hiding this key.

## Accounting safety

- Never seed fake balances, synthetic users or demo journals into the live project.
- Never bypass maker-checker approval or post from client-side calculations.
- Posted entries are immutable; corrections use the database reversal workflow.
- Test migrations and accounting workflows against the isolated local Supabase stack before production changes.
