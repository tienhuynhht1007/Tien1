/* Bộ tính biểu thức an toàn (không dùng eval) cho measure.formula_expr:
   định danh = mã chỉ tiêu, hỗ trợ + - * / ( ), số và LEAST. Thiếu giá trị coi là 0; chia cho 0 -> null. */
function tokenize(s) {
  const re = /\s*([A-Za-z_][A-Za-z0-9_]*|\d+(?:\.\d+)?|[(),+\-*/])/y;
  const out = []; let m; re.lastIndex = 0;
  while (re.lastIndex < s.length && (m = re.exec(s))) out.push(m[1]);
  if (re.lastIndex < s.trimEnd().length) throw new Error('Biểu thức có ký tự không hợp lệ: ' + s);
  return out;
}
function evaluate(expr, lookup) {
  const t = tokenize(expr); let i = 0;
  const peek = () => t[i], next = () => t[i++];
  function primary() {
    const x = next();
    if (x === undefined) throw new Error('Biểu thức thiếu toán hạng');
    if (x === '(') { const v = add(); if (next() !== ')') throw new Error('Thiếu dấu )'); return v; }
    if (x === '-') { const v = primary(); return v === null ? null : -v; }
    if (/^\d/.test(x)) return Number(x);
    if (/^[A-Za-z_]/.test(x)) {
      if (peek() !== '(') { const v = lookup(x); return v == null ? 0 : Number(v); }
      const name = x.toUpperCase();
      next();
      const args = [];
      if (peek() !== ')') {
        do {
          args.push(add());
          if (peek() !== ',') break;
          next();
        } while (true);
      }
      if (next() !== ')') throw new Error('Thiếu dấu )');
      if (name === 'LEAST' && args.length > 0) return Math.min(...args);
      throw new Error('Hàm không hợp lệ: ' + x);
    }
    throw new Error('Token không hợp lệ: ' + x);
  }
  function mul() {
    let v = primary();
    while (peek() === '*' || peek() === '/') {
      const op = next(), r = primary();
      v = v === null || r === null ? null : op === '*' ? v * r : (r === 0 ? null : v / r);
    }
    return v;
  }
  function add() {
    let v = mul();
    while (peek() === '+' || peek() === '-') {
      const op = next(), r = mul();
      v = v === null || r === null ? null : op === '+' ? v + r : v - r;
    }
    return v;
  }
  const v = add();
  if (i < t.length) throw new Error('Biểu thức thừa token: ' + t[i]);
  return v;
}
module.exports = { evaluate };
