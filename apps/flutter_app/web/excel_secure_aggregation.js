// Extension of the existing secure Excel taskpane engine for generic analytical aggregations.
(function () {
  const previousExecute = window.executeSecureExcelQuery;
  function normalize(value) { return String(value ?? '').normalize('NFKC').toLowerCase().replace(/[^a-z0-9]+/g, ' ').trim().replace(/\s+/g, ' '); }
  function compact(value) { return normalize(value).replace(/\s+/g, ''); }
  function blank(value) { return value === null || value === undefined || String(value).trim() === ''; }
  function prepare(matrix) { if (!Array.isArray(matrix)) return {headers:[],rows:[],headerIndex:-1}; const first=matrix.findIndex(r=>Array.isArray(r)&&r.some(v=>!blank(v))); if(first<0)return{headers:[],rows:[],headerIndex:-1}; const width=Math.max(0,...matrix.slice(first).filter(Array.isArray).map(r=>r.length)); const rows=matrix.slice(first).filter(Array.isArray).map(r=>{const out=Array.from(r);while(out.length<width)out.push('');return out.slice(0,width);}); if(rows.length<2||width===0)return{headers:[],rows:[],headerIndex:-1}; return{headers:rows[0].map(v=>String(v??'').trim()),rows:rows.slice(1).filter(r=>!r.every(blank)),headerIndex:first}; }
  function infos(headers){return headers.map((name,i)=>({i,name,n:normalize(name),c:compact(name)})).filter(x=>x.name);}
  const semanticAliases={city:['city','city name','town','municipality','locality'],region:['region','region name','state','state name','province','area'],country:['country','country name','nation'],product:['product','product name','item','item name','product description'],restaurant:['restaurant','restaurant name','restaurant id','restaurant identifier','restaurant code','entity','entity name','merchant name','business name'],category:['category','category name','type','class','classification'],rating:['rating','average rating','aggregate rating','score','rating score'],price:['price','unit price','sale price','selling price'],revenue:['revenue','total revenue','revenue amount','revenue generated','generated revenue','gross revenue','net revenue'],sales:['sales','total sales','sales amount','sale amount','total sales amount','sales revenue','sales generated'],quantity:['quantity','qty','quantity sold','units sold','units','number sold'],unitPrice:['unit price','unit selling price','selling unit price','selling price','sale price','price per unit']};
  function directResolve(headers,requested,allowedAliases){const schema=window.InsightFlowSchemaIntelligence;if(schema){const role=allowedAliases?Object.keys(schema.roles||{}).find(k=>JSON.stringify(schema.roles[k])===JSON.stringify(allowedAliases)):null;return schema.resolve(headers,requested,role?{role}:{});}return{index:-1,requested,candidates:[]};}
  function resolveGroup(headers,requested){const schema=window.InsightFlowSchemaIntelligence;return schema?schema.resolveDimension(headers,requested):directResolve(headers,requested);}
  function revenueIntent(text){return /\b(?:revenue|sales|sale)\b/.test(normalize(text));}
  function isRevenueSemanticHeader(name){const n=normalize(name);if(!n)return false;if(semanticAliases.revenue.includes(n)||semanticAliases.sales.includes(n))return true;if(/\brevenue\b/.test(n))return true;if(/^sales?$/.test(n))return true;if(/\bsales?\b.*\b(?:amount|total|revenue|generated)\b/.test(n))return true;if(/\b(?:amount|total|revenue|generated)\b.*\bsales?\b/.test(n))return true;return false;}
  function revenueFamily(name){const n=normalize(name);if(/\brevenue\b/.test(n))return'revenue';if(/\bsales?\b/.test(n)&&!/\b(?:price|rating|score|vote|votes)\b/.test(n))return'sales';return null;}
  function resolveRevenue(headers,requested,query){
    const wanted=normalize(requested), list=infos(headers), intent=/\brevenue\b/.test(normalize(query||requested))?'revenue':'sales';
    const semantic=list.filter(x=>isRevenueSemanticHeader(x.name));
    const preferred=semantic.filter(x=>revenueFamily(x.name)===intent);
    const equivalent=semantic.filter(x=>intent==='revenue' ? /\bsales?\b.*\bamount\b|\bamount\b.*\bsales?\b|\bsales?\s+revenue\b/.test(x.n) : /\brevenue\b/.test(x.n));
    const exact=list.filter(x=>x.n===wanted||x.c===compact(wanted));
    const exactSemantic=exact.filter(x=>isRevenueSemanticHeader(x.name));
    if(exactSemantic.length===1)return{index:exactSemantic[0].i,requested,candidates:exactSemantic};
    if(exactSemantic.length>1)return{index:-1,requested,candidates:exactSemantic};
    if(preferred.length===1)return{index:preferred[0].i,requested,candidates:preferred};
    if(preferred.length>1)return{index:-1,requested,candidates:preferred};
    if(equivalent.length===1)return{index:equivalent[0].i,requested,candidates:equivalent};
    if(equivalent.length>1)return{index:-1,requested,candidates:equivalent};
    const phraseHits=wanted?list.filter(x=>x.n.includes(wanted)||wanted.includes(x.n)):[];
    const phraseRevenueHits=phraseHits.filter(x=>isRevenueSemanticHeader(x.name));
    if(phraseRevenueHits.length===1)return{index:phraseRevenueHits[0].i,requested,candidates:phraseRevenueHits};
    if(phraseRevenueHits.length>1)return{index:-1,requested,candidates:phraseRevenueHits};
    return{index:-1,requested,candidates:[]};
  }
  function resolveMeasure(headers,requested,query){if(revenueIntent(query)||revenueIntent(requested))return resolveRevenue(headers,requested,query);const exact=directResolve(headers,requested);if(exact.index>=0){console.log('[LOCAL RESOLVER] aggregation measure resolution: exact/inflection');return exact;}const wanted=normalize(requested);if(/\brating\b/.test(wanted)){const resolved=directResolve(headers,'rating',semanticAliases.rating);console.log('[LOCAL RESOLVER] aggregation measure resolution: rating semantic fallback');return resolved;}if(exact.candidates.length>1){console.log('[LOCAL RESOLVER] aggregation measure resolution: ambiguous');return exact;}if(/\bprice\b/.test(wanted)){const resolved=directResolve(headers,'price',semanticAliases.price);console.log('[LOCAL RESOLVER] aggregation measure resolution: price semantic fallback');return resolved;}console.log('[LOCAL RESOLVER] aggregation measure resolution: unresolved');return exact;}
  function semanticInputCandidates(headers,aliases){return infos(headers).filter(x=>aliases.includes(x.n));}
  function resolveDerivedRevenueInputs(headers){const quantities=semanticInputCandidates(headers,semanticAliases.quantity);const prices=semanticInputCandidates(headers,semanticAliases.unitPrice);const quantity=quantities.length===1?{index:quantities[0].i,name:quantities[0].name,candidates:quantities}:{index:-1,name:null,candidates:quantities};const unitPrice=prices.length===1?{index:prices[0].i,name:prices[0].name,candidates:prices}:{index:-1,name:null,candidates:prices};return{quantity,unitPrice};}
  function isRankingIntent(query){const q=normalize(query);return /\b(?:top|bottom|most|least|highest|lowest|largest|smallest)\b/.test(q)||/\ball\s+.+?\s+\b(?:by|per)\b/.test(q)||/\bwhich\s+.+?\s+contribute(?:s)?\s+(?:the\s+)?(?:most|least)\s+to\b/.test(q);} function wordNumber(value){const words={one:1,two:2,three:3,four:4,five:5,six:6,seven:7,eight:8,nine:9,ten:10,eleven:11,twelve:12,thirteen:13,fourteen:14,fifteen:15,sixteen:16,seventeen:17,eighteen:18,nineteen:19,twenty:20};return words[value]||null;} function looksLikeAggregation(query){const q=normalize(query);if(/\bwhich\s+.+?\s+contribute(?:s)?\s+(?:the\s+)?(?:most|least)\s+to\b/.test(q))return true;return /\b(?:average|avg|mean|sum|count|how many|minimum|min|maximum|max|highest|lowest|top|bottom|total|most|least|largest|smallest)\b/.test(q)&&/\b(?:by|per|each|group(?:ed)?\s+by|which|what)\b/.test(q);}
  function looksLikeFilteredCount(query){const q=normalize(query);return /\b(?:count|how many|number of)\b/.test(q)&&/\b(?:male|female|man|woman|men|women)\b/.test(q)&&/\b(?:age|aged|older|younger)\b/.test(q);}
  function resolveSimpleColumn(headers,aliases){const list=infos(headers).filter(x=>aliases.includes(x.n));return list.length===1?list[0].i:-1;}
  function filteredCount(matrix,query){const prepared=prepare(matrix),diagnostics={input_rows:Array.isArray(matrix)?matrix.length:0,input_columns:Array.isArray(matrix)?Math.max(0,...matrix.filter(Array.isArray).map(r=>r.length)):0,header_index:prepared.headerIndex,data_rows:prepared.rows.length,source_mutated:false};if(!prepared.headers.length||!prepared.rows.length)return{success:false,route:'operation',error:'Dataset is empty or has no header/data row.',local_secure:true,diagnostics,source_mutated:false};const q=normalize(query),gender=resolveSimpleColumn(prepared.headers,['gender','sex']),age=resolveSimpleColumn(prepared.headers,['age','customer age','client age']);const genderMatch=q.match(/\b(male|female|man|woman|men|women)\b/);const ageMatch=q.match(/\b(?:age|aged)\s*(?:is\s*)?(greater than|more than|above|over|older than|at least|less than|below|under|younger than|at most|equal to|equals?|>=|<=|>|<)\s*(\d+(?:\.\d+)?)/)||q.match(/\b(over|above|under|below|older than|younger than|at least|at most)\s*(\d+(?:\.\d+)?)\s*(?:years?\s*)?age\b/);if(gender<0||age<0||!genderMatch||!ageMatch)return{success:false,route:'operation',error:'Could not resolve Gender/Sex and Age columns for this local count.',local_secure:true,diagnostics,source_mutated:false};const op=ageMatch[1],threshold=Number(ageMatch[2]),wanted=genderMatch[1]==='man'||genderMatch[1]==='men'?'male':genderMatch[1]==='woman'||genderMatch[1]==='women'?'female':genderMatch[1];const numeric=v=>{const n=Number(String(v??'').replace(/,/g,''));return Number.isFinite(n)?n:null;};const matches=prepared.rows.filter(row=>{const g=normalize(row[gender]);const a=numeric(row[age]);if(a===null)return false;const genderOk=g===wanted||g===wanted+'s';let ageOk=false;switch(op){case 'greater than':case 'more than':case 'above':case 'over':case 'older than':case '>':ageOk=a>threshold;break;case 'at least':case '>=':ageOk=a>=threshold;break;case 'less than':case 'below':case 'under':case 'younger than':case '<':ageOk=a<threshold;break;case 'at most':case '<=':ageOk=a<=threshold;break;default:ageOk=a===threshold;}return genderOk&&ageOk;});const label=`${wanted} customers ${op} ${threshold}`;diagnostics.operation='filtered_count';diagnostics.filters={gender_column:prepared.headers[gender],gender:wanted,age_column:prepared.headers[age],operator:op,age:threshold};return{success:true,route:'operation',operation:{action:'aggregate',aggregation:'count',filters:diagnostics.filters,columns:['Count'],rows:[{Count:matches.length}],row_count:1,source_mutated:false},message:`Found ${matches.length} ${label}. Calculated locally on this PC.`,local_secure:true,diagnostics,source_mutated:false};}
  function parse(query){const q=normalize(query);let mode='average';const explicitMode=/\b(?:sum|total|count|how many|average|avg|mean|minimum|min|lowest|maximum|max|highest)\b/.test(q);if(/\b(?:sum|total)\b/.test(q))mode='sum';else if(/\bcount\b|\bhow many\b/.test(q))mode='count';else if(/\b(?:average|avg|mean)\b/.test(q))mode='average';else if(/\b(?:minimum|min|lowest)\b/.test(q))mode='min';else if(/\b(?:maximum|max|highest)\b/.test(q))mode='max';const explicitN=q.match(/\b(?:top|bottom)\s+(\d+)\b/)||q.match(/\b(?:top|bottom)\s+(one|two|three|four|five|six|seven|eight|nine|ten|eleven|twelve|thirteen|fourteen|fifteen|sixteen|seventeen|eighteen|nineteen|twenty)\b/),allRequested=/\b(?:top|bottom)\s+all\b|\ball\b/.test(q),direction=/\b(?:bottom|least|lowest|min|minimum|smallest)\b/.test(q)?'asc':'desc',limit=explicitN?(explicitN[1]==='all'?null:(Number(explicitN[1])||wordNumber(explicitN[1]))):null;let groupText='';let measureText='';const ranked=q.match(/\b(?:top|bottom)\s+(?:\d+|one|two|three|four|five|six|seven|eight|nine|ten|eleven|twelve|thirteen|fourteen|fifteen|sixteen|seventeen|eighteen|nineteen|twenty|all)\s+(.+?)\s+by\s+(.+?)(?:\?|$)/),allRanked=q.match(/\ball\s+(.+?)\s+by\s+(.+?)(?:\?|$)/),by=q.match(/\b(?:by|per|each|group(?:ed)?\s+by)\s+(.+?)(?:\?|$)/),whichContributes=q.match(/\bwhich\s+(.+?)\s+contribute(?:s)?\s+(?:the\s+)?(?:most|least)\s+to\s+(.+?)(?:\?|$)/);if(whichContributes){groupText=whichContributes[1].trim();measureText=whichContributes[2].trim();const contribution=measureText;if(/\b(?:average|avg|mean)\b/.test(contribution))mode='average';else if(/\b(?:count|how many|number)\b/.test(contribution))mode='count';else if(/\b(?:minimum|min)\b/.test(contribution))mode='min';else if(/\b(?:maximum|max)\b/.test(contribution))mode='max';else mode='sum';}else if(ranked){groupText=ranked[1].trim();measureText=ranked[2].trim().replace(/\b(?:highest|lowest|maximum|minimum)\s+/,'').replace(/\b(?:average|avg|mean|sum|total|count)\b\s*/,'').trim();if(/\b(?:average|avg|mean)\b/.test(ranked[2]))mode='average';else if(/\b(?:count|how many|number)\b/.test(ranked[2]))mode='count';else if(/\b(?:minimum|min)\b/.test(ranked[2]))mode='min';else if(/\b(?:maximum|max)\b/.test(ranked[2]))mode='max';else mode='sum';}else if(allRanked){groupText=allRanked[1].trim();measureText=allRanked[2].trim();if(/\b(?:average|avg|mean)\b/.test(allRanked[2]))mode='average';else if(/\b(?:count|how many|number)\b/.test(allRanked[2]))mode='count';else if(/\b(?:minimum|min)\b/.test(allRanked[2]))mode='min';else if(/\b(?:maximum|max)\b/.test(allRanked[2]))mode='max';else mode='sum';}else if(by){groupText=by[1].trim();const beforeBy=q.slice(0,by.index).trim();measureText=beforeBy.replace(/^which\s+.+?\s+(?:has|have)\s+/,'').replace(/^what\s+is\s+/,'').replace(/^(show|calculate|give|find|report)\s+/,'').replace(/\b(?:top|bottom)\s+\d+\s+/,'').replace(/\b(?:highest|lowest|maximum|minimum)\s+/,'').replace(/\b(?:average|avg|mean|sum|total|count)\b\s*/,'').trim();}else{const which=q.match(/\bwhich\s+(.+?)\s+(?:has|have|with)\b/),what=q.match(/\bwhat\s+(.+?)\s+(?:has|have|with)\b/),has=q.match(/\b(?:has|have|with)\s+(.+?)(?:\?|$)/);if(which)groupText=which[1].trim();else if(what)groupText=what[1].trim();if(has)measureText=has[1].replace(/^(the|a|an)\s+/,'').replace(/\b(?:highest|lowest|maximum|minimum)\b\s*/,'').replace(/\b(?:average|avg|mean|sum|total|count)\b\s*/,'').trim();}groupText=groupText.replace(/^(the|a|an)\s+/,'').trim();return{mode,direction,limit,allRequested,groupText,measureText,explicitMode};}
  function numeric(value){if(typeof value==='number'&&Number.isFinite(value))return value;if(typeof value!=='string')return null;const cleaned=value.trim().replace(/,/g,'');if(!cleaned)return null;const n=Number(cleaned);return Number.isFinite(n)?n:null;}
  function revenueUnavailable(diagnostics,derived){const reason='Revenue cannot be calculated from this worksheet because it has no revenue or sales-amount column and no sufficient transaction data.';diagnostics.revenue_resolution='unavailable';diagnostics.derived_revenue=false;diagnostics.revenue_inputs={quantity:derived.quantity.index>=0?derived.quantity.name:null,unit_price:derived.unitPrice.index>=0?derived.unitPrice.name:null};return{success:false,route:'operation',operation:{action:'aggregate',aggregation:'sum'},error:reason,local_secure:true,diagnostics,source_mutated:false};}
  function isExplicitResolvedPriceMeasure(spec,measure,headers){if(!spec||!measure||measure.index<0)return false;const requested=normalize(spec.measureText),resolved=normalize(headers[measure.index]);return /\bprice\b/.test(requested)&&!!requested&&(requested===resolved||compact(requested)===compact(resolved));}
  function requestedChart(query){const q=normalize(query);if(!/\bchart\b/.test(q))return null;return{chartType:/\bpie\b/.test(q)?'pie':(/\bline\b/.test(q)?'line':(/\b(?:column|vertical bar)\b/.test(q)?'column':'bar'))};}
  function chartTitle(group,label,limit){const words=v=>String(v||'').replace(/[_-]+/g,' ').replace(/\s+/g,' ').trim().replace(/\b\w/g,m=>m.toUpperCase());let g=words(group);if(!/s$/i.test(g)){if(/[^aeiou]y$/i.test(g))g=g.slice(0,-1)+'ies';else if(/(s|x|z|ch|sh)$/i.test(g))g+='es';else g+='s';}return(limit!==null&&limit!==undefined?'Top '+limit+' ':'')+g+' by '+words(label);}
  function aggregate(matrix,query){const prepared=prepare(matrix),diagnostics={input_rows:Array.isArray(matrix)?matrix.length:0,input_columns:Array.isArray(matrix)?Math.max(0,...matrix.filter(Array.isArray).map(r=>r.length)):0,header_index:prepared.headerIndex,header_count:prepared.headers.filter(Boolean).length,data_rows:prepared.rows.length,aggregation_resolution:'pending',source_mutated:false};if(!prepared.headers.length||!prepared.rows.length)return{success:false,route:'operation',error:'Dataset is empty or no worksheet header/data row could be resolved.',local_secure:true,diagnostics,source_mutated:false};const spec=parse(query),group=resolveGroup(prepared.headers,spec.groupText);diagnostics.group_requested=spec.groupText;diagnostics.schema_columns=prepared.headers.slice();diagnostics.group_resolution=group.index>=0?'resolved':(group.candidates.length>1?'ambiguous':'not_found');if(group.index<0){const detail=group.candidates.length>1?`Grouping column \"${spec.groupText}\" is ambiguous; candidates: ${group.candidates.map(x=>x.name).join(', ')}.`:(/^products?$/.test(normalize(spec.groupText))?`The current worksheet does not contain product information, so product-level revenue cannot be calculated. Available columns: ${prepared.headers.join(', ')}.`:`Could not resolve grouping column \"${spec.groupText||'requested field'}\" from the current worksheet schema. Available columns: ${prepared.headers.join(', ')}.`);return{success:false,route:'operation',operation:{action:'aggregate',candidates:group.candidates.map(x=>x.name)},error:detail,local_secure:true,diagnostics,source_mutated:false};}diagnostics.resolved_group_column=prepared.headers[group.index];let measure={index:-1,requested:spec.measureText,candidates:[]},derivedRevenue=false,derivedInputs={quantity:{index:-1},unitPrice:{index:-1}};if(spec.mode!=='count'){measure=resolveMeasure(prepared.headers,spec.measureText,query);diagnostics.measure_resolution=measure.index>=0?'resolved':(measure.candidates.length>1?'ambiguous':'not_found');diagnostics.measure_requested=spec.measureText;if(measure.index<0&&revenueIntent(query)){derivedInputs=resolveDerivedRevenueInputs(prepared.headers);if(derivedInputs.quantity.index>=0&&derivedInputs.unitPrice.index>=0){derivedRevenue=true;diagnostics.revenue_resolution='derived';diagnostics.derived_revenue=true;diagnostics.revenue_inputs={quantity:prepared.headers[derivedInputs.quantity.index],unit_price:prepared.headers[derivedInputs.unitPrice.index]};}else if(measure.candidates.length===0)return revenueUnavailable(diagnostics,derivedInputs);}if(measure.index>=0 && !derivedRevenue && !spec.explicitMode && /\bprice\b/.test(normalize(spec.measureText))){if(isExplicitResolvedPriceMeasure(spec,measure,prepared.headers)&&isRankingIntent(query)){spec.mode='max';diagnostics.measure_defaulted_to='max_for_explicit_price_ranking';}else{return{success:false,route:'operation',operation:{action:'clarification',resolved_measure:prepared.headers[measure.index],question:'Do you mean highest individual '+prepared.headers[measure.index]+', average '+prepared.headers[measure.index]+', or total '+prepared.headers[measure.index]+'?'},error:'Please specify how to rank this price measure: highest individual, average, or total.',local_secure:true,diagnostics:{...diagnostics,aggregation_resolution:'clarification',resolved_measure_column:prepared.headers[measure.index]},source_mutated:false};}}if(measure.index<0&&!derivedRevenue){const detail=measure.candidates.length>1?`Measurement column \"${spec.measureText}\" is ambiguous; candidates: ${measure.candidates.map(x=>x.name).join(', ')}.`:`Could not resolve measurement column \"${spec.measureText||'requested field'}\" from the current worksheet schema.`;return{success:false,route:'operation',operation:{action:'aggregate',candidates:measure.candidates.map(x=>x.name)},error:detail,local_secure:true,diagnostics,source_mutated:false};}if(measure.index>=0)diagnostics.resolved_measure_column=prepared.headers[measure.index];}else diagnostics.measure_resolution='not_required';const groups=new Map();for(const row of prepared.rows){const key=blank(row[group.index])?null:row[group.index],mapKey=key===null?'__NULL__':`${typeof key}:${String(key)}`;if(!groups.has(mapKey))groups.set(mapKey,{key,values:[],count:0});const bucket=groups.get(mapKey);bucket.count++;if(spec.mode!=='count'){let n=null;if(derivedRevenue){const quantity=numeric(row[derivedInputs.quantity.index]),price=numeric(row[derivedInputs.unitPrice.index]);if(quantity!==null&&price!==null)n=quantity*price;}else n=numeric(row[measure.index]);if(n!==null)bucket.values.push(n);}}const output=[];for(const bucket of groups.values()){let value=bucket.count;if(spec.mode!=='count'){if(!bucket.values.length)continue;if(spec.mode==='sum')value=bucket.values.reduce((a,b)=>a+b,0);else if(spec.mode==='min')value=Math.min(...bucket.values);else if(spec.mode==='max')value=Math.max(...bucket.values);else value=bucket.values.reduce((a,b)=>a+b,0)/bucket.values.length;}output.push({key:bucket.key,value,count:bucket.count,valid_measurements:bucket.values.length});}output.sort((a,b)=>{const byValue=spec.direction==='asc'?a.value-b.value:b.value-a.value;if(byValue!==0)return byValue;const ak=a.key===null?'':String(a.key).toLowerCase(),bk=b.key===null?'':String(b.key).toLowerCase();return ak<bk?-1:ak>bk?1:0;});const namedOutput=output.filter(x=>x.key!==null);if(isRankingIntent(query)&&spec.limit===null&&!spec.allRequested){return{success:true,route:'operation',operation:{action:'rank_selection',group_by:[prepared.headers[group.index]],measure:derivedRevenue?null:(measure.index>=0?prepared.headers[measure.index]:null),derived_measure:derivedRevenue?'quantity * unit price':null,aggregation:spec.mode,sort:spec.direction,available_count:namedOutput.length,hypothetical:false,source_mutated:false},message:'How many '+prepared.headers[group.index]+' would you like to see?',local_secure:true,diagnostics:{...diagnostics,aggregation_resolution:'resolved',group_count:output.length,named_group_count:namedOutput.length,returned_group_count:0,ranking_requires_count:true,tie_policy:'Exact requested count; equal-value ties are broken deterministically by group label.'},source_mutated:false};}let selected=output;if(spec.limit!==null)selected=namedOutput.slice(0,spec.limit);const hypothetical=!derivedRevenue&&measure.index>=0&&/\bhypothetical\b/i.test(String(prepared.headers[measure.index]));const measureName=measure.index>=0?prepared.headers[measure.index]:(derivedRevenue?'Revenue':spec.measureText||'Value');const cleanMeasure=measureName.replace(/\s*\(\s*hypothetical\s*\)/i,'').trim();let label;if(spec.mode==='count')label='Count';else if(spec.mode==='sum')label='Total '+(hypothetical?'Hypothetical ':'')+cleanMeasure;else if(spec.mode==='average')label='Average '+(hypothetical?'Hypothetical ':'')+cleanMeasure;else if(spec.mode==='min')label='Minimum '+(hypothetical?'Hypothetical ':'')+cleanMeasure;else label='Maximum '+(hypothetical?'Hypothetical ':'')+cleanMeasure;const rows=selected.map(x=>({[prepared.headers[group.index]]:x.key,[label]:Number.isInteger(x.value)?x.value:Number(x.value.toFixed(10))})),columns=[prepared.headers[group.index],label];diagnostics.aggregation_resolution='resolved';diagnostics.group_count=output.length;diagnostics.named_group_count=namedOutput.length;diagnostics.returned_group_count=rows.length;diagnostics.operation=spec.mode+'_by_group';diagnostics.hypothetical=hypothetical;diagnostics.ranking=spec.limit!==null||isRankingIntent(query);diagnostics.tie_policy='Exact requested count; equal-value ties are broken deterministically by group label.';return{success:true,route:'operation',operation:{action:'aggregate',group_by:[prepared.headers[group.index]],measure:derivedRevenue?null:(measure.index>=0?prepared.headers[measure.index]:null),derived_measure:derivedRevenue?'quantity * unit price':null,aggregation:spec.mode,sort:spec.direction,limit:spec.limit,columns,rows,row_count:rows.length,hypothetical,source_mutated:false,chart:(requestedChart(query)?{chartType:requestedChart(query).chartType,categoryColumn:prepared.headers[group.index],valueColumn:label,title:chartTitle(prepared.headers[group.index],label,spec.limit),columns}:null)},message:(hypothetical?'HYPOTHETICAL REVENUE: ':'')+'Calculated '+label+' by '+prepared.headers[group.index]+' locally ('+rows.length+' result groups).',local_secure:true,diagnostics,source_mutated:false};}

  // Resolve every qualifier before grouping. Never rank an unfiltered fallback.
  function conditionalAggregate(matrix, query) {
    const suffix = query.match(/\s+(for(?!\s+each\b)|where|with)\s+(.+?)\s*[?.]?\s*$/i);
    if (suffix && suffix[1].toLowerCase() === 'with' && !/\b(by|per|each)\b/i.test(query.slice(0, suffix.index))) {
      return aggregate(matrix, query);
    }
    const formula = /\s+as\s+(?:the\s+)?sum\s+of\s+(.+?)\s*(?:\btimes\b|\bmultiplied by\b|[×*])\s*(.+?)\s*[?.]?\s*$/i;
    if (!suffix && !formula.test(query)) return aggregate(matrix, query);
    let {headers, rows} = prepare(matrix);
    const fail = error => ({success:false, route:'operation', error, local_secure:true, source_mutated:false});
    function column(name) {
      const hits = infos(headers).filter(h => h.c === compact(name));
      return hits.length === 1 ? hits[0].i : -1;
    }
    const literal = value => String(value ?? '').trim().toLowerCase();
    const applied = [];
    if (suffix) {
      query = query.slice(0, suffix.index);
      const clause = suffix[2].replace(/\s+only$/i, '').trim();
      if (clause.length > 512 || clause.split(/\s+/).length > 32) return fail('Please shorten the filter.');
      const predicateGroups = [];
      for (const groupClause of clause.split(/\s+or\s+/i)) {
        const predicates = [];
      for (const part of groupClause.split(/\s+and\s+/i)) {
        const condition = part.match(/^(.+?)\s*(>=|<=|!=|=|>|<|\bis\b|\bequals?\b|\babove\b|\bbelow\b)\s*(.+)$/i);
        if (condition) {
          const index = column(condition[1]);
          if (index < 0) return fail('Please specify an unambiguous filter column.');
          const op = condition[2].toLowerCase();
          const value = literal(condition[3].replace(/^["']|["']$/g, ''));
          if (['=', 'is', 'equal', 'equals', '!='].includes(op)) {
            predicates.push(row => (literal(row[index]) === value) !== (op === '!='));
          } else {
            const target = numeric(value);
            if (target === null) return fail('This comparison needs a numeric threshold.');
            predicates.push(row => {
              const n = numeric(row[index]);
              if (n === null) return false;
              if (op === '>=') return n >= target;
              if (op === '<=') return n <= target;
              return op === '>' || op === 'above' ? n > target : n < target;
            });
          }
          applied.push(headers[index]);
          continue;
        }
        // Match categorical phrases against complete cell values, locally only.
        const words = literal(part).replace(/\s+(?:orders?|tickets?|items?|records?|rows?|transactions?|entries|sales)$/,'').split(/\s+/);
        while (words.length) {
          let match;
          for (let size = words.length; size > 0; size--) {
            const value = words.slice(0, size).join(' ');
            const hits = headers.map((_, i) => i).filter(i => rows.some(row => literal(row[i]) === value));
            if (hits.length > 1) return fail('This value occurs in several columns. Specify the column.');
            if (hits.length === 1) {
              match = row => literal(row[hits[0]]) === value;
              applied.push(headers[hits[0]]);
              words.splice(0, size);
              break;
            }
          }
          if (!match) return fail('Could not resolve every filter. Specify column = value.');
          predicates.push(match);
        }
      }
        predicateGroups.push(predicates);
      }
      rows = rows.filter(row => predicateGroups.some(group => group.every(test => test(row))));
      if (!rows.length) return fail('No rows matched the requested filters.');
    }
    const product = query.match(formula);
    if (product) {
      const left = column(product[1]), right = column(product[2]);
      const group = query.slice(0, product.index).match(/\b(?:by|per)\s+(.+)$/i);
      if (!group || left < 0 || right < 0) return fail('Specify a grouping column and two numeric columns to multiply.');
      const name = headers[left] + ' times ' + headers[right];
      if (headers.some(h => compact(h) === compact(name))) return fail('The calculated name conflicts with an existing column.');
      headers.push(name);
      for (const row of rows) {
        const a = numeric(row[left]), b = numeric(row[right]);
        if (a === null || b === null || !Number.isFinite(a*b)) return fail('Both factors must contain finite numbers.');
        row.push(a*b);
      }
      query = 'Sum ' + name + ' by ' + group[1];
    }
    const result = aggregate([headers, ...rows], query);
    if (result.success && applied.length) {
      result.message += ' Filtered on ' + applied.join(', ') + ' (' + rows.length + ' matching rows).';
    }
    return result;
  }

  window.executeSecureExcelQuery=async function(optionsJson){try{const options=typeof optionsJson==='string'?JSON.parse(optionsJson):optionsJson,query=String(options&&options.query||'').trim(),normalized=normalize(query),rows=options&&Array.isArray(options.rows)?options.rows:[],existingGroupedCount=/\b(?:count|how many|number of)\b/.test(normalized)&&/\b(?:each|per|by|group(?:ed)?\s+by)\b/.test(normalized);let raw;if(looksLikeFilteredCount(query))raw=filteredCount(rows,query);else if(existingGroupedCount && !/\b(?:for|where|with)\b/.test(normalized))raw=JSON.parse(await previousExecute(optionsJson));else if(looksLikeAggregation(query))raw=conditionalAggregate(rows,query);else raw=JSON.parse(await previousExecute(optionsJson));if(window.InsightFlowAnswerVerification){raw.verification=window.InsightFlowAnswerVerification.verify(rows,raw,query);raw.confidence=raw.verification.confidence;}return JSON.stringify(raw);}catch(error){return JSON.stringify({success:false,route:'operation',error:`Local Excel operation failed: ${error}`,local_secure:true,source_mutated:false,confidence:'Needs review'});}};
})();

// Mac-local statistical extensions. This wrapper keeps the existing planner
// intact and handles explicit median/mode requests deterministically.
(function () {
  const previous = window.executeSecureExcelQuery;
  const norm = value => String(value ?? '').toLowerCase().replace(/[^a-z0-9]+/g, ' ').trim();
  const number = value => { const n = Number(String(value ?? '').replace(/,/g, '')); return Number.isFinite(n) ? n : null; };
  window.executeSecureExcelQuery = async function (optionsJson) {
    const options = typeof optionsJson === 'string' ? JSON.parse(optionsJson) : optionsJson;
    const query = String(options?.query ?? '');
    const normalized = norm(query);
    const match = normalized.match(/\b(median|mode|most common)\s+(.+?)\s+by\s+(.+?)(?:\?|$)/);
    if (!match || !Array.isArray(options?.rows)) return previous(optionsJson);
    const matrix = options.rows;
    const headers = matrix[0]?.map(value => String(value ?? '').trim()) ?? [];
    const measure = headers.findIndex(value => norm(value) === norm(match[2]));
    const group = headers.findIndex(value => norm(value) === norm(match[3]));
    if (measure < 0 || group < 0) return JSON.stringify({success:false, route:'operation', error:'Could not resolve the requested statistical columns.', local_secure:true, source_mutated:false});
    const buckets = new Map();
    for (const row of matrix.slice(1)) {
      const key = row[group];
      const values = buckets.get(key) ?? [];
      if (match[1] === 'mode' || match[1] === 'most common') values.push(String(row[measure] ?? ''));
      else { const value = number(row[measure]); if (value !== null) values.push(value); }
      buckets.set(key, values);
    }
    const rows = [];
    for (const [key, values] of buckets) {
      if (!values.length) continue;
      let value;
      if (match[1] === 'mode' || match[1] === 'most common') {
        const counts = new Map(values.map(item => [item, values.filter(value => value === item).length]));
        value = [...counts.entries()].sort((a, b) => b[1] - a[1] || a[0].localeCompare(b[0]))[0][0];
      } else {
        values.sort((a, b) => a - b);
        const middle = Math.floor(values.length / 2);
        value = values.length % 2 ? values[middle] : (values[middle - 1] + values[middle]) / 2;
      }
      rows.push({[headers[group]]: key, [match[1] === 'median' ? `Median ${headers[measure]}` : `Mode ${headers[measure]}`]: value});
    }
    return JSON.stringify({success:true, route:'operation', operation:{action:'aggregate', aggregation:match[1] === 'median' ? 'median' : 'mode', group_by:[headers[group]], columns:Object.keys(rows[0] ?? {}), rows, row_count:rows.length, source_mutated:false}, local_secure:true, diagnostics:{statistic_verified:true, data_rows:matrix.length - 1}, source_mutated:false});
  };
})();
