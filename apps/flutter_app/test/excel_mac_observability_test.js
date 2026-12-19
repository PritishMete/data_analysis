const fs=require('fs'),path=require('path'),vm=require('vm'),assert=require('assert');
const c={window:{},console};vm.createContext(c);vm.runInContext(fs.readFileSync(path.join(__dirname,'..','web','excel_mac_observability.js'),'utf8'),c);
const o=c.window.InsightFlowMacObservability;
assert.equal(o.confidence({confidence:'High'}),'High');
const p=o.chunkProgress(513,1000,Date.now()-10); assert.equal(p.progress,51); assert.equal(p.chunk,2); assert.equal(p.totalChunks,2);
const e=o.recordAudit({endpoint:'local',method:'none',markersDetected:false});
assert.equal(e.markersDetected,false); assert.equal(Object.prototype.hasOwnProperty.call(e,'queryText'),false);
assert.equal(o.auditSnapshot().length,1); console.log('excel_mac_observability_test: PASS');
