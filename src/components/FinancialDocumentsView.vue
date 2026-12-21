<script setup lang="ts">
import { computed, onMounted, ref, watch } from "vue";
import { supabase } from "../lib/vue-supabase";
import { formatMoney } from "../lib/utils";

type Props = { orgId: string; currency: string; documentType: "invoice" | "bill"; role:string };
type Row = Record<string, any>;
type DraftLine = { account_id: string; description: string; amount: string; tax_code_id: string };
const props = defineProps<Props>();
const isInvoice = computed(() => props.documentType === "invoice");
const canManage = computed(() => ["owner","administrator","accountant","finance_manager"].includes(props.role));
const partyLabel = computed(() => isInvoice.value ? "Customer" : "Supplier");
const lineLabel = computed(() => isInvoice.value ? "Revenue account" : "Expense account");
const controlLabel = computed(() => isInvoice.value ? "Accounts receivable" : "Accounts payable");
const docs = ref<Row[]>([]);
const currentUserId = ref("");
const parties = ref<Row[]>([]);
const accounts = ref<Row[]>([]);
const taxCodes = ref<Row[]>([]);
const selected = ref<Row | null>(null);
const lines = ref<DraftLine[]>([]);
const payments = ref<Row[]>([]);
const journalStates = ref<Record<string, Row>>({});
const loading = ref(true);
const saving = ref(false);
const error = ref("");
const notice = ref("");
const mode = ref<"list" | "edit" | "detail">("list");
const editingId = ref<string | null>(null);
const partyId = ref("");
const documentNumber = ref("");
const issueDate = ref(new Date().toISOString().slice(0, 10));
const dueDate = ref(new Date(Date.now() + 30 * 86400000).toISOString().slice(0, 10));
const controlAccountId = ref("");
const newPartyName = ref("");
const newPartyEmail = ref("");
const newPartyPhone = ref("");
const showPartyForm = ref(false);
const paymentDate = ref(new Date().toISOString().slice(0, 10));
const paymentAccountId = ref("");
const paymentAmount = ref("");
const paymentReference = ref("");
const correctionPaymentId = ref<string | null>(null);

const partyOptions = computed(() => parties.value.filter(p => p.is_active && p.party_type === (isInvoice.value ? "customer" : "supplier")));
const detailLines = ref<Row[]>([]);
const outstanding = computed(() => Number(selected.value?.outstanding ?? 0));
const eligibleLineAccounts = computed(() => accounts.value.filter(a => a.is_active && a.type === (isInvoice.value ? "revenue" : "expense")));
const controlAccounts = computed(() => accounts.value.filter(a => a.is_active && a.reporting_class === (isInvoice.value ? "receivable" : "payable")));
const cashAccounts = computed(() => accounts.value.filter(a => a.is_active && a.type === "asset" && ["cash", "bank"].includes(a.reporting_class)));

function money(value: unknown) { return formatMoney(String(value ?? "0"), props.currency); }
function emptyLine(): DraftLine { return { account_id: "", description: "", amount: "", tax_code_id: "" }; }
function addLine() { lines.value.push(emptyLine()); }
function removeLine(index: number) { if (lines.value.length > 1) lines.value.splice(index, 1); }
const availableTaxCodes = computed(() => taxCodes.value.filter(t =>
  (t.scope === "both" || t.scope === (isInvoice.value ? "sales" : "purchases")) &&
  (!t.effective_from || t.effective_from <= issueDate.value) &&
  (!t.effective_to || t.effective_to >= issueDate.value)
));
function taxFor(id: string) { return availableTaxCodes.value.find(t => t.id === id); }
function lineGross(line: DraftLine) {
  const base = Number(line.amount || 0);
  const rate = Number(taxFor(line.tax_code_id)?.rate || 0);
  return Number.isFinite(base) ? base * (1 + rate / 100) : 0;
}
const grossPreview = computed(() => lines.value.reduce((sum, line) => sum + lineGross(line), 0));
const basePreview = computed(() => lines.value.reduce((sum, line) => sum + (Number(line.amount) || 0), 0));

