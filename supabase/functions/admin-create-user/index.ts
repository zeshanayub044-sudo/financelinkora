import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const cors = { "Access-Control-Allow-Origin": "*", "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type", "Access-Control-Allow-Methods": "POST, OPTIONS" };
Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return new Response(JSON.stringify({ error: "Method not allowed" }), { status: 405, headers: { ...cors, "Content-Type": "application/json" } });
  try {
    const url = Deno.env.get("SUPABASE_URL")!; const anonKey = Deno.env.get("SUPABASE_ANON_KEY")!; const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
    const authHeader = req.headers.get("Authorization") || ""; if (!authHeader.startsWith("Bearer ")) throw new Error("Authentication required");
    const callerClient = createClient(url, anonKey, { global: { headers: { Authorization: authHeader } }, auth: { persistSession: false } });
    const { data: { user: caller }, error: callerError } = await callerClient.auth.getUser(); if (callerError || !caller) throw new Error("Invalid or expired session");
    const { orgId, email, role } = await req.json(); if (typeof orgId !== "string" || typeof email !== "string" || typeof role !== "string") throw new Error("Organization, email and role are required");
    const normalizedEmail = email.trim().toLowerCase(); if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(normalizedEmail)) throw new Error("Enter a valid email address");
    const allowedRoles = ["administrator", "finance_manager", "accountant", "approver", "auditor", "viewer", "employee"]; if (!allowedRoles.includes(role)) throw new Error("Unsupported role");
    const admin = createClient(url, serviceKey, { auth: { persistSession: false } });
    const { data: membership, error: membershipError } = await admin.from("organization_members").select("role").eq("org_id", orgId).eq("user_id", caller.id).maybeSingle();
    if (membershipError || !membership || !["owner", "administrator"].includes(membership.role)) throw new Error("Only an organization owner or administrator can invite users");
    if (role === "administrator" && membership.role !== "owner") throw new Error("Only the organization owner can assign the administrator role");
    const { data: invited, error: inviteError } = await admin.auth.admin.inviteUserByEmail(normalizedEmail); if (inviteError || !invited.user) throw new Error(inviteError?.message || "Invitation could not be created");
    const { error: addError } = await admin.from("organization_members").insert({ org_id: orgId, user_id: invited.user.id, role });
    if (addError) { await admin.auth.admin.deleteUser(invited.user.id); throw new Error(addError.message); }
    return new Response(JSON.stringify({ success: true, userId: invited.user.id, email: normalizedEmail, role }), { status: 200, headers: { ...cors, "Content-Type": "application/json" } });
  } catch (error) { const message = error instanceof Error ? error.message : "Unable to invite user"; return new Response(JSON.stringify({ error: message }), { status: 400, headers: { ...cors, "Content-Type": "application/json" } }); }
});