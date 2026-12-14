import { useCallback, useEffect, useState } from 'react';
import { api } from '../api.js';

const BASIS = [['PERIOD', 'Số trong tuần'], ['YTD', 'Lũy kế năm'], ['PY', 'Lũy kế cùng kỳ năm trước'], ['PLAN', 'Kế hoạch năm']];
const FMT = [['NUMBER', 'Số'], ['PERCENT', '% (nhân 100)'], ['DELTA', 'Chênh lệch (+/−)']];
const newCol = (n) => ({ col_key: 'cot_' + n, header: 'Cột mới', group_header: '', col_type: 'MEASURE', measure_id: '', basis: 'PERIOD', item_id: null, channel_id: null, formula: '', fmt: 'NUMBER', decimals: 0, is_kpi: false });
const newBlock = (n) => ({ code: 'KHOI_' + n, title: 'Khối mới', row_source: 'UNIT', root_unit_id: null, root_item_id: null, fixed_unit_id: null, max_depth: 9, include_groups: true, hide_empty: true, show_total: true, total_label: '', cols: [newCol(1)], overrides: [] });
const skeleton = () => ({ id: null, code: '', name: '', description: '', is_default: false, is_active: true, blocks: [newBlock(1)] });
const move = (arr, i, d) => { const j = i + d; if (j < 0 || j >= arr.length) return arr; const a = [...arr]; [a[i], a[j]] = [a[j], a[i]]; return a; };

function ColRow({ c, onChange, onMove, onDel, cat }) {
  const set = (k, v) => onChange({ ...c, [k]: v });
  return (
    <tr>
      <td><input value={c.col_key} onChange={(e) => set('col_key', e.target.value.replace(/[^A-Za-z0-9_]/g, ''))} style={{ width: 90 }} /></td>
      <td><input value={c.group_header || ''} onChange={(e) => set('group_header', e.target.value)} placeholder="Nhóm cột" /></td>
      <td><input value={c.header} onChange={(e) => set('header', e.target.value)} /></td>
      <td><select value={c.col_type} onChange={(e) => set('col_type', e.target.value)}><option value="MEASURE">Lấy từ chỉ tiêu</option><option value="EXPR">Tính từ cột khác</option></select></td>
      <td>{c.col_type === 'MEASURE'
        ? <div className="stack"><select value={c.measure_id || ''} onChange={(e) => set('measure_id', Number(e.target.value))}><option value="">— chọn chỉ tiêu —</option>
            {cat.groups.map((g) => <optgroup key={g.id} label={g.name}>{cat.measures.filter((m) => m.group_id === g.id && m.is_active).map((m) => <option key={m.id} value={m.id}>{m.name}</option>)}</optgroup>)}
            <optgroup label="Chưa phân nhóm">{cat.measures.filter((m) => !m.group_id && m.is_active).map((m) => <option key={m.id} value={m.id}>{m.name}</option>)}</optgroup></select>
          <select value={c.basis || 'PERIOD'} onChange={(e) => set('basis', e.target.value)}>{BASIS.map(([k, l]) => <option key={k} value={k}>{l}</option>)}</select>
          <select value={c.channel_id || ''} onChange={(e) => set('channel_id', e.target.value ? Number(e.target.value) : null)}><option value="">Mọi loại hình</option>{cat.items.filter((i) => i.kind === 'CHANNEL' && i.is_active).map((i) => <option key={i.id} value={i.id}>{i.name}</option>)}</select>
          <select value={c.item_id || ''} onChange={(e) => set('item_id', e.target.value ? Number(e.target.value) : null)}><option value="">Mọi mặt hàng</option>{cat.items.filter((i) => i.kind === 'COMMODITY' && i.is_active).map((i) => <option key={i.id} value={i.id}>{i.name}</option>)}</select></div>
        : <input value={c.formula || ''} onChange={(e) => set('formula', e.target.value)} placeholder="vd: kn_ytd / kn_plan" />}</td>
      <td><select value={c.fmt} onChange={(e) => set('fmt', e.target.value)}>{FMT.map(([k, l]) => <option key={k} value={k}>{l}</option>)}</select></td>
      <td><input type="number" min="0" max="6" value={c.decimals} onChange={(e) => set('decimals', Number(e.target.value))} style={{ width: 54 }} /></td>
      <td><input type="checkbox" checked={!!c.is_kpi} onChange={(e) => set('is_kpi', e.target.checked)} /></td>
      <td className="nowrap"><button onClick={() => onMove(-1)}>↑</button><button onClick={() => onMove(1)}>↓</button><button onClick={onDel}>✕</button></td>
    </tr>
  );
}

