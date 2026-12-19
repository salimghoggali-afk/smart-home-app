import { initializeTestEnvironment, assertSucceeds, assertFails } from '@firebase/rules-unit-testing';
import { ref, set, get, update, remove } from 'firebase/database';
import fs from 'fs';
const env = await initializeTestEnvironment({ projectId: 'demo-test',
  database: { rules: fs.readFileSync('database.rules.json', 'utf8'), host: '127.0.0.1', port: 9000 } });
await env.withSecurityRulesDisabled(async c => {
  await set(ref(c.database(), '/'), {
    owner: 'own', members: { mem: true },
    homes: [{ name: 'Villa', simulatorOrder: 'none', floors: [
      { name: 'G', lamps: [{ name: 'L1', order: 'none', state: 0, locked: 'none', lockstate: false }] },
      { name: 'F1', lamps: [{ name: 'L2', order: 'none', state: 0, locked: 'none', lockstate: false }] } ] }],
    boardAccounts: { brd: { home: '0', floor: '1', boardId: 'shm-1' } },
    boards: { 'shm-1': { home: 0, floor: 1, account: 'brd', cmd: 'none' }, 'shm-2': { home: 0, floor: 0, account: 'x', cmd: 'none' } },
  });
});
const db = u => env.authenticatedContext(u).database();
const own = db('own'), mem = db('mem'), brd = db('brd'), str = db('stranger');
let n = 0, bad = 0;
async function t(name, p, ok) { n++; try { await (ok ? assertSucceeds(p) : assertFails(p)); } catch (e) { bad++; console.log('FAIL', name, e.message); } }
await t('member order', set(ref(mem, 'homes/0/floors/1/lamps/0/order'), 40), true);
await t('member state denied', set(ref(mem, 'homes/0/floors/1/lamps/0/state'), 40), false);
await t('member lockstate denied', set(ref(mem, 'homes/0/floors/1/lamps/0/lockstate'), true), false);
await t('member floor simState denied', set(ref(mem, 'homes/0/floors/1/simulatorState'), true), false);
await t('member simOrder', set(ref(mem, 'homes/0/simulatorOrder'), true), true);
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
console.log(`${n - bad}/${n} rule checks passed`);
await env.cleanup();
process.exit(bad ? 1 : 0);
