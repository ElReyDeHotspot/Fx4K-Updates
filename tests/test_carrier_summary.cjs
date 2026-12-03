const fs = require('fs');
const assert = require('node:assert/strict');
const path = require('path');
const source = path.resolve(process.argv[2] || '../customgui-source');
const ts = require(path.join(source, 'node_modules/typescript'));
const code = ts.transpileModule(fs.readFileSync(path.join(source, 'lib/carrier-aggregation.ts'), 'utf8'), {
  compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2020 },
}).outputText;
const m = { exports: {} };
new Function('exports', 'require', 'module', code)(m.exports, require, m);
const {summarise, computeSegmentShares, reconcileCarriers, nativeAggregationLabel} = m.exports;
const carrier = (technology, band, earfcn, bandwidth_mhz, type='SCC') => ({technology,band,earfcn,bandwidth_mhz,type});
const resolve = cs => reconcileCarriers([], cs, '5G-SA', 1000);
const nr = resolve([carrier('NR','N25',389070,20,'PCC'),carrier('NR','NR',507870,null),carrier('NR','NR',530190,null)]);
assert.deepEqual(Object.assign({}, summarise(nr,'5G-SA')), {
  activeCount:3,totalMhz:null,previousTotalMhz:null,knownMhz:20,releasedCount:0,lteCa:false,nrCa:true,endc:false,
});
assert.deepEqual(computeSegmentShares([20,0,0]), [100/3,100/3,100/3]);
assert.deepEqual(computeSegmentShares([20,null,null]), [100/3,100/3,100/3]);
const complete=resolve([carrier('NR','N25',389070,20,'PCC'),carrier('NR','N41',507870,100)]);
assert.equal(summarise(complete,'5G-SA').totalMhz,120);
assert.equal(summarise([], '5G-SA').totalMhz,null);
assert.equal(summarise(resolve([carrier('LTE','B12',650,10,'PCC')]),'LTE').totalMhz,10);
const released=nr.map((c,i)=>({...c,released:i===2}));
assert.equal(summarise(released,'5G-SA').previousTotalMhz,null);
assert.equal(summarise(released,'5G-SA').totalMhz,null);
const lteMissing = {available:false,active:null};
const nrActive = {available:true,active:true};
assert.equal(nativeAggregationLabel('5G-SA',false,nrActive,lteMissing),'Multiple NR serving carriers');
assert.equal(nativeAggregationLabel('5G-NSA',false,nrActive,lteMissing),'Multiple NR serving carriers');
assert.equal(nativeAggregationLabel('5G-SA',true,nrActive,lteMissing),'CA data unavailable');
assert.equal(nativeAggregationLabel('LTE',false,nrActive,lteMissing),'CA data unavailable');
assert.equal(nativeAggregationLabel('5G-SA',false,{available:true,active:false},lteMissing),'NR CA not active');
assert.equal(nativeAggregationLabel('5G-SA',false,{available:true,active:null},lteMissing),'NR activation unconfirmed');
assert.equal(nativeAggregationLabel('5G-SA',false,{available:false},lteMissing),null);
const enriched=nr.map(c=>({...c,band:c.band==='NR'?'N41':c.band,bandwidth_mhz:c.band==='NR'?50:c.bandwidth_mhz}));
assert.equal(reconcileCarriers(nr,enriched,'5G-SA',2000).length,3);
console.log('16 carrier summary and status checks passed');
