import { useEffect, useState } from 'react';
import { api, dt, STATUS } from '../api.js';

const localDate = (date = new Date()) => [date.getFullYear(), String(date.getMonth() + 1).padStart(2, '0'), String(date.getDate()).padStart(2, '0')].join('-');
const localMonth = (date = new Date()) => localDate(date).slice(0, 7);

export default function AdminTasks({ onOpen }) {
  const [periods, setPeriods] = useState([]);
  const [templates, setTemplates] = useState([]);
  const [units, setUnits] = useState([]);
  const [month, setMonth] = useState(localMonth);
  const [periodId, setPeriodId] = useState('');
  const [rows, setRows] = useState([]);
  const [f, setF] = useState({ templateCode: '', unitCode: '', dueAt: '' });
  const [msg, setMsg] = useState(null);

  useEffect(() => {
    Promise.all([api('/admin/templates'), api('/admin/units')]).then(([t, u]) => {
      setTemplates(t);
      setUnits(u);
      if (t[0]) setF((x) => ({ ...x, templateCode: t[0].code }));
    }).catch((e) => setMsg({ ok: false, t: e.message }));
  }, []);
  const selectedTemplate = templates.find((t) => t.code === f.templateCode);
  const eligibleUnits = units.filter((u) => u.is_reporting && u.is_active &&
    (!selectedTemplate || !selectedTemplate.org_unit_id || u.id === selectedTemplate.org_unit_id));
  const periodType = selectedTemplate ? selectedTemplate.period_type : 'WEEK';
  useEffect(() => {
    const fixedUnit = selectedTemplate && units.find((u) => u.id === selectedTemplate.org_unit_id);
    setF((x) => ({ ...x, unitCode: fixedUnit ? fixedUnit.code : '' }));
  }, [f.templateCode, selectedTemplate, units]);
  useEffect(() => {
    let active = true;
    setPeriodId('');
    setRows([]);
    const year = Number(month.slice(0, 4));
    const monthNo = Number(month.slice(5, 7));
    if (!year || monthNo < 1 || monthNo > 12) {
      setPeriods([]);
      return () => { active = false; };
    }
    const start = month + '-01';
    const end = localDate(new Date(year, monthNo, 0));
    api('/admin/periods/ensure', { method: 'POST', body: { year } })
      .then(() => api(`/periods?type=${periodType}${periodType === 'YEAR' ? '&year=' + year : ''}`))
      .then((rows) => {
      if (!active) return;
      const periodsForSelection = periodType === 'YEAR'
        ? rows.filter((x) => x.period_year === year)
        : rows.filter((x) => x.start_date.slice(0, 10) <= end && x.end_date.slice(0, 10) >= start);
      setPeriods(periodsForSelection);
      const today = localDate();
      const current = periodsForSelection.find((x) => x.start_date.slice(0, 10) <= today && x.end_date.slice(0, 10) >= today);
      setPeriodId(String((current || periodsForSelection[0] || {}).id || ''));
    }).catch((e) => { if (active) setMsg({ ok: false, t: e.message }); });
    return () => { active = false; };
  }, [periodType, month]);
  const load = () => periodId && api('/tasks?periodId=' + periodId).then(setRows).catch((e) => setMsg({ ok: false, t: e.message }));
  useEffect(() => { load(); }, [periodId]);

  const act = (fn, ok) => async () => {
    setMsg(null);
    try {
      const result = await fn();
      setMsg({ ok: true, t: typeof ok === 'function' ? ok(result) : ok });
      await load();
    } catch (e) { setMsg({ ok: false, t: e.message }); }
  };
  const period = periods.find((p) => String(p.id) === periodId);

  return (
    <div>
      <div className="bar">
        <label>{periodType === 'YEAR' ? 'Năm kế hoạch' : 'Tháng / năm'} {periodType === 'YEAR'
          ? <input type="number" min="1901" max="9998" value={month ? month.slice(0, 4) : ''} onChange={(e) => setMonth(e.target.value ? `${e.target.value}-01` : '')} />
          : <input type="month" value={month} onChange={(e) => setMonth(e.target.value)} />}</label>
        <label>{periodType === 'YEAR' ? 'Năm báo cáo' : 'Kỳ báo cáo'} <select value={periodId} disabled={!periods.length} onChange={(e) => setPeriodId(e.target.value)}>
          {periods.map((p) => <option key={p.id} value={p.id}>{p.name} ({p.start_date.slice(5, 10)} → {p.end_date.slice(5, 10)})</option>)}</select></label>
      </div>
      {!periods.length && <p className="hint">{periodType === 'YEAR' ? 'Không có năm kế hoạch phù hợp.' : 'Không có kỳ báo cáo trong tháng đã chọn.'}</p>}
      <div className="card"><h4>{periodType === 'YEAR' ? 'Giao kế hoạch năm' : 'Giao báo cáo'}{f.unitCode ? ' cho đơn vị đã chọn' : ' cho tất cả đơn vị'}</h4>
        <div className="bar">
          <label>Biểu mẫu <select value={f.templateCode} onChange={(e) => setF({ ...f, templateCode: e.target.value })}>
            {templates.map((t) => <option key={t.code} value={t.code}>{t.name} · {t.period_type === 'YEAR' ? 'Năm' : t.period_type === 'QUARTER' ? 'Quý' : t.period_type === 'MONTH' ? 'Tháng' : 'Tuần'}</option>)}</select></label>
          <label>Đơn vị nhận <select value={f.unitCode} onChange={(e) => setF({ ...f, unitCode: e.target.value })}>
            {!selectedTemplate?.org_unit_id && <option value="">Tất cả đơn vị báo cáo</option>}
            {eligibleUnits.map((u) => <option key={u.id} value={u.code}>{u.name}</option>)}</select></label>
          <label>Hạn nộp <input type="datetime-local" value={f.dueAt} onChange={(e) => setF({ ...f, dueAt: e.target.value })} /></label>
          <button className="primary" disabled={!period || !f.templateCode} onClick={act(
            () => api('/admin/tasks/assign', { method: 'POST', body: { templateCode: f.templateCode, periodCode: period.code, unitCode: f.unitCode || null, dueAt: f.dueAt || null } }),
            (r) => `Đã giao ${r.tasks_created} báo cáo`,
          )}>{periodType === 'YEAR' ? 'Giao kế hoạch năm' : 'Giao'}</button>
        </div>
        <small>Chọn “Tất cả đơn vị báo cáo” để giao hàng loạt; chọn một đơn vị để chỉ giao cho đơn vị đó.</small>
      </div>
      {msg && <div className={msg.ok ? 'ok' : 'err'}>{msg.t}</div>}
      <table>
        <thead><tr><th>Đơn vị</th><th>Biểu mẫu</th><th>Hạn nộp</th><th>Trạng thái</th><th>Gửi lúc</th><th /></tr></thead>
        <tbody>{rows.map((t) => (
          <tr key={t.id} className={t.is_overdue ? 'late' : ''}>
            <td>{t.unit_name}</td><td>{t.template_name}</td><td>{dt(t.due_at)}</td>
            <td><span className={'tag ' + t.status}>{STATUS[t.status]}</span>{t.status === 'RETURNED' ? ' · ' + t.return_reason : ''}</td><td>{dt(t.submitted_at)}</td>
            <td className="nowrap">
              <button onClick={() => onOpen(t.id)}>Xem</button>{' '}
              {t.status === 'SUBMITTED' && <button className="primary" onClick={act(() => api(`/admin/tasks/${t.id}/complete`, { method: 'POST' }), 'Đã duyệt')}>Duyệt</button>}{' '}
              {['SUBMITTED', 'COMPLETED'].includes(t.status) && <button onClick={() => { const reason = prompt('Lý do trả lại:'); if (reason) act(() => api(`/admin/tasks/${t.id}/return`, { method: 'POST', body: { reason } }), 'Đã trả lại')(); }}>Trả lại</button>}
            </td>
          </tr>))}
          {!rows.length && <tr><td colSpan="6">{periodType === 'YEAR' ? 'Chưa giao biểu mẫu cho năm đã chọn.' : 'Chưa giao báo cáo cho kỳ đã chọn.'}</td></tr>}</tbody>
      </table>
    </div>
  );
}
