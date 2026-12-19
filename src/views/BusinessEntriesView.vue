<script setup lang="ts">
import { computed, onMounted, ref, watch } from "vue";
import { useRouter } from "vue-router";
import { supabase } from "../lib/vue-supabase";
import { formatMoney } from "../lib/utils";
type Account={id:string;code:string;name:string;type:string;reporting_class:string|null;is_active:boolean};
type Template={id:string;name:string;frequency:string;next_date:string;end_date:string|null;amount:string;description:string;is_active:boolean};
type Occurrence={template_id:string;scheduled_date:string;journal_entry_id:string;entry_no:string|null;status:string};
const props=defineProps<{orgId:string;currency:string;kind:"income"|"expense";role:string}>();
const canManage=computed(()=>["owner","administrator","accountant","finance_manager"].includes(props.role));
const router=useRouter();
const accounts=ref<Account[]>([]);const entries=ref<any[]>([]);const templates=ref<Template[]>([]);const occurrences=ref<Occurrence[]>([]);
const loading=ref(true);const busy=ref(false);const error=ref("");const notice=ref("");
const date=ref(new Date().toISOString().slice(0,10));const description=ref("");const reference=ref("");const amount=ref("");const category=ref("");const cash=ref("");
const scheduleName=ref("");const frequency=ref("monthly");const scheduleStart=ref(date.value);const scheduleEnd=ref("");const scheduleAmount=ref("");const scheduleCategory=ref("");const scheduleCash=ref("");const scheduleDescription=ref("");const schedulePrefix=ref("");
const categoryAccounts=computed(()=>accounts.value.filter(a=>a.is_active&&a.type===(props.kind==="income"?"revenue":"expense")));
const cashAccounts=computed(()=>accounts.value.filter(a=>a.is_active&&a.type==="asset"&&(a.reporting_class==="cash"||a.reporting_class==="bank")));
const title=computed(()=>props.kind==="income"?"Income":"Expenses");
function money(v:string){return formatMoney(v,props.currency);}
async function load(){
 if(!supabase)return;loading.value=true;error.value="";
 try{
  const [a,e,t,o]=await Promise.all([
   supabase.from("accounts").select("id,code,name,type,reporting_class,is_active").eq("org_id",props.orgId).order("code"),
   supabase.from("journal_entries").select("id,entry_no,entry_date,description,reference,status,created_at").eq("org_id",props.orgId).eq("entry_kind",props.kind).order("created_at",{ascending:false}).limit(100),
   supabase.from("recurring_templates").select("id,name,frequency,next_date,end_date,amount,description,is_active").eq("org_id",props.orgId).eq("transaction_kind",props.kind).order("created_at",{ascending:false}),
   supabase.from("recurring_occurrences").select("template_id,scheduled_date,journal_entry_id").eq("org_id",props.orgId).order("scheduled_date",{ascending:false}).limit(50)
  ]);
  if(a.error)throw a.error;if(e.error)throw e.error;if(t.error)throw t.error;if(o.error)throw o.error;
  accounts.value=(a.data||[]) as Account[];entries.value=e.data||[];templates.value=(t.data||[]) as Template[];
  const ids=(o.data||[]).map((x:any)=>x.journal_entry_id).filter(Boolean);
  const journals=ids.length?await supabase.from("journal_entries").select("id,entry_no,status").eq("org_id",props.orgId).in("id",ids):{data:[],error:null};
  if(journals.error)throw journals.error;const byId=new Map((journals.data||[]).map((x:any)=>[x.id,x]));
  occurrences.value=(o.data||[]).flatMap((x:any)=>{const j=byId.get(x.journal_entry_id);return j?[{...x,entry_no:j.entry_no,status:j.status}]:[];});
 }catch(e){error.value=e instanceof Error?e.message:"Unable to load this module.";}finally{loading.value=false;}
}
function validAmount(v:string){return /^(?:0|[1-9]\d{0,15})(?:\.\d{1,4})?$/.test(v)&&/[1-9]/.test(v);}
async function createEntry(){
 if(!supabase)return;error.value="";notice.value="";
 if(!description.value.trim()||!category.value||!cash.value||!validAmount(amount.value)){error.value="Enter a description, valid positive amount, category and cash/bank account.";return;}
 busy.value=true;
 try{
  const lines=props.kind==="income"?[{account_id:cash.value,debit:amount.value,credit:0,memo:null},{account_id:category.value,debit:0,credit:amount.value,memo:null}]:[{account_id:category.value,debit:amount.value,credit:0,memo:null},{account_id:cash.value,debit:0,credit:amount.value,memo:null}];
  const r=await supabase.rpc("create_journal_entry_draft",{p_org:props.orgId,p_entry_date:date.value,p_reference:reference.value.trim()||null,p_description:description.value.trim(),p_currency:props.currency,p_exchange_rate:1,p_entry_kind:props.kind,p_lines:lines});
  if(r.error)throw r.error;notice.value="Unposted journal draft created.";const id=String(r.data);await router.push("/journal-entries/"+id);
 }catch(e){error.value=e instanceof Error?e.message:"Could not create the journal draft.";}finally{busy.value=false;}
}
async function createSchedule(){
 if(!supabase)return;error.value="";notice.value="";
 if(!scheduleName.value.trim()||!scheduleDescription.value.trim()||!validAmount(scheduleAmount.value)||!scheduleCategory.value||!scheduleCash.value||!scheduleStart.value||(scheduleEnd.value&&scheduleEnd.value<scheduleStart.value)){error.value="Complete the recurring schedule with valid dates, amount and accounts.";return;}
 busy.value=true;
 try{
  const r=await supabase.rpc("create_recurring_template",{p_org:props.orgId,p_name:scheduleName.value.trim(),p_kind:props.kind,p_frequency:frequency.value,p_start:scheduleStart.value,p_end:scheduleEnd.value||null,p_amount:scheduleAmount.value,p_category_account:scheduleCategory.value,p_asset_account:scheduleCash.value,p_description:scheduleDescription.value.trim(),p_reference_prefix:schedulePrefix.value.trim()});
  if(r.error)throw r.error;notice.value="Recurring schedule saved.";scheduleName.value="";scheduleAmount.value="";scheduleDescription.value="";schedulePrefix.value="";scheduleEnd.value="";await load();
 }catch(e){error.value=e instanceof Error?e.message:"Could not create recurring schedule.";}finally{busy.value=false;}
}
async function generate(t:Template){
 if(!supabase)return;busy.value=true;error.value="";
 try{const r=await supabase.rpc("generate_recurring_journal_draft",{p_org:props.orgId,p_template:t.id,p_scheduled_date:t.next_date});if(r.error)throw r.error;await router.push("/journal-entries/"+String(r.data));}
 catch(e){error.value=e instanceof Error?e.message:"Could not generate a draft.";}finally{busy.value=false;}
}
async function toggle(t:Template){
 if(!supabase)return;busy.value=true;error.value="";
 try{const r=await supabase.rpc("set_recurring_template_active",{p_org:props.orgId,p_template:t.id,p_active:!t.is_active});if(r.error)throw r.error;await load();}
 catch(e){error.value=e instanceof Error?e.message:"Could not update schedule.";}finally{busy.value=false;}
}
onMounted(load);watch(()=>[props.orgId,props.kind],load);
</script>
<template>
 <section v-if="canManage" class="panel">
  <h2>Record {{title.toLowerCase()}}</h2>
  <p class="muted small">This creates an unposted journal draft. Approval and posting remain controlled by the maker-checker workflow.</p>
  <form class="form-grid" @submit.prevent="createEntry">
   <label>Transaction date<input v-model="date" type="date" required></label>
   <label>Amount ({{currency}})<input v-model="amount" inputmode="decimal" placeholder="0.00" required></label>
   <label class="wide">Description<input v-model="description" required minlength="2" maxlength="500"></label>
   <label>Reference (optional)<input v-model="reference" maxlength="120"></label>
   <label>{{kind==="income"?"Revenue category":"Expense category"}}<select v-model="category" required><option value="">Select account</option><option v-for="a in categoryAccounts" :key="a.id" :value="a.id">{{a.code}} · {{a.name}}</option></select></label>
   <label>{{kind==="income"?"Receiving":"Paying"}} cash/bank account<select v-model="cash" required><option value="">Select account</option><option v-for="a in cashAccounts" :key="a.id" :value="a.id">{{a.code}} · {{a.name}}</option></select></label>
   <button class="primary" :disabled="busy||!categoryAccounts.length||!cashAccounts.length">{{busy?"Saving…":"Create draft"}}</button>
  </form>
 </section>
 <section class="panel"><h2>{{title}} history</h2><div v-if="loading" class="empty">Loading…</div><div v-else-if="!entries.length" class="empty">No {{title.toLowerCase()}} entries yet.</div><div v-else class="table-wrap"><table><thead><tr><th>Entry</th><th>Date</th><th>Description</th><th>Reference</th><th>Status</th></tr></thead><tbody><tr v-for="e in entries" :key="e.id"><td><RouterLink :to="'/journal-entries/'+e.id">{{e.entry_no||"Draft"}}</RouterLink></td><td>{{e.entry_date}}</td><td>{{e.description}}</td><td>{{e.reference||"—"}}</td><td>{{e.status}}</td></tr></tbody></table></div></section>
 <section class="panel">
  <h2>Recurring {{title.toLowerCase()}} schedules</h2><p class="muted small">Schedules never auto-post. Generate creates a journal draft for review.</p>
  <form v-if="canManage" class="form-grid" @submit.prevent="createSchedule">
   <label>Schedule name<input v-model="scheduleName" required minlength="2" maxlength="200"></label>
   <label>Amount ({{currency}})<input v-model="scheduleAmount" required inputmode="decimal"></label>
   <label>Frequency<select v-model="frequency"><option value="monthly">Monthly</option><option value="quarterly">Quarterly</option><option value="annually">Annually</option></select></label>
   <label>First due date<input v-model="scheduleStart" type="date" required></label>
   <label>Final due date (optional)<input v-model="scheduleEnd" type="date"></label>
   <label>{{kind==="income"?"Revenue":"Expense"}} account<select v-model="scheduleCategory" required><option value="">Select account</option><option v-for="a in categoryAccounts" :key="a.id" :value="a.id">{{a.code}} · {{a.name}}</option></select></label>
   <label>Cash/bank account<select v-model="scheduleCash" required><option value="">Select account</option><option v-for="a in cashAccounts" :key="a.id" :value="a.id">{{a.code}} · {{a.name}}</option></select></label>
   <label>Reference prefix<input v-model="schedulePrefix" maxlength="100"></label>
   <label class="wide">Journal description<input v-model="scheduleDescription" required minlength="2" maxlength="500"></label>
   <button class="primary" :disabled="busy||!categoryAccounts.length||!cashAccounts.length">Save schedule</button>
  </form>
  <div v-if="templates.length" class="table-wrap" style="margin-top:16px"><table><thead><tr><th>Schedule</th><th>Frequency / next date</th><th>Amount</th><th>Status</th><th>Actions</th></tr></thead><tbody><tr v-for="t in templates" :key="t.id"><td>{{t.name}}<small class="muted">{{t.description}}</small></td><td>{{t.frequency}} · {{t.next_date}}</td><td>{{money(t.amount)}}</td><td>{{t.is_active?"Active":"Paused"}}</td><td><div class="action-row"><button v-if="canManage&&t.is_active" class="secondary" :disabled="busy" @click="generate(t)">Generate draft</button><button v-if="canManage" class="secondary" :disabled="busy" @click="toggle(t)">{{t.is_active?"Pause":"Resume"}}</button></div></td></tr></tbody></table></div>
  <p v-else class="empty">No recurring schedules configured.</p>
 </section>
 <section v-if="occurrences.length" class="panel"><h2>Generated occurrences</h2><div class="table-wrap"><table><thead><tr><th>Scheduled date</th><th>Journal</th><th>Status</th></tr></thead><tbody><tr v-for="o in occurrences" :key="o.journal_entry_id"><td>{{o.scheduled_date}}</td><td><RouterLink :to="'/journal-entries/'+o.journal_entry_id">{{o.entry_no||"Open draft"}}</RouterLink></td><td>{{o.status}}</td></tr></tbody></table></div></section>
 <p v-if="error" class="alert error" role="alert">{{error}}</p><p v-if="notice" class="alert info" role="status">{{notice}}</p>
</template>
