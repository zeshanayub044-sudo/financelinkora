<script setup lang="ts">
import { computed, onMounted, ref, watch } from "vue";
import { supabase } from "../lib/vue-supabase";
import { formatMoney } from "../lib/utils";
type Dimension={id:string;code:string;name:string;description:string|null;is_active:boolean;start_date?:string|null;end_date?:string|null};
type Activity={code:string;name:string;type:string;debit:string;credit:string;balance:string};
const props=defineProps<{orgId:string;currency:string;role:string;kind:"department"|"project"}>();
const items=ref<Dimension[]>([]);const activity=ref<Activity[]>([]);const loading=ref(true);const busy=ref(false);const error=ref("");const notice=ref("");
const from=ref(new Date().getFullYear()+"-01-01");const to=ref(new Date().toISOString().slice(0,10));const selected=ref("");
const code=ref("");const name=ref("");const description=ref("");const start=ref("");const end=ref("");
const canManage=computed(()=>["owner","administrator","accountant","finance_manager"].includes(props.role));
const label=computed(()=>props.kind==="department"?"Department":"Project");
const revenue=computed(()=>total(activity.value.filter(x=>x.type==="revenue").map(x=>x.balance)));
const expenses=computed(()=>total(activity.value.filter(x=>x.type==="expense").map(x=>x.balance)));
function total(values:string[]){let n=0n;for(const v of values){const [w="0",f=""]=v.split(".");n+=BigInt(w)*10000n+BigInt((f+"0000").slice(0,4));}return (n/10000n).toString()+"."+(n%10000n).toString().padStart(4,"0");}
function money(v:string){return formatMoney(v,props.currency);}
async function load(){
 if(!supabase)return;loading.value=true;error.value="";
 try{const table=props.kind==="department"?"departments":"projects";const r=await supabase.from(table).select("*").eq("org_id",props.orgId).order("code");if(r.error)throw r.error;items.value=(r.data||[]) as Dimension[];if(selected.value&&!items.value.some(x=>x.id===selected.value))selected.value="";await loadActivity();}
 catch(e){error.value=e instanceof Error?e.message:"Unable to load dimensions.";}finally{loading.value=false;}
}
async function loadActivity(){
 if(!supabase||!selected.value){activity.value=[];return;}
 const r=await supabase.rpc("dimension_activity_exact",{p_org:props.orgId,p_from:from.value,p_to:to.value,p_dimension_type:props.kind,p_dimension:selected.value});if(r.error)throw r.error;activity.value=(r.data||[]) as Activity[];
}
async function create(){
 if(!supabase)return;error.value="";notice.value="";
 if(!/^[A-Za-z0-9][A-Za-z0-9._-]{0,39}$/.test(code.value.trim())||name.value.trim().length<2||(props.kind==="project"&&start.value&&end.value&&end.value<start.value)){error.value="Enter a valid code, name and date range.";return;}
 busy.value=true;try{const r=props.kind==="department"?await supabase.rpc("create_department",{p_org:props.orgId,p_code:code.value.trim(),p_name:name.value.trim(),p_description:description.value.trim()||null}):await supabase.rpc("create_project",{p_org:props.orgId,p_code:code.value.trim(),p_name:name.value.trim(),p_description:description.value.trim()||null,p_start:start.value||null,p_end:end.value||null});if(r.error)throw r.error;notice.value=label.value+" created.";code.value="";name.value="";description.value="";start.value="";end.value="";await load();}
 catch(e){error.value=e instanceof Error?e.message:"Unable to create dimension.";}finally{busy.value=false;}
}
async function toggle(item:Dimension){if(!supabase)return;if(item.is_active&&!confirm("Deactivate this dimension? Historical posted activity will remain reportable."))return;busy.value=true;error.value="";try{const r=props.kind==="department"?await supabase.rpc("set_department_active",{p_org:props.orgId,p_department:item.id,p_active:!item.is_active}):await supabase.rpc("set_project_active",{p_org:props.orgId,p_project:item.id,p_active:!item.is_active});if(r.error)throw r.error;await load();}catch(e){error.value=e instanceof Error?e.message:"Unable to update dimension.";}finally{busy.value=false;}}
onMounted(load);watch(()=>[props.orgId,props.kind],load);watch(()=>[selected.value,from.value,to.value],()=>{if(selected.value&&from.value<=to.value)loadActivity();});
</script>
<template>
 <section v-if="canManage" class="panel"><h2>Create {{label.toLowerCase()}}</h2><form class="form-grid" @submit.prevent="create"><label>Code<input v-model="code" required maxlength="40" pattern="[A-Za-z0-9][A-Za-z0-9._-]*"></label><label>Name<input v-model="name" required minlength="2" maxlength="200"></label><label class="wide">Description<input v-model="description" maxlength="1000"></label><template v-if="kind==='project'"><label>Start date (optional)<input v-model="start" type="date"></label><label>End date (optional)<input v-model="end" type="date"></label></template><button class="primary" :disabled="busy">Create {{label.toLowerCase()}}</button></form></section>
 <section class="panel"><h2>{{label}} register</h2><div v-if="loading" class="empty">Loading…</div><div v-else-if="!items.length" class="empty">No {{label.toLowerCase()}} records yet.</div><div v-else class="table-wrap"><table><thead><tr><th>Code</th><th>Name</th><th>Description</th><th>Status</th><th></th></tr></thead><tbody><tr v-for="item in items" :key="item.id"><td>{{item.code}}</td><td>{{item.name}}</td><td>{{item.description||"—"}}</td><td>{{item.is_active?"Active":"Inactive"}}</td><td><button v-if="canManage" class="secondary" :disabled="busy" @click="toggle(item)">{{item.is_active?"Deactivate":"Reactivate"}}</button></td></tr></tbody></table></div></section>
 <section class="panel"><h2>Posted activity / profitability</h2><div class="form-grid"><label>{{label}}<select v-model="selected"><option value="">Choose {{label.toLowerCase()}}</option><option v-for="item in items" :key="item.id" :value="item.id">{{item.code}} · {{item.name}}</option></select></label><label>From<input v-model="from" type="date"></label><label>To<input v-model="to" type="date" :min="from"></label><button class="primary" :disabled="!selected||from>to" @click="loadActivity">Run report</button></div>
  <template v-if="selected"><div class="metric-grid" style="margin-top:16px"><article class="metric"><span>Revenue</span><strong>{{money(revenue)}}</strong></article><article class="metric"><span>Expenses</span><strong>{{money(expenses)}}</strong></article><article class="metric"><span>Net activity</span><strong>{{money(total([revenue,'-'+expenses]))}}</strong></article></div><div class="table-wrap"><table><thead><tr><th>Code</th><th>Account</th><th>Type</th><th>Debits</th><th>Credits</th><th>Net activity</th></tr></thead><tbody><tr v-for="(row,i) in activity" :key="i"><td>{{row.code}}</td><td>{{row.name}}</td><td>{{row.type}}</td><td>{{money(row.debit)}}</td><td>{{money(row.credit)}}</td><td>{{money(row.balance)}}</td></tr></tbody></table></div><p v-if="!activity.length" class="empty">No posted activity allocated to this {{label.toLowerCase()}} for the selected dates.</p></template>
 </section>
 <p v-if="error" class="alert error" role="alert">{{error}}</p><p v-if="notice" class="alert info" role="status">{{notice}}</p>
 <p class="muted small">Journal lines may be allocated to one department and one project. Reports use posted and reversed functional-currency amounts; unallocated lines are excluded. Deactivated dimensions remain available in historical reports.</p>
</template>
