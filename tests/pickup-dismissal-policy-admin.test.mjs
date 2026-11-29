import assert from 'node:assert/strict';
import test from 'node:test';
import {
  parsePickupDismissalPolicies, pickupPolicyMutationArgs, fetchPickupDismissalPolicies,
  createPickupDismissalPolicy, replacePickupDismissalPolicy, fetchActivePickupClasses,
} from '../src/lib/domains/pickupPolicyAdmin.ts';

const id = '10000000-0000-4000-9500-000000000050';
const classId = '10000000-0000-4000-9500-000000000020';
const input = { classId: null, weekday: 0, opensAt: '14:00', closesAt: '18:30',
  effectiveFrom: '2026-09-01', effectiveUntil: null, reason: '  School dismissal  ' };
const receipt = { policyId: id, revision: 1, timezone: 'Africa/Tunis', effectiveFrom: input.effectiveFrom, effectiveUntil: null };
const row = { ...input, id, className: null, revision: 1, createdAt: '2026-11-28T12:00:00Z' };

test('policy reader validates schoolwide and class rows and preserves empty success', async () => {
  assert.deepEqual(parsePickupDismissalPolicies([]), []);
  assert.deepEqual(parsePickupDismissalPolicies([row, {...row,classId,className:'CP A'}]), [row,{...row,classId,className:'CP A'}]);
  assert.throws(() => parsePickupDismissalPolicies([{...row,weekday:7}]));
  assert.throws(() => parsePickupDismissalPolicies([{...row,classId,className:null}]));
  assert.throws(() => parsePickupDismissalPolicies(null));
  const calls = [];
  assert.deepEqual(await fetchPickupDismissalPolicies(true,{rpc:async (...args)=>{calls.push(args);return {data:[row],error:null};}}),[row]);
  assert.deepEqual(calls,[['list_pickup_dismissal_policies',{p_include_expired:true}]]);
});

test('create covers all weekdays and both scopes; replacement preserves scope by policy id', async () => {
  const calls=[];
  const client={rpc:async (...args)=>{calls.push(args);return {data:receipt,error:null};}};
  for (let weekday=0;weekday<=6;weekday++) {
    for (const scope of [null,classId]) {
      assert.deepEqual(await createPickupDismissalPolicy({...input,weekday,classId:scope},client),receipt);
      assert.deepEqual(calls.at(-1),['create_pickup_dismissal_policy',{...pickupPolicyMutationArgs(input),p_class_id:scope,p_weekday:weekday}]);
    }
  }
  await replacePickupDismissalPolicy(id,input,client);
  assert.deepEqual(calls.at(-1),['replace_pickup_dismissal_policy',{...pickupPolicyMutationArgs(input),p_policy_id:id}]);
});

test('invalid policy inputs and server failures fail closed', async () => {
  for(const changes of [{weekday:-1},{weekday:7},{opensAt:'19:00'},{effectiveFrom:'2026-02-30'},{effectiveUntil:'2026-01-01'},{reason:' '}]) {
    assert.throws(()=>pickupPolicyMutationArgs({...input,...changes}),/invalid_dismissal_policy/);
  }
  await assert.rejects(fetchPickupDismissalPolicies(false,{rpc:async()=>({data:null,error:{message:'dismissal_policy_authority_required'}})}),/dismissal_policy_authority_required/);
  await assert.rejects(createPickupDismissalPolicy(input,{rpc:async()=>({data:{},error:null})}),/invalid_dismissal_policy_receipt/);
});

test('active classes are scoped to the single active academic year', async () => {
  const calls=[];
  const client={from(table){calls.push(['from',table]); const query={
    select(fields){calls.push(['select',fields]);return this;},
    eq(key,value){calls.push(['eq',key,value]);return this;},
    order(key){calls.push(['order',key]);return this;},
    then(resolve){return Promise.resolve({data:table==='academic_years'?[{id}]:[{id:classId,name:'CP A'}],error:null}).then(resolve);}
  };return query;}};
  assert.deepEqual(await fetchActivePickupClasses(client),[{id:classId,name:'CP A'}]);
  assert.deepEqual(calls,[['from','academic_years'],['select','id'],['eq','is_active',true],['from','school_classes'],['select','id,name'],['eq','academic_year_id',id],['eq','is_archived',false],['order','name']]);
});

test('Telegram dismissal policy screen routes reads, classes, and writes through the verified gateway', async () => {
  const calls = [];
  const client = {
    functions: { invoke: async (name, {body}) => {
      calls.push({name,body});
      const data = body.operation === 'pickup.dismissalPolicies' ? [row]
        : body.operation === 'pickup.activeClasses' ? [{id:classId,name:'CP A'}]
          : receipt;
      return {data,error:null};
    }},
    rpc() { throw new Error('Telegram must not call PostgREST RPC directly'); },
    from() { throw new Error('Telegram must not query PostgREST tables directly'); },
  };
  globalThis.window = {Telegram:{WebApp:{initData:'signed-init-data'}}};
  try {
    assert.deepEqual(await fetchPickupDismissalPolicies(false,client),[row]);
    assert.deepEqual(await fetchActivePickupClasses(client),[{id:classId,name:'CP A'}]);
    assert.deepEqual(await createPickupDismissalPolicy(input,client),receipt);
    assert.deepEqual(await replacePickupDismissalPolicy(id,input,client),receipt);
    assert.deepEqual(calls.map(({body})=>body.operation),[
      'pickup.dismissalPolicies','pickup.activeClasses',
      'pickup.createDismissalPolicy','pickup.replaceDismissalPolicy',
    ]);
    assert.ok(calls.every(({name,body})=>name==='telegram-private-ops' && body.initData==='signed-init-data'));
  } finally {
    delete globalThis.window;
  }
});

test('Telegram runtime without initData fails closed instead of using direct PostgREST', async () => {
  const client = {
    functions: { invoke: async () => { throw new Error('gateway must not be called without initData'); } },
    rpc() { throw new Error('Telegram must not fall back to direct PostgREST RPC'); },
    from() { throw new Error('Telegram must not query PostgREST tables directly'); },
  };
  globalThis.window = {Telegram:{WebApp:{}}};
  try {
    await assert.rejects(fetchPickupDismissalPolicies(false,client), /actor_unauthenticated/);
  } finally {
    delete globalThis.window;
  }
});
