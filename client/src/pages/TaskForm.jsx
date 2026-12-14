import { useEffect, useMemo, useState } from 'react';
import { api, dt, STATUS } from '../api.js';

const keyOf = (fieldId, periodId) => fieldId + ':' + periodId;

export default function TaskForm({ id, onBack }) {
  const [data, setData] = useState(null);
  const [vals, setVals] = useState({});     // "fieldId:periodId" -> chuỗi nhập
  const [orig, setOrig] = useState({});
  const [lists, setLists] = useState({});   // fieldId -> [obj]
  const [origLists, setOrigLists] = useState({});
  const [msg, setMsg] = useState(null);
  const [busy, setBusy] = useState(false);

  async function load() {
    const d = await api('/tasks/' + id);
    const v = {}; d.entries.forEach((e) => { v[keyOf(e.field_id, e.period_id)] = String(e.num_value); });
    const l = {}; d.fields.filter((f) => f.field_kind === 'LIST').forEach((f) => { l[f.id] = []; });
    d.records.forEach((r) => l[r.field_id].push(r.data));
    setData(d); setVals(v); setOrig(v); setLists(l); setOrigLists(JSON.parse(JSON.stringify(l)));
  }
  useEffect(() => { load().catch((e) => setMsg({ ok: false, t: e.message })); }, [id]);

  const sections = useMemo(() => {
    if (!data) return [];
    const m = new Map();
    data.fields.forEach((f) => { if (!m.has(f.section_code)) m.set(f.section_code, { code: f.section_code, name: f.section_name, fields: [] }); m.get(f.section_code).fields.push(f); });
    return [...m.values()];
  }, [data]);

  if (!data) return <p>{msg ? <span className="err">{msg.t}</span> : 'Đang tải…'}</p>;
  const { task } = data, editable = task.can_edit;

  const periodFor = (f, month) => (f.period_rel === 'SELF' ? task.period_id : f.period_rel === 'NEXT' ? task.next_period_id : month);

  async function save() {
    const items = [];
    const keys = new Set([...Object.keys(vals), ...Object.keys(orig)]);
    keys.forEach((k) => { if ((vals[k] ?? '') !== (orig[k] ?? '')) { const [fieldId, periodId] = k.split(':').map(Number); items.push({ fieldId, periodId, value: vals[k] === undefined || vals[k] === '' ? null : vals[k].replace(',', '.') }); } });
    const changedLists = Object.keys(lists).filter((k) => JSON.stringify(lists[k]) !== JSON.stringify(origLists[k]))
      .map((k) => ({ fieldId: Number(k), items: lists[k] }));
    if (items.length) await api(`/tasks/${id}/entries`, { method: 'PUT', body: { items } });
    if (changedLists.length) await api(`/tasks/${id}/records`, { method: 'PUT', body: { lists: changedLists } });
  }
  const wrap = (fn, okText) => async () => {
    setBusy(true); setMsg(null);
    try { await fn(); await load(); setMsg({ ok: true, t: okText }); } catch (e) { setMsg({ ok: false, t: e.message }); } finally { setBusy(false); }
  };

  const cell = (f, month) => {
    const p = periodFor(f, month);
    if (!p) return <td key={f.id} className="na">—</td>;
    const k = keyOf(f.id, p);
    return (
      <td key={f.id + '-' + p}>
        <input className="num" inputMode="decimal" disabled={!editable} value={vals[k] ?? ''} onChange={(e) => setVals({ ...vals, [k]: e.target.value })} />
      </td>
    );
  };

  return (
    <div>
      <button onClick={onBack}>← Quay lại</button>
      <h3>{task.template_name} — {task.unit_name} — {task.period_name}</h3>
      <p>Trạng thái: <span className={'tag ' + task.status}>{STATUS[task.status]}</span> · Hạn nộp: {dt(task.due_at) || '—'}
        {task.status === 'RETURNED' && <b className="err"> · Lý do trả lại: {task.return_reason}</b>}</p>
      {!editable && <p className="hint">Báo cáo ở chế độ chỉ xem.</p>}

      {sections.map((s) => {
        const cells = s.fields.filter((f) => f.field_kind === 'CELL');
        const anyF = cells.filter((f) => f.period_rel === 'ANY');
        const rowF = cells.filter((f) => f.period_rel !== 'ANY');
        const lstF = s.fields.filter((f) => f.field_kind === 'LIST');
        const measures = [...new Map(rowF.map((f) => [f.measure_id, f])).values()];
        const rows = [...new Map(rowF.map((f) => [(f.item_id || 0) + '|' + (f.channel_id || 0), f])).values()];
        return (
          <section key={s.code} className="card">
            <h4>{s.name}</h4>
            {!!rowF.length && (
              <div className="scroll"><table>
                <thead><tr><th>Mặt hàng / Loại hình</th>{measures.map((m) => <th key={m.measure_id}>{m.measure_name}{m.is_required ? ' *' : ''}<small>{m.uom_code || ''}</small></th>)}</tr></thead>
                <tbody>{rows.map((r) => (
                  <tr key={(r.item_id || 0) + '|' + (r.channel_id || 0)}>
                    <td>{[r.item_name, r.channel_name].filter(Boolean).join(' · ') || 'Chung'}</td>
                    {measures.map((m) => {
                      const f = rowF.find((x) => x.measure_id === m.measure_id && (x.item_id || 0) === (r.item_id || 0) && (x.channel_id || 0) === (r.channel_id || 0));
                      return f ? cell(f) : <td key={m.measure_id} className="na" />;
                    })}
                  </tr>))}</tbody>
              </table></div>
            )}
            {!!anyF.length && (
              <div className="scroll"><table>
                <thead><tr><th>Tháng giao hàng</th>{anyF.map((f) => <th key={f.id}>{f.measure_name}<small>{[f.item_name, f.channel_name].filter(Boolean).join(' · ')}</small></th>)}</tr></thead>
                <tbody>{data.months.map((mo) => <tr key={mo.id}><td>{mo.name}</td>{anyF.map((f) => cell(f, mo.id))}</tr>)}</tbody>
              </table></div>
            )}
            {lstF.map((f) => <ListEditor key={f.id} field={f} rows={lists[f.id] || []} editable={editable} onChange={(r) => setLists({ ...lists, [f.id]: r })} />)}
          </section>
        );
      })}

      {msg && <div className={msg.ok ? 'ok' : 'err'}>{msg.t}</div>}
      {editable && (
        <div className="actions">
          <button disabled={busy} onClick={wrap(save, 'Đã lưu')}>Lưu nháp</button>
          <button className="primary" disabled={busy} onClick={wrap(async () => { await save(); await api(`/tasks/${id}/submit`, { method: 'POST' }); }, 'Đã gửi báo cáo')}>Gửi báo cáo</button>
        </div>
      )}
    </div>
  );
}

