<script setup lang="ts">
import { computed, onMounted, ref, watch } from "vue";
import { useRouter } from "vue-router";
import { supabase } from "../lib/vue-supabase";
import { formatMoney } from "../lib/utils";
type Employee={id:string;employee_code:string;full_name:string;start_date:string;is_active:boolean};
type Component={id:string;code:string;name:string;component_type:"earning"|"deduction";account_id:string;is_active:boolean};
type Account={id:string;code:string;name:string;type:string};
type Line={employee_id:string;component_id:string;amount:string};
type Run={id:string;reference:string;period_start:string;period_end:string;status:string;journal_entry_id:string|null;created_by:string;created_at:string;lines:(Line&{employee_code:string;employee_name:string;component_code:string;component_name:string;component_type:"earning"|"deduction"})[]};
const props=defineProps<{orgId:string;role:string;userId:string;currency:string}>();
const router=useRouter();const employees=ref<Employee[]>([]);const components=ref<Component[]>([]);const accounts=ref<Account[]>([]);const runs=ref<Run[]>([]);
const loading=ref(true);const busy=ref(false);const error=ref("");const notice=ref("");
const canManage=computed(()=>["owner","administrator","finance_manager","accountant"].includes(props.role));
const canRead=computed(()=>["owner","administrator","finance_manager","accountant","approver","auditor"].includes(props.role));
const activeEmployees=computed(()=>employees.value.filter(x=>x.is_active));const activeComponents=computed(()=>components.value.filter(x=>x.is_active));
const lines=ref<Line[]>([{employee_id:"",component_id:"",amount:""}]);
const employeeCode=ref("");const employeeName=ref("");const employeeEmail=ref("");const employeeStart=ref(new Date().toISOString().slice(0,10));
const componentCode=ref("");const componentName=ref("");const componentType=ref<"earning"|"deduction">("earning");const componentAccount=ref("");
const reference=ref("");const periodStart=ref("");const periodEnd=ref("");const payable=ref("");
const editingRun=ref("");const editLines=ref<Line[]>([]);
function money(v:string){return formatMoney(v,props.currency);}
function total(items:string[]){let units=0n;for(const v of items){const [w="",f=""]=v.split(".");const sign=w.startsWith("-")?-1n:1n;const whole=w.replace("-","")||"0";units+=sign*(BigInt(whole)*10000n+BigInt((f+"0000").slice(0,4)));}const neg=units<0n;const n=neg?-units:units;return (neg?"-":"")+(n/10000n).toString()+"."+((n%10000n).toString().padStart(4,"0"));}
async function load(){
 if(!supabase)return;loading.value=true;error.value="";
 if(!canRead.value){loading.value=false;return;}
 try{
  const [e,c,a,r]=await Promise.all([
   supabase.from("payroll_employees").select("id,employee_code,full_name,start_date,is_active").eq("org_id",props.orgId).order("employee_code"),
   supabase.from("payroll_components").select("id,code,name,component_type,account_id,is_active").eq("org_id",props.orgId).order("code"),
   supabase.from("accounts").select("id,code,name,type").eq("org_id",props.orgId).eq("is_active",true).order("code"),
   supabase.from("payroll_runs").select("id,reference,period_start,period_end,status,journal_entry_id,created_by,created_at").eq("org_id",props.orgId).order("created_at",{ascending:false}).limit(100)
  ]);
  if(e.error)throw e.error;if(c.error)throw c.error;if(a.error)throw a.error;if(r.error)throw r.error;
  employees.value=(e.data||[]) as Employee[];components.value=(c.data||[]) as Component[];accounts.value=(a.data||[]) as Account[];
  const ids=(r.data||[]).map(x=>x.id);const l=ids.length?await supabase.from("payroll_run_lines").select("run_id,employee_id,component_id,employee_code,employee_name,component_code,component_name,component_type,amount").eq("org_id",props.orgId).in("run_id",ids):{data:[],error:null};
  if(l.error)throw l.error;
  runs.value=(r.data||[]).map((run:any)=>({...run,lines:(l.data||[]).filter((line:any)=>line.run_id===run.id)})) as Run[];
 }catch(e){error.value=e instanceof Error?e.message:"Unable to load payroll data.";}finally{loading.value=false;}
}
async function action(fn:()=>Promise<any>,success:string){
 if(!supabase)return;busy.value=true;error.value="";notice.value="";
 try{const r=await fn();if(r.error)throw r.error;notice.value=success;await load();}
 catch(e){error.value=e instanceof Error?e.message:"Payroll operation failed.";}finally{busy.value=false;}
}
async function addEmployee(){
 if(!employeeCode.value.trim()||!employeeName.value.trim()||!employeeStart.value){error.value="Enter employee code, full name and start date.";return;}
 await action(()=>supabase!.rpc("create_payroll_employee",{p_org:props.orgId,p_code:employeeCode.value.trim(),p_name:employeeName.value.trim(),p_start:employeeStart.value,p_email:employeeEmail.value.trim()||null}),"Employee added.");employeeCode.value="";employeeName.value="";employeeEmail.value="";
}
async function addComponent(){
 if(!componentCode.value.trim()||!componentName.value.trim()||!componentAccount.value){error.value="Complete the pay component details.";return;}
 await action(()=>supabase!.rpc("create_payroll_component",{p_org:props.orgId,p_code:componentCode.value.trim(),p_name:componentName.value.trim(),p_type:componentType.value,p_account:componentAccount.value}),"Pay component added.");componentCode.value="";componentName.value="";
}
async function createRun(){
 if(!reference.value.trim()||!periodStart.value||!periodEnd.value||periodStart.value>periodEnd.value||!payable.value||!lines.value.length||lines.value.some(l=>!l.employee_id||!l.component_id||!/^(?:0|[1-9]\d{0,15})(?:\.\d{1,4})?$/.test(l.amount)||!/[1-9]/.test(l.amount))){error.value="Enter a valid payroll period, payable account and complete positive pay lines.";return;}
 await action(()=>supabase!.rpc("create_payroll_run_draft",{p_org:props.orgId,p_reference:reference.value.trim(),p_period_start:periodStart.value,p_period_end:periodEnd.value,p_payable_account:payable.value,p_lines:lines.value}),"Payroll draft created.");
 if(!error.value){reference.value="";lines.value=[{employee_id:"",component_id:"",amount:""}];}
}
async function submitRun(run:Run){await action(()=>supabase!.rpc("submit_payroll_run",{p_run:run.id}),"Payroll run submitted for maker-checker review.");}
function startEdit(run:Run){editingRun.value=run.id;editLines.value=run.lines.map(x=>({employee_id:x.employee_id,component_id:x.component_id,amount:x.amount}));}
async function saveEdit(){if(!editingRun.value||editLines.value.some(l=>!l.employee_id||!l.component_id||!/^(?:0|[1-9]\d{0,15})(?:\.\d{1,4})?$/.test(l.amount)||!/[1-9]/.test(l.amount))){error.value="Complete every payroll correction with a positive amount.";return;}await action(()=>supabase!.rpc("update_payroll_run_draft",{p_run:editingRun.value,p_lines:editLines.value}),"Payroll draft updated.");editingRun.value="";}
onMounted(load);watch(()=>[props.orgId,props.role],load);
</script>
<template>
 <section v-if="!canRead" class="panel"><h2>Payroll access restricted</h2><p class="muted">Payroll records contain confidential compensation data. Your organization role does not permit access.</p></section>
 <template v-else>
  <section class="metric-grid"><article class="metric"><span>Employees</span><strong>{{employees.length}}</strong></article><article class="metric"><span>Pay components</span><strong>{{components.length}}</strong></article><article class="metric"><span>Payroll runs</span><strong>{{runs.length}}</strong></article></section>
  <section v-if="canManage" class="panel"><h2>Employee register</h2><form class="form-grid" @submit.prevent="addEmployee"><label>Employee code<input v-model="employeeCode" required maxlength="40"></label><label>Full name<input v-model="employeeName" required minlength="2"></label><label>Email (optional)<input v-model="employeeEmail" type="email"></label><label>Start date<input v-model="employeeStart" type="date" required></label><button class="primary" :disabled="busy">Add employee</button></form><div class="table-wrap" style="margin-top:14px"><table><thead><tr><th>Code</th><th>Employee</th><th>Start date</th><th>Status</th></tr></thead><tbody><tr v-for="e in employees" :key="e.id"><td>{{e.employee_code}}</td><td>{{e.full_name}}</td><td>{{e.start_date}}</td><td>{{e.is_active?"Active":"Inactive"}}</td></tr></tbody></table></div></section>
  <section v-if="canManage" class="panel"><h2>Pay components</h2><form class="form-grid" @submit.prevent="addComponent"><label>Code<input v-model="componentCode" required maxlength="40"></label><label>Name<input v-model="componentName" required minlength="2"></label><label>Type<select v-model="componentType"><option value="earning">Earning</option><option value="deduction">Deduction</option></select></label><label>Posting account<select v-model="componentAccount" required><option value="">Select account</option><option v-for="a in accounts.filter(a=>componentType==='earning'?a.type==='expense':a.type==='liability')" :key="a.id" :value="a.id">{{a.code}} · {{a.name}}</option></select></label><button class="primary" :disabled="busy">Add component</button></form><div class="table-wrap" style="margin-top:14px"><table><thead><tr><th>Code</th><th>Component</th><th>Type</th><th>Status</th></tr></thead><tbody><tr v-for="c in components" :key="c.id"><td>{{c.code}}</td><td>{{c.name}}</td><td>{{c.component_type}}</td><td>{{c.is_active?"Active":"Inactive"}}</td></tr></tbody></table></div></section>
  <section v-if="canManage" class="panel"><h2>Create payroll draft</h2><p class="muted small">Amounts are manually entered. Statutory tax and benefit calculations are not inferred.</p><form class="form-grid" @submit.prevent="createRun"><label>Run reference<input v-model="reference" required maxlength="80"></label><label>Period start<input v-model="periodStart" type="date" required></label><label>Period end<input v-model="periodEnd" type="date" required></label><label>Payroll payable account<select v-model="payable" required><option value="">Select liability account</option><option v-for="a in accounts.filter(a=>a.type==='liability')" :key="a.id" :value="a.id">{{a.code}} · {{a.name}}</option></select></label>
   <div class="wide"><div v-for="(line,i) in lines" :key="i" class="form-grid" style="margin-bottom:10px"><label>Employee<select v-model="line.employee_id" required><option value="">Select employee</option><option v-for="e in activeEmployees" :key="e.id" :value="e.id">{{e.employee_code}} · {{e.full_name}}</option></select></label><label>Component<select v-model="line.component_id" required><option value="">Select component</option><option v-for="c in activeComponents" :key="c.id" :value="c.id">{{c.code}} · {{c.name}}</option></select></label><label>Amount<input v-model="line.amount" inputmode="decimal" required></label><button type="button" class="secondary" :disabled="lines.length===1" @click="lines.splice(i,1)">Remove</button></div><button type="button" class="secondary" @click="lines.push({employee_id:'',component_id:'',amount:''})">Add pay line</button></div><button class="primary" :disabled="busy||!activeEmployees.length||!activeComponents.length">Save payroll draft</button>
  </form></section>
  <section class="panel"><h2>Payroll run history</h2><div v-if="loading" class="empty">Loading…</div><div v-else-if="!runs.length" class="empty">No payroll runs yet.</div><div v-else class="table-wrap"><table><thead><tr><th>Reference / period</th><th>Gross</th><th>Deductions</th><th>Net</th><th>Status</th><th>Actions</th></tr></thead><tbody><tr v-for="r in runs" :key="r.id"><td>{{r.reference}}<small class="muted">{{r.period_start}} – {{r.period_end}}</small></td><td>{{money(total(r.lines.filter(l=>l.component_type==='earning').map(l=>l.amount)))}}</td><td>{{money(total(r.lines.filter(l=>l.component_type==='deduction').map(l=>l.amount)))}}</td><td>{{money(total([total(r.lines.filter(l=>l.component_type==='earning').map(l=>l.amount)), '-'+total(r.lines.filter(l=>l.component_type==='deduction').map(l=>l.amount))]))}}</td><td>{{r.status}}</td><td><div class="action-row"><button v-if="r.status==='draft'&&r.created_by===userId&&canManage" class="secondary" :disabled="busy" @click="submitRun(r)">Submit</button><button v-if="r.status==='draft'&&r.created_by===userId&&canManage" class="secondary" @click="startEdit(r)">Edit</button><RouterLink v-if="r.journal_entry_id" :to="'/journal-entries/'+r.journal_entry_id">Open journal</RouterLink></div></td></tr></tbody></table></div></section>
  <section v-if="editingRun" class="panel"><h2>Edit payroll draft</h2><div v-for="(l,i) in editLines" :key="i" class="form-grid"><label>Employee<select v-model="l.employee_id"><option v-for="e in employees" :key="e.id" :value="e.id">{{e.employee_code}} · {{e.full_name}}</option></select></label><label>Component<select v-model="l.component_id"><option v-for="c in components" :key="c.id" :value="c.id">{{c.code}} · {{c.name}}</option></select></label><label>Amount<input v-model="l.amount" inputmode="decimal"></label><button class="secondary" @click="editLines.splice(i,1)">Remove</button></div><div class="action-row"><button class="primary" :disabled="busy" @click="saveEdit">Save corrections</button><button class="secondary" @click="editingRun=''">Cancel</button><button class="secondary" @click="editLines.push({employee_id:'',component_id:'',amount:''})">Add line</button></div></section>
 </template>
 <p v-if="error" class="alert error" role="alert">{{error}}</p><p v-if="notice" class="alert info" role="status">{{notice}}</p>
 <p class="muted small">Payroll journals follow the existing maker-checker workflow. This module does not calculate jurisdiction-specific tax, benefits, statutory deductions or payslip compliance.</p>
</template>
