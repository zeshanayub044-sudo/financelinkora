<script setup lang="ts">
import { computed, onMounted, ref, watch } from "vue";
import { RouterLink, useRoute, useRouter } from "vue-router";
import TaxView from "./TaxView.vue";
import JournalDraftForm from "../components/JournalDraftForm.vue";
import DataTable from "../components/DataTable.vue";
import FinancialDocumentsView from "../components/FinancialDocumentsView.vue";
import ReportsView from "./ReportsView.vue";
import BusinessEntriesView from "./BusinessEntriesView.vue";
import BankingView from "./BankingView.vue";
import PayrollView from "./PayrollView.vue";
import FixedAssetsView from "./FixedAssetsView.vue";
import SettingsView from "./SettingsView.vue";
import ReceiptAttachmentsView from "../components/ReceiptAttachmentsView.vue";
import DimensionsView from "./DimensionsView.vue";
import BudgetsView from "./BudgetsView.vue";
import AccountsView from "./AccountsView.vue";
import PartyView from "./PartyView.vue";
import PaymentsView from "./PaymentsView.vue";
import PeriodsView from "./PeriodsView.vue";
import { supabase, configurationError } from "../lib/vue-supabase";
import { isPositiveAmount, journalLinesBalance } from "../lib/vue-accounting";
import { formatMoney } from "../lib/utils";
type Org = {id:string;name:string;base_currency:string;role:string};
type Row = Record<string, any>;
type AccountOption = {id:string;code:string;name:string;type:string;normal_balance?:string;is_active?:boolean;reporting_class?:string};
type DimensionOption = {id:string;code:string;name:string};
const route=useRoute(); const router=useRouter();
const userEmail=ref(""); const userId=ref(""); const orgs=ref<Org[]>([]); const org=ref<Org|null>(null);
const rows=ref<Row[]>([]); const chartRange=ref<"7d"|"30d"|"12m">("30d"); const chartEntries=ref<Row[]>([]); const accounts=ref<AccountOption[]>([]); const departments=ref<DimensionOption[]>([]); const projects=ref<DimensionOption[]>([]); const metrics=ref<Row|null>(null); const dailyMetrics=ref<Row|null>(null); const cashActivity=ref<Row[]>([]);
const selectedEntry=ref<Row|null>(null); const selectedLines=ref<Row[]>([]);
const loading=ref(true); const error=ref(""); const notice=ref(""); const creating=ref(false); const editingJournal=ref(false);
const orgName=ref(""); const ownerName=ref(""); const entryDate=ref(new Intl.DateTimeFormat("en-CA",{timeZone:"Asia/Karachi",year:"numeric",month:"2-digit",day:"2-digit"}).format(new Date()));
const entryDescription=ref(""); const debitAccount=ref(""); const creditAccount=ref(""); const amount=ref("");
const page=computed(()=>route.path==="/journal-entries/new"?"journal-new":/^\/journal-entries\/[0-9a-f-]{36}$/i.test(route.path)?"journal-detail":route.path.split("/").filter(Boolean).pop()||"dashboard");
const entryId=computed(()=>page.value==="journal-detail"?route.path.split("/").pop()||"": "");
const titles:Record<string,string>={dashboard:"Overview",ratios:"Financial ratios",accounts:"Chart of accounts","journal-entries":"Journal entries","journal-new":"New journal entry","journal-detail":"Journal entry details",ledger:"General ledger","trial-balance":"Trial balance",periods:"Accounting periods",approvals:"Transaction approvals","audit-logs":"Audit log",banking:"Banking",budgets:"Budgets","cash-flow":"Cash flow",customers:"Customers",departments:"Departments",expenses:"Expenses","fixed-assets":"Fixed assets",income:"Income",invoices:"Invoices",bills:"Bills",payments:"Payments",payroll:"Payroll",projects:"Projects",reports:"Financial reports",settings:"Settings",statements:"Financial statements",suppliers:"Suppliers",tax:"Tax management"};
const title=computed(()=>route.path.startsWith("/customers/")?"Customer details":route.path.startsWith("/suppliers/")?"Supplier details":titles[page.value]||"Finance workspace");
const canCreateJournal=computed(()=>["owner","administrator","accountant","finance_manager"].includes(org.value?.role??""));
const canReviewJournal=computed(()=>["owner","administrator","finance_manager","approver"].includes(org.value?.role??""));
const canPostJournal=computed(()=>["owner","administrator","accountant","finance_manager"].includes(org.value?.role??""));
const nav=[{group:"My Money",links:[["Overview","/dashboard"],["Income","/income"],["Expenses","/expenses"],["Invoices","/invoices"],["Bills","/bills"],["Banking","/banking"],["Payments","/payments"]]},{group:"Account",links:[["Settings","/settings"]]}];
const visibleNav=computed(()=>{const role=org.value?.role??"";const restricted:Record<string,string[]>={"/settings":["owner","administrator"],"/payroll":["owner","administrator","finance_manager","accountant","approver","auditor"],"/audit-logs":["owner","administrator","auditor"],"/approvals":["owner","administrator","finance_manager","accountant","approver"],"/accounts":["owner","administrator","accountant","finance_manager"],"/budgets":["owner","administrator","accountant","finance_manager","approver","auditor"],"/banking":["owner","administrator","accountant","finance_manager","auditor","viewer"]};return nav.map(group=>({...group,links:group.links.filter(link=>!restricted[link[1]]||restricted[link[1]].includes(role))})).filter(group=>group.links.length>0);});
const columns=computed(()=>{
 if(page.value==="accounts")return [["code","Code"],["name","Account"],["type","Type"],["normal_balance","Normal balance"],["is_active","Active"]];
 if(page.value==="journal-entries"||page.value==="approvals")return [["entry_no","Entry"],["entry_date","Date"],["description","Description"]];
 if(page.value==="ledger")return [["entry_date","Date"],["entry_no","Entry"],["code","Code"],["account_name","Account"],["description","Description"],["debit","Debit"],["credit","Credit"],["running_balance","Balance"]];
 if(page.value==="trial-balance")return [["code","Code"],["name","Account"],["type","Type"],["debit","Debit"],["credit","Credit"]];
 if(page.value==="periods")return [["start_date","Start"],["end_date","End"],["is_closed","Closed"]];
 if(page.value==="audit-logs")return [["at","Date"],["action","Action"],["entity_type","Record type"],["entity_id","Record ID"]];
 return rows.value.length?Object.keys(rows.value[0]).slice(0,6).map(k=>[k,k.replaceAll("_"," ")]):[];
});
const currency=computed(()=>org.value?.base_currency||"PKR");
function fmt(value:unknown){return formatMoney(String(value??"0"),currency.value);}
function today(){return new Intl.DateTimeFormat("en-CA",{timeZone:"Asia/Karachi",year:"numeric",month:"2-digit",day:"2-digit"}).format(new Date());}
function dateDaysAgo(days:number){const d=new Date();d.setDate(d.getDate()-days);return new Intl.DateTimeFormat("en-CA",{timeZone:"Asia/Karachi",year:"numeric",month:"2-digit",day:"2-digit"}).format(d);}
const chartPoints=computed(()=>{const count=chartRange.value==="7d"?7:chartRange.value==="30d"?30:12;const monthly=chartRange.value==="12m";const buckets=new Map<string,{label:string,income:number,expenses:number}>();const now=new Date(today()+"T12:00:00");for(let i=count-1;i>=0;i--){const d=new Date(now);if(monthly)d.setMonth(d.getMonth()-i,1);else d.setDate(d.getDate()-i);const key=monthly?d.toISOString().slice(0,7):d.toISOString().slice(0,10);const label=monthly?d.toLocaleDateString("en",{month:"short",timeZone:"UTC"}):chartRange.value==="7d"?d.toLocaleDateString("en",{weekday:"short",timeZone:"UTC"}):String(d.getUTCDate());buckets.set(key,{label,income:0,expenses:0});}for(const e of chartEntries.value){const d=String(e.entry_date||"");const key=monthly?d.slice(0,7):d;if(!buckets.has(key))continue;const amount=Number(e.amount||0);const b=buckets.get(key)!;if(e.entry_kind==="income")b.income+=amount;else if(e.entry_kind==="expense")b.expenses+=amount;}return [...buckets.values()];});
const chartMax=computed(()=>Math.max(1,...chartPoints.value.flatMap(p=>[p.income,p.expenses])));
function chartY(value:number){return 190-(value/chartMax.value)*160;}
function chartLine(kind:"income"|"expenses"){const n=chartPoints.value.length;return chartPoints.value.map((p,i)=>`${n===1?360:24+i*672/(n-1)},${chartY(p[kind])}`).join(" ");}
const chartTotal=computed(()=>chartPoints.value.reduce((a,p)=>({income:a.income+p.income,expenses:a.expenses+p.expenses}),{income:0,expenses:0}));
async function load(){
 if(!supabase){error.value=configurationError()||"Supabase is not configured.";loading.value=false;return;}
 loading.value=true;error.value="";rows.value=[];accounts.value=[];metrics.value=null;dailyMetrics.value=null;cashActivity.value=[];selectedEntry.value=null;selectedLines.value=[];editingJournal.value=false;
 const auth=await supabase.auth.getUser();
 if(auth.error||!auth.data.user){await router.replace("/login");loading.value=false;return;}
 userEmail.value=auth.data.user.email||"";userId.value=auth.data.user.id;
 const membership=await supabase.from("organization_members").select("org_id,role,organizations(id,name,base_currency)").eq("user_id",userId.value);
 if(membership.error){error.value=membership.error.message;loading.value=false;return;}
 orgs.value=(membership.data||[]).flatMap((m:any)=>m.organizations?[{...m.organizations,role:m.role}]:[]);
 if(!orgs.value.length){loading.value=false;return;}
 const saved=localStorage.getItem("linkora_org");
 org.value=orgs.value.find(o=>o.id===saved)||orgs.value[0];localStorage.setItem("linkora_org",org.value.id);
 const orgId=org.value.id;
 try{
  const [summaryResult,dailyResult,cashAccountsResult,chartJournalResult]=await Promise.all([
   supabase.from("journal_entries").select("id,entry_date,entry_kind").eq("org_id",orgId).eq("status","posted").in("entry_kind",["income","expense"]).gte("entry_date",dateDaysAgo(365)).lte("entry_date",today()).order("entry_date",{ascending:true}).limit(5000),
   supabase.rpc("financial_summary_exact",{p_org:orgId,p_from:"0001-01-01",p_to:today(),p_as_of:today()}),
   supabase.rpc("financial_summary_exact",{p_org:orgId,p_from:today(),p_to:today(),p_as_of:today()}),
   supabase.from("accounts").select("id").eq("org_id",orgId).in("reporting_class",["cash","bank"])
  ]);
  if(summaryResult.error)throw summaryResult.error;if(dailyResult.error)throw dailyResult.error;if(cashAccountsResult.error)throw cashAccountsResult.error;if(chartJournalResult.error)throw chartJournalResult.error;
  const chartJournals=chartJournalResult.data||[];if(chartJournals.length){const lineResult=await supabase.from("journal_lines").select("entry_id,debit").eq("org_id",orgId).in("entry_id",chartJournals.map((j:any)=>j.id));if(lineResult.error)throw lineResult.error;const amounts=new Map<string,number>();for(const line of lineResult.data||[])amounts.set(line.entry_id,(amounts.get(line.entry_id)||0)+Number(line.debit||0));chartEntries.value=chartJournals.map((j:any)=>({...j,amount:amounts.get(j.id)||0}));}else chartEntries.value=[];
  metrics.value=summaryResult.data?.[0]||null;dailyMetrics.value=dailyResult.data?.[0]||null;
  // Only send valid account UUIDs to PostgREST. A malformed/empty account row
  // must never turn into an "in.(undefined)" filter and block the whole workspace.
  const cashAccountIds=(cashAccountsResult.data||[])
   .map((a:any)=>a?.id)
   .filter((id:unknown):id is string=>typeof id==="string"&&/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(id));
  cashActivity.value=[];
  if(cashAccountIds.length){
   const activity=await supabase.from("ledger_exact").select("account_id,account_name,entry_no,entry_date,description,debit,credit").eq("org_id",orgId).eq("entry_date",today()).in("account_id",cashAccountIds).order("entry_no",{ascending:false}).limit(8);
   if(activity.error)throw activity.error;
   cashActivity.value=activity.data||[];
  }
  if(page.value==="dashboard"){
   const r=await supabase.from("journal_entries").select("id,entry_no,entry_date,description").eq("org_id",orgId).eq("status","posted").order("created_at",{ascending:false}).limit(5);
   if(r.error)throw r.error;rows.value=r.data||[];
  }else if(page.value==="accounts"||page.value==="journal-new"){
   const r=await supabase.from("accounts").select("id,code,name,type,normal_balance,is_active,reporting_class").eq("org_id",orgId).order("code");
   if(r.error)throw r.error;accounts.value=(r.data||[]) as AccountOption[];rows.value=accounts.value;
   if(page.value==="journal-new"){const [d,p]=await Promise.all([supabase.from("departments").select("id,code,name").eq("org_id",orgId).eq("is_active",true).order("code"),supabase.from("projects").select("id,code,name").eq("org_id",orgId).eq("is_active",true).order("code")]);if(d.error)throw d.error;if(p.error)throw p.error;departments.value=(d.data||[]) as DimensionOption[];projects.value=(p.data||[]) as DimensionOption[];}
  }else if(page.value==="journal-detail"){
   const [entryResult,lineResult,accountResult,departmentResult,projectResult]=await Promise.all([
    supabase.from("journal_entries").select("id,org_id,entry_no,entry_date,reference,description,currency,exchange_rate,entry_kind,status,created_by,approved_by,created_at,submitted_at,posted_at,rejection_reason,reversal_reason,reverses_id").eq("org_id",orgId).eq("id",entryId.value).single(),
    supabase.rpc("journal_entry_lines_with_dimensions_exact",{p_entry:entryId.value}),
    supabase.from("accounts").select("id,code,name,type").eq("org_id",orgId),
    supabase.from("departments").select("id,code,name").eq("org_id",orgId),
    supabase.from("projects").select("id,code,name").eq("org_id",orgId)
   ]);
   if(entryResult.error)throw entryResult.error;
   if(lineResult.error)throw lineResult.error;
   if(accountResult.error)throw accountResult.error;
   if(departmentResult.error)throw departmentResult.error;
   if(projectResult.error)throw projectResult.error;
   selectedEntry.value=entryResult.data;
   const accountMap=new Map((accountResult.data||[]).map((a:any)=>[a.id,a]));
   const departmentMap=new Map((departmentResult.data||[]).map((d:any)=>[d.id,d]));
   const projectMap=new Map((projectResult.data||[]).map((p:any)=>[p.id,p]));
   selectedLines.value=(lineResult.data||[]).map((l:any)=>({...l,account:accountMap.get(l.account_id)||null,department:departmentMap.get(l.department_id)||null,project:projectMap.get(l.project_id)||null}));
  }else if(page.value==="journal-entries"||page.value==="approvals"){
   let q=supabase.from("journal_entries").select("id,entry_no,entry_date,description").eq("org_id",orgId).eq("status","posted").order("created_at",{ascending:false}).limit(200);
   const r=await q;if(r.error)throw r.error;rows.value=r.data||[];
  }else if(page.value==="ledger"){
   const r=await supabase.from("ledger_exact").select("account_id,code,account_name,entry_no,entry_date,description,memo,debit,credit,running_balance").eq("org_id",orgId).order("entry_date",{ascending:false}).limit(500);
   if(r.error)throw r.error;rows.value=r.data||[];
  }else if(page.value==="trial-balance"){
   const r=await supabase.rpc("trial_balance_as_of_exact",{p_org:orgId,p_as_of:today()});if(r.error)throw r.error;rows.value=r.data||[];
  }else if(page.value==="periods"){
   const r=await supabase.from("accounting_periods").select("id,start_date,end_date,is_closed").eq("org_id",orgId).order("start_date",{ascending:false});if(r.error)throw r.error;rows.value=r.data||[];
  }else if(page.value==="audit-logs"){
   const r=await supabase.from("audit_logs").select("id,at,action,entity_type,entity_id").eq("org_id",orgId).order("at",{ascending:false}).limit(200);if(r.error)throw r.error;rows.value=r.data||[];
  }else if(page.value==="invoices"||page.value==="bills"||page.value==="suppliers"||page.value==="customers"||page.value==="payments"){
   const table=page.value==="invoices"||page.value==="bills"?"financial_documents":page.value==="payments"?"financial_document_payments":"financial_parties";
   let q=supabase.from(table).select("*").eq("org_id",orgId).order("created_at",{ascending:false}).limit(100);
   if(page.value==="invoices"||page.value==="bills")q=q.eq("document_type",page.value==="invoices"?"invoice":"bill");if(page.value==="suppliers")q=q.eq("party_type","supplier");if(page.value==="customers")q=q.eq("party_type","customer");
   const r=await q;if(r.error)throw r.error;rows.value=r.data||[];
  }else if(page.value==="budgets"){
   const r=await supabase.from("budgets").select("id,name,start_date,end_date,status,created_at").eq("org_id",orgId).order("created_at",{ascending:false});if(r.error)throw r.error;rows.value=r.data||[];
  }else if(page.value==="projects"||page.value==="departments"){
   const r=await supabase.from(page.value).select("*").eq("org_id",orgId).order("code");if(r.error)throw r.error;rows.value=r.data||[];
  }else if(route.path.startsWith("/customers/")||route.path.startsWith("/suppliers/")||["tax","reports","statements","cash-flow","ratios","income","expenses","banking","payroll","fixed-assets","settings","projects","departments","budgets"].includes(page.value)){}else{notice.value="This module is being ported from the legacy interface. No sample financial data is displayed.";}
 }catch(e){
  // Supabase/PostgREST errors are plain objects, not always Error instances.
  const detail=(e as {message?:unknown;details?:unknown;hint?:unknown;code?:unknown})||{};
  const message=typeof detail.message==="string"?detail.message:"Unable to load this workspace.";
  const extra=[detail.code,detail.details,detail.hint].filter((v)=>typeof v==="string"&&v.length).join(" · ");
  error.value=extra?message+" ("+extra+")":message;
  console.error("Linkora Finance workspace load failed",e);
 }
 finally{loading.value=false;}
}
async function createOrg(){
 if(!supabase||!orgName.value.trim()||!ownerName.value.trim())return;creating.value=true;error.value="";
 try{const r=await supabase.rpc("create_organization",{p_name:orgName.value.trim(),p_legal:null,p_country:null,p_city:null,p_base_currency:"PKR",p_fy_start_month:1,p_method:"accrual",p_owner_name:ownerName.value.trim()});if(r.error)throw r.error;localStorage.setItem("linkora_org",r.data);await load();}
 catch(e){error.value=e instanceof Error?e.message:"Organization setup failed.";}finally{creating.value=false;}
}
async function createDraft(){
 if(!supabase||!org.value)return;error.value="";notice.value="";
 if(debitAccount.value===creditAccount.value){error.value="Choose two different accounts.";return;}
 if(!isPositiveAmount(amount.value)){error.value="Enter a positive amount with no more than four decimal places.";return;}
 if(!journalLinesBalance([{debit:amount.value,credit:"0"},{debit:"0",credit:amount.value}])){error.value="Journal lines must balance exactly.";return;}
 try{
  const r=await supabase.rpc("create_journal_entry_draft",{p_org:org.value.id,p_entry_date:entryDate.value,p_reference:null,p_description:entryDescription.value.trim(),p_currency:org.value.base_currency,p_exchange_rate:1,p_entry_kind:"general",p_lines:[{account_id:debitAccount.value,debit:amount.value,credit:0,memo:null},{account_id:creditAccount.value,debit:0,credit:amount.value,memo:null}]});
  if(r.error)throw r.error;notice.value="Journal draft created successfully.";entryDescription.value="";amount.value="";await router.push("/journal-entries");
 }catch(e){error.value=e instanceof Error?e.message:"Could not create journal draft.";}
}
async function workflowAction(id:string,action:string){
 if(!supabase)return;error.value="";
 const args:any={p_entry:id};
 if(action==="reject_journal_entry"){args.p_reason=window.prompt("Enter a reason for rejection:")||"";if(!args.p_reason.trim())return;}
 if(action==="reverse_journal_entry"){args.p_date=window.prompt("Reversal date (YYYY-MM-DD):",today())||"";if(!/^\d{4}-\d{2}-\d{2}$/.test(args.p_date))return;args.p_reason=window.prompt("Reason for reversal:")||"";if(!args.p_reason.trim())return;}
 try{const r=await supabase.rpc(action,args);if(r.error)throw r.error;notice.value="Workflow action completed.";await load();}
 catch(e){error.value=e instanceof Error?e.message:"Workflow action failed.";}
}
async function signOut(){if(!supabase)return;await supabase.auth.signOut();localStorage.removeItem("linkora_org");await router.replace("/login");}
async function switchOrg(id:string){localStorage.setItem("linkora_org",id);await load();}
onMounted(load);watch(()=>route.path,load);
</script>

