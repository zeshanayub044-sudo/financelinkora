<script setup lang="ts">
import { computed, onMounted, ref, watch } from "vue";
import { supabase } from "../lib/vue-supabase";
type Member={user_id:string;role:string};
const props=defineProps<{orgId:string;role:string;userId:string;email:string}>();
const members=ref<Member[]>([]);const org=ref<any>(null);const loading=ref(true);const busy=ref(false);const error=ref("");const notice=ref("");
const newUser=ref("");const newRole=ref("employee");const requireApproval=ref(true);
const roles=["owner","administrator","finance_manager","accountant","approver","auditor","viewer","employee"];
const canManage=computed(()=>["owner","administrator"].includes(props.role));
const owner=computed(()=>props.role==="owner");
const assignable=computed(()=>owner.value?roles.filter(r=>r!=="owner"):roles.filter(r=>!["owner","administrator"].includes(r)));
async function load(){
 if(!supabase)return;loading.value=true;error.value="";
 try{const [m,o]=await Promise.all([supabase.from("organization_members").select("user_id,role").eq("org_id",props.orgId).order("role"),supabase.from("organizations").select("legal_name,country,city,base_currency,fy_start_month,accounting_method,require_approval").eq("id",props.orgId).single()]);if(m.error)throw m.error;if(o.error)throw o.error;members.value=(m.data||[]) as Member[];org.value=o.data;requireApproval.value=o.data?.require_approval??true;}
 catch(e){error.value=e instanceof Error?e.message:"Unable to load organization settings.";}finally{loading.value=false;}
}
async function run(fn:()=>any,message:string){if(!supabase)return;busy.value=true;error.value="";notice.value="";try{const r=await fn();if(r.error)throw r.error;notice.value=message;await load();}catch(e){error.value=e instanceof Error?e.message:"Membership change failed.";}finally{busy.value=false;}}
async function setApproval(value:boolean){if(!supabase)return;if(!owner.value){error.value="Only the organization owner can change the approval requirement.";return;}busy.value=true;error.value="";notice.value="";try{const r=await supabase.from("organizations").update({require_approval:value}).eq("id",props.orgId);if(r.error)throw r.error;requireApproval.value=value;notice.value="Approval requirement updated.";}catch(e){error.value=e instanceof Error?e.message:"Unable to update approval requirement.";}finally{busy.value=false;}}
async function add(){
 if(!supabase)return;
 const inviteEmail=newUser.value.trim().toLowerCase();
 if(!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(inviteEmail)){error.value="Enter a valid work email address.";return;}
 busy.value=true;error.value="";notice.value="";
 try{
  const result=await supabase.functions.invoke("admin-create-user",{body:{orgId:props.orgId,email:inviteEmail,role:newRole.value}});
  if(result.error){
   const context=(result.error as {context?:Response}).context;
   const payload=context?await context.clone().json().catch(()=>null):null;
   throw new Error(payload?.error||payload?.message||result.error.message||"Unable to create or add this user.");
  }
  if(result.data?.success!==true)throw new Error(result.data?.error||"Unable to create or add this user.");
  notice.value=result.data.existingAccount
   ?"Existing account added to this organization: "+inviteEmail+". The user can sign in with their existing credentials."
   :"Invitation sent to "+inviteEmail+". The user can activate their account from the email.";
  newUser.value="";await load();
 }catch(e){error.value=e instanceof Error?e.message:"Unable to invite user.";}finally{busy.value=false;}
}
async function change(m:Member,role:string){if(role===m.role)return;if(!confirm("Change this member's organization role?"))return;await run(()=>supabase!.rpc("set_organization_member_role",{p_org:props.orgId,p_user:m.user_id,p_role:role}),"Member role updated.");}
async function remove(m:Member){if(m.user_id===props.userId){error.value="You cannot remove your own membership from this screen.";return;}if(!confirm("Remove this member from the organization? They will lose access to its financial records."))return;await run(()=>supabase!.rpc("remove_organization_member",{p_org:props.orgId,p_user:m.user_id}),"Member removed.");}
onMounted(load);watch(()=>[props.orgId,props.role],load);
</script>
<template>
 <section class="panel"><h2>Organization profile</h2><div v-if="loading" class="empty">Loading…</div><dl v-else class="detail-grid"><div><dt>Legal name</dt><dd>{{org?.legal_name||"Not set"}}</dd></div><div><dt>Location</dt><dd>{{[org?.city,org?.country].filter(Boolean).join(", ")||"Not set"}}</dd></div><div><dt>Base currency</dt><dd>{{org?.base_currency}}</dd></div><div><dt>Fiscal year start month</dt><dd>{{org?.fy_start_month}}</dd></div><div><dt>Accounting method</dt><dd>{{org?.accounting_method}}</dd></div></dl><p class="muted small">Organization profile fields are read-only in this Vue migration. Changes are not exposed until the database workflow is verified.</p></section>
 <section class="panel"><h2>Accounting and security controls</h2><p class="muted">Journal posting requires maker-checker approval. The creator cannot approve their own journal. Posted entries are immutable and corrections use reversal journals. Organization isolation is enforced by Supabase Row Level Security and database RPCs.</p><p class="muted small" style="margin-top:10px">Signed in as {{email}} · role: {{role}}</p></section>
 <section class="panel"><h2>Approval policy</h2><p class="muted small">When enabled, financial journal entries must be submitted and approved by a different authorized member before posting.</p><div class="action-row"><strong>{{requireApproval?"Maker-checker approval required":"Approval requirement disabled"}}</strong><button v-if="owner" class="secondary" :disabled="busy" @click="setApproval(!requireApproval)">{{requireApproval?"Disable approval requirement":"Require approval"}}</button><span v-else class="muted small">Only the organization owner can change this policy.</span></div></section>
 <section class="panel"><h2>Organization members</h2><p class="muted small">Invite a user by email. Only the owner or administrator can send invitations; only the owner can assign administrator access.</p>
  <form v-if="canManage" class="form-grid" @submit.prevent="add"><label class="wide">Work email<input v-model.trim="newUser" type="email" required placeholder="employee@company.com"></label><label>Organization role<select v-model="newRole"><option v-for="r in assignable" :key="r" :value="r">{{r.replaceAll("_"," ")}}</option></select></label><button class="primary" :disabled="busy">Send invitation</button></form>
  <div v-if="members.length" class="table-wrap" style="margin-top:16px"><table><thead><tr><th>User ID</th><th>Role</th><th>Actions</th></tr></thead><tbody><tr v-for="m in members" :key="m.user_id"><td><code>{{m.user_id}}</code><small v-if="m.user_id===userId" class="muted"> (you)</small></td><td><select v-if="canManage&&(owner||!['owner','administrator'].includes(m.role))" :value="m.role" @change="change(m,($event.target as HTMLSelectElement).value)"><option v-for="r in (owner?roles:assignable)" :key="r" :value="r">{{r.replaceAll("_"," ")}}</option></select><span v-else>{{m.role.replaceAll("_"," ")}}</span></td><td><button v-if="canManage&&m.user_id!==userId&&(owner||!['owner','administrator'].includes(m.role))" class="danger-button" :disabled="busy" @click="remove(m)">Remove</button></td></tr></tbody></table></div><p v-else class="empty">No members found.</p><p v-if="!canManage" class="muted small">Only an owner or administrator can manage organization membership.</p>
 </section>
 <p v-if="error" class="alert error" role="alert">{{error}}</p><p v-if="notice" class="alert info" role="status">{{notice}}</p>
</template>
