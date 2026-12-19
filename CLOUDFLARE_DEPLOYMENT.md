# Cloudflare deployment

Linkora Finance is a Next.js 16 App Router application. It needs a server-capable runtime because it uses Supabase SSR cookies, the Next.js proxy, route handlers, and server actions. Do not publish it as a static Pages export.

The production target is Cloudflare Workers using the OpenNext Cloudflare adapter. The Worker is configured for `finance.linkorasolution.com`.

## GitHub repository secrets

Add these three secrets under **Settings → Secrets and variables → Actions → Repository secrets**:

- `CLOUDFLARE_API_TOKEN`: Cloudflare API token scoped to this account with permission to deploy Workers and manage Workers custom domains/routes for the zone.
- `CLOUDFLARE_ACCOUNT_ID`: Cloudflare account ID that owns `linkorasolution.com`.
- `NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY`: the publishable key for the approved Supabase project `jztejhppiepczvqiebik`. This is a browser-safe publishable key, not a service-role/secret key.

Never add a Supabase service-role key or database password to GitHub, browser variables, or this workflow.

## Deployment

After the secrets exist, pushing to `main` or manually running **Deploy Linkora Finance to Cloudflare Workers** from the Actions tab builds the Next.js app with OpenNext and deploys the Worker. The workflow intentionally installs the Cloudflare adapter only in the CI runner, so the application's existing dependency lockfile is not rewritten by deployment setup.

The first deployment can fail if the Cloudflare token lacks Workers Scripts or custom-domain permissions, or if the zone is not active in the selected account. Review the Actions log; do not change DNS records blindly.

## Supabase Auth

After the Worker is live, set the Supabase Auth Site URL to `https://finance.linkorasolution.com` and add `https://finance.linkorasolution.com/auth/callback` to the allowed redirect URLs. Keep local development redirect URLs if still needed.

## Verification checklist

Before inviting users, verify the production home redirect, login, email confirmation callback, password reset callback, protected dashboard, organization setup, and a read-only ledger/report request. Test tenant isolation with separate test organizations. Do not enter real financial transactions until the production smoke tests pass.