function BlockEditor({ b, onChange, onMove, onDel, cat }) {
  const set = (k, v) => onChange({ ...b, [k]: v });
  const setCol = (i, c) => set('cols', b.cols.map((x, j) => (j === i ? c : x)));
  const unitOpts = cat.units.filter((u) => u.is_active);
  return (
    <section className="card">
      <div className="bar"><b>Khối: {b.title}</b><span className="grow" /><button onClick={() => onMove(-1)}>↑</button><button onClick={() => onMove(1)}>↓</button><button onClick={onDel}>Xóa khối</button></div>
      <div className="builder-grid">
        <label>Mã khối<input value={b.code} onChange={(e) => set('code', e.target.value.replace(/[^A-Za-z0-9_-]/g, ''))} /></label>
        <label>Tiêu đề<input value={b.title} onChange={(e) => set('title', e.target.value)} /></label>
        <label>Mỗi dòng là<select value={b.row_source} onChange={(e) => set('row_source', e.target.value)}><option value="UNIT">1 đơn vị (phòng / chi nhánh)</option><option value="ITEM">1 mặt hàng</option></select></label>
        {b.row_source === 'UNIT'
          ? <label>Bắt đầu từ đơn vị<select value={b.root_unit_id || ''} onChange={(e) => set('root_unit_id', e.target.value ? Number(e.target.value) : null)}><option value="">Toàn công ty</option>{unitOpts.map((u) => <option key={u.id} value={u.id}>{u.name}</option>)}</select></label>
          : <><label>Số liệu của đơn vị<select value={b.fixed_unit_id || ''} onChange={(e) => set('fixed_unit_id', e.target.value ? Number(e.target.value) : null)}><option value="">Toàn công ty</option>{unitOpts.map((u) => <option key={u.id} value={u.id}>{u.name}</option>)}</select></label>
            <label>Bắt đầu từ nhóm hàng<select value={b.root_item_id || ''} onChange={(e) => set('root_item_id', e.target.value ? Number(e.target.value) : null)}><option value="">Tất cả nhóm gốc</option>{cat.items.filter((i) => i.kind === 'COMMODITY' && i.is_active).map((i) => <option key={i.id} value={i.id}>{i.name}</option>)}</select></label></>}
        <label>Số cấp hiển thị<input type="number" min="1" max="9" value={b.max_depth} onChange={(e) => set('max_depth', Number(e.target.value))} /></label>
        <label>Nhãn dòng tổng<input value={b.total_label || ''} onChange={(e) => set('total_label', e.target.value)} placeholder="Toàn công ty" /></label>
        <label className="checkbox-label"><input type="checkbox" checked={!!b.show_total} onChange={(e) => set('show_total', e.target.checked)} />Hiện dòng tổng</label>
        <label className="checkbox-label"><input type="checkbox" checked={!!b.hide_empty} onChange={(e) => set('hide_empty', e.target.checked)} />Ẩn dòng chưa có số</label>
        {b.row_source === 'UNIT' && <label className="checkbox-label"><input type="checkbox" checked={!!b.include_groups} onChange={(e) => set('include_groups', e.target.checked)} />Hiện dòng nhóm (vd Văn phòng)</label>}
      </div>
      <div className="scroll"><table className="builder-table">
        <thead><tr><th>Mã cột</th><th>Nhóm cột</th><th>Tiêu đề</th><th>Kiểu</th><th>Nguồn số / công thức</th><th>Định dạng</th><th>Số lẻ</th><th>KPI</th><th /></tr></thead>
        <tbody>{b.cols.map((c, i) => <ColRow key={i} c={c} cat={cat} onChange={(x) => setCol(i, x)} onMove={(d) => set('cols', move(b.cols, i, d))} onDel={() => set('cols', b.cols.filter((_, j) => j !== i))} />)}</tbody></table></div>
      <div className="bar"><button onClick={() => set('cols', [...b.cols, newCol(b.cols.length + 1)])}>+ Thêm cột</button>
        <span className="hint">Cột "Tính từ cột khác" dùng mã cột: + − × / và ngoặc, vd <code>ytd / plan</code>. Cột KPI hiện thành thẻ số và biểu đồ ở đầu dashboard.</span></div>
    </section>
  );
}

