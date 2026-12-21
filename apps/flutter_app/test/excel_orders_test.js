const assert = require('node:assert/strict');
global.window = { executeSecureExcelQuery: async () => '{}', waitForOfficeReady: async () => {} };
for (const file of ['supply_model', 'excel_delivery', 'excel_orders', 'excel_supply'])
  require('../web/' + file + '.js');
const headers = [...window.insightOrderAnalysis.fields, 'Late_delivery_risk'];
const source = [
  headers,
  [
    1,
    '1/1/2017 21:00',
    '1/3/2017 21:00',
    1,
    12,
    'First Class',
    'West',
    'Consumer',
    'COMPLETE',
    'CASH',
    'Golf',
    0,
  ],
  [
    1,
    '1/1/2017 21:00',
    '1/3/2017 21:00',
    1,
    -15,
    'First Class',
    'West',
    'Consumer',
    'COMPLETE',
    'CASH',
    'Golf',
    0,
  ],
  [
    2,
    '1/1/2017 21:00',
    '1/2/2017 09:00',
    0,
    9,
    'Same Day',
    'East',
    'Consumer',
    'PENDING',
    'CASH',
    'Pets',
    1,
  ],
];
const ask = async (query, rows = source) =>
  JSON.parse(await window.executeSecureExcelQuery({ rows, query }));
const rate = 'What is the overall late-delivery rate?';
async function test() {
  const before = JSON.stringify(source);
  assert.match((await ask('Which payment statuses create the most delays?')).message, /Status .*late rate/);
  assert.match((await ask(rate)).message, /2 of 3.*66.67%/);
  assert.match((await ask('What is the late rate using the risk flag?')).message, /1 of 3.*33.33%/);
  assert.match((await ask('What share of orders are loss-making?')).message, /Loss-making 1 \(50.00%\)/);
  assert.match((await ask('What is the average profit per order?')).message, /\$3.00 .*2 orders/);
  assert.match((await ask('Total profit from profitable orders?')).message, /\$9.00 .*1 profitable orders/);
  assert.match((await ask('Average profit by delay days?')).message, /On time .*9.00.*1d late .*1.50/s);
  assert.match((await ask('What is the 90th percentile delay in days?')).message, /1 days/);
  assert.match(
    (await ask('Which department has the highest delay rate in West?')).message,
    /West.*Golf.*100.00%/s,
  );
  assert.match((await ask('Can we predict late deliveries before fulfillment?')).message, /Insufficient/);
  assert.deepEqual(await ask('Sum sales by region'), {});
  const bad = structuredClone(source);
  bad[1][3] = 2;
  assert.equal((await ask(rate, bad)).confidence, 'Needs review');
  bad[0].push('Order Id');
  assert.equal((await ask(rate, bad)).confidence, 'Needs review');
  assert.equal(before, JSON.stringify(source));

  // The bridge must read the scanned range again after each filter change.
  let visible = source.slice(1),
    hidden = false;
  const range = {
    load() {},
    rowCount: source.length,
    getRow: () => ({ load() {}, values: [headers] }),
    getCell: (offset, j) => ({
      getResizedRange: (height, width) => {
        assert.equal(offset, 1);
        assert.equal(width, 0);
        assert.equal(height, 2);
        return {
          columnHidden: hidden,
          load() {},
          getVisibleView: () => ({ load() {}, values: visible.map((r) => [r[j]]) }),
        };
      },
    }),
  };
  global.Excel = { run: async (fn) => fn({ sync: async () => {} }) };
  global._resolveScannedSource = async () => ({ source: { id: 'test' }, sheet: { id: 'test' } });
  global._scannedRange = async () => range;
  const live = async () => JSON.parse(await window.queryVisibleSupply(rate)).message;
  assert.match(await live(), /66.67%/);
  visible = [source[3]];
  assert.match(await live(), /0 of 1 .*0.00%/);
  visible = [];
  assert.match(await live(), /No visible/);
  visible = source.slice(1);
  assert.match(await live(), /66.67%/);
  hidden = true;
  await assert.rejects(live, /align visible/);
}
test().catch((err) => {
  console.error(err);
  process.exitCode = 1;
});
