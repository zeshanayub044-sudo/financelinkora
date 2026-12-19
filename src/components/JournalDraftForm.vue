<script setup lang="ts">
import { computed, reactive, ref } from "vue";
import { useRouter } from "vue-router";
import { supabase } from "../lib/vue-supabase";
import { isPositiveAmount, journalLinesBalance } from "../lib/vue-accounting";
import { formatMoney, sumDecimals, negateDecimal } from "../lib/utils";
type Account={id:string;code:string;name:string;type:string};
type Dimension={id:string;code:string;name:string};
type Line={account_id:string;department_id:string;project_id:string;memo:string;debit:string;credit:string};
type InitialEntry={id:string;entry_date:string;reference:string|null;description:string;currency:string;exchange_rate:string|number;entry_kind:string};
type InitialLine={account_id:string;department_id:string|null;project_id:string|null;memo:string|null;debit:string|number;credit:string|number};
const props=defineProps<{orgId:string;currency:string;accounts:Account[];departments:Dimension[];projects:Dimension[];entryId?:string;initialEntry?:InitialEntry|null;initialLines?:InitialLine[]}>();
const router=useRouter();const today=new Date().toISOString().slice(0,10);
const form=reactive({entry_date:props.initialEntry?.entry_date??today,reference:props.initialEntry?.reference??"",description:props.initialEntry?.description??"",currency:props.initialEntry?.currency??props.currency,exchange_rate:String(props.initialEntry?.exchange_rate??"1"),entry_kind:props.initialEntry?.entry_kind??"general"});
function blank():Line{return {account_id:"",department_id:"",project_id:"",memo:"",debit:"0",credit:"0"};}
const lines=ref<Line[]>(props.initialLines?.length?props.initialLines.map(l=>({account_id:l.account_id,department_id:l.department_id??"",project_id:l.project_id??"",memo:l.memo??"",debit:String(l.debit),credit:String(l.credit)})):[blank(),blank()]);
const busy=ref(false);const error=ref("");const notice=ref("");
const selectableAccounts=computed(()=>form.entry_kind==="opening_balance"?props.accounts.filter(a=>["asset","liability","equity"].includes(a.type)):form.entry_kind==="income"?props.accounts.filter(a=>["asset","revenue"].includes(a.type)):form.entry_kind==="expense"?props.accounts.filter(a=>["asset","expense"].includes(a.type)):form.entry_kind==="bank_transfer"?props.accounts.filter(a=>a.type==="asset"):props.accounts);
const debit=computed(()=>sumDecimals(lines.value.map(l=>l.debit||"0")));const credit=computed(()=>sumDecimals(lines.value.map(l=>l.credit||"0")));const difference=computed(()=>sumDecimals([debit.value,negateDecimal(credit.value)]));const balanced=computed(()=>journalLinesBalance(lines.value));
function updateKind(){for(const l of lines.value)l.account_id="";}
async function save(){
 error.value="";notice.value="";if(!supabase){error.value="Supabase is not configured.";return;}
 if(form.description.trim().length<2){error.value="Add an entry description.";return;}
 if(!/^\d{4}-\d{2}-\d{2}$/.test(form.entry_date)){error.value="Choose a valid entry date.";return;}
 if(!/^[A-Z]{3}$/.test(form.currency)){error.value="Use a three-letter uppercase currency code.";return;}
 if(!/^(?:0|[1-9]\d{0,9})(?:\.\d{1,8})?$/.test(form.exchange_rate)||!isPositiveAmount(form.exchange_rate)){error.value="Enter a positive exchange rate with up to eight decimal places.";return;}
 if(lines.value.length<1){error.value="Add at least one journal line.";return;}
 for(let i=0;i<lines.value.length;i++){const l=lines.value[i];if(!l.account_id){error.value="Choose an account for line "+(i+1)+".";return;}if(isPositiveAmount(l.debit)===isPositiveAmount(l.credit)){error.value="Line "+(i+1)+" must have an amount on exactly one side.";return;}if(!/^(?:0|[1-9]\d{0,15})(?:\.\d{1,4})?$/.test(l.debit)||!/^(?:0|[1-9]\d{0,15})(?:\.\d{1,4})?$/.test(l.credit)){error.value="Line "+(i+1)+" has an invalid amount.";return;}}
 busy.value=true;
 try{
  const payload=lines.value.map(l=>({account_id:l.account_id,debit:l.debit,credit:l.credit,memo:l.memo.trim()||null,department_id:l.department_id||null,project_id:l.project_id||null}));
  if(props.entryId){
   const r=await supabase.rpc("update_journal_entry_draft",{p_entry:props.entryId,p_entry_date:form.entry_date,p_reference:form.reference.trim()||null,p_description:form.description.trim(),p_lines:payload});if(r.error)throw r.error;
   notice.value="Journal draft updated.";await router.push("/journal-entries");await router.push("/journal-entries/"+props.entryId);
  }else{
   const orgResult=await supabase.from("organizations").select("base_currency").eq("id",props.orgId).single();if(orgResult.error)throw orgResult.error;
   if(form.currency===orgResult.data.base_currency&&Number(form.exchange_rate)!==1)throw new Error("Entries in "+orgResult.data.base_currency+" must use an exchange rate of 1.");
   const r=await supabase.rpc("create_journal_entry_draft",{p_org:props.orgId,p_entry_date:form.entry_date,p_reference:form.reference.trim()||null,p_description:form.description.trim(),p_currency:form.currency,p_exchange_rate:form.exchange_rate,p_entry_kind:form.entry_kind,p_lines:payload});if(r.error)throw r.error;
   notice.value="Draft saved. Balance it before submitting for review.";await router.push("/journal-entries/"+String(r.data));
  }
 }catch(e){error.value=e instanceof Error?e.message:"Unable to save journal draft. Please try again.";}finally{busy.value=false;}
}
</script>
<template>
 <section class="panel">
  <h2>{{entryId?"Edit journal draft":"Create journal draft"}}</h2>
  <p class="muted">Drafts can be saved before balancing. Submission, approval and posting are validated by the database.</p>
  <form class="form-grid" @submit.prevent="save">
   <label>Entry date<input v-model="form.entry_date" type="date" required /></label>
   <label>Reference<input v-model="form.reference" maxlength="120" placeholder="Optional reference" /></label>
   <label class="wide">Description<input v-model="form.description" required minlength="2" maxlength="500" /></label>
   <label v-if="!entryId">Entry type<select v-model="form.entry_kind" @change="updateKind"><option value="general">Standard journal entry</option><option value="opening_balance">Opening balance</option><option value="income">Income</option><option value="expense">Expense</option><option value="bank_transfer">Bank transfer</option></select></label>
   <label v-else>Entry type<input :value="form.entry_kind.replaceAll('_',' ')" readonly /></label>
   <label>Currency<input v-model="form.currency" maxlength="3" :readonly="Boolean(entryId)" @input="form.currency=form.currency.toUpperCase()" /><small>Three-letter ISO currency code.</small></label>
   <label>Exchange rate<input v-model="form.exchange_rate" inputmode="decimal" :readonly="Boolean(entryId)" /><small>Base currency units per 1 transaction currency unit.</small></label>
   <div class="table-wrap wide"><table><thead><tr><th>Account</th><th>Department</th><th>Project</th><th>Memo</th><th>Debit</th><th>Credit</th><th></th></tr></thead><tbody><tr v-for="(line,i) in lines" :key="i">
    <td><select v-model="line.account_id" :aria-label="'Account line '+(i+1)"><option value="">Select account</option><option v-for="a in selectableAccounts" :key="a.id" :value="a.id">{{a.code}} · {{a.name}}</option></select></td>
    <td><select v-model="line.department_id"><option value="">No department</option><option v-for="d in departments" :key="d.id" :value="d.id">{{d.code}} · {{d.name}}</option></select></td>
    <td><select v-model="line.project_id"><option value="">No project</option><option v-for="p in projects" :key="p.id" :value="p.id">{{p.code}} · {{p.name}}</option></select></td>
    <td><input v-model="line.memo" maxlength="500" placeholder="Memo" /></td><td><input v-model="line.debit" inputmode="decimal" /></td><td><input v-model="line.credit" inputmode="decimal" /></td><td><button type="button" class="secondary" :disabled="lines.length===1" @click="lines.splice(i,1)">Remove</button></td>
   </tr></tbody></table></div>
   <div class="wide totals-row"><span>Total debit: {{formatMoney(debit,form.currency)}}</span><span>Total credit: {{formatMoney(credit,form.currency)}}</span><strong :class="balanced?'good-text':'warn-text'">{{balanced?"Balanced":"Difference: "+formatMoney(difference,form.currency)}}</strong></div>
   <div class="wide action-row"><button type="button" class="secondary" @click="lines.push(blank())">Add line</button><button class="primary" :disabled="busy">{{busy?"Saving…":entryId?"Save draft changes":"Save draft"}}</button></div>
   <p v-if="error" class="alert error wide" role="alert">{{error}}</p><p v-if="notice" class="alert info wide" role="status">{{notice}}</p>
  </form>
 </section>
</template>
