<script setup lang="ts">
import { computed, onMounted, ref, watch } from "vue";
import { supabase } from "../lib/vue-supabase";
import { formatMoney } from "../lib/utils";

type ReportRow = Record<string, unknown>;
const props = defineProps<{ orgId: string; currency: string; mode: "statements" | "cash-flow" | "ratios" }>();
const today = new Date().toISOString().slice(0, 10);
const from = ref("");
const to = ref(today);
const loading = ref(false);
const error = ref("");
const pnl = ref<ReportRow[]>([]);
const balance = ref<ReportRow[]>([]);
const equity = ref<ReportRow[]>([]);
const cashFlow = ref<ReportRow[]>([]);
const ratios = ref<ReportRow[]>([]);
const summary = ref<ReportRow|null>(null);
const title = computed(() => props.mode === "cash-flow" ? "Cash flow statement" : props.mode === "ratios" ? "Financial ratios" : "Financial statements");
const sections: Record<string,string> = { operating:"Operating activities", investing:"Investing activities", financing:"Financing activities", unclassified:"Unclassified activities", net_change:"Net change in cash", opening_cash:"Opening cash", closing_cash:"Closing cash", ledger_cash_movement:"Ledger cash movement", reconciliation_difference:"Reconciliation difference" };
function money(v:unknown){ return formatMoney(String(v ?? "0"), props.currency); }
async function load(){
 if(!supabase)return;
 loading.value=true; error.value="";
 try {
  if(!from.value){const settings=await supabase.from("organizations").select("fy_start_month").eq("id",props.orgId).single();const month=settings.data?.fy_start_month??1;const year=Number(today.slice(0,4))-(Number(today.slice(5,7))<month?1:0);from.value=year+"-"+String(month).padStart(2,"0")+"-01";}
  if(props.mode==="statements"){
   const [p,b,s,e]=await Promise.all([
    supabase.rpc("profit_and_loss_exact",{p_org:props.orgId,p_from:from.value,p_to:to.value}),
    supabase.rpc("balance_sheet_exact",{p_org:props.orgId,p_as_of:to.value}),
    supabase.rpc("financial_summary_exact",{p_org:props.orgId,p_from:from.value,p_to:to.value,p_as_of:to.value}),
    supabase.rpc("statement_of_changes_in_equity_exact",{p_org:props.orgId,p_from:from.value,p_to:to.value})
   ]);
   if(p.error)throw p.error;if(b.error)throw b.error;if(s.error)throw s.error;
   pnl.value=(p.data||[]) as ReportRow[];balance.value=(b.data||[]) as ReportRow[];summary.value=(s.data?.[0]||null) as ReportRow|null;equity.value=(e.data||[]) as ReportRow[];
   if(e.error)error.value="Equity movement report is unavailable: "+e.error.message;
  }else if(props.mode==="cash-flow"){
   const r=await supabase.rpc("cash_flow_statement_exact",{p_org:props.orgId,p_from:from.value,p_to:to.value});if(r.error)throw r.error;cashFlow.value=(r.data||[]) as ReportRow[];
  }else{
   const r=await supabase.rpc("financial_ratios_exact",{p_org:props.orgId,p_from:from.value,p_to:to.value,p_as_of:to.value});if(r.error)throw r.error;ratios.value=(r.data||[]) as ReportRow[];
  }
 }catch(e){error.value=e instanceof Error?e.message:"Unable to load this financial report.";}
 finally{loading.value=false;}
}
onMounted(load);watch(()=>[props.orgId,props.mode],load);
const total = (key:string) => String(summary.value?.[key] ?? "0");
</script>
<template>
 <section class="panel">
  <div class="form-grid" style="grid-template-columns:repeat(auto-fit,minmax(180px,1fr));align-items:end">
   <label>From<input v-model="from" type="date" :max="to"></label>
   <label>To<input v-model="to" type="date" :min="from"></label>
   <button class="primary" :disabled="loading || from>to" @click="load">{{loading?"Loading…":"Run report"}}</button>
  </div>
  <p class="muted small" style="margin-top:10px">Reports use posted ledger activity. Period movement covers {{from}} to {{to}}; balance-sheet values are as of {{to}}.</p>
 </section>
 <section v-if="loading" class="panel">Loading report data…</section>
 <section v-else-if="error" class="panel alert error" role="alert">{{error}}</section>
 <template v-else-if="mode==='statements'">
  <div class="metric-grid">
   <article class="metric"><span>Assets</span><strong>{{money(total("assets"))}}</strong></article>
   <article class="metric"><span>Liabilities</span><strong>{{money(total("liabilities"))}}</strong></article>
   <article class="metric"><span>Equity</span><strong>{{money(total("equity"))}}</strong></article>
   <article class="metric"><span>Net result</span><strong>{{money(total("profit"))}}</strong></article>
  </div>
  <section class="panel"><h2>Profit and loss</h2><div class="table-wrap"><table><thead><tr><th>Code</th><th>Account</th><th>Type</th><th>Amount</th></tr></thead><tbody><tr v-for="(r,i) in pnl" :key="i"><td>{{r.code}}</td><td>{{r.name}}</td><td>{{r.type}}</td><td>{{money(r.amount)}}</td></tr></tbody></table></div><p v-if="!pnl.length" class="empty">No posted income or expense activity in this period.</p></section>
  <section class="panel"><h2>Balance sheet</h2><div class="table-wrap"><table><thead><tr><th>Section</th><th>Code</th><th>Account</th><th>Balance</th></tr></thead><tbody><tr v-for="(r,i) in balance" :key="i"><td>{{r.section}}</td><td>{{r.code}}</td><td>{{r.name}}</td><td>{{money(r.balance)}}</td></tr></tbody></table></div><p v-if="!balance.length" class="empty">No posted balance sheet activity.</p></section>
  <section class="panel"><h2>Statement of changes in equity</h2><div class="table-wrap"><table><thead><tr><th>Code</th><th>Account</th><th>Opening</th><th>Movement</th><th>Closing</th></tr></thead><tbody><tr v-for="(r,i) in equity" :key="i"><td>{{r.code||"—"}}</td><td>{{r.name}}</td><td>{{money(r.opening_balance)}}</td><td>{{money(r.period_movement)}}</td><td>{{money(r.closing_balance)}}</td></tr></tbody></table></div><p v-if="!equity.length" class="empty">No equity movement available.</p></section>
 </template>
 <section v-else-if="mode==='cash-flow'" class="panel">
  <h2>Cash flow detail</h2><div class="table-wrap"><table><thead><tr><th>Section</th><th>Amount</th></tr></thead><tbody><tr v-for="(r,i) in cashFlow" :key="i"><td>{{sections[String(r.section)]||r.section}}</td><td>{{money(r.amount)}}</td></tr></tbody></table></div><p v-if="!cashFlow.length" class="empty">No posted cash activity in this period.</p>
  <p class="muted small">Unclassified activity and reconciliation differences remain visible; review account cash-flow classifications before relying on the report.</p>
 </section>
 <section v-else class="panel">
  <h2>Financial ratios</h2><div class="table-wrap"><table><thead><tr><th>Ratio</th><th>Value</th><th>Numerator</th><th>Denominator</th></tr></thead><tbody><tr v-for="(r,i) in ratios" :key="i"><td>{{r.label}}</td><td>{{r.value===null?"N/A":String(r.value)+" "+String(r.unit||"")}}</td><td>{{r.numerator}}</td><td>{{r.denominator}}</td></tr></tbody></table></div><p v-if="!ratios.length" class="empty">No posted activity is available for this period.</p>
  <p class="muted small">A zero denominator is reported as N/A. Ratios are management indicators and should be reviewed against your accounting policy.</p>
 </section>
</template>
