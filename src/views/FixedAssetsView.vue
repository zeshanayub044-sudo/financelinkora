<script setup lang="ts">
import { computed, onMounted, ref, watch } from "vue";
import { useRouter } from "vue-router";
import { supabase } from "../lib/vue-supabase";
import { formatMoney } from "../lib/utils";
type Account={id:string;code:string;name:string;type:string;reporting_class:string|null;normal_balance:string;is_active:boolean};
type Asset={id:string;asset_code:string;name:string;description:string|null;acquisition_date:string;in_service_date:string;cost:string;residual_value:string;useful_life_months:number;asset_account_code:string;accumulated_depreciation_account_code:string;depreciation_expense_account_code:string;acquisition_entry_id:string;status:string;accumulated_depreciation:string;net_book_value:string};
type Entry={id:string;entry_no:string|null;entry_date:string;description:string};
type DepRun={id:string;period_start:string;period_end:string;status:string;journal_entry_id:string|null;created_at:string};
const props=defineProps<{orgId:string;currency:string;role:string}>();
const router=useRouter();const assets=ref<Asset[]>([]);const accounts=ref<Account[]>([]);const entries=ref<Entry[]>([]);const runs=ref<DepRun[]>([]);
const loading=ref(true);const busy=ref(false);const error=ref("");const notice=ref("");
const canManage=computed(()=>["owner","administrator","accountant","finance_manager"].includes(props.role));
const fixedAccounts=computed(()=>accounts.value.filter(a=>a.is_active&&a.type==="asset"&&a.reporting_class===null&&a.normal_balance==="debit"));
const accumulatedAccounts=computed(()=>accounts.value.filter(a=>a.is_active&&a.type==="asset"&&a.reporting_class==="accumulated_depreciation"));
const expenseAccounts=computed(()=>accounts.value.filter(a=>a.is_active&&a.type==="expense"));
const cashAccounts=computed(()=>accounts.value.filter(a=>a.is_active&&a.type==="asset"&&(a.reporting_class==="cash"||a.reporting_class==="bank")));
const revenueAccounts=computed(()=>accounts.value.filter(a=>a.is_active&&a.type==="revenue"));
const code=ref("");const name=ref("");const description=ref("");const acquisitionDate=ref("");const inServiceDate=ref("");const cost=ref("");const residual=ref("0");const life=ref("36");const assetAccount=ref("");const accumulatedAccount=ref("");const expenseAccount=ref("");const acquisitionEntry=ref("");
const depreciationDate=ref(new Date(new Date().getFullYear(),new Date().getMonth()+1,0).toISOString().slice(0,10));
const disposalProceeds=ref<Record<string,string>>({});const disposalDate=ref<Record<string,string>>({});const disposalCash=ref<Record<string,string>>({});const disposalGain=ref<Record<string,string>>({});const disposalLoss=ref<Record<string,string>>({});
function money(v:string){return formatMoney(v,props.currency);}
function decimalValid(v:string,zero=true){return (zero?/^(?:0|[1-9]\d{0,15})(?:\.\d{1,4})?$/:/^(?:0|[1-9]\d{0,15})(?:\.\d{1,4})?$/).test(v)&&(zero||/[1-9]/.test(v));}
function compare(a:string,b:string){const units=(v:string)=>{const [w="0",f=""]=v.split(".");return BigInt(w)*10000n+BigInt((f+"0000").slice(0,4));};const x=units(a),y=units(b);return x>y?1:x<y?-1:0;}
async function load(){
 if(!supabase)return;loading.value=true;error.value="";
 try{
  const [a,c,e,r]=await Promise.all([
   supabase.from("fixed_assets_exact").select("id,asset_code,name,description,acquisition_date,in_service_date,cost,residual_value,useful_life_months,asset_account_code,accumulated_depreciation_account_code,depreciation_expense_account_code,acquisition_entry_id,status,accumulated_depreciation,net_book_value").eq("org_id",props.orgId).order("asset_code"),
   supabase.from("accounts").select("id,code,name,type,reporting_class,normal_balance,is_active").eq("org_id",props.orgId).eq("is_active",true).order("code"),
   supabase.from("journal_entries").select("id,entry_no,entry_date,description").eq("org_id",props.orgId).eq("status","posted").eq("currency",props.currency).eq("exchange_rate",1).order("entry_date",{ascending:false}).limit(200),
   supabase.from("asset_depreciation_runs").select("id,period_start,period_end,status,journal_entry_id,created_at").eq("org_id",props.orgId).order("period_end",{ascending:false}).limit(36)
  ]);
  if(a.error)throw a.error;if(c.error)throw c.error;if(e.error)throw e.error;if(r.error)throw r.error;assets.value=(a.data||[]) as Asset[];accounts.value=(c.data||[]) as Account[];entries.value=(e.data||[]) as Entry[];runs.value=(r.data||[]) as DepRun[];
 }catch(e){error.value=e instanceof Error?e.message:"Unable to load fixed asset records.";}finally{loading.value=false;}
}
async function action(fn:()=>Promise<any>,message:string){if(!supabase)return;busy.value=true;error.value="";notice.value="";try{const r=await fn();if(r.error)throw r.error;notice.value=message;await load();}catch(e){error.value=e instanceof Error?e.message:"Fixed asset action failed.";}finally{busy.value=false;}}
async function registerAsset(){
 if(!code.value.trim()||!name.value.trim()||!acquisitionDate.value||!inServiceDate.value||acquisitionDate.value>inServiceDate.value||!decimalValid(cost.value,false)||!decimalValid(residual.value)||compare(cost.value,residual.value)<0||!/^\d+$/.test(life.value)||Number(life.value)<1||Number(life.value)>1200||!assetAccount.value||!accumulatedAccount.value||!expenseAccount.value||!acquisitionEntry.value){error.value="Complete all asset fields with valid dates, positive cost, residual value and account selections.";return;}
 await action(()=>supabase!.rpc("register_fixed_asset",{p_org:props.orgId,p_asset_code:code.value.trim(),p_name:name.value.trim(),p_description:description.value.trim()||null,p_acquisition_date:acquisitionDate.value,p_in_service_date:inServiceDate.value,p_cost:cost.value,p_residual_value:residual.value,p_useful_life_months:Number(life.value),p_asset_account:assetAccount.value,p_accumulated_depreciation_account:accumulatedAccount.value,p_depreciation_expense_account:expenseAccount.value,p_acquisition_entry:acquisitionEntry.value}),"Asset registered against its posted acquisition journal.");
}
async function depreciation(){if(!depreciationDate.value){error.value="Choose a depreciation month end.";return;}if(!supabase)return;busy.value=true;error.value="";try{const r=await supabase.rpc("create_fixed_asset_depreciation_draft",{p_org:props.orgId,p_period_end:depreciationDate.value});if(r.error)throw r.error;await router.push("/journal-entries/"+String(r.data));}catch(e){error.value=e instanceof Error?e.message:"Unable to prepare depreciation journal.";}finally{busy.value=false;}}
function disposalResult(asset:Asset){const p=disposalProceeds.value[asset.id]??"0";if(!decimalValid(p))return {valid:false,gain:false,loss:false,hasProceeds:false};const cmp=compare(p,asset.net_book_value);return {valid:true,gain:cmp>0,loss:cmp<0,hasProceeds:compare(p,"0")>0};}
async function dispose(asset:Asset){
 if(!supabase)return;const result=disposalResult(asset);const p=disposalProceeds.value[asset.id]??"0";const d=disposalDate.value[asset.id]??"";
 if(!result.valid||!d||(result.hasProceeds&&!disposalCash.value[asset.id])||(result.gain&&!disposalGain.value[asset.id])||(result.loss&&!disposalLoss.value[asset.id])){error.value="Complete the disposal date, valid proceeds and required accounts.";return;}
 busy.value=true;error.value="";
 try{const r=await supabase.rpc("create_fixed_asset_disposal_draft",{p_org:props.orgId,p_asset:asset.id,p_disposal_date:d,p_proceeds:p,p_proceeds_account:result.hasProceeds?disposalCash.value[asset.id]:null,p_gain_account:result.gain?disposalGain.value[asset.id]:null,p_loss_account:result.loss?disposalLoss.value[asset.id]:null});if(r.error)throw r.error;await router.push("/journal-entries/"+String(r.data));}
 catch(e){error.value=e instanceof Error?e.message:"Unable to create the disposal journal.";}finally{busy.value=false;}
}
onMounted(load);watch(()=>[props.orgId,props.role],load);
</script>
<template>
 <section v-if="canManage" class="panel"><h2>Register acquired asset</h2><p class="muted small">Requires a posted base-currency acquisition journal with an exact debit to the selected fixed asset account. Register each asset amount only once.</p>
  <form class="form-grid" @submit.prevent="registerAsset">
   <label>Asset code<input v-model="code" required maxlength="40"></label><label>Asset name<input v-model="name" required minlength="2" maxlength="200"></label><label class="wide">Description<input v-model="description" maxlength="1000"></label>
   <label>Posted acquisition journal<select v-model="acquisitionEntry" required><option value="">Select posted entry</option><option v-for="e in entries" :key="e.id" :value="e.id">{{e.entry_no||e.id.slice(0,8)}} · {{e.entry_date}} · {{e.description}}</option></select></label>
   <label>Acquisition date<input v-model="acquisitionDate" type="date" required></label><label>In-service date<input v-model="inServiceDate" type="date" required></label><label>Cost ({{currency}})<input v-model="cost" inputmode="decimal" required></label><label>Residual value<input v-model="residual" inputmode="decimal" required></label><label>Useful life (months)<input v-model="life" type="number" min="1" max="1200" required></label>
   <label>Fixed asset account<select v-model="assetAccount" required><option value="">Select account</option><option v-for="a in fixedAccounts" :key="a.id" :value="a.id">{{a.code}} · {{a.name}}</option></select></label>
   <label>Accumulated depreciation account<select v-model="accumulatedAccount" required><option value="">Select account</option><option v-for="a in accumulatedAccounts" :key="a.id" :value="a.id">{{a.code}} · {{a.name}}</option></select></label>
   <label>Depreciation expense account<select v-model="expenseAccount" required><option value="">Select account</option><option v-for="a in expenseAccounts" :key="a.id" :value="a.id">{{a.code}} · {{a.name}}</option></select></label>
   <button class="primary" :disabled="busy||!entries.length||!fixedAccounts.length||!accumulatedAccounts.length||!expenseAccounts.length">Register asset</button>
  </form>
 </section>
 <section v-if="canManage" class="panel"><h2>Monthly depreciation</h2><p class="muted small">Prepares an unposted journal for eligible assets. Prior monthly periods must be posted in order.</p><form class="action-row" @submit.prevent="depreciation"><label>Month end<input v-model="depreciationDate" type="date" required></label><button class="primary" :disabled="busy">Prepare depreciation journal</button></form></section>
 <section class="panel"><h2>Asset register</h2><div v-if="loading" class="empty">Loading…</div><div v-else-if="!assets.length" class="empty">No fixed assets registered.</div><div v-else class="table-wrap"><table><thead><tr><th>Code</th><th>Asset</th><th>Acquired</th><th>Cost</th><th>Accumulated depreciation</th><th>Net book value</th><th>Life</th><th>Status</th></tr></thead><tbody><tr v-for="a in assets" :key="a.id"><td>{{a.asset_code}}</td><td>{{a.name}}</td><td>{{a.acquisition_date}}</td><td>{{money(a.cost)}}</td><td>{{money(a.accumulated_depreciation)}}</td><td>{{money(a.net_book_value)}}</td><td>{{a.useful_life_months}} mo.</td><td>{{a.status}}</td></tr></tbody></table></div></section>
 <section v-if="canManage&&assets.some(a=>a.status==='active')" class="panel"><h2>Dispose an asset</h2><p class="muted small">Disposal removes asset cost and accumulated depreciation, records proceeds and recognizes gain or loss through a journal draft.</p>
  <article v-for="a in assets.filter(a=>a.status==='active')" :key="a.id" class="panel" style="margin-top:12px"><h3>{{a.asset_code}} · {{a.name}} · Carrying value {{money(a.net_book_value)}}</h3>
   <div class="form-grid"><label>Disposal date<input v-model="disposalDate[a.id]" type="date" required></label><label>Proceeds<input v-model="disposalProceeds[a.id]" inputmode="decimal" placeholder="0.00" required></label>
    <label v-if="disposalResult(a).hasProceeds">Receiving cash/bank account<select v-model="disposalCash[a.id]"><option value="">Select account</option><option v-for="x in cashAccounts" :key="x.id" :value="x.id">{{x.code}} · {{x.name}}</option></select></label>
    <label v-if="disposalResult(a).gain">Gain account<select v-model="disposalGain[a.id]"><option value="">Select account</option><option v-for="x in revenueAccounts" :key="x.id" :value="x.id">{{x.code}} · {{x.name}}</option></select></label>
    <label v-if="disposalResult(a).loss">Loss account<select v-model="disposalLoss[a.id]"><option value="">Select account</option><option v-for="x in expenseAccounts" :key="x.id" :value="x.id">{{x.code}} · {{x.name}}</option></select></label>
   </div><p class="muted small">Depreciation through the disposal date must already be posted. Asset remains active until the disposal journal posts.</p><button class="primary" :disabled="busy" @click="dispose(a)">Submit disposal draft</button>
  </article>
 </section>
 <section class="panel"><h2>Depreciation history</h2><div v-if="!runs.length" class="empty">No depreciation runs yet.</div><div v-else class="table-wrap"><table><thead><tr><th>Period</th><th>Status</th><th>Journal</th><th>Created</th></tr></thead><tbody><tr v-for="r in runs" :key="r.id"><td>{{r.period_start}} – {{r.period_end}}</td><td>{{r.status}}</td><td><RouterLink v-if="r.journal_entry_id" :to="'/journal-entries/'+r.journal_entry_id">Open journal</RouterLink><span v-else>—</span></td><td>{{new Date(r.created_at).toLocaleDateString()}}</td></tr></tbody></table></div></section>
 <p v-if="error" class="alert error" role="alert">{{error}}</p><p v-if="notice" class="alert info" role="status">{{notice}}</p>
 <p class="muted small">Only straight-line depreciation is supported, calculated monthly. Foreign-currency revaluation, impairment and alternative depreciation methods are not implemented.</p>
</template>