async function load() {
  const client = supabase;
  if (!client) { error.value = "Supabase is not configured."; loading.value = false; return; }
  loading.value = true; error.value = "";
  try {
    const auth = await client.auth.getUser();
    if (auth.error || !auth.data.user) throw new Error("Your session has expired. Please sign in again.");
    currentUserId.value = auth.data.user.id;
    const [documents, totals, partyResult, accountResult, taxResult] = await Promise.all([
      client.from("financial_documents").select("id,org_id,document_type,document_number,party_id,control_account_id,issue_date,due_date,status,journal_entry_id,created_by,created_at").eq("org_id", props.orgId).eq("document_type", props.documentType).order("created_at", { ascending: false }).limit(200),
      client.from("financial_documents_exact").select("id,total,paid,outstanding,collection_status,journal_status").eq("org_id", props.orgId).eq("document_type", props.documentType),
      client.from("financial_parties").select("id,party_type,name,email,phone,is_active").eq("org_id", props.orgId).order("name"),
      client.from("accounts").select("id,code,name,type,reporting_class,is_active").eq("org_id", props.orgId).eq("is_active", true).order("code"),
      client.from("tax_codes").select("id,code,name,scope,rate,effective_from,effective_to,is_active").eq("org_id", props.orgId).eq("is_active", true).order("code")
    ]);
    if (documents.error) throw documents.error;
    if (totals.error) throw totals.error;
    if (partyResult.error) throw partyResult.error;
    if (accountResult.error) throw accountResult.error;
    if (taxResult.error) throw taxResult.error;
    const totalMap = new Map((totals.data || []).map((r: Row) => [r.id, r]));
    docs.value = (documents.data || []).map((d: Row) => ({ ...d, ...(totalMap.get(d.id) || {}) }));
    parties.value = partyResult.data || [];
    accounts.value = accountResult.data || [];
    taxCodes.value = taxResult.data || [];
  } catch (e) { error.value = e instanceof Error ? e.message : "Unable to load documents."; }
  finally { loading.value = false; }
}
function startNew() {
  selected.value = null; editingId.value = null; mode.value = "edit"; error.value = ""; notice.value = "";
  partyId.value = ""; documentNumber.value = ""; issueDate.value = new Date().toISOString().slice(0, 10);
  dueDate.value = new Date(Date.now() + 30 * 86400000).toISOString().slice(0, 10);
  controlAccountId.value = controlAccounts.value[0]?.id || ""; lines.value = [emptyLine()];
}
async function editDocument(doc: Row) {
  const client = supabase; if (!client) return;
  error.value = ""; notice.value = "";
  try {
    const [header, lineResult] = await Promise.all([
      client.from("financial_documents").select("*").eq("org_id", props.orgId).eq("id", doc.id).single(),
      client.from("financial_document_lines").select("account_id,description,amount,tax_code_id").eq("org_id", props.orgId).eq("document_id", doc.id).order("created_at")
    ]);
    if (header.error) throw header.error; if (lineResult.error) throw lineResult.error;
    if (header.data.status !== "draft") throw new Error("Only draft invoices and bills can be edited.");
    selected.value = { ...doc, ...header.data }; editingId.value = doc.id;
    partyId.value = header.data.party_id; documentNumber.value = header.data.document_number;
    issueDate.value = header.data.issue_date; dueDate.value = header.data.due_date; controlAccountId.value = header.data.control_account_id;
    lines.value = (lineResult.data || []).map((l: Row) => ({ account_id: l.account_id, description: l.description, amount: String(l.amount), tax_code_id: l.tax_code_id || "" }));
    if (!lines.value.length) lines.value = [emptyLine()];
    mode.value = "edit";
  } catch (e) { error.value = e instanceof Error ? e.message : "Unable to edit document."; }
}
async function saveDraft() {
  const client = supabase; if (!client) return;
  error.value = ""; notice.value = "";
  if (!partyId.value || !controlAccountId.value || !documentNumber.value.trim()) { error.value = "Select a party and control account, and enter a document number."; return; }
  if (!issueDate.value || !dueDate.value || dueDate.value < issueDate.value) { error.value = "Due date cannot be earlier than issue date."; return; }
  if (!lines.value.length || lines.value.some(l => !l.account_id || !l.description.trim() || !/^\d+(\.\d{1,4})?$/.test(l.amount) || Number(l.amount) <= 0)) { error.value = "Each line needs an account, description and positive amount with up to four decimals."; return; }
  const payload = lines.value.map(l => ({ account_id: l.account_id, description: l.description.trim(), amount: l.amount, tax_code_id: l.tax_code_id || null }));
  saving.value = true;
  try {
    if (editingId.value) {
      const r = await client.rpc("update_and_post_financial_document", { p_document: editingId.value, p_party: partyId.value, p_document_number: documentNumber.value.trim(), p_issue_date: issueDate.value, p_due_date: dueDate.value, p_control_account: controlAccountId.value, p_lines: payload });
      if (r.error) throw r.error;
    } else {
      const r = await client.rpc("create_and_post_financial_document", { p_org: props.orgId, p_document_type: props.documentType, p_party: partyId.value, p_document_number: documentNumber.value.trim(), p_issue_date: issueDate.value, p_due_date: dueDate.value, p_control_account: controlAccountId.value, p_lines: payload });
      if (r.error) throw r.error;
    }
    notice.value = (isInvoice.value ? "Invoice" : "Bill") + " saved and posted. Ledger, balances and reports are updated.";
    mode.value = "list"; await load();
  } catch (e) { error.value = e instanceof Error ? e.message : "Unable to save draft."; }
  finally { saving.value = false; }
}
async function createParty() {
  const client = supabase; if (!client) return;
  if (!newPartyName.value.trim()) { error.value = "Enter a name for the new party."; return; }
  saving.value = true; error.value = "";
  try {
    const r = await client.rpc("create_financial_party", { p_org: props.orgId, p_party_type: props.documentType === "invoice" ? "customer" : "supplier", p_name: newPartyName.value.trim(), p_email: newPartyEmail.value.trim() || null, p_phone: newPartyPhone.value.trim() || null });
    if (r.error) throw r.error;
    await load(); partyId.value = r.data; showPartyForm.value = false; newPartyName.value = ""; newPartyEmail.value = ""; newPartyPhone.value = "";
  } catch (e) { error.value = e instanceof Error ? e.message : "Unable to create party."; }
  finally { saving.value = false; }
}
async function submitDocument(doc: Row) {
  const client = supabase; if (!client) return;
  
  saving.value = true; error.value = "";
  try { const r = await client.rpc("submit_financial_document", { p_document: doc.id }); if (r.error) throw r.error; notice.value = (isInvoice.value ? "Invoice" : "Bill") + " posted. Ledger, balances and reports are updated."; await load(); }
  catch (e) { error.value = e instanceof Error ? e.message : "Unable to submit document."; }
  finally { saving.value = false; }
}
async function openDetail(doc: Row) {
  const client = supabase; if (!client) return;
  error.value = ""; selected.value = doc; mode.value = "detail";
  try {
    const [linesResult, paymentResult] = await Promise.all([
      client.from("financial_document_lines").select("id,account_id,description,amount,tax_code_id,tax_rate,tax_amount").eq("org_id", props.orgId).eq("document_id", doc.id).order("created_at"),
      client.from("financial_document_payments").select("id,payment_date,account_id,amount,reference,journal_entry_id,created_by,created_at").eq("org_id", props.orgId).eq("document_id", doc.id).order("created_at", { ascending: false })
    ]);
    if (linesResult.error) throw linesResult.error; if (paymentResult.error) throw paymentResult.error;
    detailLines.value = linesResult.data || []; payments.value = paymentResult.data || [];
    const ids = payments.value.map(p => p.journal_entry_id).filter(Boolean);
    if (ids.length) {
      const j = await client.from("journal_entries").select("id,status,rejection_reason").eq("org_id", props.orgId).in("id", ids);
      if (j.error) throw j.error;
      journalStates.value = Object.fromEntries((j.data || []).map((x: Row) => [x.id, x]));
    } else journalStates.value = {};
  } catch (e) { error.value = e instanceof Error ? e.message : "Unable to load document details."; }
}
function startPayment(payment?: Row) {
  correctionPaymentId.value = payment?.id || null;
  paymentDate.value = payment?.payment_date || new Date().toISOString().slice(0, 10);
  paymentAccountId.value = payment?.account_id || cashAccounts.value[0]?.id || "";
  paymentAmount.value = payment ? String(payment.amount) : String(selected.value?.outstanding || "");
  paymentReference.value = payment?.reference || "";
}
async function savePayment() {
  const client = supabase; if (!client || !selected.value) return;
  error.value = "";
  if (!paymentAccountId.value || !/^\d+(\.\d{1,4})?$/.test(paymentAmount.value) || Number(paymentAmount.value) <= 0) { error.value = "Enter a valid positive payment amount and cash/bank account."; return; }
  saving.value = true;
  try {
    const args = { p_payment_date: paymentDate.value, p_account: paymentAccountId.value, p_amount: paymentAmount.value, p_reference: paymentReference.value.trim() || null };
    const r = correctionPaymentId.value
      ? await client.rpc("correct_and_resubmit_financial_document_payment", { p_payment: correctionPaymentId.value, ...args })
      : await client.rpc("record_financial_document_payment", { p_document: selected.value.id, ...args });
    if (r.error) throw r.error;
    notice.value = "Payment saved and posted. Cash/bank balance and document balance are updated.";
    correctionPaymentId.value = null; paymentAmount.value = ""; await load();
    const fresh = docs.value.find(d => d.id === selected.value?.id); if (fresh) await openDetail(fresh);
  } catch (e) { error.value = e instanceof Error ? e.message : "Unable to save payment."; }
  finally { saving.value = false; }
}
function collectionLabel(doc: Row) { return doc.collection_status || (doc.status === "draft" ? "Draft" : doc.status); }
watch(() => [props.orgId, props.documentType], load);
onMounted(load);
</script>

