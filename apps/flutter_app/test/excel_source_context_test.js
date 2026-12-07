const fs=require('fs');const vm=require('vm');const assert=require('assert');
const source=fs.readFileSync(require('path').join(__dirname,'..','web','excel_helper.js'),'utf8');
const state={active:'Quality_Report',settings:{},sourceMatrix:[['Product','marked_price'],['A',100]]};
const sourceSheet={name:'Restaurants',id:'sheet-source-1',isNullObject:false,load(){}};
const reportSheet={name:'Quality_Report',id:'sheet-report-1',isNullObject:false,load(){}};
const settings={
  getItemOrNullObject(key){return {key,value:state.settings[key],isNullObject:state.settings[key]===undefined,load(){}};},
  add(key,value){state.settings[key]=value;}
};
const workbook={
  getSelectedRange(){return {address:'Restaurants!A1:B2',rowCount:2,columnCount:2,load(){},getCurrentRegion(){return {address:'Restaurants!A1:B2',rowCount:2,columnCount:2,load(){}};}};},
  settings,
  worksheets:{
    getActiveWorksheet(){return state.active==='Quality_Report'?reportSheet:sourceSheet;},
    getItemOrNullObject(name){return name==='Restaurants'||name==='sheet-source-1'?sourceSheet:(name==='Quality_Report'||name==='sheet-report-1'?reportSheet:{name,isNullObject:true});},
    getItem(name){return name==='Restaurants'?sourceSheet:reportSheet;}
  }
};
const context={console,window:{waitForOfficeReady:async()=>{},insightflowRequireMutationAuthorization:async()=>false},Excel:{run:async fn=>fn({workbook,sync:async()=>{}})}};
vm.createContext(context);vm.runInContext(source,context);
context.window._onOfficeReady();

async function main(){
  state.settings['InsightFlow.SourceWorksheet']=JSON.stringify({id:'sheet-source-1',name:'Restaurants'});
  const restored=await context.window.getInsightFlowSourceWorksheetName();
  assert.strictEqual(restored,'Restaurants');

  // A named worksheet choice is workbook metadata, not a mutation. It must
  // persist even when the mutation authorization bridge is unavailable.
  state.settings={};
  assert.strictEqual(await context.window.setInsightFlowSourceWorksheetName('Restaurants'),true);
  const named = JSON.parse(state.settings['InsightFlow.SourceWorksheet']);
  assert.strictEqual(named.id,'sheet-source-1');
  assert.strictEqual(named.name,'Restaurants');
  assert.strictEqual(named.rangeAddress,undefined);

  state.settings={};
  state.active='Quality_Report';
  assert.strictEqual(await context.window.establishInsightFlowSourceFromActiveWorksheet(),null);
  const sourceError=JSON.parse(context.window.getInsightFlowSourceContextError());
  assert.strictEqual(sourceError.code,'generated_worksheet_active');

  state.active='Restaurants';
  assert.strictEqual(await context.window.establishInsightFlowSourceFromActiveWorksheet(),'Restaurants');
  const storedRange=JSON.parse(state.settings['InsightFlow.SourceWorksheet']);
  assert.strictEqual(storedRange.rangeAddress,'Restaurants!A1:B2');

  // Non-cell Excel selections (for example a chart or shape) must fall back
  // to the active worksheet instead of throwing from the catch path.
  const originalGetSelectedRange = workbook.getSelectedRange;
  workbook.getSelectedRange = () => { throw new Error('The current selection is invalid for this operation.'); };
  state.settings = {};
  assert.strictEqual(await context.window.establishInsightFlowSourceFromActiveWorksheet(),'Restaurants');
  const nonCellSource = JSON.parse(state.settings['InsightFlow.SourceWorksheet']);
  assert.strictEqual(nonCellSource.name,'Restaurants');
  assert.strictEqual(nonCellSource.rangeAddress,null);
  workbook.getSelectedRange = originalGetSelectedRange;

  state.active='Quality_Report';
  assert.strictEqual(await context.window.getInsightFlowSourceWorksheetName(),'Restaurants');

  state.active='Restaurants';
  assert.strictEqual(await context.window.establishInsightFlowSourceFromActiveWorksheet(),'Restaurants');
  const stored=JSON.parse(state.settings['InsightFlow.SourceWorksheet']);
  assert.strictEqual(stored.id,'sheet-source-1');
  assert.strictEqual(stored.name,'Restaurants');

  state.active='Quality_Report';
  assert.strictEqual(await context.window.getInsightFlowSourceWorksheetName(),'Restaurants');

  sourceSheet.name='Products';
  assert.strictEqual(await context.window.getInsightFlowSourceWorksheetName(),'Products');

  assert.strictEqual(await context.window.setInsightFlowSourceWorksheetName('Quality_Report'),false);
  const mutation = await context.window.jsExecuteLocalFilterQuery(JSON.stringify({
    useActiveSelection: true,
    steps: [{column: 'Product', operator: 'equals', value: 'A'}],
  }));
  assert.match(mutation.error, /mutation authorization denied/i);
  console.log('excel_source_context_test: PASS');
}
main().catch(e=>{console.error(e);process.exit(1)});
