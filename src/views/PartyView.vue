<script setup lang="ts">
import { computed, onMounted, ref, watch } from "vue";
import { supabase } from "../lib/vue-supabase";
import { formatMoney } from "../lib/utils";
type Party={id:string;name:string;email:string|null;phone:string|null;is_active:boolean;created_at:string};
type Document={id:string;document_type:string;document_number:string;party_id:string;issue_date:string;due_date:string;status:string;journal_status:string|null;total:string;paid:string;outstanding:string;collection_status:string};
const props=defineProps<{orgId:string;currency:string;role:string;partyType:"customer"|"supplier";partyId?:string}>();
const parties=ref<Party[]>([]);const documents=ref<Document[]>([]);const selected=ref<Party|null>(null);const loading=ref(true);const busy=ref(false);const error=ref("");const notice=ref("");
const name=ref("");const email=ref("");const phone=ref("");
const canManage=computed(()=>["owner","administrator","accountant","finance_manager"].includes(props.role));
const title=computed(()=>props.partyType==="customer"?"Customers":"Suppliers");
function money(v:string){return formatMoney(v,props.currency);}
async function load(){
 if(!supabase)return;loading.value=true;error.value="";
 try{
  const p=await supabase.from("financial_parties").select("id,name,email,phone,is_active,created_at").eq("org_id",props.orgId).eq("party_type",props.partyType).order("name");if(p.error)throw p.error;parties.value=(p.data||[]) as Party[];
  selected.value=props.partyId?parties.value.find(x=>x.id===props.partyId)||null:null;
  if(props.partyId&&!selected.value)throw new Error("This party record was not found in the selected organization.");
  if(selected.value){const d=await supabase.from("financial_documents_exact").select("id,document_type,document_number,party_id,issue_date,due_date,status,journal_status,total,paid,outstanding,collection_status").eq("org_id",props.orgId).eq("party_id",selected.value.id).order("issue_date",{ascending:false});if(d.error)throw d.error;documents.value=(d.data||[]) as Document[];}else documents.value=[];
 }catch(e){error.value=e instanceof Error?e.message:"Unable to load party records.";}finally{loading.value=false;}
}
async function create(){
 if(!supabase)return;error.value="";notice.value="";if(name.value.trim().length<2){error.value="Enter a name of at least two characters.";return;}busy.value=true;
 try{const r=await supabase.rpc("create_financial_party",{p_org:props.orgId,p_party_type:props.partyType,p_name:name.value.trim(),p_email:email.value.trim()||null,p_phone:phone.value.trim()||null});if(r.error)throw r.error;notice.value=title.value.slice(0,-1)+" created.";name.value="";email.value="";phone.value="";await load();}
 catch(e){error.value=e instanceof Error?e.message:"Unable to create party record.";}finally{busy.value=false;}
}
onMounted(load);watch(()=>[props.orgId,props.partyType,props.partyId],load);
</script>
<template>
 <section v-if="!partyId" class="panel"><div class="panel-heading"><div><h2>{{title}} directory</h2><p class="muted small">Organization-scoped records used by sales invoices and supplier bills.</p></div></div>
  <form v-if="canManage" class="form-grid" @submit.prevent="create"><label>Name<input v-model="name" required minlength="2" maxlength="200"></label><label>Email (optional)<input v-model="email" type="email" maxlength="254"></label><label>Phone (optional)<input v-model="phone" maxlength="60"></label><button class="primary" :disabled="busy">Add {{partyType}}</button></form>
  <div v-if="loading" class="empty">Loading…</div><div v-else-if="!parties.length" class="empty">No {{title.toLowerCase()}} recorded.</div><div v-else class="table-wrap"><table><thead><tr><th>Name</th><th>Email</th><th>Phone</th><th>Added</th><th>Status</th></tr></thead><tbody><tr v-for="p in parties" :key="p.id"><td><RouterLink :to="'/'+(partyType==='customer'?'customers':'suppliers')+'/'+p.id">{{p.name}}</RouterLink></td><td>{{p.email||"—"}}</td><td>{{p.phone||"—"}}</td><td>{{new Date(p.created_at).toLocaleDateString()}}</td><td>{{p.is_active?"Active":"Inactive"}}</td></tr></tbody></table></div>
 </section>
 <template v-else-if="selected"><section class="panel"><div class="panel-heading"><div><p class="eyebrow">{{partyType}}</p><h2>{{selected.name}}</h2><p class="muted small">{{selected.email||"No email"}} · {{selected.phone||"No phone"}}</p></div><RouterLink class="secondary button-link" :to="partyType==='customer'?'/customers':'/suppliers'">Back to {{title.toLowerCase()}}</RouterLink></div></section>
  <section class="panel"><h2>{{partyType==='customer'?'Invoices and receivables':'Bills and payables'}}</h2><div v-if="loading" class="empty">Loading…</div><div v-else-if="!documents.length" class="empty">No financial documents for this party.</div><div v-else class="table-wrap"><table><thead><tr><th>Document</th><th>Issue date</th><th>Due date</th><th>Status</th><th>Total</th><th>Paid</th><th>Outstanding</th></tr></thead><tbody><tr v-for="d in documents" :key="d.id"><td>{{d.document_number}}</td><td>{{d.issue_date}}</td><td>{{d.due_date}}</td><td>{{d.collection_status}} · {{d.journal_status||d.status}}</td><td>{{money(d.total)}}</td><td>{{money(d.paid)}}</td><td>{{money(d.outstanding)}}</td></tr></tbody></table></div></section>
 </template>
 <section v-else-if="!loading" class="panel"><p class="empty">Party record unavailable.</p></section>
 <p v-if="error" class="alert error" role="alert">{{error}}</p><p v-if="notice" class="alert info" role="status">{{notice}}</p>
</template>
