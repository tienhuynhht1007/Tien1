import { useCallback, useEffect, useMemo, useState } from 'react';
import { api, dt } from '../api.js';

const UNIT_TYPES = [['COMPANY', 'Công ty'], ['GROUP', 'Nhóm'], ['DEPARTMENT', 'Phòng ban'], ['BRANCH', 'Chi nhánh'], ['FACTORY', 'Nhà máy'], ['CENTER', 'Trung tâm']];
const NATURE = [['FLOW', 'Phát sinh trong kỳ (cộng dồn)'], ['STOCK', 'Số dư / tồn (lấy số cuối kỳ)'], ['RATIO', 'Tỷ lệ / tỷ giá (không cộng lên cấp trên)']];
const AGG = [['SUM', 'Cộng dồn'], ['LAST', 'Lấy số kỳ cuối'], ['AVG', 'Trung bình'], ['MAX', 'Lớn nhất'], ['MIN', 'Nhỏ nhất'], ['NONE', 'Không lũy kế']];
const CALC = [['INPUT', 'Đơn vị tự nhập'], ['EXPR', 'Tính theo công thức'], ['PRICE', 'Số lượng × đơn giá'], ['FX', 'Quy đổi theo tỷ giá']];

const TABS = {
  units: { label: 'Đơn vị', path: 'units', rows: (c) => c.units, fields: [
    { k: 'code', l: 'Mã', t: 'text', lock: true }, { k: 'name', l: 'Tên', t: 'text' }, { k: 'parent_id', l: 'Trực thuộc', t: 'ref', from: 'units' },
    { k: 'unit_type', l: 'Loại', t: 'sel', opts: UNIT_TYPES }, { k: 'is_reporting', l: 'Là nơi nhập báo cáo', t: 'bool' }, { k: 'sort_order', l: 'Thứ tự', t: 'int' }, { k: 'is_active', l: 'Đang dùng', t: 'bool' }],
    blank: { unit_type: 'BRANCH', is_reporting: true, sort_order: 100, is_active: true } },
  commodity: { label: 'Hàng hóa', path: 'items', kind: 'COMMODITY', rows: (c) => c.items.filter((i) => i.kind === 'COMMODITY'), fields: [
    { k: 'code', l: 'Mã', t: 'text', lock: true }, { k: 'name', l: 'Tên', t: 'text' }, { k: 'parent_id', l: 'Thuộc nhóm', t: 'ref', from: 'commodity' },
    { k: 'uom_code', l: 'Đơn vị tính', t: 'text' }, { k: 'sort_order', l: 'Thứ tự', t: 'int' }, { k: 'is_active', l: 'Đang dùng', t: 'bool' }],
    blank: { uom_code: 'TON', sort_order: 100, is_active: true } },
  channel: { label: 'Loại hình kinh doanh', path: 'items', kind: 'CHANNEL', rows: (c) => c.items.filter((i) => i.kind === 'CHANNEL'), fields: [
    { k: 'code', l: 'Mã', t: 'text', lock: true }, { k: 'name', l: 'Tên', t: 'text' }, { k: 'parent_id', l: 'Thuộc loại', t: 'ref', from: 'channel' },
    { k: 'sort_order', l: 'Thứ tự', t: 'int' }, { k: 'is_active', l: 'Đang dùng', t: 'bool' }], blank: { sort_order: 100, is_active: true } },
  measures: { label: 'Chỉ tiêu', path: 'measures', rows: (c) => c.measures, fields: [
    { k: 'code', l: 'Mã (chữ HOA, không dấu)', t: 'text', lock: true }, { k: 'name', l: 'Tên chỉ tiêu', t: 'text' }, { k: 'group_id', l: 'Nhóm', t: 'ref', from: 'groups' },
    { k: 'uom_code', l: 'Đơn vị tính', t: 'text' }, { k: 'value_nature', l: 'Bản chất số', t: 'sel', opts: NATURE }, { k: 'agg_method', l: 'Cách lũy kế theo thời gian', t: 'sel', opts: AGG },
    { k: 'calc_mode', l: 'Cách có số', t: 'sel', opts: CALC }, { k: 'formula_expr', l: 'Công thức (dùng mã chỉ tiêu khác)', t: 'text', when: (v) => v.calc_mode === 'EXPR' },
    { k: 'source_measure_id', l: 'Chỉ tiêu nguồn', t: 'ref', from: 'measures', when: (v) => ['PRICE', 'FX'].includes(v.calc_mode) },
    { k: 'price_currency', l: 'Loại tiền (VND/USD)', t: 'text', when: (v) => ['PRICE', 'FX'].includes(v.calc_mode) },
    { k: 'scale_divisor', l: 'Chia cho (vd 1000000000 = tỷ)', t: 'num', when: (v) => ['PRICE', 'FX'].includes(v.calc_mode) },
    { k: 'decimals', l: 'Số lẻ hiển thị', t: 'int' }, { k: 'sort_order', l: 'Thứ tự', t: 'int' }, { k: 'is_active', l: 'Đang dùng', t: 'bool' }],
    blank: { value_nature: 'FLOW', agg_method: 'SUM', calc_mode: 'INPUT', decimals: 0, sort_order: 500, is_active: true, uom_code: 'TON' } },
};

