import Link from "next/link";
import { AuthForm } from "@/components/auth-form";
import { supabaseConfigured } from "@/lib/supabase/config";
import { safeInternalPath } from "@/lib/safe-redirect";

type LoginSearchParams = { next?: string | string[] };

export default async function LoginPage({ searchParams }: { searchParams: Promise<LoginSearchParams> }) {
  const params = await searchParams;
  const redirectTo = safeInternalPath(typeof params.next === "string" ? params.next : null);

  return (
    <>
      <p className="text-xs font-semibold uppercase tracking-[.16em] text-blue-600">Linkora Finance</p>
      <h2 className="mt-3 text-3xl font-bold">Welcome back</h2>
      <p className="mb-8 mt-2 text-sm text-slate-500">Sign in to continue to your finance workspace.</p>
      {!supabaseConfigured && (
        <div role="status" className="mb-5 rounded-lg border border-amber-200 bg-amber-50 p-3 text-sm leading-6 text-amber-900">
          Sign-in is temporarily unavailable because the approved Supabase connection is not configured. Please contact your workspace administrator.
        </div>
      )}
      <AuthForm redirectTo={redirectTo} />
      <div className="mt-4 flex justify-between">
        <Link href="/signup" className="text-sm font-medium text-blue-700 hover:underline">Create account</Link>
        <Link href="/forgot-password" className="text-sm font-medium text-blue-700 hover:underline">Forgot password?</Link>
      </div>
      <p className="mt-10 text-center text-xs text-slate-400">Access is managed by organization membership and database permissions.</p>
    </>
  );
}