const COLS = {
  direction: 'Mua/Bán (BUY/SELL)', contract_no: 'Số hợp đồng', counterparty: 'Đối tác', product: 'Mặt hàng',
  contract_qty_ton: 'SL hợp đồng (tấn)', delivered_qty_ton: 'SL đã giao (tấn)', days_late: 'Số ngày trễ', reason: 'Lý do', resolution: 'Hướng giải quyết',
  contract_qty: 'SL hợp đồng (tấn)', delivered_qty: 'SL đã giao (tấn)', planned_date: 'Ngày giao dự kiến',
  category: 'Loại tồn (RAW/FINISHED/TRADING/SLOW_MOVING)', warehouse: 'Kho', item_code: 'Mã hàng', item_name: 'Tên hàng', qty_ton: 'Số lượng (tấn)', note: 'Ghi chú',
  nature: 'Tính chất (QUALITY/WEIGHT)', party: 'Bên (SELLER/BUYER)', new_qty_ton: 'Phát sinh mới (tấn)', resolved_qty_ton: 'Đã giải quyết (tấn)', pending_qty_ton: 'Tồn đọng (tấn)',
  surveyor: 'Đơn vị giám định', new_qty: 'Số lượng phát sinh', new_value_usd: 'Giá trị phát sinh (USD)', resolved_qty: 'Số lượng đã giải quyết',
  resolved_value_usd: 'Giá trị đã giải quyết (USD)', pending_qty: 'Số lượng tồn đọng', pending_value_usd: 'Giá trị tồn đọng (USD)',
  customer: 'Khách hàng', invoice_no: 'Số hóa đơn', amount_usd: 'Số tiền (USD)', overdue_days: 'Số ngày quá hạn', type: 'Loại', content: 'Nội dung',
  invoice_date: 'Ngày hóa đơn', term_days: 'Thời hạn thanh toán (ngày)', payment_status: 'Tình trạng thanh toán',
  topic: 'Chủ đề', task_title: 'Công việc', assigned_date: 'Ngày giao', due: 'Hạn hoàn thành', progress: 'Tiến độ', remaining: 'Việc còn lại', issues: 'Vướng mắc',
};
const LABELS = { LATE_DELIVERY: 'Hợp đồng trễ hạn giao', INVENTORY: 'Tồn kho', CLAIM: 'Khiếu nại hàng hóa', OVERDUE: 'Thanh toán quá hạn', NARRATIVE: 'Nội dung / đánh giá', DIRECTIVE: 'Công việc theo chỉ đạo' };