export default function AdminReportDesigner({ onView }) {
  const [cat, setCat] = useState(null);
  const [list, setList] = useState([]);
  const [def, setDef] = useState(null);
  const [msg, setMsg] = useState({ ok: '', err: '' });
  const [saving, setSaving] = useState(false);
  const loadList = useCallback(() => api('/admin/report-defs').then(setList), []);
  useEffect(() => { api('/admin/catalog').then(setCat).catch((e) => setMsg({ ok: '', err: e.message })); loadList().catch((e) => setMsg({ ok: '', err: e.message })); }, [loadList]);
  const open = async (id) => { setMsg({ ok: '', err: '' }); try { setDef(await api('/admin/report-defs/' + id)); } catch (e) { setMsg({ ok: '', err: e.message }); } };
  const save = async () => {
    setSaving(true); setMsg({ ok: '', err: '' });
    try {
      if (def.id) { await api('/admin/report-defs/' + def.id, { method: 'PUT', body: def }); await open(def.id); }
      else { const r = await api('/admin/report-defs', { method: 'POST', body: def }); await open(r.id); }
      await loadList(); setMsg({ ok: 'Đã lưu. Dashboard đổi ngay, không cần sửa code hay database.', err: '' });
    } catch (e) { setMsg({ ok: '', err: e.message }); } finally { setSaving(false); }
  };
  const clone = async () => {
    const code = window.prompt('Mã cho bản sao (chữ không dấu, số, _ -):', def.code + '_COPY'); if (!code) return;
    try { const r = await api(`/admin/report-defs/${def.id}/clone`, { method: 'POST', body: { code } }); await loadList(); await open(r.id); } catch (e) { setMsg({ ok: '', err: e.message }); }
  };
  if (!cat) return <p>{msg.err || 'Đang tải…'}</p>;
  const setBlock = (i, b) => setDef({ ...def, blocks: def.blocks.map((x, j) => (j === i ? b : x)) });
  return (
    <div>
      <div className="bar">
        <b>Dashboard:</b>
        {list.map((r) => <button key={r.id} className={def && def.id === r.id ? 'on' : ''} onClick={() => open(r.id)}>{r.name}{r.is_default ? ' ★' : ''}{r.is_active ? '' : ' (tắt)'}</button>)}
        <button className="primary" onClick={() => { setDef(skeleton()); setMsg({ ok: '', err: '' }); }}>+ Dashboard mới</button>
      </div>
      {msg.err && <p className="err">{msg.err}</p>}{msg.ok && <p className="ok">{msg.ok}</p>}
      {!def && <p className="hint">Chọn một dashboard để chỉnh, hoặc tạo mới. Mỗi dashboard gồm nhiều khối (bảng); mỗi khối có các cột lấy từ "chỉ tiêu" trong Danh mục.</p>}
      {def && <>
        <section className="card">
          <div className="builder-grid">
            <label>Mã dashboard<input value={def.code} disabled={!!def.id} onChange={(e) => setDef({ ...def, code: e.target.value.replace(/[^A-Za-z0-9_-]/g, '') })} /></label>
            <label>Tên<input value={def.name} onChange={(e) => setDef({ ...def, name: e.target.value })} /></label>
            <label>Mô tả<input value={def.description || ''} onChange={(e) => setDef({ ...def, description: e.target.value })} /></label>
            <label className="checkbox-label"><input type="checkbox" checked={!!def.is_default} onChange={(e) => setDef({ ...def, is_default: e.target.checked })} />Mở mặc định</label>
            <label className="checkbox-label"><input type="checkbox" checked={!!def.is_active} onChange={(e) => setDef({ ...def, is_active: e.target.checked })} />Đang bật</label>
          </div>
        </section>
        {def.blocks.map((b, i) => <BlockEditor key={i} b={b} cat={cat} onChange={(x) => setBlock(i, x)} onMove={(d) => setDef({ ...def, blocks: move(def.blocks, i, d) })} onDel={() => window.confirm('Xóa khối này khỏi dashboard?') && setDef({ ...def, blocks: def.blocks.filter((_, j) => j !== i) })} />)}
        <div className="actions"><button onClick={() => setDef({ ...def, blocks: [...def.blocks, newBlock(def.blocks.length + 1)] })}>+ Thêm khối</button>
          <button className="primary" disabled={saving} onClick={save}>{saving ? 'Đang lưu…' : 'Lưu dashboard'}</button>
          {def.id && <><button onClick={clone}>Nhân bản</button><button onClick={() => onView(def.code)}>Xem dashboard này</button></>}</div>
      </>}
    </div>
  );
}
