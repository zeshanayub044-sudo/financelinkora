<script setup lang="ts">
import { computed, onMounted, ref, watch } from "vue";
import { RouterLink, useRoute, useRouter } from "vue-router";
import TaxView from "./TaxView.vue";
import DataTable from "../components/DataTable.vue";
import { supabase, configurationError } from "../lib/vue-supabase";
import { isPositiveAmount, journalLinesBalance } from "../lib/vue-accounting";
import { formatMoney } from "../lib/utils";
type Org = {id:string;name:string;base_currency:string;role:string};
type Row = Record<string, any>;
const route=useRoute(); const router=useRouter();
const userEmail=ref(""); const userId=ref(""); const orgs=ref<Org[]>([]); const org=ref<Org|null>(null);
const rows=ref<Row[]>([]); const accounts=ref<Row[]>([]); const metrics=ref<Row|null>(null);
const loading=ref(true); const error=ref(""); const notice=ref(""); const creating=ref(false);
const orgName=ref(""); const ownerName=ref(""); const entryDate=ref(new Date().toISOString().slice(0,10));
const entryDescription=ref(""); const debitAccount=ref(""); const creditAccount=ref(""); const amount=ref("");
const page=computed(()=>route.path==="/journal-entries/new"?"journal-new":route.path.split("/").filter(Boolean).pop()||"dashboard");
const titles:Record<string,string>={dashboard:"Overview",accounts:"Chart of accounts","journal-entries":"Journal entries","journal-new":"New journal entry",ledger:"General ledger","trial-balance":"Trial balance",periods:"Accounting periods",approvals:"Transaction approvals","audit-logs":"Audit log",banking:"Banking",budgets:"Budgets","cash-flow":"Cash flow",customers:"Customers",departments:"Departments",expenses:"Expenses","fixed-assets":"Fixed assets",income:"Income",invoices:"Invoices",payments:"Payments",payroll:"Payroll",projects:"Projects",reports:"Financial reports",settings:"Settings",statements:"Financial statements",suppliers:"Suppliers",tax:"Tax management"};
const title=computed(()=>titles[page.value]||"Finance workspace");
const nav=[{group:"Workspace",links:[["Overview","/dashboard"],["Chart of accounts","/accounts"],["Journal entries","/journal-entries"],["General ledger","/ledger"],["Trial balance","/trial-balance"],["Accounting periods","/periods"],["Approvals","/approvals"],["Audit log","/audit-logs"]]},{group:"Modules",links:[["Income","/income"],["Expenses","/expenses"],["Banking","/banking"],["Customers","/customers"],["Suppliers","/suppliers"],["Invoices","/invoices"],["Payments","/payments"],["Budgets","/budgets"],["Cash flow","/cash-flow"],["Statements","/statements"],["Projects","/projects"],["Departments","/departments"],["Fixed assets","/fixed-assets"],["Tax","/tax"],["Payroll","/payroll"],["Reports","/reports"],["Settings","/settings"]]}];
const columns=computed(()=>{
 if(page.value==="accounts")return [["code","Code"],["name","Account"],["type","Type"],["normal_balance","Normal balance"],["is_active","Active"]];
 if(page.value==="journal-entries"||page.value==="approvals")return [["entry_no","Entry"],["entry_date","Date"],["description","Description"],["status","Status"]];
 if(page.value==="ledger")return [["entry_date","Date"],["entry_no","Entry"],["code","Code"],["account_name","Account"],["description","Description"],["debit","Debit"],["credit","Credit"],["running_balance","Balance"]];
 if(page.value==="trial-balance")return [["code","Code"],["name","Account"],["type","Type"],["debit","Debit"],["credit","Credit"]];
 if(page.value==="periods")return [["start_date","Start"],["end_date","End"],["is_closed","Closed"]];
 if(page.value==="audit-logs")return [["at","Date"],["action","Action"],["entity_type","Record type"],["entity_id","Record ID"]];
 return rows.value.length?Object.keys(rows.value[0]).slice(0,6).map(k=>[k,k.replaceAll("_"," ")]):[];
});
const currency=computed(()=>org.value?.base_currency||"PKR");
function fmt(value:unknown){return formatMoney(String(value??"0"),currency.value);}
function today(){return new Date().toISOString().slice(0,10);}
async function load(){
 if(!supabase){error.value=configurationError()||"Supabase is not configured.";loading.value=false;return;}
 loading.value=true;error.value="";rows.value=[];accounts.value=[];metrics.value=null;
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
  if(page.value==="dashboard"){
   const results=await Promise.all([supabase.rpc("financial_summary_exact",{p_org:orgId,p_from:"0001-01-01",p_to:today(),p_as_of:today()}),supabase.from("journal_entries").select("id,entry_no,entry_date,description,status").eq("org_id",orgId).order("created_at",{ascending:false}).limit(8)]);
   if(results[0].error)throw results[0].error;if(results[1].error)throw results[1].error;
   metrics.value=results[0].data?.[0]||null;rows.value=results[1].data||[];
  }else if(page.value==="accounts"||page.value==="journal-new"){
   const r=await supabase.from("accounts").select("id,code,name,type,normal_balance,is_active,reporting_class").eq("org_id",orgId).order("code");
   if(r.error)throw r.error;accounts.value=r.data||[];rows.value=accounts.value;
  }else if(page.value==="journal-entries"||page.value==="approvals"){
   let q=supabase.from("journal_entries").select("id,entry_no,entry_date,description,status,created_by,approved_by").eq("org_id",orgId).order("created_at",{ascending:false}).limit(200);
   if(page.value==="approvals")q=q.in("status",["draft","submitted","pending_approval","approved"]);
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
  }else if(page.value==="invoices"||page.value==="suppliers"||page.value==="customers"||page.value==="payments"){
   const table=page.value==="invoices"?"financial_documents":page.value==="payments"?"financial_document_payments":"financial_parties";
   let q=supabase.from(table).select("*").eq("org_id",orgId).order("created_at",{ascending:false}).limit(100);
   if(page.value==="invoices")q=q.eq("document_type","invoice");if(page.value==="suppliers")q=q.eq("party_type","supplier");if(page.value==="customers")q=q.eq("party_type","customer");
   const r=await q;if(r.error)throw r.error;rows.value=r.data||[];
  }else if(page.value==="budgets"){
   const r=await supabase.from("budgets").select("id,name,start_date,end_date,status,created_at").eq("org_id",orgId).order("created_at",{ascending:false});if(r.error)throw r.error;rows.value=r.data||[];
  }else if(page.value==="projects"||page.value==="departments"){
   const r=await supabase.from(page.value).select("*").eq("org_id",orgId).order("code");if(r.error)throw r.error;rows.value=r.data||[];
  }else{notice.value="This module is being ported from the legacy interface. No sample financial data is displayed.";}
 }catch(e){error.value=e instanceof Error?e.message:"Unable to load this workspace.";}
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
   <nav v-for="group in nav" :key="group.group" class="nav-group"><p>{{group.group}}</p><RouterLink v-for="link in group.links" :key="link[1]" :to="link[1]" :class="{active:route.path===link[1]}">{{link[0]}}</RouterLink></nav>
   <div class="sidebar-bottom"><span class="user-email">{{userEmail}}</span><button class="nav-button" @click="signOut">Sign out</button></div>
  </aside>
  <main class="main-area">
   <header class="topbar"><div><span class="muted small">Workspace / </span><strong>{{title}}</strong></div><span class="user-chip">{{userEmail}}</span></header>
   <div class="content">
    <div class="page-heading"><div><p class="eyebrow">{{org?.name||"WORKSPACE SETUP"}}</p><h1>{{title}}</h1><p class="muted">Accounting and financial operations workspace.</p></div><RouterLink v-if="page==='journal-entries'" class="primary button-link" to="/journal-entries/new">New journal entry</RouterLink></div>
    <div v-if="error" class="alert error" role="alert">{{error}}</div><div v-if="notice" class="alert info">{{notice}}</div>
    <section v-if="loading" class="panel">Loading secure workspace…</section>
    <section v-else-if="!org" class="panel setup-panel"><h2>Create your organization</h2><p class="muted">The secured database function creates the organization, owner membership and starter chart of accounts.</p><form class="form-grid" @submit.prevent="createOrg"><label>Organization name<input v-model="orgName" required /></label><label>Your name<input v-model="ownerName" required /></label><button class="primary" :disabled="creating">{{creating?"Creating…":"Create organization"}}</button></form></section>
    <template v-else-if="page==='dashboard'">
     <div class="metric-grid"><article class="metric"><span>Total income</span><strong>{{fmt(metrics?.income)}}</strong></article><article class="metric"><span>Total expenses</span><strong>{{fmt(metrics?.expenses)}}</strong></article><article class="metric"><span>Net result</span><strong>{{fmt(metrics?.profit)}}</strong></article><article class="metric"><span>Cash balance</span><strong>{{fmt(metrics?.cash_balance)}}</strong></article></div>
     <section class="panel"><div class="panel-heading"><h2>Recent journal entries</h2><RouterLink to="/journal-entries">View all</RouterLink></div><DataTable v-if="rows.length" :rows="rows" :columns="[['entry_no','Entry'],['entry_date','Date'],['description','Description'],['status','Status']]"/><p v-else class="empty">No journal entries yet. Create an entry to begin recording activity.</p></section>
    </template>
    <template v-else-if="page==='journal-new'">
     <section class="panel"><h2>Create journal draft</h2><p class="muted">The database validates organization access, account activity, balanced totals and period status.</p>
      <form class="form-grid" @submit.prevent="createDraft"><label>Entry date<input v-model="entryDate" type="date" required /></label><label>Description<input v-model="entryDescription" required maxlength="500" /></label>
       <label>Debit account<select v-model="debitAccount" required><option value="">Choose account</option><option v-for="a in accounts.filter(a=>a.is_active)" :key="a.id" :value="a.id">{{a.code}} · {{a.name}}</option></select></label>
       <label>Credit account<select v-model="creditAccount" required><option value="">Choose account</option><option v-for="a in accounts.filter(a=>a.is_active)" :key="a.id" :value="a.id">{{a.code}} · {{a.name}}</option></select></label>
       <label>Amount<input v-model="amount" inputmode="decimal" pattern="(?:0|[1-9][0-9]*)(?:\.[0-9]{1,4})?" required /></label><button class="primary">Save draft</button>
      </form>
     </section>
    </template>
    <template v-else-if="page==='approvals'">
     <section class="panel"><h2>Maker-checker workflow</h2><p class="muted">The database enforces separation of duties. A user cannot approve their own entry.</p>
      <div v-for="r in rows" :key="r.id" class="workflow-row"><div><strong>{{r.entry_no||"Draft"}} · {{r.description}}</strong><p class="muted small">{{r.entry_date}} · {{r.status}}</p></div><div class="action-row">
       <button v-if="r.status==='draft'&&r.created_by===userId" class="secondary" @click="workflowAction(r.id,'submit_journal_entry')">Submit</button>
       <button v-if="r.status==='submitted'" class="secondary" @click="workflowAction(r.id,'queue_journal_entry')">Queue</button>
       <button v-if="r.status==='pending_approval'&&r.created_by!==userId" class="secondary" @click="workflowAction(r.id,'approve_journal_entry')">Approve</button>
       <button v-if="r.status==='pending_approval'&&r.created_by!==userId" class="danger-button" @click="workflowAction(r.id,'reject_journal_entry')">Reject</button>
       <button v-if="r.status==='approved'" class="primary" @click="workflowAction(r.id,'post_journal_entry')">Post</button>
      </div></div><p v-if="!rows.length" class="empty">No items awaiting review.</p>
     </section>
    </template>
    <section v-else-if="rows.length" class="panel"><DataTable :rows="rows" :columns="columns"/></section>
    <section v-else-if="['journal-entries','accounts','ledger','trial-balance','periods','audit-logs'].includes(page)" class="panel"><p class="empty">No records found for this organization.</p></section>
    <section v-else class="panel"><h2>{{title}} is being migrated</h2><p class="muted">{{notice||"This module will be enabled after its Vue workflows and data validation are ported. Existing Supabase records and RLS rules are not changed."}}</p></section>
   </div>
  </main>
 </div>
</template>    <template v-else-if="page==='tax' && org"><TaxView :org-id="org.id" :currency="currency" /></template>

