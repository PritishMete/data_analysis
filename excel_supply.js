// Local cosine nearest neighbor over the fitted TF-IDF examples.
(function () {
  const previous = window.executeSecureExcelQuery;
  function classify(query) {
    const {idf, samples} = window.supplyIntentModel;
    const words = query.toLowerCase().match(/[a-z]+/g) || [];
    const v = Object.create(null);
    for (const word of words) v[word] = (v[word] || 0) + (Object.hasOwn(idf, word) ? idf[word] : 4);
    const norm = Math.hypot(...Object.values(v));
    const scores = new Map();
    for (const [label, weights] of samples) {
      const score = Object.entries(weights).reduce((s,[w,x]) => s + x * (v[w] || 0), 0) / norm;
      scores.set(label, Math.max(scores.get(label) || 0, score));
    }
    const [best, next] = [...scores].sort((a,b) => b[1] - a[1]);
    return best[1] >= .62 && best[1] - next[1] >= .06 ? best[0] : null;
  }

  function answer(rows, query) {
    const detailed = window.insightOrderAnalysis?.run(rows,query,classify);
    if (detailed) return detailed;
    const headers = rows[0] || [];
    const flag = headers.indexOf('Late_delivery_risk');
    if (flag < 0 || !/\b(late|delay(?:s|ed)?|profit at risk|on time delivery)\b/i.test(query)) return;
    const review = question => ({success:true, route:'operation', local_secure:true,
      confidence:'Needs review', operation:{action:'clarification', question}});
    const backtest = /^backtest delivery delay alerts on final day[?.!]?$/i.test(query.trim());
    const intent = backtest || /^(?:show |generate )?(?:predictive |local )?(?:late delivery|delivery delay) alerts[?.!]?$/i.test(query.trim())
      ? 'late_delivery_prediction' : classify(query);
    if (/\b(filter|sort|where|show rows|count|median|mode of|average|group by|remove|extract)\b/i.test(query)) return;
    if (!intent || /\d|[<>=]|\b(except|only|where|excluding|not|in|last|before (?!fulfillment)|after|lowest)\b/i.test(query))
      return review('Please specify an unfiltered delay rate, shipping mode, payment status, region, month or profit at risk.');
    const dimensions = {
      shipping_mode_delay:['Shipping Mode'], payment_delay:['Order Status'],
      delay_segments:[...(/region/i.test(query)?['Order Region']:[]), ...(/department/i.test(query)?['Department Name']:[])],
      seasonal_delay:['order date (DateOrders)']
    }[intent] || [];
    const profit = intent === 'profit_at_risk';
    const required = ['Late_delivery_risk', ...dimensions, ...(profit ? ['Order Profit Per Order'] : [])];
    if (rows.length < 2 || required.some(h => headers.filter(x => x === h).length !== 1))
      return review('Check for missing or duplicate required columns and provide data rows.');
    const prediction = intent === 'late_delivery_prediction';
    const seasonal = intent === 'seasonal_delay';
    let calendar;
    if (prediction || seasonal) {
      const date = 'order date (DateOrders)';
      const result = (message, confidence) => ({success:true, route:'operation', local_secure:true,
        source_mutated:false, operation:{action:'supply_summary', intent}, message, confidence});
      if ([date,...(prediction?['Shipping Mode']:[])].some(h=>headers.filter(x=>x===h).length!==1))
        return result('Provide a unique order date and shipping mode column.', 'Needs review');
      try {
        calendar = window.insightDelivery.dates(rows,headers.indexOf(date));
        if (prediction) {
          const output = window.insightDelivery.forecast(rows,calendar.days,headers.indexOf('Shipping Mode'),flag,backtest);
          if (calendar.swapped) output.push('Mixed Excel dates corrected assuming DataCo MDY. Verify source.');
          return result(output.join('\n'),'Needs review');
        }
      } catch (err) {
        return result(err.message,'Needs review');
      }
    }
    const groups = dimensions.map(name => ({name, index:headers.indexOf(name), counts:new Map()}));
    const p = headers.indexOf('Order Profit Per Order');
    let late = 0, sum = 0;
    for (let i=1; i<rows.length; i++) {
      const row = rows[i];
      if (!/^[01]$/.test(String(row[flag]))) return review('Expected a complete binary late flag.');
      const y = Number(row[flag]);
      late += y;
      if (profit && y) {
        if (!/^-?\d+(\.\d+)?$/.test(String(row[p]))) return review('Check delayed line profit values.');
        sum += Number(row[p]);
      }
      for (const g of groups) {
        let key = String(row[g.index] ?? '').trim();
        if (seasonal) key = 'Month ' + (new Date(calendar.days[i]*86400000).getUTCMonth()+1);
        if (!key) return review('Missing group value.');
        if (intent === 'payment_delay' && !/PAYMENT/.test(key)) continue;
        const count = g.counts.get(key) || [0,0];
        count[0] += y;
        count[1]++;
        g.counts.set(key,count);
      }
    }
    const rate = ([n,d]) => (100*n/d).toFixed(2) + '%';
    const lines = [late + ' of ' + (rows.length-1) + ' item rows flagged late (' + rate([late,rows.length-1]) + ').'];
    for (const g of groups) {
      const ranked = [...g.counts].sort(([,a],[,b]) => b[0]/b[1]-a[0]/a[1]);
      if (!ranked.length) return review('No matching payment statuses.');
      lines.push(g.name + ' by late rate — ' + ranked.slice(0,5).map(([k,c]) => k+' '+rate(c)+' ('+c.join('/')+')').join(', '));
    }
    if (profit) lines.push('Net profit on flagged lines = ' + sum.toFixed(2) + '. Actual loss cannot be inferred.');
    const advice = {
      shipping_mode_delay:'Audit carrier capacity and promised windows. Rates alone cannot establish causes.',
      payment_delay:'Check payment review timestamps before attributing delays to processing.',
      actions:'DataCo report (§8) suggests auditing premium shipping, piloting early alerts and escalating stalled payment reviews.'
    }[intent];
    if (calendar?.swapped) lines.push('Mixed Excel dates corrected assuming DataCo MDY. Verify source.');
    if (advice) lines.push(advice);
    return {success:true, route:'operation', local_secure:true, source_mutated:false,
      operation:{action:'supply_summary', intent}, message:lines.join('\n'),
      confidence:advice || calendar?.swapped ? 'Needs review' : 'High'};
  }
  // Direct Office reads stay in the task pane. Do not serialize the whole
  // worksheet through Flutter, especially for multi-million-cell sources.
  window.queryVisibleSupply = async query => {
    const engine = window.insightOrderAnalysis;
    if (!engine) throw Error('Reload InsightFlow to load Excel order analysis.');
    await window.waitForOfficeReady();
    return Excel.run(async context => {
      const resolved = await _resolveScannedSource(context);
      if (!resolved) throw Error('No scanned source');
      const range = await _scannedRange(context,resolved.source,resolved.sheet);
      const header = range.getRow(0);
      header.load('values');
      range.load('rowCount');
      await context.sync();
      const names = header.values[0].map(h => String(h).trim());
      const flagOnly = engine.flagRate(query) && names.includes('Late_delivery_risk');
      if (!flagOnly && !engine.eligible(names,query)) return null;
      const fields = flagOnly ? ['Late_delivery_risk'] : engine.fields;
      const indices = fields.map(h => names.indexOf(h));
      if (indices.some((j,i) => names.lastIndexOf(fields[i]) !== j))
        return JSON.stringify(engine.result('Duplicate order field. Check worksheet headers.',true));
      const rows = [fields];
      for (let offset=1; offset<range.rowCount; offset+=6000) {
        const size = Math.min(6000,range.rowCount-offset);
        const views = indices.map(j => {
          const column = range.getCell(offset,j).getResizedRange(size-1,0);
          column.load('columnHidden');
          const view = column.getVisibleView();
          view.load('values');
          return {column,view};
        });
        await context.sync();
        const values = views.map(({view}) => view.values);
        const length = values[0].length;
        if (length>size || views.some(({column,view}) =>
          column.columnHidden !== false || view.values.length!==length))
          throw Error('Unable to align visible columns');
        for (let i=0;i<length;i++) {
          const row = values.map(column => column[i][0]);
          if (row.some(v=>v!=='' && v!=null)) rows.push(row);
        }
      }
      const response = engine.run(rows,query,classify);
      response.message += '\nVisible order lines · '+(rows.length-1).toLocaleString('en-US');
      return JSON.stringify(response);
    });
  };
  window.executeSecureExcelQuery = async input => {
    const options = typeof input === 'string' ? JSON.parse(input) : input;
    const result = options?.rows && answer(options.rows, String(options.query));
    return result ? JSON.stringify(result) : previous(input);
  };
})();
