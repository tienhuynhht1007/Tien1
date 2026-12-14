const { evaluate } = require('../src/expr');
const vals = { PROFIT_MVND: 500, COST_MGMT: 100, COST_DEPR: 50, COST_LOAN: 0, COST_OTHER: 25 };
const f = 'PROFIT_MVND - (COST_MGMT + COST_DEPR + COST_LOAN + COST_OTHER)';
const r = evaluate(f, (c) => vals[c]);
if (r !== 325) throw new Error('expected 325, got ' + r);
if (evaluate('A / B', (c) => ({ A: 1, B: 0 })[c]) !== null) throw new Error('div0 should be null');
if (evaluate('2 + 3 * 4', () => 0) !== 14) throw new Error('precedence');
if (evaluate('LEAST(0, BALANCE)', (c) => ({ BALANCE: -3 })[c]) !== -3) throw new Error('least');
if (evaluate('LEAST(0, 5, 2)', () => 0) !== 0) throw new Error('least arguments');
try { evaluate('1 + $', () => 0); throw new Error('should fail'); } catch (e) { if (e.message === 'should fail') throw e; }
console.log('expr OK');
