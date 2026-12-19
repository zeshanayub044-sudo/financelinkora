import { createClient } from "@supabase/supabase-js";
const projectUrl = import.meta.env.VITE_SUPABASE_URL as string | undefined;
const publishableKey = import.meta.env.VITE_SUPABASE_PUBLISHABLE_KEY as string | undefined;
export const supabaseConfigured = Boolean(projectUrl === "https://fisndfcdwkwnngbimvsb.supabase.co" && publishableKey?.trim());
export const supabase = supabaseConfigured ? createClient(projectUrl!, publishableKey!, { auth: { persistSession: true, autoRefreshToken: true, detectSessionInUrl: true }, global: { headers: { "X-Client-Info": "linkora-finance-vue/1.0.0" } } }) : null;
export function configurationError() {
 if (!projectUrl) return "Supabase URL is not configured. Add VITE_SUPABASE_URL to GitHub Actions variables.";
 if (projectUrl !== "https://fisndfcdwkwnngbimvsb.supabase.co") return "The configured Supabase URL does not match the approved Linkora Finance project.";
 if (!publishableKey?.trim()) return "Supabase publishable key is missing. Add VITE_SUPABASE_PUBLISHABLE_KEY to GitHub Actions variables.";
 return null;
}
