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
    const headers = rows[0] || [];
    const flag = headers.indexOf('Late_delivery_risk');
    if (flag < 0 || !/\b(late|delay(?:s|ed)?|profit at risk|on time delivery)\b/i.test(query)) return;
    const review = question => ({success:true, route:'operation', local_secure:true,
      confidence:'Needs review', operation:{action:'clarification', question}});
    const intent = classify(query);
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
        if (intent === 'seasonal_delay') {
          const m = key.match(/^(0?[1-9]|1[012])\/\d{1,2}\/\d{4}\b/);
          // Excel for Windows imports CSV timestamps as serial days (1900 system).
          const serial = row[g.index];
          if (typeof serial === 'number' && serial >= 61 && serial < 2958466) {
            key = 'Month ' + (new Date((Math.floor(serial)-25569)*86400000).getUTCMonth()+1);
          } else if (m) {
            key = 'Month ' + Number(m[1]);
          } else return review('Use DataCo month/day/year dates.');
        }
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
      late_delivery_prediction:'The DataCo report (§8) proposes a Random Forest alert. Validate on later orders using only information available at confirmation. No forecast was run.',
      actions:'DataCo report (§8) suggests auditing premium shipping, piloting early alerts and escalating stalled payment reviews.'
    }[intent];
    if (advice) lines.push(advice);
    return {success:true, route:'operation', local_secure:true, source_mutated:false,
      operation:{action:'supply_summary', intent}, message:lines.join('\n'),
      confidence:advice ? 'Needs review' : 'High'};
  }
  window.executeSecureExcelQuery = async input => {
    const options = typeof input === 'string' ? JSON.parse(input) : input;
    const result = options?.rows && answer(options.rows, String(options.query));
    return result ? JSON.stringify(result) : previous(input);
  };
})();
