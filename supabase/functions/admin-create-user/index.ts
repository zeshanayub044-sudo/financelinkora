import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const json = (body: Record<string, unknown>, status = 200) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { ...cors, "Content-Type": "application/json" },
  });

async function findUserByEmail(admin: ReturnType<typeof createClient>, email: string) {
  for (let page = 1; page <= 20; page++) {
    const { data, error } = await admin.auth.admin.listUsers({ page, perPage: 1000 });
    if (error) throw error;
    const match = data.users.find((user) => user.email?.toLowerCase() === email);
    if (match) return match;
    if (data.users.length < 1000) return null;
  }
  throw new Error("Could not safely locate the existing account. Please contact the system owner.");
}

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return json({ error: "Method not allowed" }, 405);

  let newlyInvited = false;
  try {
    const url = Deno.env.get("SUPABASE_URL");
    const anonKey = Deno.env.get("SUPABASE_ANON_KEY");
    const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
    if (!url || !anonKey || !serviceKey) throw new Error("User invitation service is not configured.");

    const authHeader = req.headers.get("Authorization") || "";
    if (!authHeader.startsWith("Bearer ")) throw new Error("Authentication required.");
    const callerClient = createClient(url, anonKey, {
      global: { headers: { Authorization: authHeader } },
      auth: { persistSession: false },
    });
    const { data: { user: caller }, error: callerError } = await callerClient.auth.getUser();
    if (callerError || !caller) throw new Error("Your session is invalid or expired. Sign in again.");

    const body = await req.json();
    const { orgId, email, role } = body;
    if (typeof orgId !== "string" || typeof email !== "string" || typeof role !== "string") {
      throw new Error("Organization, email and role are required.");
    }
    const normalizedEmail = email.trim().toLowerCase();
    if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(normalizedEmail)) throw new Error("Enter a valid email address.");

    const allowedRoles = ["administrator", "finance_manager", "accountant", "approver", "auditor", "viewer", "employee"];
    if (!allowedRoles.includes(role)) throw new Error("Unsupported organization role.");

    const admin = createClient(url, serviceKey, { auth: { persistSession: false } });
    const { data: membership, error: membershipError } = await admin
      .from("organization_members").select("role").eq("org_id", orgId).eq("user_id", caller.id).maybeSingle();
    if (membershipError || !membership || !["owner", "administrator"].includes(membership.role)) {
      throw new Error("Only an organization owner or administrator can invite users.");
    }
    if (role === "administrator" && membership.role !== "owner") {
      throw new Error("Only the organization owner can assign the administrator role.");
    }

    let targetUser: { id: string; email?: string; email_confirmed_at?: string | null; invited_at?: string | null };
    const { data: invited, error: inviteError } = await admin.auth.admin.inviteUserByEmail(normalizedEmail);

    if (inviteError || !invited.user) {
      const duplicateEmail = /already been registered|already exists|email_exists/i.test(inviteError?.message || "");
      if (!duplicateEmail) throw new Error(inviteError?.message || "Invitation could not be created.");
      const existingUser = await findUserByEmail(admin, normalizedEmail);
      if (!existingUser) throw new Error("This email already exists in Auth, but its account could not be located.");
      if (!existingUser.email_confirmed_at && !existingUser.invited_at) {
        throw new Error("This email already has an unconfirmed account. Ask the user to finish that account's email verification first.");
      }
      targetUser = existingUser;
    } else {
      targetUser = invited.user;
      newlyInvited = true;
    }

    const { data: existingMembership, error: existingMembershipError } = await admin
      .from("organization_members").select("role").eq("org_id", orgId).eq("user_id", targetUser.id).maybeSingle();
    if (existingMembershipError) {
      if (newlyInvited) await admin.auth.admin.deleteUser(targetUser.id);
      throw existingMembershipError;
    }
    if (existingMembership) {
      if (newlyInvited) await admin.auth.admin.deleteUser(targetUser.id);
      throw new Error("This user is already a member of this organization.");
    }

    const { error: addError } = await admin.from("organization_members").insert({
      org_id: orgId, user_id: targetUser.id, role,
    });
    if (addError) {
      if (newlyInvited) await admin.auth.admin.deleteUser(targetUser.id);
      throw addError;
    }

    return json({
      success: true,
      userId: targetUser.id,
      email: normalizedEmail,
      role,
      existingAccount: !newlyInvited,
      message: newlyInvited
        ? "Invitation email sent. The user can activate their account from the email."
        : "Existing account added to this organization. The user can sign in with their existing credentials.",
    });
  } catch (error) {
    const message = error instanceof Error ? error.message : "Unable to create or add this user.";
    return json({ success: false, error: message }, 400);
  }
});