<template>
 <div v-if="!supabase" class="config-screen"><section class="auth-card"><div class="brand-mark">L</div><h1>Connect Linkora Finance</h1><p class="muted">{{ configurationError() }}</p></section></div>
 <div v-else class="app-shell">
  <aside class="sidebar">
   <div class="sidebar-brand"><div class="brand-mark small-mark">L</div><div><strong>LINKORA</strong><small>FINANCE</small></div></div>
   <div v-if="orgs.length" class="org-select"><label>ORGANIZATION</label><select :value="org?.id" @change="switchOrg(($event.target as HTMLSelectElement).value)"><option v-for="o in orgs" :key="o.id" :value="o.id">{{o.name}}</option></select></div>
   <nav v-for="group in visibleNav" :key="group.group" class="nav-group"><p>{{group.group}}</p><RouterLink v-for="link in group.links" :key="link[1]" :to="link[1]" :class="{active:route.path===link[1]}">{{link[0]}}</RouterLink></nav>
   <div class="sidebar-bottom"><span class="user-email">{{userEmail}}</span><button class="nav-button" @click="signOut">Sign out</button></div>
  </aside>
  <main class="main-area">
   <header class="topbar"><div><span class="muted small">Personal finance / </span><strong>{{title}}</strong></div><span class="user-chip">{{userEmail}}</span></header>
   <section v-if="org && !loading" class="cash-overview"><div class="cash-overview-head"><div><p class="eyebrow">YOUR MONEY</p><strong>Cash overview</strong><span>{{org.name}} · {{today()}}</span></div><div class="cash-total"><small>Available cash & bank</small><strong>{{fmt(Number(metrics?.cash_balance||0)+Number(metrics?.bank_balance||0))}}</strong></div></div><div class="cash-overview-stats"><div><small>Total received</small><strong>{{fmt(metrics?.income)}}</strong></div><div><small>Total spent</small><strong>{{fmt(metrics?.expenses)}}</strong></div><div><small>Today in</small><strong>{{fmt(dailyMetrics?.income)}}</strong></div><div><small>Today out</small><strong>{{fmt(dailyMetrics?.expenses)}}</strong></div></div><div class="cash-overview-foot"><span>Cash {{fmt(metrics?.cash_balance)}} · Bank {{fmt(metrics?.bank_balance)}}</span><span v-if="cashActivity.length">{{cashActivity.length}} cash/bank movements today</span><span v-else>No cash/bank movement today</span></div></section>
   <div class="content">
    <div class="page-heading"><div><p class="eyebrow">{{org?.name||"WORKSPACE SETUP"}}</p><h1>{{title}}</h1><p class="muted">Accounting and financial operations workspace.</p></div><RouterLink v-if="page==='journal-entries'&&canCreateJournal" class="primary button-link" to="/journal-entries/new">New journal entry</RouterLink></div>
    <div v-if="error" class="alert error" role="alert">{{error}}</div><div v-if="notice" class="alert info">{{notice}}</div>
    <section v-if="loading" class="panel">Loading secure workspace…</section>
    <section v-else-if="!org" class="panel setup-panel"><h2>Create your organization</h2><p class="muted">The secured database function creates the organization, owner membership and starter chart of accounts.</p><form class="form-grid" @submit.prevent="createOrg"><label>Organization name<input v-model="orgName" required /></label><label>Your name<input v-model="ownerName" required /></label><button class="primary" :disabled="creating">{{creating?"Creating…":"Create organization"}}</button></form></section>
    <template v-else-if="page==='dashboard'">
     <section class="panel cash-chart-panel"><div class="panel-heading chart-heading"><div><h2>Money in & out</h2><p class="muted">Posted income and expenses over time</p></div><div class="chart-filters"><button v-for="item in [{value:'7d',label:'7D'},{value:'30d',label:'30D'},{value:'12m',label:'12M'}]" :key="item.value" :class="{active:chartRange===item.value}" @click="chartRange=item.value as '7d'|'30d'|'12m'">{{item.label}}</button></div></div><div class="chart-legend"><span><i class="income-dot"></i>Income {{fmt(chartTotal.income)}}</span><span><i class="expense-dot"></i>Expenses {{fmt(chartTotal.expenses)}}</span></div><div class="cash-chart"><svg viewBox="0 0 720 220" role="img" aria-label="Income and expense trend line chart"><line v-for="y in [30,70,110,150,190]" :key="y" x1="24" :y1="y" x2="696" :y2="y" class="chart-gridline"/><polyline :points="chartLine('income')" class="chart-income-line"/><polyline :points="chartLine('expenses')" class="chart-expense-line"/><circle v-for="(p,i) in chartPoints" :key="'i'+i" :cx="chartPoints.length===1?360:24+i*672/(chartPoints.length-1)" :cy="chartY(p.income)" r="3.5" class="chart-income-point"/><circle v-for="(p,i) in chartPoints" :key="'e'+i" :cx="chartPoints.length===1?360:24+i*672/(chartPoints.length-1)" :cy="chartY(p.expenses)" r="3.5" class="chart-expense-point"/></svg><div class="chart-axis"><template v-for="(p,i) in chartPoints" :key="i"><span v-if="chartRange==='7d'||i===0||i===chartPoints.length-1||i%5===0">{{p.label}}</span></template></div></div><p v-if="!chartEntries.length" class="muted chart-note">No posted income or expense transactions in this period yet. Your graph will update as transactions are posted.</p></section>
     <section class="panel"><div class="panel-heading"><div><h2>Recent activity</h2><p class="muted">Your latest cash and bank movements</p></div><div class="action-row"><RouterLink class="primary button-link" to="/income">+ Add income</RouterLink><RouterLink class="secondary button-link" to="/expenses">+ Add expense</RouterLink></div></div><div v-if="cashActivity.length" class="table-wrap"><table><thead><tr><th>Account</th><th>What happened</th><th>Received</th><th>Spent</th></tr></thead><tbody><tr v-for="(item,index) in cashActivity" :key="item.entry_no+'-'+item.account_id+'-'+index"><td>{{item.account_name}}</td><td>{{item.description||'—'}}</td><td>{{Number(item.debit)>Number(item.credit)?fmt(Number(item.debit)-Number(item.credit)):'—'}}</td><td>{{Number(item.credit)>Number(item.debit)?fmt(Number(item.credit)-Number(item.debit)):'—'}}</td></tr></tbody></table></div><p v-else class="empty">No cash activity recorded today.</p></section>
     <section class="panel"><div class="panel-heading"><h2>Latest entries</h2></div><DataTable v-if="rows.length" :rows="rows" :columns="[['entry_no','Entry'],['entry_date','Date'],['description','Description'],['status','Status']]"/><p v-else class="empty">No entries yet. Use Add income or Add expense to start.</p></section>
    </template>
    <template v-else-if="page==='journal-new'&&canCreateJournal"><JournalDraftForm :org-id="org.id" :currency="currency" :accounts="accounts" :departments="departments" :projects="projects" /></template>
    <section v-else-if="page==='journal-new'" class="panel"><h2>Journal creation restricted</h2><p class="muted">Your organization role does not allow creating journal entries.</p></section>
    <template v-else-if="page==='journal-detail' && selectedEntry">
     <section class="panel">
      <div class="panel-heading"><div><h2>{{selectedEntry.entry_no||'Journal draft'}}</h2><p class="muted">{{selectedEntry.entry_date}} · {{selectedEntry.status}}</p></div><RouterLink class="secondary button-link" to="/journal-entries">Back to entries</RouterLink></div>
      <div class="detail-grid">
       <div><span>Description</span><strong>{{selectedEntry.description}}</strong></div>
       <div><span>Reference</span><strong>{{selectedEntry.reference||'—'}}</strong></div>
       <div><span>Entry type</span><strong>{{selectedEntry.entry_kind}}</strong></div>
       <div><span>Currency / rate</span><strong>{{selectedEntry.currency}} · {{selectedEntry.exchange_rate}}</strong></div>
       <div><span>Created</span><strong>{{new Date(selectedEntry.created_at).toLocaleString()}}</strong></div>
       <div><span>Posted</span><strong>{{selectedEntry.posted_at?new Date(selectedEntry.posted_at).toLocaleString():'—'}}</strong></div>
      </div>
      <div v-if="selectedEntry.rejection_reason" class="alert error">Rejection reason: {{selectedEntry.rejection_reason}}</div>
      <div v-if="selectedEntry.reversal_reason" class="alert info">Reversal reason: {{selectedEntry.reversal_reason}}</div>
     </section>
     <section class="panel">
      <h2>Journal lines</h2>
      <div class="table-wrap"><table><thead><tr><th>Account</th><th>Memo</th><th>Department</th><th>Project</th><th>Debit</th><th>Credit</th></tr></thead>
       <tbody><tr v-for="line in selectedLines" :key="line.id"><td>{{line.account?.code||'—'}} · {{line.account?.name||line.account_id}}</td><td>{{line.memo||'—'}}</td><td>{{line.department?.code||'—'}}</td><td>{{line.project?.code||'—'}}</td><td>{{fmt(line.debit)}}</td><td>{{fmt(line.credit)}}</td></tr></tbody>
      </table></div>
      <p v-if="!selectedLines.length" class="empty">No journal lines found.</p>
      <div class="action-row" style="margin-top:18px">
       <button v-if="selectedEntry.status==='draft'&&selectedEntry.created_by===userId&&canCreateJournal" class="primary" @click="workflowAction(selectedEntry.id,'submit_journal_entry')">Submit for review</button>
       <button v-if="selectedEntry.status==='submitted'&&canReviewJournal&&selectedEntry.created_by!==userId" class="secondary" @click="workflowAction(selectedEntry.id,'queue_journal_entry')">Queue for approval</button>
       <button v-if="selectedEntry.status==='pending_approval'&&selectedEntry.created_by!==userId&&canReviewJournal" class="primary" @click="workflowAction(selectedEntry.id,'approve_journal_entry')">Approve</button>
       <button v-if="selectedEntry.status==='pending_approval'&&selectedEntry.created_by!==userId&&canReviewJournal" class="danger-button" @click="workflowAction(selectedEntry.id,'reject_journal_entry')">Reject</button>
       <button v-if="selectedEntry.status==='approved'&&canPostJournal" class="primary" @click="workflowAction(selectedEntry.id,'post_journal_entry')">Post to ledger</button>
       <button v-if="selectedEntry.status==='draft'&&selectedEntry.created_by===userId&&canCreateJournal" class="secondary" @click="editingJournal=true">Edit draft</button>
       <button v-if="selectedEntry.status==='posted'&&!selectedEntry.reverses_id&&canPostJournal" class="danger-button" @click="workflowAction(selectedEntry.id,'reverse_journal_entry')">Reverse entry</button>
      </div>
     </section>
     <ReceiptAttachmentsView v-if="['income','expense'].includes(selectedEntry.entry_kind)" :org-id="org.id" :entry-id="selectedEntry.id" :can-upload="['owner','administrator','accountant','finance_manager'].includes(org.role)" />
     <JournalDraftForm v-if="editingJournal" :org-id="org.id" :currency="currency" :accounts="accounts" :departments="departments" :projects="projects" :entry-id="selectedEntry.id" :initial-entry="selectedEntry" :initial-lines="selectedLines" />
    </template>
    <template v-else-if="page==='approvals'">
     <section class="panel"><h2>Maker-checker workflow</h2><p class="muted">The database enforces separation of duties. A user cannot approve their own entry.</p>
      <div v-for="r in rows" :key="r.id" class="workflow-row"><div><strong>{{r.entry_no||"Draft"}} · {{r.description}}</strong><p class="muted small">{{r.entry_date}} · {{r.status}}</p></div><div class="action-row">
       <button v-if="r.status==='draft'&&r.created_by===userId&&canCreateJournal" class="secondary" @click="workflowAction(r.id,'submit_journal_entry')">Submit</button>
       <button v-if="r.status==='submitted'&&canReviewJournal&&r.created_by!==userId" class="secondary" @click="workflowAction(r.id,'queue_journal_entry')">Queue</button>
       <button v-if="r.status==='pending_approval'&&r.created_by!==userId&&canReviewJournal" class="secondary" @click="workflowAction(r.id,'approve_journal_entry')">Approve</button>
       <button v-if="r.status==='pending_approval'&&r.created_by!==userId&&canReviewJournal" class="danger-button" @click="workflowAction(r.id,'reject_journal_entry')">Reject</button>
       <button v-if="r.status==='approved'&&canPostJournal" class="primary" @click="workflowAction(r.id,'post_journal_entry')">Post</button>
      </div></div><p v-if="!rows.length" class="empty">No items awaiting review.</p>
     </section>
    </template>
    <template v-else-if="(page==='invoices'||page==='bills') && org"><FinancialDocumentsView :org-id="org.id" :currency="currency" :document-type="page==='invoices'?'invoice':'bill'" :role="org.role" /></template>
    <template v-else-if="page==='accounts' && org"><AccountsView :org-id="org.id" :role="org.role" /></template>
    <template v-else-if="(page==='customers'||route.path.startsWith('/customers/')) && org"><PartyView :org-id="org.id" :currency="currency" :role="org.role" party-type="customer" :party-id="route.path.split('/').length>2?route.path.split('/').pop():undefined" /></template>
    <template v-else-if="(page==='suppliers'||route.path.startsWith('/suppliers/')) && org"><PartyView :org-id="org.id" :currency="currency" :role="org.role" party-type="supplier" :party-id="route.path.split('/').length>2?route.path.split('/').pop():undefined" /></template>
    <template v-else-if="page==='tax' && org"><TaxView :org-id="org.id" :currency="currency" :role="org.role" /></template>
    <template v-else-if="(page==='income'||page==='expenses') && org"><BusinessEntriesView :org-id="org.id" :currency="currency" :kind="page==='income'?'income':'expense'" :role="org.role" /></template>
    <template v-else-if="page==='banking' && org"><BankingView :org-id="org.id" :currency="currency" :role="org.role" /></template>
    <template v-else-if="page==='payroll' && org"><PayrollView :org-id="org.id" :currency="currency" :role="org.role" :user-id="userId" /></template>
    <template v-else-if="page==='payments' && org"><PaymentsView :org-id="org.id" :currency="currency" :role="org.role" :user-id="userId" /></template>
    <template v-else-if="page==='periods' && org"><PeriodsView :org-id="org.id" :role="org.role" /></template>
    <template v-else-if="page==='fixed-assets' && org"><FixedAssetsView :org-id="org.id" :currency="currency" :role="org.role" /></template>
    <template v-else-if="page==='settings' && org"><SettingsView :org-id="org.id" :role="org.role" :user-id="userId" :email="userEmail" /></template>
    <template v-else-if="(page==='projects'||page==='departments') && org"><DimensionsView :org-id="org.id" :currency="currency" :role="org.role" :kind="page==='projects'?'project':'department'" /></template>
    <template v-else-if="page==='budgets' && org"><BudgetsView :org-id="org.id" :currency="currency" :role="org.role" :user-id="userId" /></template>
    <template v-else-if="(page==='statements'||page==='cash-flow'||page==='ratios') && org"><ReportsView :org-id="org.id" :currency="currency" :mode="page==='cash-flow'?'cash-flow':page==='ratios'?'ratios':'statements'" /></template>
    <section v-else-if="page==='reports'" class="panel"><h2>Financial reports</h2><div class="action-row"><RouterLink class="secondary button-link" to="/statements">Financial statements</RouterLink><RouterLink class="secondary button-link" to="/cash-flow">Cash flow</RouterLink><RouterLink class="secondary button-link" to="/reports/ratios">Financial ratios</RouterLink><RouterLink class="secondary button-link" to="/trial-balance">Trial balance</RouterLink><RouterLink class="secondary button-link" to="/ledger">General ledger</RouterLink></div></section>
    <section v-else-if="rows.length" class="panel"><DataTable :rows="rows" :columns="columns"/></section>
    <section v-else-if="['journal-entries','accounts','ledger','trial-balance','periods','audit-logs'].includes(page)" class="panel"><p class="empty">No records found for this organization.</p></section>
    <section v-else class="panel"><h2>{{title}} is being migrated</h2><p class="muted">{{notice||"This module will be enabled after its Vue workflows and data validation are ported. Existing Supabase records and RLS rules are not changed."}}</p></section>
   </div>
  </main>
 </div>
</template>
