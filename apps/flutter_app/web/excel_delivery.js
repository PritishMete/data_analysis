(function () {
  'use strict';
  const dayMs = 86400000;
  const epoch = 25569;
  // Decode DataCo MDY timestamps. A DMY Excel import leaves days 13–31
  // as MDY text and converts only ambiguous dates into swapped serials.
  function dates(rows, index) {
    const days = new Int32Array(rows.length);
    const serials = [];
    let anchors = 0, unambiguousSerial = false, otherText = false;
    function make(y,m,d) {
      const dt = new Date(Date.UTC(y,m-1,d));
      if (y < 1901 || dt.getUTCMonth() !== m-1 || dt.getUTCDate() !== d)
        throw Error('Invalid order date. Check the source.');
      return dt.getTime()/dayMs;
    }
    for (let i=1; i<rows.length; i++) {
      const v = rows[i][index];
      if (typeof v === 'number' && v >= 366 && v < 2958466) {
        days[i] = Math.floor(v)-epoch;
        serials.push(i);
        if (new Date(days[i]*dayMs).getUTCDate()>12) unambiguousSerial = true;
        continue;
      }
      const s = String(v).trim();
      const match = s.match(/^(\d{1,2})\/(\d{1,2})\/(\d{4})(?:[ T](?:[01]?\d|2[0-3]):[0-5]\d(?::[0-5]\d)?)?$/);
      const iso = s.match(/^(\d{4})-(\d\d)-(\d\d)(?:[ T](?:[01]?\d|2[0-3]):[0-5]\d(?::[0-5]\d)?)?$/);
      if (iso) {
        days[i] = make(+iso[1],+iso[2],+iso[3]);
        otherText = true;
      } else if (match) {
        days[i] = make(+match[3],+match[1],+match[2]);
        if (+match[2]>12) anchors++;
        else otherText = true;
      } else throw Error('Check order dates. Use DataCo M/D/YYYY or ISO YYYY-MM-DD.');
    }
    const swapped = serials.length > 0 && anchors > 0 && !otherText && !unambiguousSerial;
    if (swapped) {
      if (anchors<10 || serials.length<10)
        throw Error('Ambiguous mixed dates. Reimport the order date column as MDY.');
      for (const i of serials) {
        const dt = new Date(days[i]*dayMs);
        days[i] = make(dt.getUTCFullYear(),dt.getUTCDate(),dt.getUTCMonth()+1);
      }
    } else if (serials.length && anchors && !unambiguousSerial) {
      throw Error('Inconsistent mixed dates. Reimport as MDY.');
    }
    return {days, swapped};
  }

  // Local wall-clock order time, never shipment time. Date-only inputs
  // cannot establish an hour; zero serial fractions are ambiguous.
  function period(value) {
    if (typeof value === 'number') {
      const fraction = value % 1;
      return fraction === 0 ? '' : fraction >= .5 ? 'PM' : 'AM';
    }
    const match = String(value).match(/[ T](\d{1,2}):/);
    return match ? (+match[1] >= 12 ? 'PM' : 'AM') : '';
  }

  function forecast(rows, days, modeIndex, flagIndex, backtest=false) {
    const unique = name => rows[0].indexOf(name) === rows[0].lastIndexOf(name)
      ? rows[0].indexOf(name) : -1;
    const orderDate = unique('order date (DateOrders)');
    const payment = unique('Type');
    const finalDay = backtest ? days.subarray(1).reduce((a,b)=>Math.max(a,b)) : null;
    const history = [], pending = [];
    for (let i=1;i<rows.length;i++) {
      const label = String(rows[i][flagIndex] ?? '').trim();
      const mode = String(rows[i][modeIndex] ?? '').trim();
      if (!mode || !/^[01]?$/.test(label))
        throw Error('Use shipping modes and 0/1 outcomes. Leave only pending outcomes blank.');
      if (backtest && !label) throw Error('Use fully labeled history for the final-day test.');
      const shift = period(rows[i][orderDate]);
      const type = String(rows[i][payment] ?? '').trim().toUpperCase();
      const point = {day:days[i],mode,y:Number(label),row:i,shift,
        type:/^(CASH|DEBIT|PAYMENT|TRANSFER)$/.test(type) ? type : ''};
      (label && days[i]!==finalDay ? history : pending).push(point);
    }
    history.sort((a,b)=>a.day-b.day);
    if (history.length<100) throw Error('Need at least 100 labeled item rows for a chronological test.');
    const cutoff = history[Math.floor(history.length*.8)].day;
    const train = history.filter(p=>p.day<cutoff-7);
    const test = history.filter(p=>p.day>=cutoff);
    if (train.length<50 || test.length<20)
      throw Error('Need more distinct order dates for the seven-day validation gap.');
    function fit(points) {
      const groups = new Map(), periods = new Map(), payments = new Map();
      function add(map,key,y) {
        const g = map.get(key) || {n:0,sum:0};
        g.n++; g.sum+=y;
        map.set(key,g);
      }
      let positives=0;
      for (const {mode,y,shift,type} of points) {
        add(groups,mode,y);
        if (shift) add(periods,JSON.stringify([mode,shift]),y);
        if (type) add(payments,JSON.stringify([mode,shift,type]),y);
        positives+=y;
      }
      const prior = positives/points.length;
      if (prior===0 || prior===1) throw Error('Need both late and on-time training examples.');
      const scores = new Map();
      for (const [mode,g] of groups)
        if (g.n>=20) scores.set(mode,(g.sum+20*prior)/(g.n+20));
      function predict({mode,shift,type}) {
        let risk = scores.get(mode);
        if (risk===undefined) return;
        const g = shift && periods.get(JSON.stringify([mode,shift]));
        if (g && g.n>=50) risk=(g.sum+50*risk)/(g.n+50);
        // Limit the influence of payment subgroups on the parent estimate.
        const sub = type && payments.get(JSON.stringify([mode,shift,type]));
        if (sub && sub.n>=50) risk=(2*risk+sub.sum/sub.n)/3;
        return risk;
      }
      return {prior,scores,predict,usesTime:[...periods.values()].some(g=>g.n>=50),
        usesType:[...payments.values()].some(g=>g.n>=50)};
    }
    const model = fit(train);
    const {prior,scores} = model;
    const threshold=.70;
    function measure(sample, score) {
      let alerts=0, hits=0, actual=0, correct=0;
      for (const p of sample) {
        const warn = (score(p) ?? 0)>=threshold;
        actual+=p.y;
        if (warn) { alerts++; hits+=p.y; }
        if (warn===Boolean(p.y)) correct++;
      }
      return {alerts,hits,actual,correct};
    }
    const {alerts,hits,actual,correct} = measure(test,model.predict);
    const old = measure(test,p=>scores.get(p.mode));
    const pct = n => (100*n).toFixed(2)+'%';
    const date = d => new Date(d*dayMs).toISOString().slice(0,10);
    const lines = [
      'Local model: shipping mode'+(model.usesTime?' + order time':'')+(model.usesType?' + payment type':'')+' • '+train.length+' training rows, 7-day gap, '+test.length+' validation rows from '+date(cutoff)+'.',
      'Alerts at ≥70%: '+alerts+' ('+hits+' correct). Precision '+(alerts?pct(hits/alerts):'N/A')+
      ', recall '+(actual?pct(hits/actual):'N/A')+', accuracy '+pct(correct/test.length)+
      ', training-majority baseline '+pct(prior>=.5?actual/test.length:1-actual/test.length)+'.'
    ];
    if (actual) lines.push('Shipping mode alone: accuracy '+pct(old.correct/test.length)+
      ', recall '+pct(old.hits/actual)+', precision '+(old.alerts?pct(old.hits/old.alerts):'N/A')+'.');
    if (!alerts || !actual || hits/alerts<=actual/test.length) {
      lines.push('No validated precision gain. Alerts withheld.');
      return lines;
    }
    const refit = fit(history);
    const final = refit.scores;
    if (backtest) {
      const describe = (title,m) => title+': '+m.alerts+' alerts, '+m.hits+
        ' correct, '+(m.actual-m.hits)+' missed, accuracy '+pct(m.correct/pending.length)+'.';
      lines.push('Final day held out: '+date(finalDay)+' ('+pending.length+' rows).',
        describe('Previous',measure(pending,p=>final.get(p.mode))),
        describe('Updated',measure(pending,refit.predict)));
      return lines;
    }
    const flagged = [...final].filter(([,p])=>p>=threshold).sort((a,b)=>b[1]-a[1]);
    lines.push('Refit on '+history.length+' labeled rows. Mode averages above threshold: '+
      (flagged.slice(0,8).map(([m,p])=>m+' '+pct(p)).join(', ') || 'none')+'.');
    let unknown=0, count=0;
    const examples=[];
    for (const p of pending) {
      const risk = refit.predict(p);
      if (risk===undefined || p.day<=history.at(-1).day) { unknown++; continue; }
      if (risk>=threshold) {
        count++;
        if (examples.length<10) examples.push('#'+p.row+' '+pct(risk));
      }
    }
    lines.push(pending.length ? count+' alerts among '+pending.length+' blank outcomes; '+unknown+
      ' unscored (older or unsupported). First alerts by data-row position: '+(examples.join(', ')||'none')+'.'
      : 'No pending rows. Historical validation only.');
    return lines;
  }
  window.insightDelivery = {dates,forecast};
})();
