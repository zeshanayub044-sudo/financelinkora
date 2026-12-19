<script setup lang="ts">
import { computed, onMounted, ref, watch } from "vue";
import { formatMoney } from "../lib/utils";
import { supabase } from "../lib/vue-supabase";

type Account = { id:string; code:string; name:string; type:string };
type TaxCode = { id:string; code:string; name:string; scope:"sales"|"purchases"|"both"; rate:string; sales_account_id:string|null; purchase_account_id:string|null; effective_from:string; effective_to:string|null; is_active:boolean };
const props = defineProps<{ orgId:string; currency:string; role:string }>();
const canManage = computed(() => ["owner","administrator","finance_manager","accountant"].includes(props.role));
const from = ref(new Date().getFullYear()+"-01-01");
const to = ref(new Date().toISOString().slice(0,10));
const activity = ref<any[]>([]);
const accounts = ref<Account[]>([]);
const codes = ref<TaxCode[]>([]);
const loading = ref(true);
const busy = ref(false);
const error = ref("");
const notice = ref("");
const code = ref("");
const name = ref("");
const scope = ref<"sales"|"purchases"|"both">("both");
const rate = ref("");
const salesAccount = ref("");
const purchaseAccount = ref("");
const effectiveFrom = ref(new Date().toISOString().slice(0,10));
const effectiveTo = ref("");

const liabilities = computed(() => accounts.value.filter(a => a.type === "liability"));
const assets = computed(() => accounts.value.filter(a => a.type === "asset"));
function accountLabel(id:string|null) {
  const a = accounts.value.find(x => x.id === id);
  return a ? `${a.code} · ${a.name}` : "—";
}
async function load() {
  if (!supabase) return;
  loading.value = true; error.value = "";
  const [a,c,t] = await Promise.all([
    supabase.from("accounts").select("id,code,name,type").eq("org_id",props.orgId).eq("is_active",true).order("code"),
    supabase.from("tax_codes").select("id,code,name,scope,rate,sales_account_id,purchase_account_id,effective_from,effective_to,is_active").eq("org_id",props.orgId).order("effective_from",{ascending:false}),
    supabase.rpc("tax_activity_exact",{p_org:props.orgId,p_from:from.value,p_to:to.value})
  ]);
  if (a.error || c.error || t.error) error.value = a.error?.message || c.error?.message || t.error?.message || "Unable to load tax settings.";
  accounts.value = a.data || [];
  codes.value = c.data || [];
  activity.value = t.data || [];
  loading.value = false;
}
async function createCode() {
  if (!supabase) return;
  error.value = ""; notice.value = "";
  if (!code.value.trim() || !name.value.trim() || !/^\d{1,3}(?:\.\d{1,6})?$/.test(rate.value) || Number(rate.value)>100) {
    error.value = "Enter a code, name and a valid rate between 0 and 100 (up to six decimals)."; return;
  }
  if (Number(rate.value)>0 && ((scope.value === "sales" || scope.value === "both") && !salesAccount.value || (scope.value === "purchases" || scope.value === "both") && !purchaseAccount.value)) {
    error.value = "Select the required tax posting accounts."; return;
  }
  busy.value = true;
  const result = await supabase.rpc("create_tax_code", {
    p_org:props.orgId, p_code:code.value.trim(), p_name:name.value.trim(), p_scope:scope.value, p_rate:rate.value,
    p_sales_account:salesAccount.value || null, p_purchase_account:purchaseAccount.value || null,
    p_effective_from:effectiveFrom.value, p_effective_to:effectiveTo.value || null
  });
  busy.value = false;
  if (result.error) { error.value = result.error.message; return; }
  code.value=""; name.value=""; rate.value=""; salesAccount.value=""; purchaseAccount.value=""; effectiveTo.value="";
  notice.value = "Tax code created.";
  await load();
}
async function toggleActive(item:TaxCode) {
  if (!supabase) return;
  error.value = ""; notice.value = ""; busy.value = true;
  const result = await supabase.rpc("set_tax_code_active",{p_org:props.orgId,p_tax_code:item.id,p_active:!item.is_active});
  busy.value = false;
  if (result.error) { error.value = result.error.message; return; }
  notice.value = `${item.code} ${item.is_active ? "deactivated" : "activated"}.`;
  await load();
}
onMounted(load);
watch(()=>[props.orgId,props.role],load);
</script>

