<script setup lang="ts">
import { computed, onMounted, ref, watch } from "vue";
import { useRouter } from "vue-router";
import { supabase } from "../lib/vue-supabase";
import { formatMoney, sumDecimals } from "../lib/utils";
import { parseBankStatementCsv, type BankStatementCsvRow } from "../lib/bank-statement-csv";
type Account={id:string;code:string;name:string;type:string;reporting_class:string|null;is_active:boolean};
type StatementImport={id:string;account_id:string;file_name:string;statement_start_date:string;statement_end_date:string;opening_balance:string;closing_balance:string;created_at:string};
type StatementRow={id:string;import_id:string;account_id:string;row_number:number;transaction_date:string;description:string;reference:string|null;amount:string;matched_journal_line_id:string|null};
type Candidate={journal_line_id:string;account_id:string;entry_no:string;entry_date:string;description:string;memo:string|null;amount:string;matched_statement_row_id:string|null};
const props=defineProps<{orgId:string;currency:string;role:string}>();
const router=useRouter();
const accounts=ref<Account[]>([]);const entries=ref<any[]>([]);const imports=ref<StatementImport[]>([]);const statementRows=ref<StatementRow[]>([]);const candidates=ref<Candidate[]>([]);const reports=ref<Record<string,any>>({});
const loading=ref(true);const busy=ref(false);const error=ref("");const notice=ref("");
const date=ref(new Date().toISOString().slice(0,10));const description=ref("");const reference=ref("");const amount=ref("");const kind=ref<"bank_deposit"|"bank_withdrawal"|"bank_transfer">("bank_deposit");const source=ref("");const destination=ref("");const offset=ref("");
const file=ref<File|null>(null);const csvRows=ref<BankStatementCsvRow[]>([]);const importAccount=ref("");const startDate=ref("");const endDate=ref("");const opening=ref("");const closing=ref("");
const canManage=computed(()=>["owner","administrator","accountant","finance_manager"].includes(props.role));
const cashAccounts=computed(()=>accounts.value.filter(a=>a.is_active&&a.type==="asset"&&(a.reporting_class==="cash"||a.reporting_class==="bank")));
const offsetAccounts=computed(()=>accounts.value.filter(a=>a.is_active&&!(a.type==="asset"&&(a.reporting_class==="cash"||a.reporting_class==="bank"))));
function money(v:string){return formatMoney(v,props.currency);}
function validAmount(v:string){return /^(?:0|[1-9]\d{0,15})(?:\.\d{1,4})?$/.test(v)&&/[1-9]/.test(v);}
async function load(){
 if(!supabase)return;const client=supabase;loading.value=true;error.value="";
 try{
  const [a,e,i]=await Promise.all([
   client.from("accounts").select("id,code,name,type,reporting_class,is_active").eq("org_id",props.orgId).order("code"),
   client.from("journal_entries").select("id,entry_no,entry_date,description,reference,status,entry_kind").eq("org_id",props.orgId).in("entry_kind",["bank_transfer","bank_deposit","bank_withdrawal"]).order("created_at",{ascending:false}).limit(100),
   client.from("bank_statement_imports").select("id,account_id,file_name,statement_start_date,statement_end_date,opening_balance,closing_balance,created_at").eq("org_id",props.orgId).order("created_at",{ascending:false}).limit(20)
  ]);
  if(a.error)throw a.error;if(e.error)throw e.error;if(i.error)throw i.error;accounts.value=(a.data||[]) as Account[];entries.value=e.data||[];imports.value=(i.data||[]) as StatementImport[];
  const ids=imports.value.map(x=>x.id);
  const [rows,cands]=await Promise.all([
   ids.length?client.from("bank_statement_rows_exact").select("id,import_id,account_id,row_number,transaction_date,description,reference,amount,matched_journal_line_id").eq("org_id",props.orgId).in("import_id",ids).order("transaction_date",{ascending:false}):Promise.resolve({data:[],error:null}),
   ids.length?client.from("bank_reconciliation_candidates").select("journal_line_id,account_id,entry_no,entry_date,description,memo,amount,matched_statement_row_id").eq("org_id",props.orgId):Promise.resolve({data:[],error:null})
  ]);
  if(rows.error)throw rows.error;if(cands.error)throw cands.error;statementRows.value=(rows.data||[]) as StatementRow[];candidates.value=(cands.data||[]) as Candidate[];
  const result=await Promise.all(imports.value.map(async x=>{const r=await client.rpc("bank_reconciliation_report_exact",{p_import:x.id});return [x.id,r.error?{error:r.error.message}:r.data?.[0]||null] as const;}));
  reports.value=Object.fromEntries(result);
 }catch(e){error.value=e instanceof Error?e.message:"Unable to load banking records.";}finally{loading.value=false;}
}
async function createMovement(){
 if(!supabase)return;error.value="";notice.value="";
 if(!validAmount(amount.value)||!description.value.trim()||!source.value){error.value="Enter a valid amount, description and account.";return;}
 if(kind.value==="bank_transfer"&&(!destination.value||destination.value===source.value)){error.value="Choose two different cash or bank accounts.";return;}
 if(kind.value!=="bank_transfer"&&!offset.value){error.value="Choose an offset account.";return;}
 busy.value=true;
 try{
  const lines=kind.value==="bank_transfer"?[{account_id:destination.value,debit:amount.value,credit:0,memo:"Transfer received"},{account_id:source.value,debit:0,credit:amount.value,memo:"Transfer sent"}]:kind.value==="bank_deposit"?[{account_id:source.value,debit:amount.value,credit:0,memo:null},{account_id:offset.value,debit:0,credit:amount.value,memo:null}]:[{account_id:offset.value,debit:amount.value,credit:0,memo:null},{account_id:source.value,debit:0,credit:amount.value,memo:null}];
  const r=await supabase.rpc("create_journal_entry_draft",{p_org:props.orgId,p_entry_date:date.value,p_reference:reference.value.trim()||null,p_description:description.value.trim(),p_currency:props.currency,p_exchange_rate:1,p_entry_kind:kind.value,p_lines:lines});
  if(r.error)throw r.error;await router.push("/journal-entries/"+String(r.data));
 }catch(e){error.value=e instanceof Error?e.message:"Could not create the banking draft.";}finally{busy.value=false;}
}
async function chooseFile(f?:File){
 file.value=f||null;csvRows.value=[];error.value="";notice.value="";
 if(!f)return;
 if(!f.name.toLowerCase().endsWith(".csv")){error.value="Choose a CSV file.";return;}
 try{csvRows.value=parseBankStatementCsv(await f.text());notice.value=csvRows.value.length+" rows parsed and ready to import.";}catch(e){error.value=e instanceof Error?e.message:"Could not parse CSV.";}
}
async function importStatement(){
 if(!supabase||!file.value)return;error.value="";notice.value="";
 if(!importAccount.value||!startDate.value||!endDate.value||startDate.value>endDate.value||!validAmount(opening.value)&&!/^0(?:\.\d{1,4})?$/.test(opening.value)||!validAmount(closing.value)&&!/^0(?:\.\d{1,4})?$/.test(closing.value)||!csvRows.value.length){error.value="Complete the account, date range, opening/closing balances and valid CSV.";return;}
 if(csvRows.value.some(r=>r.date<startDate.value||r.date>endDate.value)){error.value="Every CSV transaction must fall inside the selected statement date range.";return;}
 busy.value=true;
 try{const r=await supabase.rpc("import_bank_statement",{p_org:props.orgId,p_account:importAccount.value,p_file_name:file.value.name,p_start_date:startDate.value,p_end_date:endDate.value,p_opening_balance:opening.value,p_closing_balance:closing.value,p_rows:csvRows.value.map(x=>({date:x.date,description:x.description,reference:x.reference,amount:x.amount}))});if(r.error)throw r.error;notice.value="Statement imported.";file.value=null;csvRows.value=[];await load();}
 catch(e){error.value=e instanceof Error?e.message:"Statement import failed.";}finally{busy.value=false;}
}
async function match(row:StatementRow,lineId:string){
 if(!supabase)return;busy.value=true;error.value="";notice.value="";
 try{const r=await supabase.rpc("match_bank_statement_row",{p_row:row.id,p_journal_line:lineId||null});if(r.error)throw r.error;notice.value="Statement match updated.";await load();}
 catch(e){error.value=e instanceof Error?e.message:"Unable to update statement match.";}finally{busy.value=false;}
}
function choices(row:StatementRow){return candidates.value.filter(c=>c.account_id===row.account_id&&sumDecimals([c.amount])===sumDecimals([row.amount])&&(!c.matched_statement_row_id||c.matched_statement_row_id===row.id));}
onMounted(load);watch(()=>[props.orgId,props.role],load);
</script>
<template>
 <section class="panel">
  <h2>Cash and bank transactions</h2><p class="muted small">Deposits, withdrawals and internal transfers create unposted journals; they never bypass maker-checker approval.</p>
  <form class="form-grid" @submit.prevent="createMovement">
   <label>Transaction type<select v-model="kind"><option value="bank_deposit">Deposit</option><option value="bank_withdrawal">Withdrawal</option><option value="bank_transfer">Internal transfer</option></select></label>
   <label>Date<input v-model="date" type="date" required></label><label>Amount ({{currency}})<input v-model="amount" inputmode="decimal" required></label>
   <label class="wide">Description<input v-model="description" required minlength="2" maxlength="500"></label><label>Reference (optional)<input v-model="reference" maxlength="120"></label>
   <label>{{kind==="bank_withdrawal"?"Paying":"Source"}} cash/bank account<select v-model="source" required><option value="">Select account</option><option v-for="a in cashAccounts" :key="a.id" :value="a.id">{{a.code}} · {{a.name}}</option></select></label>
   <label v-if="kind==='bank_transfer'">Destination cash/bank account<select v-model="destination" required><option value="">Select account</option><option v-for="a in cashAccounts.filter(x=>x.id!==source)" :key="a.id" :value="a.id">{{a.code}} · {{a.name}}</option></select></label>
   <label v-else>Offset account<select v-model="offset" required><option value="">Select account</option><option v-for="a in offsetAccounts" :key="a.id" :value="a.id">{{a.code}} · {{a.name}}</option></select></label>
   <button class="primary" :disabled="busy||!canManage||!cashAccounts.length">{{busy?"Saving…":"Create journal draft"}}</button>
  </form>
  <p v-if="!canManage" class="muted small">Your organization role is read-only for banking operations.</p>
 </section>
 <section class="panel"><h2>Banking journal history</h2><div v-if="loading" class="empty">Loading…</div><div v-else-if="!entries.length" class="empty">No bank deposits, withdrawals or transfers yet.</div><div v-else class="table-wrap"><table><thead><tr><th>Entry</th><th>Date</th><th>Description</th><th>Type</th><th>Status</th></tr></thead><tbody><tr v-for="e in entries" :key="e.id"><td><RouterLink :to="'/journal-entries/'+e.id">{{e.entry_no||"Draft"}}</RouterLink></td><td>{{e.entry_date}}</td><td>{{e.description}}</td><td>{{e.entry_kind.replaceAll("bank_","")}}</td><td>{{e.status}}</td></tr></tbody></table></div></section>
 <section class="panel">
  <h2>Import bank statement (CSV)</h2><p class="muted small">CSV headers: date, description, amount; optional reference. Dates must be YYYY-MM-DD. Amounts are signed from the account's perspective. Maximum 5,000 rows and 2 MB.</p>
  <form class="form-grid" @submit.prevent="importStatement">
   <label>Cash/bank account<select v-model="importAccount" required><option value="">Select account</option><option v-for="a in cashAccounts" :key="a.id" :value="a.id">{{a.code}} · {{a.name}}</option></select></label>
   <label>Statement start<input v-model="startDate" type="date" required></label><label>Statement end<input v-model="endDate" type="date" required></label>
   <label>Opening balance<input v-model="opening" inputmode="decimal" required></label><label>Closing balance<input v-model="closing" inputmode="decimal" required></label>
   <label class="wide">Statement CSV<input type="file" accept=".csv,text/csv" @change="chooseFile(($event.target as HTMLInputElement).files?.[0])"></label>
   <button class="primary" :disabled="busy||!canManage||!csvRows.length">{{busy?"Importing…":"Import statement"}}</button>
  </form>
  <p v-if="csvRows.length" class="muted small">Preview: {{csvRows.length}} parsed rows. First row: {{csvRows[0].date}} · {{csvRows[0].description}} · {{csvRows[0].amount}}</p>
 </section>
 <section class="panel">
  <h2>Statement reconciliation</h2><div v-if="!imports.length" class="empty">No statements imported yet.</div>
  <article v-for="imp in imports" :key="imp.id" class="panel" style="margin-top:12px">
   <div class="panel-heading"><div><h3>{{imp.file_name}}</h3><p class="muted small">{{accounts.find(a=>a.id===imp.account_id)?.name||"Bank account"}} · {{imp.statement_start_date}} to {{imp.statement_end_date}}</p></div><span class="muted small">{{statementRows.filter(r=>r.import_id===imp.id&&r.matched_journal_line_id).length}} / {{statementRows.filter(r=>r.import_id===imp.id).length}} matched</span></div>
   <p v-if="reports[imp.id]?.error" class="alert error">{{reports[imp.id].error}}</p>
   <p v-else-if="reports[imp.id]" class="muted small">Opening difference: {{money(reports[imp.id].opening_difference)}} · Closing difference: {{money(reports[imp.id].closing_difference)}} · Activity difference: {{money(reports[imp.id].unmatched_activity_difference)}} · {{reports[imp.id].is_reconciled?"Reconciled":"Differences remain"}}</p>
   <div v-for="row in statementRows.filter(r=>r.import_id===imp.id)" :key="row.id" class="workflow-row">
    <div><strong>{{row.transaction_date}} · {{row.description}}</strong><p class="muted small">{{money(row.amount)}} {{row.reference||""}}</p></div>
    <select :value="row.matched_journal_line_id||''" :disabled="busy||!canManage" @change="match(row,($event.target as HTMLSelectElement).value)"><option value="">Unmatched — select exact ledger line</option><option v-for="candidate in choices(row)" :key="candidate.journal_line_id" :value="candidate.journal_line_id">{{candidate.entry_no}} · {{candidate.entry_date}} · {{candidate.description}} · {{money(candidate.amount)}}</option></select>
   </div>
  </article>
 </section>
 <p v-if="error" class="alert error" role="alert">{{error}}</p><p v-if="notice" class="alert info" role="status">{{notice}}</p>
</template>
