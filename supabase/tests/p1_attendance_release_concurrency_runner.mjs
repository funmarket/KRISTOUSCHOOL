#!/usr/bin/env node
// Real PostgreSQL sessions in the explicitly disposable local Supabase container.
// No DATABASE_URL or hosted target is accepted. Fixtures intentionally remain until db reset.
import assert from 'node:assert/strict';
import { spawn, spawnSync } from 'node:child_process';
import { readFileSync } from 'node:fs';
import { createInterface } from 'node:readline';

if (process.env.P1_DISPOSABLE_DB !== '1') throw new Error('Set P1_DISPOSABLE_DB=1 for isolated local Supabase only');
const container = 'supabase_db_kristouschool-local';
const args = ['exec', '-i', container, 'psql', '-U', 'postgres', '-d', 'postgres', '-X', '-qAt'];
const id = n => `10000000-0000-4000-9500-${String(n).padStart(12, '0')}`;
const today = "(clock_timestamp() at time zone 'Africa/Tunis')::date";
const classId = id(20);
const clock = `create or replace function public.pickup_class_timing_now() returns timestamptz language sql volatile set search_path=pg_catalog as $$ select ((${today} + time '12:00') at time zone 'Africa/Tunis'); $$;`;
function sql(text) {
  const result = spawnSync('docker', [...args, '-v', 'ON_ERROR_STOP=1'], {
    input: `set statement_timeout='12s'; set lock_timeout='8s'; ${text}`, encoding: 'utf8', timeout: 20000,
  });
  if (result.error || result.status !== 0) throw new Error(result.stderr || result.error?.message || 'local psql failed');
  return result.stdout.trim();
}
class Session {
  constructor(name) {
    this.lines = []; this.errors = []; this.sequence = 0;
    this.process = spawn('docker', [...args, '-v', 'ON_ERROR_STOP=0']);
    createInterface({ input: this.process.stdout }).on('line', line => this.lines.push(line));
    createInterface({ input: this.process.stderr }).on('line', line => this.errors.push(line));
    this.process.on('error', error => this.errors.push(error.message));
    this.process.on('close', () => { this.closed = true; });
    this.name = name;
  }
  async exec(text) {
    const marker = `P1_END_${this.name}_${++this.sequence}`;
    const start = this.lines.length, errorStart = this.errors.length;
    this.process.stdin.write(`${text}\n\\echo ${marker}\n`);
    const deadline = Date.now() + 16000;
    while (!this.lines.slice(start).includes(marker)) {
      if (this.closed || Date.now() > deadline) throw new Error(`${this.name}: session timeout/exit ${this.errors.slice(errorStart).join('\n')}`);
      await new Promise(resolve => setTimeout(resolve, 15));
    }
    assert.deepEqual(this.errors.slice(errorStart).filter(line => /ERROR|FATAL|deadlock detected/i.test(line)), [], this.name);
    return this.lines.slice(start, this.lines.indexOf(marker, start)).filter(Boolean);
  }
  async begin(user = 1) {
    const rows = await this.exec(`begin; set local statement_timeout='12s'; set local lock_timeout='8s'; select pg_backend_pid();`);
    this.pid = Number(rows.at(-1));
    assert.ok(Number.isInteger(this.pid) && this.pid > 0);
    await this.exec(auth(user));
  }
  close() { this.process.stdin.end(); this.process.kill('SIGTERM'); }
}
function auth(user) {
  return `select set_config('request.jwt.claim.sub','${id(user)}',true); select set_config('request.jwt.claims','{"sub":"${id(user)}","role":"authenticated"}',true); set local role authenticated;`;
}
function adjust(request, cls = 20, version = 0) {
  return `public.adjust_class_session_timing('${id(cls)}',15,${version},'${id(request)}',null,'P1 concurrent adjustment')`;
}
function expectError(expression, message) {
  return `do $$ begin perform ${expression}; raise exception 'expected error missing'; exception when sqlstate 'P0001' then if sqlerrm <> '${message}' then raise; end if; end $$;`;
}
async function blocked(waiter, blocker) {
  const deadline = Date.now() + 5000;
  while (Date.now() < deadline) {
    if (sql(`select ${blocker.pid}=any(pg_blocking_pids(${waiter.pid}));`) === 't') return;
    await new Promise(resolve => setTimeout(resolve, 30));
  }
  throw new Error(`No actual PostgreSQL lock wait: ${waiter.name} on ${blocker.name}`);
}
const a = new Session('A'), b = new Session('B');
let originalClock;
try {
  assert.equal(sql(`select count(*) from public.profiles where id::text like '10000000-0000-4000-9500-%';`), '0', 'db reset required before runner');
  originalClock = sql("select pg_get_functiondef('public.pickup_class_timing_now()'::regprocedure);");
  const source = readFileSync(new URL('./attendance_session_timing_and_pickup_feed.test.sql', import.meta.url), 'utf8');
  const fixture = source.split('-- P1_FIXTURE_BEGIN:')[1]?.split('-- P1_FIXTURE_END')[0];
  assert.ok(fixture, 'single shared SQL fixture block exists');
  sql(`begin; -- P1_FIXTURE_BEGIN:${fixture}\n${clock} commit;`);

  await a.begin(); await b.begin();
  await a.exec(`select ${adjust(301)};`);
  const firstRace = b.exec(expectError(adjust(302), 'version_conflict'));
  await blocked(b, a); await a.exec('commit;'); await firstRace; await b.exec('commit;');
  assert.equal(sql(`select version from public.class_session_timing_overrides where class_id='${classId}';`), '1');
  assert.equal(sql(`select count(*) from public.class_session_timing_events where class_id='${classId}';`), '1');
  console.log('PASS first-write serialization: one adjustment, one stale-version denial');

  await a.begin(); await b.begin();
  const receipt = (await a.exec(`select ${adjust(303, 21)};`)).at(-1);
  const replay = b.exec(`select ${adjust(303, 21)};`);
  await blocked(b, a); await a.exec('commit;');
  assert.deepEqual(JSON.parse((await replay).at(-1)), JSON.parse(receipt)); await b.exec('commit;');
  assert.equal(sql(`select count(*) from public.class_session_timing_events where class_id='${id(21)}';`), '1');
  console.log('PASS concurrent identical retries: exact receipt, exactly one event');

  await a.begin(); await b.begin(3);
  await a.exec(`select pg_advisory_xact_lock(hashtextextended('class_session_timing_key:${classId}:'||${today}::text,0));`);
  const revoked = b.exec(expectError(adjust(304, 20, 1), 'timing_authority_required'));
  await blocked(b, a);
  sql(`update public.teacher_class_assignments set active=false where teacher_user_id='${id(3)}';`);
  await a.exec('commit;'); await revoked; await b.exec('commit;');
  sql(`update public.teacher_class_assignments set active=true where teacher_user_id='${id(3)}';`);
  assert.equal(sql(`select count(*) from public.class_session_timing_events where class_id='${classId}';`), '1');
  console.log('PASS post-wait revocation denies mutation');

  const marks = [30,31,32,33,34,35].map((n,i) => ({ studentId:id(n), mark:['PRESENT','LATE','ABSENT','EXCUSED','PRESENT','PRESENT'][i] }));
  function save(version, request, entries) {
    return `public.save_attendance_register('${classId}',${today},${version},public.get_attendance_register('${classId}',${today},'${id(3)}')->>'rosterFingerprint','${id(request)}','${JSON.stringify(entries)}'::jsonb,true,'P1 concurrent correction','${id(3)}')`;
  }
  sql(`begin; ${auth(3)} select ${save(0,400,marks)}; commit;`);
  sql(`update public.pickup_cycles set state='PARENT_ARRIVED',version=2,arrival_at=clock_timestamp(),arrival_actor_user_id='${id(6)}',collector_id=case student_id when '${id(30)}' then '${id(70)}'::uuid else '${id(71)}'::uuid end where class_id='${classId}' and school_date=${today};`);
  const cycle = n => sql(`select cycle_id from public.pickup_cycles where student_id='${id(n)}' and school_date=${today};`);
  const release = (n,request) => `public.release_pupil('${cycle(n)}','${id(n+40)}','${id(request)}',2,true,null)`;

  await a.begin(3); await b.begin();
  await a.exec(`select ${save(1,401,[{studentId:id(30),mark:'ABSENT'}])};`);
  const deniedRelease = b.exec(expectError(release(30,410),'attendance_ineligible'));
  await blocked(b,a); await a.exec('commit;'); await deniedRelease; await b.exec('commit;');
  assert.equal(sql(`select state from public.pickup_cycles where student_id='${id(30)}' and school_date=${today};`), 'PARENT_ARRIVED');
  console.log('PASS attendance wins: release waits and rejects corrected absence');

  await a.begin(); await b.begin(3);
  await a.exec(`select ${release(31,411)};`);
  const corrected = b.exec(`select ${save(2,402,[{studentId:id(30),mark:'PRESENT'}])};`);
  await blocked(b,a); await a.exec('commit;'); await corrected; await b.exec('commit;');
  assert.equal(sql(`select state from public.pickup_cycles where student_id='${id(31)}' and school_date=${today};`), 'RELEASED');
  assert.equal(sql(`select count(*) from public.pickup_cycles where class_id='${classId}' and school_date=${today};`), '2');
  assert.equal(sql(`select count(*) from public.pickup_events where class_id='${classId}' and action='CYCLE_PROVISIONED';`), '2');
  assert.equal(sql(`select count(*) from public.pickup_events where class_id='${classId}' and action='CHILD_RELEASED';`), '1');
  assert.equal(sql(`select mark from public.attendance_entries where student_id='${id(30)}';`), 'PRESENT');
  console.log('PASS release wins: correction waits, custody retained, no duplicate cycles/events');

  // R2: two independent authenticated operators race the delegated class/day reconciler.
  // Provisioning must converge through the same advisory-locked Pickup owner.
  await a.begin(1); await b.begin(1);
  const reconcile = `public.provision_pickup_cycles(${today})`;
  const firstReceipt = (await a.exec(`select ${reconcile};`)).at(-1);
  const duplicateReconcile = b.exec(`select ${reconcile};`);
  await blocked(b, a); await a.exec('commit;');
  const secondReceipt = (await duplicateReconcile).at(-1); await b.exec('commit;');
  assert.deepEqual(JSON.parse(secondReceipt), JSON.parse(firstReceipt));
  assert.equal(sql(`select count(*) from public.pickup_cycles where class_id='${classId}' and school_date=${today} and state in ('WAITING','PARENT_ARRIVED');`), '1');
  assert.equal(sql(`select count(*) from public.pickup_events where class_id='${classId}' and action='CYCLE_PROVISIONED';`), '2');
  console.log('PASS R2 concurrent class/day reconciliation: real advisory-lock wait, same receipt, no duplicate active cycle/event');
  console.log('Pickup concurrency: 6 scenarios passed, 0 deadlocks, committed-state assertions passed');
} finally {
  for (const session of [a,b]) {
    try { await session.exec('rollback;'); } catch { /* preserve primary failure */ }
    session.close();
  }
  if (originalClock) sql(originalClock);
}