<template>
  <section class="panel">
    <h2>Tax codes</h2>
    <p class="muted">Configure organization tax codes and posting accounts. Enter rates from your approved local tax policy; no legal rate is prefilled.</p>
    <form v-if="canManage" class="form-grid" @submit.prevent="createCode">
      <label>Code<input v-model="code" required maxlength="40" placeholder="VAT-STD"></label>
      <label>Name<input v-model="name" required maxlength="200" placeholder="Standard VAT"></label>
      <label>Applies to<select v-model="scope"><option value="sales">Sales</option><option value="purchases">Purchases</option><option value="both">Sales and purchases</option></select></label>
      <label>Rate (%)<input v-model="rate" type="number" min="0" max="100" step="0.000001" required></label>
      <label>Sales tax liability account<select v-model="salesAccount"><option value="">Select account</option><option v-for="a in liabilities" :key="a.id" :value="a.id">{{a.code}} · {{a.name}}</option></select></label>
      <label>Recoverable purchase tax asset<select v-model="purchaseAccount"><option value="">Select account</option><option v-for="a in assets" :key="a.id" :value="a.id">{{a.code}} · {{a.name}}</option></select></label>
      <label>Effective from<input v-model="effectiveFrom" type="date" required></label>
      <label>Effective through (optional)<input v-model="effectiveTo" type="date"></label>
      <button class="primary" :disabled="busy">{{busy ? "Saving…" : "Create tax code"}}</button>
    </form>
    <p v-if="error" class="alert error" role="alert">{{error}}</p>
    <p v-if="notice" class="alert info" role="status">{{notice}}</p>
  </section>
  <section class="panel">
    <div v-if="loading" class="empty">Loading tax codes…</div>
    <div v-else-if="!codes.length" class="empty">No tax codes configured.</div>
    <div v-else class="table-wrap"><table><thead><tr><th>Code</th><th>Name</th><th>Scope</th><th>Rate</th><th>Sales account</th><th>Purchase account</th><th>Effective</th><th>Status</th><th></th></tr></thead>
      <tbody><tr v-for="item in codes" :key="item.id"><td>{{item.code}}</td><td>{{item.name}}</td><td>{{item.scope}}</td><td>{{item.rate}}%</td><td>{{accountLabel(item.sales_account_id)}}</td><td>{{accountLabel(item.purchase_account_id)}}</td><td>{{item.effective_from}}<span v-if="item.effective_to"> – {{item.effective_to}}</span></td><td>{{item.is_active ? "Active" : "Inactive"}}</td><td><button v-if="canManage" class="secondary" :disabled="busy" @click="toggleActive(item)">{{item.is_active ? "Deactivate" : "Activate"}}</button><span v-else>—</span></td></tr></tbody>
    </table></div>
    <p class="muted small">Amounts and tax rates are stored in the database; the database remains responsible for authorization and accounting validation. Currency: {{currency}}.</p>
  </section>
  <section class="panel">
    <h2>Posted tax activity</h2>
    <p class="muted small">Posted sales tax and recoverable purchase tax movements, using the selected dates.</p>
    <div class="form-grid"><label>From<input v-model="from" type="date" :max="to"></label><label>To<input v-model="to" type="date" :min="from"></label><button class="primary" :disabled="from>to||loading" @click="load">Run report</button></div>
    <div v-if="activity.length" class="table-wrap" style="margin-top:14px"><table><thead><tr><th>Tax code</th><th>Tax</th><th>Rate</th><th>Sales tax</th><th>Purchase tax</th><th>Net movement</th></tr></thead><tbody><tr v-for="(row,i) in activity" :key="i"><td>{{row.code}}</td><td>{{row.name}}</td><td>{{row.rate}}%</td><td>{{formatMoney(String(row.sales_tax),currency)}}</td><td>{{formatMoney(String(row.purchase_tax),currency)}}</td><td>{{formatMoney(String(row.net_tax),currency)}}</td></tr></tbody></table></div><p v-else class="empty">No posted tax activity in this period.</p>
  </section>
</template>
