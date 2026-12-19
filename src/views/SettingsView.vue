<script setup lang="ts">
import { computed, onMounted, ref, watch } from "vue";
import { supabase } from "../lib/vue-supabase";
type Member={user_id:string;role:string};
const props=defineProps<{orgId:string;role:string;userId:string;email:string}>();
const members=ref<Member[]>([]);const org=ref<any>(null);const loading=ref(true);const busy=ref(false);const error=ref("");const notice=ref("");
const newUser=ref("");const newRole=ref("accountant");
const roles=["owner","administrator","finance_manager","accountant","approver","auditor","viewer","employee"];
const canManage=computed(()=>["owner","administrator"].includes(props.role));
const owner=computed(()=>props.role==="owner");
const assignable=computed(()=>owner.value?roles:roles.filter(r=>!["owner","administrator"].includes(r)));
async function load(){
 if(!supabase)return;loading.value=true;error.value="";
 try{const [m,o]=await Promise.all([supabase.from("organization_members").select("user_id,role").eq("org_id",props.orgId).order("role"),supabase.from("organizations").select("legal_name,country,city,base_currency,fy_start_month,accounting_method").eq("id",props.orgId).single()]);if(m.error)throw m.error;if(o.error)throw o.error;members.value=(m.data||[]) as Member[];org.value=o.data;}
 catch(e){error.value=e instanceof Error?e.message:"Unable to load organization settings.";}finally{loading.value=false;}
}
async function run(fn:()=>Promise<any>,message:string){if(!supabase)return;busy.value=true;error.value="";notice.value="";try{const r=await fn();if(r.error)throw r.error;notice.value=message;await load();}catch(e){error.value=e instanceof Error?e.message:"Membership change failed.";}finally{busy.value=false;}}
async function add(){if(!/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(newUser.value.trim())){error.value="Enter a valid existing Supabase Auth user UUID.";return;}await run(()=>supabase!.rpc("add_organization_member",{p_org:props.orgId,p_user:newUser.value.trim(),p_role:newRole.value}),"Organization member added.");if(!error.value)newUser.value="";}
async function change(m:Member,role:string){if(role===m.role)return;if(!confirm("Change this member's organization role?"))return;await run(()=>supabase!.rpc("set_organization_member_role",{p_org:props.orgId,p_user:m.user_id,p_role:role}),"Member role updated.");}
async function remove(m:Member){if(m.user_id===props.userId){error.value="You cannot remove your own membership from this screen.";return;}if(!confirm("Remove this member from the organization? They will lose access to its financial records."))return;await run(()=>supabase!.rpc("remove_organization_member",{p_org:props.orgId,p_user:m.user_id}),"Member removed.");}
onMounted(load);watch(()=>[props.orgId,props.role],load);
</script>
<template>
 <section class="panel"><h2>Organization profile</h2><div v-if="loading" class="empty">Loading…</div><dl v-else class="detail-grid"><div><dt>Legal name</dt><dd>{{org?.legal_name||"Not set"}}</dd></div><div><dt>Location</dt><dd>{{[org?.city,org?.country].filter(Boolean).join(", ")||"Not set"}}</dd></div><div><dt>Base currency</dt><dd>{{org?.base_currency}}</dd></div><div><dt>Fiscal year start month</dt><dd>{{org?.fy_start_month}}</dd></div><div><dt>Accounting method</dt><dd>{{org?.accounting_method}}</dd></div></dl><p class="muted small">Organization profile fields are read-only in this Vue migration. Changes are not exposed until the database workflow is verified.</p></section>
 <section class="panel"><h2>Accounting and security controls</h2><p class="muted">Journal posting requires maker-checker approval. The creator cannot approve their own journal. Posted entries are immutable and corrections use reversal journals. Organization isolation is enforced by Supabase Row Level Security and database RPCs.</p><p class="muted small" style="margin-top:10px">Signed in as {{email}} · role: {{role}}</p></section>
 <section class="panel"><h2>Organization members</h2><p class="muted small">Add an existing Supabase Auth user by UUID. This does not create an account or send an invitation.</p>
  <form v-if="canManage" class="form-grid" @submit.prevent="add"><label class="wide">Existing Auth user UUID<input v-model="newUser" required placeholder="xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx"></label><label>Organization role<select v-model="newRole"><option v-for="r in assignable" :key="r" :value="r">{{r.replaceAll("_"," ")}}</option></select></label><button class="primary" :disabled="busy">Add member</button></form>
  <div v-if="members.length" class="table-wrap" style="margin-top:16px"><table><thead><tr><th>User ID</th><th>Role</th><th>Actions</th></tr></thead><tbody><tr v-for="m in members" :key="m.user_id"><td><code>{{m.user_id}}</code><small v-if="m.user_id===userId" class="muted"> (you)</small></td><td><select v-if="canManage&&(owner||!['owner','administrator'].includes(m.role))" :value="m.role" @change="change(m,($event.target as HTMLSelectElement).value)"><option v-for="r in (owner?roles:assignable)" :key="r" :value="r">{{r.replaceAll("_"," ")}}</option></select><span v-else>{{m.role.replaceAll("_"," ")}}</span></td><td><button v-if="canManage&&m.user_id!==userId&&(owner||!['owner','administrator'].includes(m.role))" class="danger-button" :disabled="busy" @click="remove(m)">Remove</button></td></tr></tbody></table></div><p v-else class="empty">No members found.</p><p v-if="!canManage" class="muted small">Only an owner or administrator can manage organization membership.</p>
 </section>
 <p v-if="error" class="alert error" role="alert">{{error}}</p><p v-if="notice" class="alert info" role="status">{{notice}}</p>
</template>
