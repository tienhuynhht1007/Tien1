import { useEffect, useMemo, useState } from 'react';
import { Bar, BarChart, CartesianGrid, ResponsiveContainer, Tooltip, XAxis, YAxis } from 'recharts';
import { api, fmt } from '../api.js';
import { useWeeks } from '../usePeriods.js';

const num = (v, d) => (v == null ? '' : Number(v).toLocaleString('vi-VN', { minimumFractionDigits: d, maximumFractionDigits: d }));
export function cell(v, col) {
  if (v == null) return '';
  if (col.fmt === 'PERCENT') return num(v * 100, col.decimals) + '%';
  if (col.fmt === 'DELTA') return (v > 0 ? '+' : '') + num(v, col.decimals);
  return num(v, col.decimals);
}
const cls = (v, col) => (v != null && v < 0 ? 'neg' : col.fmt === 'DELTA' && v > 0 ? 'pos' : '');

/* header 2 tầng: gom các cột liên tiếp cùng group_header */
function headerGroups(columns) {
  const out = [];
  for (const c of columns) {
    const last = out[out.length - 1];
    if (last && last.name === (c.group || '')) last.span += 1; else out.push({ name: c.group || '', span: 1 });
  }
  return out;
}

function Block({ block }) {
  const groups = useMemo(() => headerGroups(block.columns), [block]);
  const hasGroups = groups.some((g) => g.name);
  const rows = block.total ? [...block.rows, { key: 'total', label: block.total.label, depth: 0, values: block.total.values, isTotal: true }] : block.rows;
  return (
    <section className="card rv-block">
      <h3>{block.title}</h3>
      <div className="scroll">
        <table className="rv">
          <thead>
            <tr><th rowSpan={hasGroups ? 2 : 1} className="rv-first">{block.rowSource === 'ITEM' ? 'Mặt hàng' : 'Đơn vị'}</th>
              {hasGroups ? groups.map((g, i) => <th key={i} colSpan={g.span}>{g.name}</th>) : block.columns.map((c) => <th key={c.key}>{c.header}</th>)}</tr>
            {hasGroups && <tr>{block.columns.map((c) => <th key={c.key}>{c.header}</th>)}</tr>}
          </thead>
          <tbody>
            {rows.map((r) => (
              <tr key={r.key} className={r.isTotal ? 'rv-total' : r.depth === 0 && block.rows.some((x) => x.depth > 0) ? 'rv-group' : ''}>
                <td className="rv-first" style={{ paddingLeft: 8 + r.depth * 16 }}>{r.label}</td>
                {block.columns.map((c) => { const v = r.values[c.key]; return <td key={c.key} className={cls(v, c)}>{cell(v, c)}</td>; })}
              </tr>
            ))}
            {!rows.length && <tr><td colSpan={block.columns.length + 1} className="na">Chưa có số liệu (đơn vị chưa gửi báo cáo kỳ này)</td></tr>}
          </tbody>
        </table>
      </div>
    </section>
  );
}

