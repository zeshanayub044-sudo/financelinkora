const AMOUNT_PATTERN=/^(?:0|[1-9][0-9]{0,15})(?:\.[0-9]{1,4})?$/;
export function amountToUnits(value:string):bigint|null{
 const input=value.trim();
 if(!AMOUNT_PATTERN.test(input))return null;
 const [whole,fraction=""]=input.split(".");
 try{return BigInt(whole)*10000n+BigInt((fraction+"0000").slice(0,4));}catch{return null;}
}
export function isPositiveAmount(value:string):boolean{
 const units=amountToUnits(value);return units!==null&&units>0n;
}
export function journalLinesBalance(lines:{debit:string;credit:string}[]):boolean{
 if(lines.length<2)return false;
 let debit=0n;let credit=0n;
 for(const line of lines){const d=amountToUnits(line.debit);const c=amountToUnits(line.credit);if(d===null||c===null)return false;debit+=d;credit+=c;}
 return debit===credit&&debit>0n;
}
