import { initializeTestEnvironment, assertSucceeds, assertFails } from '@firebase/rules-unit-testing';
import { ref, set, get, update, remove } from 'firebase/database';
import fs from 'fs';
const env = await initializeTestEnvironment({ projectId: 'demo-test',
  database: { rules: fs.readFileSync('database.rules.json', 'utf8'), host: '127.0.0.1', port: 9000 } });
await env.withSecurityRulesDisabled(async c => {
  await set(ref(c.database(), '/'), {
    owner: 'own', members: { mem: true, noacc: true, mem1: true, flo: true },
    access: { mem: { 0: { all: true } }, mem1: { 1: { floors: { 0: true } } }, flo: { 0: { floors: { 1: true } } } },
    users: { mem: { email: 'm@x.dz', role: 'user' } },
    homes: [{ name: 'Villa', simulatorOrder: 'none', floors: [
      { name: 'G', lamps: [{ name: 'L1', order: 'none', state: 0, locked: 'none', lockstate: false }] },
      { name: 'F1', lamps: [{ name: 'L2', order: 'none', state: 0, locked: 'none', lockstate: false }] } ] },
      { name: 'Flat', simulatorOrder: 'none', floors: [
      { name: 'G', lamps: [{ name: 'L1', order: 'none', state: 0, locked: 'none', lockstate: false }] } ] }],
    boardAccounts: { brd: { home: '0', floor: '1', boardId: 'shm-1' } },
    boards: { 'shm-1': { home: 0, floor: 1, account: 'brd', cmd: 'none' }, 'shm-2': { home: 0, floor: 0, account: 'x', cmd: 'none' } },
  });
});
const db = u => env.authenticatedContext(u).database();
const own = db('own'), mem = db('mem'), brd = db('brd'), str = db('stranger');
const noacc = db('noacc'), mem1 = db('mem1'), flo = db('flo');
let n = 0, bad = 0;
async function t(name, p, ok) { n++; try { await (ok ? assertSucceeds(p) : assertFails(p)); } catch (e) { bad++; console.log('FAIL', name, e.message); } }
await t('member order', set(ref(mem, 'homes/0/floors/1/lamps/0/order'), 40), true);
await t('member state denied', set(ref(mem, 'homes/0/floors/1/lamps/0/state'), 40), false);
await t('member lockstate denied', set(ref(mem, 'homes/0/floors/1/lamps/0/lockstate'), true), false);
await t('member floor simState denied', set(ref(mem, 'homes/0/floors/1/simulatorState'), true), false);
await t('member home simOrder denied (v2.3 per floor)', set(ref(mem, 'homes/0/simulatorOrder'), true), false);
await t('member floor simOrder', set(ref(mem, 'homes/0/floors/1/simulatorOrder'), true), true);
await t('member floor simOrder bad value', set(ref(mem, 'homes/0/floors/1/simulatorOrder'), 3), false);
await t('member reads boards', get(ref(mem, 'boards')), true);
await t('stranger reads boards denied', get(ref(str, 'boards')), false);
await t('member cmd denied', set(ref(mem, 'boards/shm-1/cmd'), 'reboot'), false);
await t('board reads own floor', get(ref(brd, 'homes/0/floors/1')), true);
await t('board reads other floor denied', get(ref(brd, 'homes/0/floors/0')), false);
await t('board reads home denied', get(ref(brd, 'homes/0')), false);
await t('board reads simOrder', get(ref(brd, 'homes/0/simulatorOrder')), true);
await t('board writes state', set(ref(brd, 'homes/0/floors/1/lamps/0/state'), 55), true);
await t('board writes lockstate', set(ref(brd, 'homes/0/floors/1/lamps/0/lockstate'), true), true);
await t('board state out of range', set(ref(brd, 'homes/0/floors/1/lamps/0/state'), 101), false);
await t('board state missing lamp denied', set(ref(brd, 'homes/0/floors/1/lamps/5/state'), 1), false);
await t('board other floor state denied', set(ref(brd, 'homes/0/floors/0/lamps/0/state'), 55), false);
await t('board order denied', set(ref(brd, 'homes/0/floors/1/lamps/0/order'), 55), false);
await t('board simState', set(ref(brd, 'homes/0/floors/1/simulatorState'), false), true);
await t('board simOrder write denied', set(ref(brd, 'homes/0/simulatorOrder'), false), false);
await t('board status update', update(ref(brd, 'boards/shm-1'), { fw: '1.0.0', online: true, lastSeen: 123, rssi: -60, uptime: 5, lamps: 1, stmLink: true }), true);
await t('board server timestamp', set(ref(brd, 'boards/shm-1/lastSeen'), { '.sv': 'timestamp' }), true);
await t('board reads own record', get(ref(brd, 'boards/shm-1')), true);
await t('board reads all boards denied', get(ref(brd, 'boards')), false);
await t('board other record denied', update(ref(brd, 'boards/shm-2'), { online: true }), false);
await t('board cmd none', set(ref(brd, 'boards/shm-1/cmd'), 'none'), true);
await t('board cmd reboot denied', set(ref(brd, 'boards/shm-1/cmd'), 'reboot'), false);
await t('board cmdAck', set(ref(brd, 'boards/shm-1/cmdAck'), 'reboot'), true);
await t('board home denied', set(ref(brd, 'boards/shm-1/home'), 1), false);
await t('board boardAccounts write denied', set(ref(brd, 'boardAccounts/brd/floor'), '0'), false);
await t('board reads own account', get(ref(brd, 'boardAccounts/brd')), true);
await t('board users write own', set(ref(brd, 'users/brd'), { x: 1 }), true);
await t('owner cmd', set(ref(own, 'boards/shm-1/cmd'), 'factory_reset'), true);
await t('owner bad cmd', set(ref(own, 'boards/shm-1/cmd'), 'format'), false);
await t('owner registers', set(ref(own, 'boardAccounts/new'), { home: '0', floor: '0', boardId: 'shm-3' }), true);
await t('owner record', update(ref(own, 'boards/shm-3'), { home: 0, floor: 0, name: 'x', account: 'new', created: { '.sv': 'timestamp' }, cmd: 'none' }), true);
await t('member registers denied', set(ref(mem, 'boardAccounts/new2'), { home: '0', floor: '0' }), false);
await t('owner removes', remove(ref(own, 'boards/shm-2')), true);
await t('owner lamp order', set(ref(own, 'homes/0/floors/0/lamps/0/order'), 10), true);
// v2.2 users made by the owner: only the homes under access/{uid}.
await t('user reads given home', get(ref(mem, 'homes/0')), true);
await t('user reads all homes denied', get(ref(mem, 'homes')), false);
await t('user reads other home denied', get(ref(mem, 'homes/1')), false);
await t('user order other home denied', set(ref(mem, 'homes/1/floors/0/lamps/0/order'), 40), false);
await t('user simOrder other home denied', set(ref(mem, 'homes/1/floors/0/simulatorOrder'), true), false);
await t('floor user reads whole home denied', get(ref(mem1, 'homes/1')), false);
await t('floor user reads home name', get(ref(mem1, 'homes/1/name')), true);
await t('floor user reads given floor', get(ref(mem1, 'homes/1/floors/0')), true);
await t('partial user order', set(ref(mem1, 'homes/1/floors/0/lamps/0/locked'), true), true);
await t('partial user other home denied', set(ref(mem1, 'homes/0/floors/0/lamps/0/order'), 40), false);
await t('member without access reads denied', get(ref(noacc, 'homes/0')), false);
await t('member without access order denied', set(ref(noacc, 'homes/0/floors/0/lamps/0/order'), 40), false);
await t('user reads own access', get(ref(mem, 'access/mem')), true);
await t('user reads other access denied', get(ref(mem, 'access/mem1')), false);
await t('user writes own access denied', set(ref(mem, 'access/mem/1'), { all: true }), false);
await t('user reads all access denied', get(ref(mem, 'access')), false);
await t('user writes own labels', set(ref(mem, 'users/mem/labels/h0'), 'My villa'), true);
await t('user writes other user denied', set(ref(mem, 'users/mem1/name'), 'x'), false);
await t('user lists users denied', get(ref(mem, 'users')), false);
await t('user writes members denied', set(ref(mem, 'members/mem2'), true), false);
await t('owner lists users', get(ref(own, 'users')), true);
await t('owner lists access', get(ref(own, 'access')), true);
await t('owner writes new user', update(ref(own, 'users/newu'), { email: 'n@x.dz', name: 'N', role: 'user', active: true, createdBy: 'own', createdAt: { '.sv': 'timestamp' } }), true);
await t('owner gives access', set(ref(own, 'access/newu/0'), { floors: { 0: true } }), true);
await t('owner adds member', set(ref(own, 'members/newu'), true), true);
await t('owner removes access', remove(ref(own, 'access/newu')), true);
await t('owner reads all homes', get(ref(own, 'homes')), true);
await t('stranger reads home denied', get(ref(str, 'homes/0')), false);
// v2.3: floors only.
await t('flo reads home denied', get(ref(flo, 'homes/0')), false);
await t('flo reads name', get(ref(flo, 'homes/0/name')), true);
await t('flo reads archived', get(ref(flo, 'homes/0/archived')), true);
await t('flo reads given floor', get(ref(flo, 'homes/0/floors/1')), true);
await t('flo reads other floor denied', get(ref(flo, 'homes/0/floors/0')), false);
await t('flo order given floor', set(ref(flo, 'homes/0/floors/1/lamps/0/order'), 30), true);
await t('flo order other floor denied', set(ref(flo, 'homes/0/floors/0/lamps/0/order'), 30), false);
await t('flo simOrder given floor', set(ref(flo, 'homes/0/floors/1/simulatorOrder'), true), true);
await t('flo simOrder other floor denied', set(ref(flo, 'homes/0/floors/0/simulatorOrder'), true), false);
await t('flo rename floor denied', set(ref(flo, 'homes/0/floors/1/name'), 'x'), false);
await t('board reads own floor simOrder', get(ref(brd, 'homes/0/floors/1/simulatorOrder')), true);
await t('board writes simOrder denied', set(ref(brd, 'homes/0/floors/1/simulatorOrder'), true), false);
await t('owner floor simOrder', set(ref(own, 'homes/0/floors/0/simulatorOrder'), false), true);
console.log(`${n - bad}/${n} rule checks passed`);
await env.cleanup();
process.exit(bad ? 1 : 0);