function toCsv(report) {
  const esc = (s) => '"' + String(s ?? '').replace(/"/g, '""') + '"';
  const lines = [];
  for (const b of report.blocks) {
    lines.push(esc(b.title));
    lines.push([b.rowSource === 'ITEM' ? 'Mặt hàng' : 'Đơn vị', ...b.columns.map((c) => (c.group ? c.group + ' - ' : '') + c.header)].map(esc).join(','));
    const rows = b.total ? [...b.rows, { label: b.total.label, values: b.total.values }] : b.rows;
    for (const r of rows) lines.push([r.label, ...b.columns.map((c) => { const v = r.values[c.key]; return v == null ? '' : c.fmt === 'PERCENT' ? v * 100 : v; })].map(esc).join(','));
    lines.push('');
  }
  return '\ufeff' + lines.join('\r\n');
}

export default function ReportView({ initialCode }) {
  const { weeks, sel, setSel, month, setMonth, error: periodError } = useWeeks();
  const [list, setList] = useState([]);
  const [code, setCode] = useState(initialCode || null);
  const [data, setData] = useState(null);
  const [err, setErr] = useState('');
  const [loading, setLoading] = useState(false);
  const [kpiKey, setKpiKey] = useState(null);

  useEffect(() => { api('/reports').then((r) => { setList(r); setCode((c) => c || (r.find((x) => x.is_default) || r[0] || {}).code || null); }).catch((e) => setErr(e.message)); }, []);
  useEffect(() => {
    if (!sel || !code) return;
    let live = true;
    setLoading(true); setErr('');
    api(`/reports/${encodeURIComponent(code)}?periodId=${sel}`).then((d) => { if (live) { setData(d); setKpiKey((k) => (d.kpis.some((x) => x.block + x.key === k) ? k : (d.kpis[0] ? d.kpis[0].block + d.kpis[0].key : null))); } })
      .catch((e) => { if (live) { setData(null); setErr(e.message); } }).finally(() => live && setLoading(false));
    return () => { live = false; };
  }, [sel, code]);

  const chart = useMemo(() => {
    if (!data || !kpiKey) return null;
    const k = data.kpis.find((x) => x.block + x.key === kpiKey);
    const b = data.blocks.find((x) => k && x.code === k.block);
    if (!k || !b) return null;
    const col = b.columns.find((c) => c.key === k.key);
    return { k, col, rows: b.rows.filter((r) => r.depth === 0 && r.values[k.key] != null).map((r) => ({ name: r.label, value: r.values[k.key] })) };
  }, [data, kpiKey]);

  const download = () => {
    const url = URL.createObjectURL(new Blob([toCsv(data)], { type: 'text/csv;charset=utf-8' }));
    const a = document.createElement('a'); a.href = url; a.download = `${data.report.code}_${data.period.code}.csv`; a.click(); URL.revokeObjectURL(url);
  };
  const week = weeks.find((w) => w.id === sel);

  return (
    <div className="rv-page">
      <div className="bar no-print">
        <label>Tháng <input type="month" value={month} onChange={(e) => setMonth(e.target.value)} /></label>
        <label>Tuần <select value={sel || ''} onChange={(e) => setSel(Number(e.target.value))}>
          {weeks.map((w) => <option key={w.id} value={w.id}>{w.name} ({w.start_date.slice(5, 10)} → {w.end_date.slice(5, 10)})</option>)}</select></label>
        {list.length > 1 && <label>Báo cáo <select value={code || ''} onChange={(e) => setCode(e.target.value)}>{list.map((r) => <option key={r.code} value={r.code}>{r.name}</option>)}</select></label>}
        <span className="grow" />
        <button disabled={!data} onClick={download}>Xuất Excel (CSV)</button>
        <button disabled={!data} onClick={() => window.print()}>In</button>
      </div>
      {periodError && <p className="err">{periodError}</p>}
      {err && <p className="err">{err}</p>}
      {loading && <p className="hint">Đang tải…</p>}
      {!weeks.length && !periodError && <p className="hint">Tháng này chưa có kỳ tuần. Admin dùng "Giao &amp; duyệt báo cáo" để sinh kỳ.</p>}
      {data && <>
        <div className="rv-title"><h2>{data.report.name}</h2><span className="hint">{week ? week.name : data.period.name} · {String(data.period.start_date).slice(0, 10)} → {String(data.period.end_date).slice(0, 10)}</span></div>
        {data.kpis.length > 0 && <div className="kpis">
          {data.kpis.map((k) => (
            <button key={k.block + k.key} className={'kpi' + (kpiKey === k.block + k.key ? ' on' : '')} onClick={() => setKpiKey(k.block + k.key)}>
              <small>{k.group || ''}</small><span>{k.header}</span><b>{cell(k.value, k)}</b>
            </button>))}
        </div>}
        {chart && chart.rows.length > 0 && <section className="card no-print">
          <h3>{chart.k.group ? chart.k.group + ' — ' : ''}{chart.k.header} theo đơn vị</h3>
          <div style={{ height: 260 }}><ResponsiveContainer>
            <BarChart data={chart.rows} margin={{ left: 8, right: 8 }}>
              <CartesianGrid strokeDasharray="3 3" vertical={false} /><XAxis dataKey="name" interval={0} tick={{ fontSize: 11 }} /><YAxis tickFormatter={(v) => fmt(v)} width={80} />
              <Tooltip formatter={(v) => cell(v, chart.col)} /><Bar dataKey="value" fill="#2563eb" radius={[3, 3, 0, 0]} />
            </BarChart></ResponsiveContainer></div>
        </section>}
        {data.blocks.map((b) => <Block key={b.code} block={b} />)}
        <p className="hint">Chỉ cộng báo cáo ở trạng thái <b>Đã gửi</b> hoặc <b>Đã duyệt</b>. Bản nháp / bị trả lại chưa vào tổng hợp.</p>
      </>}
    </div>
  );
}
