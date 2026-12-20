const assert = require('node:assert/strict');
const fs = require('node:fs');
global.window = {executeSecureExcelQuery:async ()=>'{}'};
require('../web/supply_model.js');
require('../web/excel_delivery.js');
require('../web/excel_supply.js');
const cases = [
  ['What is our overall late delivery rate?', 'overall'],
  ['Compare delay rates by shipping mode', 'shipping_mode_delay'],
  ['Can we predict late deliveries?', 'late_delivery_prediction'],
  ['Which payment statuses cause the most delays?', 'payment_delay'],
  ['What is the profit at risk from delayed orders?', 'profit_at_risk'],
  ['Which regions have the highest delay rates?', 'delay_segments'],
  ['Which months have the highest shipping delays?', 'seasonal_delay'],
  ['How can we reduce late deliveries?', 'actions'],
];
async function run() {
  const csv = process.argv.includes('--csv');
  const data = csv ? JSON.parse(fs.readFileSync(0,'utf8')) : {
    columns:['Late_delivery_risk','Shipping Mode','Order Status','Order Profit Per Order','Order Region','order date (DateOrders)','Customer Email'],
    data:[[1,'Express','PAYMENT_REVIEW',10,'West','1/1/2018','private@example.com'],[0,'Slow','PENDING_PAYMENT',20,'East','2/1/2018','private@example.com']]
  };
  const rows = [data.columns,...data.data];
  const serial = JSON.parse(await window.executeSecureExcelQuery({
    rows:[['Late_delivery_risk','order date (DateOrders)'],[1,43101.5]],
    query:'Late delivery rate by month'
  }));
  assert.match(serial.message, /Month 1 100\.00%/);
  const ask = async query => JSON.parse(await window.executeSecureExcelQuery({rows,query}));
  let passed = 0;
  for (const [q,label] of cases) {
    const start = performance.now();
    const r = await ask(q);
    console.log(label,r.operation.intent,Math.round(performance.now()-start),csv?r.message:'');
    assert(!JSON.stringify(r).includes('private@example.com'));
    if (r.operation.intent === label) passed++;
  }
  assert.equal(passed,cases.length);
  if (csv) {
    for (const e of require('../../../docs/supply_chain_training_seed.json').examples)
      assert.equal((await ask(e.text)).operation.intent,e.answer_key);
    assert.match((await ask(cases[1][0])).message,/First Class 95\.32%/);
    assert.match((await ask(cases[3][0])).message,/PENDING_PAYMENT 57\.55%/);
    assert.match((await ask(cases[5][0])).message,/Central Africa 57\.96%/);
    assert.match((await ask(cases[6][0])).message,/Month 8 55\.79%/);
  }
  assert.match((await ask(cases[0][0])).message,csv?/54\.83%/:/50\.00%/);
  assert.match((await ask(cases[4][0])).message,csv?/2140051\.68/:/10\.00/);
  assert.equal((await ask('Delivery delay?')).confidence,'Needs review');
  assert.deepEqual(await ask('Sum sales by region'),{});
}
run().catch(e=>{console.error(e);process.exitCode=1});