function ListEditor({ field, rows, editable, onChange }) {
  const schema = field.json_schema ? JSON.parse(field.json_schema) : {};
  const cols = Object.keys(schema.properties || {});
  if (!cols.length) cols.push(...(schema.required || []));
  const required = new Set(schema.required || []);
  const set = (i, k, v) => onChange(rows.map((r, j) => (j === i ? { ...r, [k]: v } : r)));
  return (
    <div className="list">
      <h5>{schema.title || LABELS[field.record_type] || field.record_type}{field.is_required ? ' *' : ''}</h5>
      <div className="scroll"><table>
        <thead><tr>{cols.map((c) => <th key={c}>{(schema.properties || {})[c]?.title || COLS[c] || c}{required.has(c) ? ' *' : ''}</th>)}{editable && <th />}</tr></thead>
        <tbody>
          {rows.map((r, i) => (
            <tr key={i}>
              {cols.map((c) => {
                const property = (schema.properties || {})[c] || {};
                const value = r[c] ?? '';
                return (
                  <td key={c}>
                    {Array.isArray(property.enum) ? (
                      <select disabled={!editable} value={value} onChange={(e) => set(i, c, e.target.value)}>
                        <option value="">-- Chọn --</option>
                        {property.enum.map((option) => <option key={option} value={option}>{option}</option>)}
                      </select>
                    ) : (
                      <input disabled={!editable} type={property.format === 'date' ? 'date' : ['number', 'integer'].includes(property.type) ? 'number' : 'text'}
                        step={property.type === 'integer' ? 1 : 'any'} value={value} onChange={(e) => set(i, c, e.target.value)} />
                    )}
                  </td>
                );
              })}
              {editable && <td><button onClick={() => onChange(rows.filter((_, j) => j !== i))}>Xóa</button></td>}
            </tr>
          ))}
          {!rows.length && <tr><td colSpan={cols.length + 1} className="na">Chưa có dòng nào</td></tr>}
        </tbody>
      </table></div>
      {editable && <button onClick={() => onChange([...rows, Object.fromEntries(cols.map((c) => [c, '']))])}>{schema.addButtonLabel || '+ Thêm dòng'}</button>}
    </div>
  );
}