<template>
  <div v-if="error" class="alert error" role="alert">{{ error }}</div>
  <div v-if="notice" class="alert info">{{ notice }}</div>
  <section v-if="loading" class="panel">Loading {{ isInvoice ? "invoices" : "bills" }}…</section>
  <template v-else-if="mode === 'list'">
    <section class="panel">
      <div class="panel-heading">
        <div><h2>{{ isInvoice ? "Sales invoices" : "Supplier bills" }}</h2><p class="muted">Save invoices and bills directly to the ledger, track balances and record payments.</p></div>
        <button v-if="canManage" class="primary" @click="startNew">Create {{ isInvoice ? "invoice" : "bill" }}</button>
      </div>
      <div v-if="!docs.length" class="empty">No {{ isInvoice ? "invoices" : "bills" }} yet. Create the first document to get started.</div>
      <div v-else class="table-wrap">
        <table><thead><tr><th>Number</th><th>{{ partyLabel }}</th><th>Issue date</th><th>Due date</th><th>Total</th><th>Outstanding</th><th>Status</th><th>Actions</th></tr></thead>
          <tbody><tr v-for="doc in docs" :key="doc.id">
            <td><strong>{{ doc.document_number }}</strong></td><td>{{ parties.find(p => p.id === doc.party_id)?.name || "—" }}</td>
            <td>{{ doc.issue_date }}</td><td>{{ doc.due_date }}</td><td>{{ money(doc.total) }}</td><td>{{ money(doc.outstanding) }}</td><td>{{ collectionLabel(doc) }}</td>
            <td><div class="action-row"><button class="secondary" @click="openDetail(doc)">View</button><button v-if="canManage && doc.status === 'draft' && doc.created_by === currentUserId" class="secondary" @click="editDocument(doc)">Edit</button><button v-if="canManage && doc.status === 'draft' && doc.created_by === currentUserId" class="primary" :disabled="saving" @click="submitDocument(doc)">Post now</button></div></td>
          </tr></tbody>
        </table>
      </div>
    </section>
  </template>
  <template v-else-if="mode === 'edit'">
    <section class="panel">
      <div class="panel-heading"><div><h2>{{ editingId ? "Edit draft" : "New " + (isInvoice ? "invoice" : "bill") }}</h2><p class="muted">Amounts are validated to four decimal places. Saving posts the document and updates balances immediately.</p></div><button class="secondary" @click="mode='list'">Back</button></div>
      <div class="form-grid">
        <label>{{ partyLabel }}
          <select v-model="partyId" required><option value="">Select {{ partyLabel.toLowerCase() }}</option><option v-for="p in partyOptions" :key="p.id" :value="p.id">{{ p.name }}</option></select>
        </label>
        <label>Document number<input v-model="documentNumber" maxlength="80" required /></label>
        <label>Issue date<input v-model="issueDate" type="date" required /></label>
        <label>Due date<input v-model="dueDate" type="date" :min="issueDate" required /></label>
        <label class="wide">{{ controlLabel }}
          <select v-model="controlAccountId" required><option value="">Select control account</option><option v-for="a in controlAccounts" :key="a.id" :value="a.id">{{ a.code }} · {{ a.name }}</option></select>
        </label>
      </div>
      <div class="panel-heading" style="margin-top:24px"><h2>Line items</h2><button class="secondary" @click="addLine">Add line</button></div>
      <div class="table-wrap">
        <table><thead><tr><th>{{ lineLabel }}</th><th>Description</th><th>Amount ({{ currency }})</th><th>Tax code</th><th></th></tr></thead>
          <tbody><tr v-for="(line, index) in lines" :key="index">
            <td><select v-model="line.account_id"><option value="">Select account</option><option v-for="a in eligibleLineAccounts" :key="a.id" :value="a.id">{{ a.code }} · {{ a.name }}</option></select></td>
            <td><input v-model="line.description" maxlength="500" placeholder="Description" /></td>
            <td><input v-model="line.amount" inputmode="decimal" placeholder="0.00" /></td>
            <td><select v-model="line.tax_code_id"><option value="">No tax</option><option v-for="t in availableTaxCodes" :key="t.id" :value="t.id">{{ t.code }} · {{ t.rate }}%</option></select></td>
            <td><button class="danger-button" :disabled="lines.length===1" @click="removeLine(index)">Remove</button></td>
          </tr></tbody>
        </table>
      </div>
      <div class="totals-row" style="margin-top:14px"><span>Subtotal: <strong>{{ money(basePreview) }}</strong></span><span>Estimated total incl. tax: <strong>{{ money(grossPreview) }}</strong></span></div>
      <div v-if="!partyOptions.length" class="alert info" style="margin-top:16px">No active {{ partyLabel.toLowerCase() }} found. Add one below.</div>
      <div style="margin-top:18px">
        <button v-if="canManage" class="secondary" @click="showPartyForm=!showPartyForm">{{ showPartyForm ? "Close" : "＋ Add " + partyLabel.toLowerCase() }}</button>
        <form v-if="showPartyForm" class="form-grid" @submit.prevent="createParty">
          <label>Name<input v-model="newPartyName" required /></label><label>Email<input v-model="newPartyEmail" type="email" /></label><label>Phone<input v-model="newPartyPhone" /></label><button class="primary" :disabled="saving">Save {{ partyLabel.toLowerCase() }}</button>
        </form>
      </div>
      <div class="action-row" style="margin-top:22px"><button class="primary" :disabled="saving" @click="saveDraft">{{ saving ? "Saving…" : "Save draft" }}</button><button class="secondary" @click="mode='list'">Cancel</button></div>
    </section>
  </template>
  <template v-else-if="selected">
    <section class="panel">
      <div class="panel-heading"><div><h2>{{ selected.document_number }}</h2><p class="muted">{{ partyLabel }}: {{ parties.find(p => p.id === selected?.party_id)?.name || "—" }} · {{ selected.status }}</p></div><button class="secondary" @click="mode='list'">Back to list</button></div>
      <div class="detail-grid"><div><span>Issue date</span><strong>{{ selected.issue_date }}</strong></div><div><span>Due date</span><strong>{{ selected.due_date }}</strong></div><div><span>Total</span><strong>{{ money(selected.total) }}</strong></div><div><span>Paid</span><strong>{{ money(selected.paid) }}</strong></div><div><span>Outstanding</span><strong>{{ money(selected.outstanding) }}</strong></div><div><span>Collection status</span><strong>{{ collectionLabel(selected) }}</strong></div></div>
      <h2>Document lines</h2>
      <div class="table-wrap"><table><thead><tr><th>Description</th><th>Amount</th><th>Tax</th><th>Line total</th></tr></thead><tbody><tr v-for="line in detailLines" :key="line.id"><td>{{ line.description }}</td><td>{{ money(line.amount) }}</td><td>{{ money(line.tax_amount) }}</td><td>{{ money(Number(line.amount)+Number(line.tax_amount)) }}</td></tr></tbody></table></div>
      <div class="action-row" style="margin-top:18px">
        <button v-if="canManage && selected.status==='draft' && selected.created_by===currentUserId" class="secondary" @click="editDocument(selected)">Edit draft</button>
        <button v-if="canManage && selected.status==='draft' && selected.created_by===currentUserId" class="primary" :disabled="saving" @click="submitDocument(selected)">Submit for approval</button>
        <button v-if="canManage && selected.status==='issued' && outstanding>0" class="primary" @click="startPayment()">Record payment</button>
      </div>
    </section>
    <section v-if="correctionPaymentId || (selected.status==='issued' && outstanding>0 && paymentAmount)" class="panel">
      <h2>{{ correctionPaymentId ? "Correct rejected payment" : "Record payment" }}</h2>
      <div class="form-grid">
        <label>Payment date<input v-model="paymentDate" type="date" required /></label>
        <label>Cash / bank account<select v-model="paymentAccountId"><option value="">Select account</option><option v-for="a in cashAccounts" :key="a.id" :value="a.id">{{ a.code }} · {{ a.name }}</option></select></label>
        <label>Amount<input v-model="paymentAmount" inputmode="decimal" required /></label><label>Reference<input v-model="paymentReference" maxlength="120" /></label>
      </div>
      <div class="action-row" style="margin-top:16px"><button class="primary" :disabled="saving" @click="savePayment">{{ saving ? "Submitting…" : "Submit payment" }}</button><button class="secondary" @click="paymentAmount='';correctionPaymentId=null">Cancel</button></div>
    </section>
    <section class="panel">
      <h2>Payment history</h2>
      <div v-if="!payments.length" class="empty">No payments recorded.</div>
      <div v-else class="table-wrap"><table><thead><tr><th>Date</th><th>Amount</th><th>Reference</th><th>Approval status</th><th></th></tr></thead><tbody>
        <tr v-for="payment in payments" :key="payment.id"><td>{{ payment.payment_date }}</td><td>{{ money(payment.amount) }}</td><td>{{ payment.reference || "—" }}</td><td>{{ journalStates[payment.journal_entry_id]?.status || "Pending" }}<span v-if="journalStates[payment.journal_entry_id]?.rejection_reason"> · {{ journalStates[payment.journal_entry_id].rejection_reason }}</span></td><td><button v-if="canManage && journalStates[payment.journal_entry_id]?.status==='rejected' && journalStates[payment.journal_entry_id]?.rejection_reason && payment.created_by===currentUserId" class="secondary" @click="startPayment(payment)">Correct & resubmit</button></td></tr>
      </tbody></table></div>
    </section>
  </template>
</template>
