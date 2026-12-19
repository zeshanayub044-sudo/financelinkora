<script setup lang="ts">
import { computed, onMounted, ref, watch } from "vue";
import { useRoute, useRouter } from "vue-router";
import { supabase } from "../lib/vue-supabase";
import { formatMoney } from "../lib/utils";
type Account={id:string;code:string;name:string;type:string};
type Budget={id:string;name:string;start_date:string;end_date:string;status:string;created_by:string;created_at:string};
type Line={account_id:string;period_start:string;amount:string};
const props=defineProps<{orgId:string;currency:string;role:string;userId:string}>();
const route=useRoute();const router=useRouter();const budgets=ref<Budget[]>([]);const accounts=ref<Account[]>([]);const variance=ref<any[]>([]);const selected=ref<Budget|null>(null);const loading=ref(true);const busy=ref(false);const error=ref("");const notice=ref("");
const name=ref("Financial year budget");const start=ref(new Date().getFullYear()+"-01-01");const end=ref(new Date().getFullYear()+"-12-31");const lines=ref<Line[]>([{account_id:"",period_start:new Date().getFullYear()+"-01",amount:""}]);
const canManage=computed(()=>["owner","administrator","accountant","finance_manager"].includes(props.role));
const canApprove=computed(()=>!!selected.value&&["owner","finance_manager","approver"].includes(props.role)&&selected.value.created_by!==props.userId);
const editing=computed(()=>selected.value?.status==="draft"&&selected.value.created_by===props.userId);
function money(v:string){return formatMoney(v,props.currency);}
function valid(v:string){return /^(?:0|[1-9]\d{0,15})(?:\.\d{1,4})?$/.test(v);}
async function load(){
 if(!supabase)return;loading.value=true;error.value="";
 try{const [b,a]=await Promise.all([supabase.from("budgets").select("id,name,start_date,end_date,status,created_by,created_at").eq("org_id",props.orgId).order("created_at",{ascending:false}),supabase.from("accounts").select("id,code,name,type").eq("org_id",props.orgId).eq("is_active",true).in("type",["revenue","expense"]).order("code")]);if(b.error)throw b.error;if(a.error)throw a.error;budgets.value=(b.data||[]) as Budget[];accounts.value=(a.data||[]) as Account[];const id=String(route.query.budget||"");selected.value=budgets.value.find(x=>x.id===id)||null;if(selected.value){const v=await supabase.rpc("budget_variance_exact",{p_budget:selected.value.id});if(v.error)throw v.error;variance.value=v.data||[];if(selected.value.status==="draft"&&selected.value.created_by===props.userId){name.value=selected.value.name;start.value=selected.value.start_date;end.value=selected.value.end_date;lines.value=variance.value.map((row:any)=>({account_id:row.account_id,period_start:String(row.period_start).slice(0,7),amount:String(row.budget)}));if(!lines.value.length)lines.value=[{account_id:"",period_start:start.value.slice(0,7),amount:""}];}}else variance.value=[];}
 catch(e){error.value=e instanceof Error?e.message:"Unable to load budgets.";}finally{loading.value=false;}
}
function editBudget(b:Budget){selected.value=b;router.replace({path:"/budgets",query:{budget:b.id}});}
function newBudget(){selected.value=null;variance.value=[];name.value="Financial year budget";start.value=new Date().getFullYear()+"-01-01";end.value=new Date().getFullYear()+"-12-31";lines.value=[{account_id:"",period_start:start.value.slice(0,7),amount:""}];router.replace("/budgets");}
function resetForm(){name.value="Financial year budget";start.value=new Date().getFullYear()+"-01-01";end.value=new Date().getFullYear()+"-12-31";lines.value=[{account_id:"",period_start:start.value.slice(0,7),amount:""}];}
async function save(){
 if(!supabase)return;error.value="";notice.value="";
 if(name.value.trim().length<2||!start.value||!end.value||start.value>end.value||!lines.value.length||lines.value.some(l=>!l.account_id||!/^\d{4}-\d{2}$/.test(l.period_start)||!valid(l.amount))){error.value="Enter a valid budget name, date range and monthly account targets.";return;}
 const seen=new Set<string>();for(const l of lines.value){const key=l.account_id+":"+l.period_start;if(seen.has(key)){error.value="Each account can have only one target per month.";return;}seen.add(key);const monthStart=l.period_start+"-01";if(monthStart<start.value||monthStart>end.value){error.value="Every monthly target must fall inside the budget date range.";return;}}
 busy.value=true;
 try{const payload={p_name:name.value.trim(),p_start:start.value,p_end:end.value,p_lines:lines.value.map(l=>({account_id:l.account_id,period_start:l.period_start+"-01",amount:l.amount}))};const r=editing.value?await supabase.rpc("update_budget_draft",{p_budget:selected.value!.id,...payload}):await supabase.rpc("create_budget_draft",{p_org:props.orgId,...payload});if(r.error)throw r.error;notice.value=editing.value?"Budget draft updated.":"Budget draft created.";const id=editing.value?selected.value!.id:String(r.data);await router.replace({path:"/budgets",query:{budget:id}});await load();}
 catch(e){error.value=e instanceof Error?e.message:"Unable to save budget draft.";}finally{busy.value=false;}
}
async function approve(){if(!supabase||!selected.value)return;if(!confirm("Approve and lock this budget? The creator cannot approve their own budget."))return;busy.value=true;error.value="";try{const r=await supabase.rpc("approve_budget",{p_budget:selected.value.id});if(r.error)throw r.error;notice.value="Budget approved.";await load();}catch(e){error.value=e instanceof Error?e.message:"Budget approval failed.";}finally{busy.value=false;}}
onMounted(load);watch(()=>[props.orgId,route.query.budget],load);
</script>
<template>
 <section class="panel"><h2>Budget plans</h2><div v-if="loading" class="empty">Loading…</div><div v-else-if="!budgets.length" class="empty">No budgets created yet.</div><div v-else class="table-wrap"><table><thead><tr><th>Budget</th><th>Date range</th><th>Status</th><th>Created</th><th></th></tr></thead><tbody><tr v-for="b in budgets" :key="b.id"><td>{{b.name}}</td><td>{{b.start_date}} – {{b.end_date}}</td><td>{{b.status}}</td><td>{{new Date(b.created_at).toLocaleDateString()}}</td><td><button class="secondary" @click="editBudget(b)">Open</button></td></tr></tbody></table></div></section>
 <section v-if="canManage" class="panel"><div class="panel-heading"><h2>{{editing?"Edit budget draft":"Create budget draft"}}</h2><button type="button" class="secondary" @click="newBudget">New budget</button></div><p class="muted small">Budget plans are not journal entries. Actuals are compared against posted and reversed ledger activity.</p>
  <form class="form-grid" @submit.prevent="save"><label>Budget name<input v-model="name" required minlength="2" maxlength="150"></label><label>Start date<input v-model="start" type="date" required></label><label>End date<input v-model="end" type="date" required></label>
   <div class="wide"><div v-for="(line,i) in lines" :key="i" class="form-grid" style="margin-bottom:10px"><label>Revenue / expense account<select v-model="line.account_id" required><option value="">Select account</option><option v-for="a in accounts" :key="a.id" :value="a.id">{{a.code}} · {{a.name}} ({{a.type}})</option></select></label><label>Month<input v-model="line.period_start" type="month" required></label><label>Target amount ({{currency}})<input v-model="line.amount" inputmode="decimal" required></label><button type="button" class="secondary" :disabled="lines.length===1" @click="lines.splice(i,1)">Remove</button></div><button type="button" class="secondary" @click="lines.push({account_id:'',period_start:start.slice(0,7),amount:''})">Add monthly target</button></div>
   <div class="action-row"><button class="primary" :disabled="busy||!accounts.length">{{busy?"Saving…":editing?"Save draft changes":"Save budget draft"}}</button><button type="button" class="secondary" @click="resetForm">Clear form</button></div>
  </form>
 </section>
 <section v-if="selected" class="panel"><div class="panel-heading"><div><p class="eyebrow">{{selected.status}} plan</p><h2>{{selected.name}}</h2><p class="muted small">{{selected.start_date}} through {{selected.end_date}} · {{currency}}</p></div><button v-if="canApprove&&selected.status==='draft'" class="primary" :disabled="busy" @click="approve">Approve budget</button></div>
  <div class="table-wrap"><table><thead><tr><th>Month</th><th>Code</th><th>Account</th><th>Type</th><th>Budget</th><th>Posted actual</th><th>Actual − budget</th></tr></thead><tbody><tr v-for="(r,i) in variance" :key="i"><td>{{r.period_start}}</td><td>{{r.code}}</td><td>{{r.name}}</td><td>{{r.type}}</td><td>{{money(r.budget)}}</td><td>{{money(r.actual)}}</td><td>{{money(r.actual_minus_budget)}}</td></tr></tbody></table></div><p v-if="!variance.length" class="empty">No budget lines for this plan.</p>
 </section>
 <p v-if="error" class="alert error" role="alert">{{error}}</p><p v-if="notice" class="alert info" role="status">{{notice}}</p>
</template>
