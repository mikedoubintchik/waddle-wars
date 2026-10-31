import test from 'node:test';
import assert from 'node:assert/strict';
import { DatabaseSync } from 'node:sqlite';
import {readFileSync} from 'node:fs';
import {recordCommerceOutcome,recordRevenueCatOutcomes} from '../leaderboard/src/commerce_analytics.mjs';
function environment() {
 const db=new DatabaseSync(':memory:');db.exec(readFileSync(new URL('../web-host/migrations/0001_analytics.sql',import.meta.url),'utf8'));
 return {db,COMMERCE_MODE:'live',ANALYTICS_ENABLED:'true',ANALYTICS_PRODUCTS:'founder',ANALYTICS_BUILD:'commerce-test',
  ANALYTICS_DB:{
   prepare(sql) { return {bind(...args) { return {run:async()=>db.prepare(sql).run(...args)}; }}; },
   async batch(items) {for(const item of items) await item.run();}
  }
 };
}
test('live verified outcomes are idempotent and exclude raw transaction identifiers',async()=>{
 const env=environment();await recordCommerceOutcome(env,'apple','raw-transaction-secret','founder','active');await recordCommerceOutcome(env,'apple','raw-transaction-secret','founder','active');await recordCommerceOutcome(env,'apple','raw-transaction-secret','founder','refunded');
 const rows=env.db.prepare('SELECT * FROM analytics_commerce ORDER BY outcome').all();assert.equal(rows.length,2);assert.ok(rows.every(x=>/^[a-f0-9]{64}$/.test(x.event_id)));assert.ok(rows.every(x=>x.amount_minor===null&&x.currency===null));assert.ok(!JSON.stringify(rows).includes('raw-transaction-secret'));
});
test('test purchases, unsupported providers, and disputes do not become sales/refunds',async()=>{
 const env=environment();env.COMMERCE_MODE='test';assert.equal(await recordCommerceOutcome(env,'apple','transaction','founder','active'),false);
 env.COMMERCE_MODE='live';assert.equal(await recordCommerceOutcome(env,'revenuecat','transaction','founder','active'),false);assert.equal(await recordCommerceOutcome(env,'stripe','transaction','founder','disputed'),false);assert.equal(env.db.prepare('SELECT count(*) n FROM analytics_commerce').get().n,0);
});
test('Stripe keeps verified minor units and currency',async()=>{
 const env=environment();await recordCommerceOutcome(env,'stripe','cs_example','founder','active',499,'USD');const row=env.db.prepare('SELECT * FROM analytics_commerce').get();assert.equal(row.platform,'web');assert.equal(row.amount_minor,499);assert.equal(row.currency,'USD');
});
test('analytics failure cannot interrupt purchase fulfillment or log sensitive detail',async()=>{
 const env=environment();env.ANALYTICS_DB.prepare=()=>{throw Error('secret receipt body')};const logs=[];const original=console.error;console.error=(...x)=>logs.push(x);
 try {assert.equal(await recordCommerceOutcome(env,'apple','secret-transaction','founder','active'),false);} finally {console.error=original;}
 assert.deepEqual(logs,[['analytics: commerce_write_failed']]);
});
test('RevenueCat accepted transaction history uses one selected authority and explicit refunds only',async()=>{
 const env=environment();const item={key:'live:app_store:private-id',store:'app_store',product_id:'founder',refunded:false};
 assert.equal(await recordRevenueCatOutcomes(env,[item]),false);
 env.ANALYTICS_COMMERCE_SOURCE='revenuecat';
 assert.equal(await recordCommerceOutcome(env,'apple','direct-id','founder','active'),false);
 await recordRevenueCatOutcomes(env,[item]);await recordRevenueCatOutcomes(env,[item]);
 assert.equal(env.db.prepare('SELECT count(*) n FROM analytics_commerce').get().n,1);
 await recordRevenueCatOutcomes(env,[]); // Empty entitlement/history is not a refund.
 assert.equal(env.db.prepare("SELECT count(*) n FROM analytics_commerce WHERE outcome='refund'").get().n,0);
 await recordRevenueCatOutcomes(env,[{...item,refunded:true}]);
 const rows=env.db.prepare('SELECT * FROM analytics_commerce').all();assert.equal(rows.length,2);assert.ok(rows.every(x=>x.provider==='revenuecat_apple'&&x.amount_minor===null));assert.ok(!JSON.stringify(rows).includes('private-id'));
});
