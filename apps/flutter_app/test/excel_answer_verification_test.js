const fs=require('fs'),path=require('path'),vm=require('vm'),assert=require('assert');
const c={window:{},console}; vm.createContext(c);
vm.runInContext(fs.readFileSync(path.join(__dirname,'..','web','excel_answer_verification.js'),'utf8'),c);
const rows=[['Region','Sales'],['East',20],['West',30]];
let r=c.window.InsightFlowAnswerVerification.verify(rows,{success:true,diagnostics:{schema_columns:['Region','Sales'],statistic_verified:true}},'mean sales');
assert.equal(r.confidence,'High'); assert.equal(r.verified,true);
r=c.window.InsightFlowAnswerVerification.verify(rows,{success:false,operation:{action:'clarification'},diagnostics:{}},'which one?');
assert.equal(r.confidence,'Needs review'); assert.equal(r.clarification_required,true);
console.log('excel_answer_verification_test: PASS');
