import { describe, expect, it } from "vitest";
import { amountToUnits, isPositiveAmount, journalLinesBalance } from "./vue-accounting";
describe("Vue accounting decimal helpers",()=>{
 it("keeps four decimal places exact",()=>{expect(amountToUnits("0.0001")).toBe(1n);expect(amountToUnits("123.4500")).toBe(1234500n);});
 it("rejects invalid or zero amounts",()=>{expect(isPositiveAmount("0")).toBe(false);expect(isPositiveAmount("-1")).toBe(false);expect(isPositiveAmount("1.12345")).toBe(false);expect(isPositiveAmount("01")).toBe(false);});
 it("balances journal lines without floating point arithmetic",()=>{expect(journalLinesBalance([{debit:"0.1",credit:"0"},{debit:"0",credit:"0.1000"}])).toBe(true);expect(journalLinesBalance([{debit:"0.1",credit:"0"},{debit:"0",credit:"0.1001"}])).toBe(false);});
});
