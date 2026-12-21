// Local DataCo analysis. Keep the report vocabulary and units aligned with the Power BI visual.
(function () {
  'use strict';
  const dims = {
    Mode: /\b(modes?|shipping methods?|shipping class(?:es)?|carriers?)\b/,
    Region: /\b(regions?|geograph\w*)\b/,
    Segment: /\b(segments?|customer types?)\b/,
    Status: /\b(status(?:es)?|order states?)\b/,
    Payment: /\b(payment (?:types?|methods?)|tenders?)\b/,
    Department: /\b(departments?|divisions?)\b/,
    Month: /\b(months?|monthly|seasonal(?:ity)?)\b/,
    Weekday: /\b(weekdays?|days? of (?:the )?week|day of week)\b/,
    Hour: /\b(hours?|hourly|time of day)\b/,
  };

  const fmt = (x) => x.toLocaleString('en-US', { maximumFractionDigits: 2 });
  const money = (x) => x.toLocaleString('en-US', { style: 'currency', currency: 'USD' });
  const pct = (x) => x.toFixed(2) + '%';
  const norm = (s) =>
    s
      .toLowerCase()
      .replace(/[-_]/g, ' ')
      .replace(/[^a-z0-9% ]/g, ' ')
      .replace(/\s+/g, ' ')
      .trim();
  const rate = (b) => (100 * b.late) / b.count;
  const desc = (b) => fmt(b.late) + ' of ' + fmt(b.count) + ' late (' + pct(rate(b)) + ')';
  const keys = Object.keys(dims);
  const help =
    'Ask about delivery rates, delayed profit, line counts or delay days. Use Excel filters to narrow the data.';
  const unavailable =
    'That combination is unavailable. Apply an Excel filter first, then ask for one comparison.';
  function answer({ totals, groups, orders, classify }, question) {
    const [count, late, net, exposed, positive, p90, max, gain, loss, even, one] = totals;
    const q = norm(question);
    if (
      !q ||
      q.length > 400 ||
      /\b(except|exclude|excluding|not|without|before \d|last|next|yesterday|today|quarter\w*|year\w*|city|cities|countries|country|warehouses?|products?|skus?|customers? by|median|discounts?|revenue|sales)\b/.test(
        q,
      ) ||
      /[<>]/.test(question)
    )
      return unavailable;
    const hint = classify(q);
    if (
      /\b(early|earlier|ahead of|soonest|duplicate|refunds?|returned|returns|costs?|inventory|shipping time|transit time|duration|over time|cancelled|cancellations)\b/.test(
        q,
      )
    )
      return unavailable;
    const matches = (k) =>
      groups
        .get(k)
        .filter(
          (b) =>
            k !== 'Hour' &&
            !(
              k === 'Payment' &&
              norm(b.label) === 'payment' &&
              /\b(payment (types?|methods?|status(?:es)?|review)|pending payment)\b/.test(q)
            ) &&
            !(k === 'Status' && norm(b.label) === 'pending' && q.includes('pending payment')) &&
            (' ' + q + ' ').includes(' ' + norm(b.label) + ' '),
        );
    const regions = matches('Region');
    const region = regions[0]?.label;
    if (regions.length > 1) return unavailable;
    const targets = keys.filter((k) => dims[k].test(q));
    const hits = keys.filter((k) => k !== 'Region' && matches(k).length);
    if (hits.length > 1) return unavailable;
    if (hits.length && !targets.includes(hits[0])) targets.push(hits[0]);
    if (!targets.length && region) targets.push('Region');
    const wantProfit = /\b(profit\w*|margin\w*|earnings?)\b/.test(q);
    const delayed = /\b(late|lateness|delay\w*|at risk|overdue)\b/.test(q);
    const avg = /\b(average|avg|mean)\b/.test(q);
    const onTime = /\bon time\b/.test(q);
    const low =
      /\b(lowest|least|minimum|min|fewest|bottom)\b/.test(q) ||
      (onTime || wantProfit ? /\bworst\b/ : /\bbest\b/).test(q);
    const howMany =
      /\b(how many|count|number of|volume)\b/.test(q) && !/\b(rate|percentage|share|percent)\b/.test(q);
    const trend = /\b(trends?|pattern|evolution)\b/.test(q);
    const top = q.match(/\b(?:top|bottom|highest|lowest) (\d+)\b/);
    if (/\d/.test(q.replace(/\b(?:top|bottom|highest|lowest) \d+\b|\b90th\b|\bp90\b|\b1 day\b/g, '')))
      return unavailable;
    if (/\b(unique|distinct)\b/.test(q) && (!orders || targets.length || !/\borders?\b/.test(q)))
      return unavailable;
    if (
      /\b(in|for|during|from)\s+/.test(
        q.replace(
          /\b(?:from|for|in) (?:the |all )?(?:profitable|positive|profit making|loss making|unprofitable) (?:orders?|lines?|order lines?)\b/g,
          '',
        ),
      ) &&
      !region &&
      !hits.length &&
      !/\b(in total|from (?:late|delayed)|for (?:all|late|delayed)|in days|for each|for the|in profit|in (?:late deliveries|delays|delay rates?))\b/.test(
        q,
      )
    )
      return unavailable;
    if (
      orders &&
      /\b(predict\w*|forecast\w*|likelihood|probability|chance|delay risk|risk of (?:delay|late))\b/.test(q)
    ) {
      if (
        wantProfit ||
        targets.some((t) => t !== 'Mode') ||
        (!delayed && hint !== 'late_delivery_prediction')
      )
        return unavailable;
      return predict(
        orders,
        matches('Mode').map((b) => b.label),
      );
    }
    if (orders && !targets.length) {
      const result = orderAnswer(orders, q, net);
      if (result) return result;
      if (/\b(profitable|positive)\b/.test(q) && /\b(profit|profits)\b/.test(q) && !delayed && !avg)
        return money(positive) + ' total profit from profitable lines.';
    }
    if (/\b(predict|prediction|forecast|predictive)\b/.test(q) || hint === 'late_delivery_prediction')
      return (
        'The observed late rate is ' +
        pct((100 * late) / count) +
        '. A forecast before fulfillment needs a validated model using only information available at order time. These summaries cannot predict individual shipments.'
      );
    if (/\b(why|drivers?|caus\w*|recommend\w*|actions?)\b/.test(q) || hint === 'actions') {
      if (region || targets.some((t) => t !== 'Mode' && t !== 'Status')) return unavailable;
      if (!delayed && hint !== 'actions') return help;
      if (!targets.includes('Status')) {
        const modes = matches('Mode');
        const b = modes[0] || [...groups.get('Mode')].sort((a, b) => rate(b) - rate(a))[0];
        const gap = b.actual - b.scheduled;
        return (
          b.label +
          ' · ' +
          desc(b) +
          '. Shipping averaged ' +
          fmt(b.actual) +
          ' days against ' +
          fmt(b.scheduled) +
          ' scheduled. ' +
          (gap > 0
            ? 'Review the promised window and carrier capacity. '
            : 'Review variation within the shipping window. ') +
          'These figures do not establish a cause.'
        );
      }
    }
    if (targets.length) {
      if (
        !delayed &&
        !wantProfit &&
        !onTime &&
        !howMany &&
        hint !== 'seasonal_delay' &&
        hint !== 'payment_delay' &&
        !(hits.length && /\bcompare\b/.test(q))
      )
        return help;
      if (
        region &&
        ((wantProfit && targets.some((k) => k !== 'Region')) ||
          targets.some((k) => !['Region', 'Mode', 'Status', 'Payment', 'Department'].includes(k)))
      )
        return unavailable;
      if (hits.length && targets.length > 1) return unavailable;
      if (
        /\b(percentile|p90|maximum delay in days|loss making|break even|in hours)\b/.test(q) ||
        (avg && delayed && !wantProfit && !/rate|percent/.test(q))
      )
        return unavailable;
      if (trend && (targets.length !== 1 || !['Month', 'Weekday', 'Hour'].includes(targets[0])))
        return unavailable;
      const plural = /\b(months|regions|departments|statuses|modes|weekdays|hours|segments)\b/.test(q);
      const limit = top ? Number(top[1]) : plural ? 3 : 1;
      if (limit < 1 || limit > 15) return 'Choose a ranking of 1 to 15 groups.';
      const answerParts = [];
      for (const k of targets) {
        const rows = groups.get(k + (region && k !== 'Region' ? '@' + region : ''));
        if (!rows) return unavailable;
        const selected = matches(k).map((b) => b.label);
        const list = selected.length ? rows.filter((b) => selected.includes(b.label)) : rows.slice();
        if (!list.length) return 'No matching group in the current filter context.';
        const score = (b) =>
          wantProfit
            ? (delayed ? b.exposed : b.net) / (avg ? (delayed ? b.late : b.count) : 1)
            : howMany
              ? onTime
                ? b.count - b.late
                : delayed
                  ? b.late
                  : b.count
              : onTime
                ? 100 - rate(b)
                : rate(b);
        const sorted = list
          .filter((b) => Number.isFinite(score(b)))
          .sort((a, b) => (low ? 1 : -1) * (score(a) - score(b)));
        if (!sorted.length) return 'No matching lines under these filters.';
        const cutoff = score(sorted[Math.min(selected.length ? sorted.length : limit, sorted.length) - 1]);
        const display = trend
          ? sorted
          : sorted.filter((b) => (low ? score(b) <= cutoff : score(b) >= cutoff));
        if (trend) {
          const order =
            k === 'Month'
              ? 'January February March April May June July August September October November December'
              : 'Monday Tuesday Wednesday Thursday Friday Saturday Sunday';
          display.sort((a, b) =>
            k === 'Hour'
              ? Number(a.label) - Number(b.label)
              : order.indexOf(a.label) - order.indexOf(b.label),
          );
        }
        const title = wantProfit
          ? (avg ? 'mean ' : '') + (delayed ? 'delayed profit' : 'net profit')
          : howMany
            ? onTime
              ? 'on-time count'
              : delayed
                ? 'late count'
                : 'lines'
            : onTime
              ? 'on-time rate'
              : 'late rate';
        answerParts.push(
          k +
            ' · ' +
            title +
            '\n' +
            display
              .map((b) => {
                const label = k === 'Hour' ? b.label.padStart(2, '0') + ':00' : b.label;
                return (
                  label +
                  ' — ' +
                  (wantProfit
                    ? money(score(b))
                    : howMany && !delayed
                      ? fmt(score(b))
                      : onTime
                        ? pct(score(b))
                        : desc(b))
                );
              })
              .join('\n'),
        );
        if (/\bmost delays\b/.test(q) && !howMany && !wantProfit) {
          const most = Math.max(...list.map((b) => b.late));
          answerParts.push(
            'Most late lines by count: ' +
              list
                .filter((b) => b.late === most)
                .map((b) => b.label)
                .join(', ') +
              ' — ' +
              fmt(most) +
              '.',
          );
        }
      }
      return (region && !targets.includes('Region') ? region + '\n' : '') + answerParts.join('\n\n');
    }
    if (/\b(90th percentile|p90)\b/.test(q))
      return late
        ? '90th percentile among delayed lines: ' + fmt(p90) + ' days. Maximum: ' + fmt(max) + ' days.'
        : 'There are no late lines to measure.';
    if (/\b(maximum|longest|max)\b/.test(q) && delayed)
      return 'Maximum delay: ' + fmt(Math.max(0, max)) + ' days.';
    if (/\b(one|1) day\b/.test(q) && delayed) return pct(one) + ' of lines were one day late.';
    if (trend || (avg && delayed && !wantProfit && !/rate|percent/.test(q))) return unavailable;
    if (/\b(loss|losses|losing|unprofitable|profitability|break even|profitable)\b/.test(q) && !delayed)
      return 'Profitable ' + pct(gain) + ' · Loss-making ' + pct(loss) + ' · Break-even ' + pct(even) + '.';
    if (wantProfit || hint === 'profit_at_risk') {
      if (delayed && avg && !late) return 'No delayed lines under these filters.';
      const value = delayed ? exposed : /\bpositive\b/.test(q) ? positive : net;
      if (avg)
        return (
          money(value / (delayed ? late : count)) +
          ' average profit per ' +
          (delayed ? 'late ' : '') +
          'order line. The data is at line-item level.'
        );
      return delayed
        ? money(exposed) +
            ' profit on ' +
            fmt(late) +
            ' delayed lines. This measures exposure. Actual losses require a separate estimate.'
        : 'Net profit ' + money(net) + '. Positive lines contributed ' + money(positive) + '.';
    }
    if (onTime)
      return (
        pct((100 * (count - late)) / count) +
        ' on time or early (' +
        fmt(count - late) +
        ' of ' +
        fmt(count) +
        ').'
      );
    if (delayed || hint === 'overall') {
      if (/\b(days|duration|time taken)\b/.test(q)) return help;
      return (
        fmt(late) + ' of ' + fmt(count) + ' order lines were late (' + pct((100 * late) / count) + ').'
      );
    }
    if (/\b(orders?|lines?|deliveries|rows?)\b/.test(q) && /\b(total|how many|count|number)\b/.test(q))
      return fmt(count) + ' order lines. A single order can have several lines.';
    return help;
  }

  const { orderAnswer, predict } = (() => {
    const fmt = (x) => x.toLocaleString('en-US');
    const cash = money;
    const pct = (n, d) => ((100 * n) / d).toFixed(2) + '%';
    // A one-feature probability table. Only historical, already shipped orders train it.
    // Predict late at >=50%. Test labels are used only for evaluation.
    function predict(o, selected) {
      const groups = o.risk.filter((g) => !selected.length || selected.includes(g.mode));
      if (!groups.length || groups.some((g) => g.train < 30 || g.test < 30))
        return 'Insufficient history under these filters. Each shipping mode needs at least 30 earlier and 30 later orders to assess risk.';
      let correct = 0,
        tp = 0,
        flagged = 0,
        n = 0,
        actual = 0,
        hits = 0,
        train = 0;
      for (const g of groups) {
        const flag = 2 * g.hits >= g.train;
        correct += flag ? g.late : g.test - g.late;
        tp += flag ? g.late : 0;
        flagged += flag ? g.test : 0;
        n += g.test;
        actual += g.late;
        train += g.train;
        hits += g.hits;
      }
      const baseline = 2 * hits >= train ? actual : n - actual;
      return (
        'Estimated late risk by shipping mode, based on ' +
        fmt(train) +
        ' orders before June 24, 2017:\n' +
        groups
          .sort((a, b) => b.hits / b.train - a.hits / a.train)
          .map((g) => g.mode + ' ' + pct(g.hits, g.train))
          .join(' · ') +
        '\nTested from July 2017 on ' +
        fmt(n) +
        ' later orders. Accuracy ' +
        pct(correct, n) +
        ' vs ' +
        pct(baseline, n) +
        ' for the training majority. Precision ' +
        (flagged ? pct(tp, flagged) : 'undefined (none flagged)') +
        '. Risk ≥50% flags a delay. Historical estimates, not a guarantee.'
      );
    }

    function orderAnswer(o, q, net) {
      const line = /\b(lines?|line items?|rows?)\b/.test(q);
      const profit = /\b(profit|profits|earnings?)\b/.test(q);
      const avg = /\b(average|avg|mean)\b/.test(q);
      const delayed = /\b(late|delay\w*|overdue|at risk)\b/.test(q);
      const profitable = /\b(profitable|positive|profit making)\b/.test(q);
      const byDay =
        /\b(by|per|each|across|grouped by|for different|for every)\s+(?:the |number of |each |different )?(?:days? (?:of delay|late|delayed)|delay (?:in )?days?|delay (?:length|duration|levels?)|day of delay)\b/.test(
          q,
        );
      if (profit && byDay) {
        const onlyLate = /\b(late orders|late lines|delayed orders|delayed lines|days? late)\b/.test(q);
        const days = o.days.filter((d) => !onlyLate || d.days > 0);
        if (!days.length) return 'No late orders under these filters.';
        const perOrder = !line && /\borders?\b/.test(q);
        return (
          (avg ? 'Mean profit per ' + (perOrder ? 'order' : 'line') : 'Total profit') +
          ' by delay\n' +
          days
            .map(
              (d) =>
                (d.days < 0 ? -d.days + 'd early' : d.days > 0 ? d.days + 'd late' : 'On time') +
                ' · ' +
                cash(d.profit / (avg ? (perOrder ? d.orders : d.lines) : 1)),
            )
            .join('\n')
        );
      }
      if (line || !/\b(orders?|purchases?)\b/.test(q)) return;
      const n = o.count;
      if (
        /\b(loss|losses|losing|unprofitable|profitability|break even|profitable|positive|profit making)\b/.test(
          q,
        )
      ) {
        if (delayed) return 'Profit tiers for delayed orders are unavailable under these filters.';
        if (profit && profitable) {
          if (avg && !o.positive) return 'No profitable orders under these filters.';
          return (
            cash(o.gross / (avg ? o.positive : 1)) +
            (avg
              ? ' average profit per profitable order'
              : ' total profit across ' + fmt(o.positive) + ' profitable orders') +
            '. Lines are summed by order first.'
          );
        }
        if (profit && !profitable) return 'That profit breakdown is unavailable.';
        const part = (v) => fmt(v) + ' (' + pct(v, n) + ')';
        return (
          fmt(n) +
          ' distinct orders · Loss-making ' +
          part(o.negative) +
          ' · Profitable ' +
          part(o.positive) +
          ' · Break-even ' +
          part(n - o.positive - o.negative) +
          '.'
        );
      }
      if (/\b(one|1) day\b/.test(q) && delayed && !profit)
        return fmt(o.one) + ' of ' + fmt(n) + ' orders were one day late (' + pct(o.one, n) + ').';
      if (/\b(percentile|p90|days?|longest|maximum|max|why|drivers?|caus\w*)\b/.test(q)) return;
      const punctual = /\bon time\b/.test(q);
      const denominator = delayed ? o.late : punctual ? n - o.late : n;
      if (profit) {
        if (!denominator) return 'No matching orders under these filters.';
        const value = delayed ? o.exposed : punctual ? net - o.exposed : net;
        const label = delayed ? 'late ' : punctual ? 'on-time or early ' : '';
        if (avg)
          return (
            cash(value / denominator) +
            ' average profit per ' +
            label +
            'order (' +
            cash(value) +
            ' across ' +
            fmt(denominator) +
            ' orders).'
          );
        return (
          cash(value) +
          ' profit across ' +
          fmt(denominator) +
          ' ' +
          label +
          'orders.' +
          (delayed ? ' This is exposure. Actual losses require separate evidence.' : '')
        );
      }
      if (delayed || punctual)
        return (
          fmt(denominator) +
          ' of ' +
          fmt(n) +
          ' distinct orders were ' +
          (delayed ? 'late' : 'on time or early') +
          ' (' +
          pct(denominator, n) +
          ').'
        );
      if (/\b(total|how many|count|number|unique|distinct)\b/.test(q))
        return fmt(n) + ' distinct orders under the current filters.';
    }

    return { orderAnswer, predict };
  })();

  // The full DataCo schema supports elapsed-day calculations. Smaller extracts
  // continue through the existing flag-based engine. Never infer order IDs.
  const fields = [
    'Order Id',
    'order date (DateOrders)',
    'shipping date (DateOrders)',
    'Days for shipment (scheduled)',
    'Order Profit Per Order',
    'Shipping Mode',
    'Order Region',
    'Customer Segment',
    'Order Status',
    'Type',
    'Department Name',
  ];
  const months =
    'January February March April May June July August September October November December'.split(' ');
  const weekdays = 'Sunday Monday Tuesday Wednesday Thursday Friday Saturday'.split(' ');
  function clock(value) {
    if (typeof value === 'number') return Math.round((value % 1) * 86400);
    const match = String(value).match(/[ T](\d{1,2}):(\d{2})(?::(\d{2}))?$/);
    return match ? Number(match[1]) * 3600 + Number(match[2]) * 60 + Number(match[3] || 0) : 0;
  }
  function check(ok) {
    if (!ok) throw Error('Invalid or inconsistent order data');
  }
  function label(value) {
    check(typeof value === 'string' && value.trim() && value.length <= 100 && !/[\r\n]/.test(value));
    return value.trim();
  }
  function numeric(value) {
    check(
      (typeof value === 'number' || (typeof value === 'string' && /^-?\d+(\.\d+)?$/.test(value))) &&
        Number.isFinite(+value),
    );
    return +value;
  }
  function summarize(rows, classify) {
    const placed = window.insightDelivery.dates(rows, 1),
      shipped = window.insightDelivery.dates(rows, 2);
    const byId = new Map(),
      days = new Map(),
      modes = new Map(),
      buckets = new Map();
    const orders = { count: 0, late: 0, positive: 0, negative: 0, gross: 0, one: 0, exposed: 0 };
    let late = 0,
      net = 0,
      positive = 0,
      gain = 0,
      loss = 0,
      one = 0;
    const n = rows.length - 1;
    const cutoff = Date.UTC(2017, 6, 1) / 86400000;
    function add(key, name, isLate, p, actual, scheduled) {
      if (!buckets.has(key)) buckets.set(key, new Map());
      const group = buckets.get(key);
      if (!group.has(name)) {
        check(group.size < 256 && buckets.size < 1100);
        group.set(name, { label: name, count: 0, late: 0, net: 0, exposed: 0, actual: 0, scheduled: 0 });
      }
      const b = group.get(name);
      b.count++;
      b.net += p;
      b.actual += actual;
      b.scheduled += scheduled;
      if (isLate) {
        b.late++;
        b.exposed += p;
      }
    }
    for (let i = 1; i < rows.length; i++) {
      const r = rows[i],
        id = numeric(r[0]),
        scheduled = numeric(r[3]),
        p = numeric(r[4]);
      check(Number.isSafeInteger(id) && id > 0 && Number.isSafeInteger(scheduled) && scheduled >= 0);
      const start = placed.days[i],
        end = shipped.days[i],
        t = clock(r[1]),
        u = clock(r[2]);
      const actual = end - start - (u < t ? 1 : 0);
      check(actual >= 0);
      const delay = actual - scheduled,
        isLate = delay > 0,
        mode = label(r[5]),
        region = label(r[6]);
      const date = new Date(start * 86400000);
      const labels = [
        mode,
        region,
        label(r[7]),
        label(r[8]),
        label(r[9]),
        label(r[10]),
        months[date.getUTCMonth()],
        weekdays[date.getUTCDay()],
        String(Math.floor(t / 3600)),
      ];
      for (let j = 0; j < keys.length; j++) {
        add(keys[j], labels[j], isLate, p, actual, scheduled);
        if (j === 0 || j === 3 || j === 4 || j === 5)
          add(keys[j] + '@' + region, labels[j], isLate, p, actual, scheduled);
      }
      late += Number(isLate);
      net += p;
      positive += Math.max(0, p);
      gain += Number(p > 0);
      loss += Number(p < 0);
      one += Number(delay === 1);
      if (isLate) orders.exposed += p;
      if (!days.has(delay)) days.set(delay, { days: delay, profit: 0, lines: 0, orders: 0 });
      const d = days.get(delay);
      d.profit += p;
      d.lines++;
      if (!byId.has(id)) {
        byId.set(id, { mode, start, end, delay, profit: 0 });
        d.orders++;
      }
      const order = byId.get(id);
      check(order.mode === mode && order.start === start && order.end === end && order.delay === delay);
      order.profit += p;
    }
    check(Number.isFinite(net) && Number.isFinite(positive) && Number.isFinite(orders.exposed));
    for (const { mode, start, end, delay, profit } of byId.values()) {
      orders.count++;
      orders.late += Number(delay > 0);
      orders.one += Number(delay === 1);
      const balance = Math.round(profit * 1e6) / 1e6;
      if (balance > 0) {
        orders.positive++;
        orders.gross += balance;
      }
      if (balance < 0) orders.negative++;
      if (!modes.has(mode)) modes.set(mode, { mode, train: 0, hits: 0, test: 0, late: 0 });
      const m = modes.get(mode);
      // Leave a full week between cohorts. Ignore outcomes unavailable at cutoff.
      if (start < cutoff - 7 && end < cutoff) {
        m.train++;
        m.hits += Number(delay > 0);
      }
      if (start >= cutoff) {
        m.test++;
        m.late += Number(delay > 0);
      }
    }
    orders.risk = [...modes.values()];
    orders.days = [...days.values()].sort((a, b) => a.days - b.days);
    const groups = new Map();
    for (const [key, map] of buckets) {
      const list = [...map.values()];
      for (const b of list) {
        b.actual /= b.count;
        b.scheduled /= b.count;
      }
      groups.set(key, list);
    }
    const delayed = orders.days.filter((d) => d.days > 0);
    function at(index) {
      for (const d of delayed) {
        index -= d.lines;
        if (index < 0) return d.days;
      }
      return 0;
    }
    const pos = (late - 1) * 0.9;
    const p90 = at(Math.floor(pos)) * (1 - (pos % 1)) + at(Math.ceil(pos)) * (pos % 1);
    const totals = [
      n,
      late,
      net,
      orders.exposed,
      positive,
      p90,
      at(late - 1),
      (100 * gain) / n,
      (100 * loss) / n,
      (100 * (n - gain - loss)) / n,
      (100 * one) / n,
    ];
    return { totals, groups, orders, classify, swapped: placed.swapped || shipped.swapped };
  }
  function eligible(headers, query) {
    if (!fields.every((f) => headers.includes(f)) || /^\s*(?:please\s+)?create\b/i.test(query))
      return false;
    if (
      /\b(backtest|alerts?|risk flag|flagged|filter|sort|extract|pivot|chart|duplicates?|missing|sales|revenue|discount|products?)\b|late_delivery_risk/i.test(
        query,
      )
    )
      return false;
    return (
      /\b(late|delay\w*|on[ -]time|lateness|overdue)\b/i.test(query) ||
      (/\borders?\b/i.test(query) &&
        /\b(profit\w*|loss|break[ -]even|unprofitable|lines?|count|distinct|unique|how many|total)\b/i.test(
          query,
        ))
    );
  }
  function result(message, review = false) {
    return {
      success: true,
      route: 'operation',
      local_secure: true,
      source_mutated: false,
      operation: { action: 'supply_summary', intent: 'delivery_orders' },
      message,
      confidence: review ? 'Needs review' : 'High',
    };
  }
  function flagRate(query) {
    return (
      /\b(risk flag|flagged|late_delivery_risk)\b/i.test(query) &&
      /\b(rate|percent\w*|share)\b/i.test(query) &&
      !/\b(by|where|except|only|in|for|which|highest|lowest|profit|excluding|from)\b/i.test(query)
    );
  }
  function run(rows, query, classify) {
    if (rows[0]?.includes('Late_delivery_risk') && flagRate(query)) {
      const index = rows[0].indexOf('Late_delivery_risk');
      if (rows.length === 1) return result('No visible order lines. Check your filters.', true);
      let flagged = 0;
      for (let i = 1; i < rows.length; i++) {
        if (index !== rows[0].lastIndexOf('Late_delivery_risk') || !/^[01]$/.test(String(rows[i][index])))
          return result('Check the late risk flag for missing or ambiguous values.', true);
        flagged += Number(rows[i][index]);
      }
      return result(
        flagged +
          ' of ' +
          (rows.length - 1) +
          ' item rows flagged late (' +
          pct((100 * flagged) / (rows.length - 1)) +
          ').',
      );
    }
    if (!eligible(rows[0] || [], query)) return;
    if (rows.length === 1) return result('No visible order lines. Check your filters.', true);
    try {
      const indices = fields.map((f) => rows[0].indexOf(f));
      check(indices.every((j, i) => rows[0].lastIndexOf(fields[i]) === j));
      const data = indices.every((j, i) => i === j) ? rows : rows.map((r) => indices.map((j) => r[j]));
      const summary = summarize(data, classify);
      const message = answer(summary, query);
      const suffix = summary.swapped
        ? '\nMixed Excel dates corrected assuming DataCo MDY. Verify source.'
        : '';
      return result(
        message + suffix,
        summary.swapped ||
          message === unavailable ||
          message === help ||
          /historical|insufficient|cause/i.test(message),
      );
    } catch (_) {
      return result(
        'Check for missing or inconsistent order fields. Import both date columns as month/day/year with time, then retry.',
        true,
      );
    }
  }
  window.insightOrderAnalysis = { fields, eligible, run, result, flagRate };
})();