export default function AdminCatalog() {
  const [cat, setCat] = useState(null);
  const [tab, setTab] = useState('units');
  const [form, setForm] = useState(null);       // { id|null, v:{} }
  const [msg, setMsg] = useState({ ok: '', err: '' });
  const [year, setYear] = useState(new Date().getFullYear());
  const [audit, setAudit] = useState([]);
  const [q, setQ] = useState('');
  const [deleting, setDeleting] = useState(null);
  const load = useCallback(() => api('/admin/catalog').then(setCat).catch((e) => setMsg({ ok: '', err: e.message })), []);
  const loadAudit = useCallback(() => api('/admin/audit?limit=30').then(setAudit).catch(() => {}), []);
  useEffect(() => { load(); loadAudit(); }, [load, loadAudit]);
  const T = TABS[tab];
  const rows = useMemo(() => (cat ? T.rows(cat).filter((r) => !q || (r.code + ' ' + r.name).toLowerCase().includes(q.toLowerCase())) : []), [cat, T, q]);
  const refOptions = (from) => {
    if (!cat) return [];
    const src = from === 'units' ? cat.units : from === 'groups' ? cat.groups : from === 'measures' ? cat.measures : cat.items.filter((i) => i.kind === (from === 'commodity' ? 'COMMODITY' : 'CHANNEL'));
    return src.map((r) => [r.id, `${r.name} (${r.code})`]);
  };
  const label = (f, r) => {
    const v = r[f.k];
    if (f.t === 'bool') return v ? '✓' : '';
    if (f.t === 'ref') return v == null ? '' : (refOptions(f.from).find(([id]) => id === v) || [, '#' + v])[1];
    if (f.t === 'sel') return (f.opts.find(([k]) => k === v) || [, v ?? ''])[1];
    return v ?? '';
  };
  const save = async () => {
    setMsg({ ok: '', err: '' });
    try {
      const body = { ...form.v }; if (T.kind) body.kind = T.kind;
      if (form.id) await api(`/admin/catalog/${T.path}/${form.id}`, { method: 'PATCH', body }); else await api(`/admin/catalog/${T.path}`, { method: 'POST', body });
      setMsg({ ok: 'Đã lưu.', err: '' }); setForm(null); load(); loadAudit();
    } catch (e) { setMsg({ ok: '', err: e.message }); }
  };
  const remove = async (r) => {
    if (!window.confirm(`Xóa ${T.label.toLowerCase()} "${r.name}" (${r.code})? Nếu đang được dữ liệu khác sử dụng, hệ thống sẽ từ chối xóa.`)) return;
    setDeleting(r.id);
    setMsg({ ok: '', err: '' });
    try {
      await api(`/admin/catalog/${T.path}/${r.id}`, { method: 'DELETE' });
      if (form?.id === r.id) setForm(null);
      setMsg({ ok: `Đã xóa ${T.label.toLowerCase()} "${r.name}".`, err: '' });
      await Promise.all([load(), loadAudit()]);
    } catch (e) { setMsg({ ok: '', err: e.message }); }
    finally { setDeleting(null); }
  };
  const recalc = async () => {
    setMsg({ ok: '', err: '' });
    try { await api('/admin/recalc', { method: 'POST', body: { year: Number(year) } }); setMsg({ ok: `Đã tính lại tổng hợp năm ${year}.`, err: '' }); loadAudit(); } catch (e) { setMsg({ ok: '', err: e.message }); }
  };
  if (!cat) return <p>{msg.err || 'Đang tải…'}</p>;
  return (
    <div>
      <div className="bar">
        {Object.entries(TABS).map(([k, t]) => <button key={k} className={tab === k ? 'on' : ''} onClick={() => { setTab(k); setForm(null); setQ(''); }}>{t.label}</button>)}
        <span className="grow" />
        <input placeholder="Tìm theo mã / tên" value={q} onChange={(e) => setQ(e.target.value)} />
        <button className="primary" onClick={() => setForm({ id: null, v: { ...T.blank } })}>+ Thêm {T.label.toLowerCase()}</button>
      </div>
      {msg.err && <p className="err">{msg.err}</p>}{msg.ok && <p className="ok">{msg.ok}</p>}
      {form && <section className="card">
        <h3>{form.id ? 'Sửa' : 'Thêm'} {T.label.toLowerCase()}</h3>
        <div className="builder-grid">
          {T.fields.filter((f) => !f.when || f.when(form.v)).map((f) => (
            <label key={f.k} className={f.t === 'bool' ? 'checkbox-label' : ''}>{f.l}
              {f.t === 'bool' ? <input type="checkbox" checked={!!form.v[f.k]} onChange={(e) => setForm({ ...form, v: { ...form.v, [f.k]: e.target.checked } })} />
                : f.t === 'sel' ? <select value={form.v[f.k] ?? ''} onChange={(e) => setForm({ ...form, v: { ...form.v, [f.k]: e.target.value } })}>{f.opts.map(([k, l]) => <option key={k} value={k}>{l}</option>)}</select>
                : f.t === 'ref' ? <select value={form.v[f.k] ?? ''} onChange={(e) => setForm({ ...form, v: { ...form.v, [f.k]: e.target.value ? Number(e.target.value) : null } })}><option value="">— không —</option>{refOptions(f.from).filter(([id]) => id !== form.id).map(([id, l]) => <option key={id} value={id}>{l}</option>)}</select>
                : <input type={f.t === 'int' || f.t === 'num' ? 'number' : 'text'} disabled={f.lock && !!form.id} value={form.v[f.k] ?? ''} onChange={(e) => setForm({ ...form, v: { ...form.v, [f.k]: e.target.value } })} />}
            </label>))}
        </div>
        {tab === 'measures' && <p className="hint">Chỉ tiêu mới tạo ở đây dùng được ngay trong "Thiết kế biểu mẫu" (để đơn vị nhập) và "Thiết kế dashboard" (để hiện lên bảng tổng hợp). Mã không đổi được sau khi tạo.</p>}
        <div className="bar"><button className="primary" onClick={save}>Lưu</button><button onClick={() => setForm(null)}>Hủy</button></div>
      </section>}
      <div className="scroll"><table><thead><tr>{T.fields.filter((f) => !f.when).map((f) => <th key={f.k}>{f.l}</th>)}<th /></tr></thead>
        <tbody>{rows.map((r) => (
          <tr key={r.id} className={r.is_active ? '' : 'late'}>
            {T.fields.filter((f) => !f.when).map((f) => <td key={f.k} className={f.t === 'text' ? 'nowrap' : ''}>{label(f, r)}</td>)}
            <td className="nowrap">
              <button onClick={() => { setForm({ id: r.id, v: { ...r } }); window.scrollTo(0, 0); }}>Sửa</button>{' '}
              <button className="danger" disabled={deleting !== null || (tab === 'measures' && !r.is_custom)}
                title={tab === 'measures' && !r.is_custom ? 'Chỉ tiêu hệ thống không thể xóa' : 'Xóa'}
                onClick={() => remove(r)}>{deleting === r.id ? 'Đang xóa…' : 'Xóa'}</button>
            </td>
          </tr>))}
          {!rows.length && <tr><td colSpan={T.fields.length + 1} className="na">Không có dữ liệu</td></tr>}</tbody></table></div>
      <section className="card">
        <h3>Tính lại bảng tổng hợp</h3>
        <p className="hint">Sau khi đổi kế hoạch năm, đơn giá, tỷ giá hoặc cây đơn vị / hàng hóa, bấm tính lại để dashboard lấy số mới. Việc gửi / trả báo cáo tự tính lại tuần đó.</p>
        <div className="bar"><label>Năm <input type="number" value={year} onChange={(e) => setYear(e.target.value)} style={{ width: 90 }} /></label><button onClick={recalc}>Tính lại cả năm</button></div>
      </section>
      <section className="card">
        <h3>Nhật ký thay đổi gần đây</h3>
        <div className="scroll"><table><thead><tr><th>Thời gian</th><th>Người</th><th>Bảng</th><th>Mã</th><th>Thao tác</th></tr></thead>
          <tbody>{audit.map((a) => <tr key={a.id}><td className="nowrap">{dt(a.created_at)}</td><td className="nowrap">{a.actor}</td><td className="nowrap">{a.table_name}</td><td className="nowrap">{a.pk_value}</td><td className="nowrap">{a.action}</td></tr>)}
            {!audit.length && <tr><td colSpan={5} className="na">Chưa có</td></tr>}</tbody></table></div>
      </section>
    </div>
  );
}
