  import { useEffect, useMemo, useState } from 'react';
import { Bar, BarChart, CartesianGrid, Legend, ResponsiveContainer, Tooltip, XAxis, YAxis } from 'recharts';
import { api, fmt, pct, STATUS } from '../api.js';

const localDate = (date = new Date()) => [date.getFullYear(), String(date.getMonth() + 1).padStart(2, '0'), String(date.getDate()).padStart(2, '0')].join('-');
const localMonth = (date = new Date()) => localDate(date).slice(0, 7);

function useWeeks() {
  const [weeks, setWeeks] = useState([]);
  const [sel, setSel] = useState(null);
  const [month, setMonth] = useState(localMonth);
  const [periodError, setPeriodError] = useState('');
  useEffect(() => {
    let active = true;
    const year = Number(month.slice(0, 4));
    const monthNo = Number(month.slice(5, 7));
    if (!year || monthNo < 1 || monthNo > 12) {
      setWeeks([]);
      setSel(null);
      return () => { active = false; };
    }
    setPeriodError('');
    api('/periods?type=WEEK').then((w) => {
      const start = month + '-01';
      const end = localDate(new Date(year, monthNo, 0));
      const monthWeeks = w.filter((x) => x.start_date.slice(0, 10) <= end && x.end_date.slice(0, 10) >= start);
      if (!active) return;
      setWeeks(monthWeeks);
      const today = localDate();
      const current = monthWeeks.find((x) => x.start_date.slice(0, 10) <= today && x.end_date.slice(0, 10) >= today);
      const past = monthWeeks.filter((x) => x.end_date.slice(0, 10) < today);
      setSel((current || past[past.length - 1] || monthWeeks[0] || {}).id || null);
    }).catch((e) => {
      if (!active) return;
      setWeeks([]);
      setSel(null);
      setPeriodError(e.message);
    });
    return () => { active = false; };
  }, [month]);
  return { weeks, sel, setSel, month, setMonth, periodError };
}

export default function Dashboard({ admin = true, onOpen }) {
  const { weeks, sel, setSel, month, setMonth, periodError } = useWeeks();
  const [d, setD] = useState(null);
  const [unitId, setUnitId] = useState(null);
  const [err, setErr] = useState('');
  const [tab, setTab] = useState('sum');
  const [oversight, setOversight] = useState(null);
  const [oversightError, setOversightError] = useState('');
  const [oversightLoading, setOversightLoading] = useState(false);

  useEffect(() => {
    if (!sel) return;
    setErr('');
    api(`/dashboard?periodId=${sel}${unitId ? '&unitId=' + unitId : ''}`).then(setD).catch((e) => setErr(e.message));
  }, [sel, unitId]);

  useEffect(() => {
    if (!admin || tab !== 'work') return;
    if (!/^\d{4}-\d{2}$/.test(month)) {
      setOversight(null);
      setOversightError('Chọn tháng/năm hợp lệ để xem công việc.');
      return;
    }
    let active = true;
    setOversight(null);
    setOversightError('');
    setOversightLoading(true);
    api('/admin/oversight?month=' + encodeURIComponent(month)).then((result) => {
      if (active) setOversight(result);
    }).catch((e) => {
      if (active) setOversightError(e.message);
    }).finally(() => {
      if (active) setOversightLoading(false);
    });
    return () => { active = false; };
  }, [admin, month, tab]);

  const depth = useMemo(() => {
    if (!d) return {};
    const byId = Object.fromEntries(d.units.map((u) => [u.id, u]));
    const f = (u) => (u.parent_id && byId[u.parent_id] ? 1 + f(byId[u.parent_id]) : 0);
    return Object.fromEntries(d.units.map((u) => [u.id, f(u)]));
  }, [d]);

  return (
    <div>
      <div className="bar">
        <label>Tháng / năm <input type="month" value={month} onChange={(e) => setMonth(e.target.value)} /></label>
        <label>Tuần <select value={sel || ''} onChange={(e) => { setSel(Number(e.target.value)); }}>
          {weeks.map((w) => <option key={w.id} value={w.id}>{w.name} ({w.start_date.slice(5, 10)} → {w.end_date.slice(5, 10)})</option>)}
        </select></label>
        {['sum', 'next', 'com', 'pro', 'sta'].map((k, i) => <button key={k} className={tab === k ? 'on' : ''} onClick={() => setTab(k)}>{['Tổng hợp', 'Kế hoạch tuần tới', 'Hàng hóa (tấn)', 'Lợi nhuận', 'Tình trạng nộp'][i]}</button>)}
        {admin && <button className={tab === 'work' ? 'on' : ''} onClick={() => setTab('work')}>Công việc & chi tiết</button>}
      </div>
      <p className="hint">Số thực hiện chỉ tính báo cáo đã gửi/đã duyệt; bản đang nhập hoặc bị trả lại chưa được cộng. Kế hoạch tuần tới được tổng hợp riêng ở tab “Kế hoạch tuần tới”.</p>
      {(tab !== 'work' && (err || periodError)) && <div className="err">{err || periodError}</div>}
      {tab === 'work' && admin ? (
        <WorkOverview data={oversight} loading={oversightLoading} error={oversightError} onOpen={onOpen} month={month} />
      ) : !d ? <p>{sel ? 'Đang tải…' : 'Không có tuần báo cáo cho tháng đã chọn.'}</p> : (
        <>
          {tab === 'sum' && <Summary d={d} depth={depth} />}
          {tab === 'next' && <NextPlan d={d} depth={depth} />}
          {tab === 'com' && <Commodity d={d} unitId={unitId || d.commodityUnitId} setUnitId={setUnitId} admin={admin} />}
          {tab === 'pro' && <Profit d={d} depth={depth} />}
          {tab === 'sta' && <Status d={d} />}
        </>
      )}
    </div>
  );
}

function WorkOverview({ data, loading, error, onOpen, month }) {
  const [filter, setFilter] = useState('all');
  const [search, setSearch] = useState('');
  if (loading) return <p>Đang tải công việc và chi tiết của {month}…</p>;
  if (error) return <div className="err">{error}</div>;
  if (!data) return <p>Chưa có dữ liệu công việc cho tháng đã chọn.</p>;

  const filters = [
    { id: 'all', label: 'Tất cả' },
    { id: 'overdue', label: 'Trễ hạn', test: (task) => Boolean(task.is_overdue) },
    { id: 'todo', label: 'Cần nhập / chỉnh sửa', test: (task) => ['ASSIGNED', 'DRAFT', 'RETURNED'].includes(task.status) },
    { id: 'submitted', label: 'Chờ Admin duyệt', test: (task) => task.status === 'SUBMITTED' },
    { id: 'completed', label: 'Đã duyệt', test: (task) => task.status === 'COMPLETED' },
  ];
  const matches = (value) => String(value || '').toLocaleLowerCase('vi').includes(search.trim().toLocaleLowerCase('vi'));
  const selected = filters.find((item) => item.id === filter) || filters[0];
  const visibleTasks = data.tasks.filter((task) =>
    (!selected.test || selected.test(task)) &&
    matches([task.unit_name, task.template_name, task.period_name, STATUS[task.status], task.return_reason].join(' ')));
  const visibleDetails = data.details.filter((detail) =>
    matches([detail.unit_name, detail.template_name, detail.period_name, detail.section_name,
      ...detail.values.map((item) => `${item.label} ${item.value}`)].join(' ')));
  const visibleMetrics = data.metrics.filter((metric) =>
    matches([metric.unit_name, metric.template_name, metric.period_name, metric.section_name, metric.measure_name].join(' ')));

  return (
    <div>
      <p className="hint">Theo dõi toàn bộ việc được giao trong tháng. Bản nháp được ghi rõ trạng thái và không được cộng vào số thực hiện; số liệu mới tổng hợp sau khi gửi.</p>
      <div className="bar">
        {filters.map((item) => {
          const count = data.tasks.filter((task) => !item.test || item.test(task)).length;
          return <button key={item.id} className={filter === item.id ? 'on' : ''} onClick={() => setFilter(item.id)}>{item.label} ({count})</button>;
        })}
        <label>Tìm đơn vị / biểu mẫu / nội dung <input value={search} onChange={(e) => setSearch(e.target.value)} /></label>
      </div>

      <section className="card">
        <h4>Tiến độ công việc</h4>
        <div className="scroll"><table>
          <thead><tr><th>Kỳ</th><th>Đơn vị</th><th>Công việc</th><th>Hạn nộp</th><th>Trạng thái</th><th /></tr></thead>
          <tbody>{visibleTasks.map((task) => (
            <tr key={task.id} className={task.is_overdue ? 'late' : ''}>
              <td>{task.period_name}</td><td>{task.unit_name}</td><td>{task.template_name}</td>
              <td>{task.due_at ? new Date(task.due_at).toLocaleString('vi-VN') : '—'}{task.is_overdue ? ' · quá hạn' : ''}</td>
              <td><span className={'tag ' + task.status}>{STATUS[task.status]}</span>{task.status === 'RETURNED' && <small>{task.return_reason}</small>}</td>
              <td><button onClick={() => onOpen(task.id)}>Mở báo cáo</button></td>
            </tr>
          ))}
          {!visibleTasks.length && <tr><td colSpan="6">Không có công việc phù hợp trong tháng này.</td></tr>}</tbody>
        </table></div>
      </section>

      <section className="card">
        <h4>Chi tiết đã nhập theo biểu mẫu</h4>
        <p className="hint">Trạng thái báo cáo luôn hiển thị bên cạnh nội dung để phân biệt bản nháp với báo cáo đã gửi/duyệt.</p>
        <div className="scroll"><table>
          <thead><tr><th>Kỳ</th><th>Đơn vị</th><th>Biểu mẫu / nhóm</th><th>Trạng thái</th><th>Nội dung chi tiết</th><th /></tr></thead>
          <tbody>{visibleDetails.map((detail) => {
            const late = detail.values.some((item) => ['days_late', 'overdue_days'].includes(item.key) && Number(item.value) > 0);
            return (
              <tr key={detail.record_id} className={late ? 'late' : ''}>
                <td>{detail.period_name}</td><td>{detail.unit_name}</td><td>{detail.template_name}<small>{detail.section_name}</small></td>
                <td><span className={'tag ' + detail.status}>{STATUS[detail.status]}</span></td>
                <td style={{ textAlign: 'left', minWidth: 280 }}>{detail.values.map((item) => (
                  <span key={item.key} style={{ display: 'inline-block', marginRight: 12 }}>{item.label}: <b>{String(item.value)}</b></span>
                ))}</td>
                <td><button onClick={() => onOpen(detail.task_id)}>Mở</button></td>
              </tr>
            );
          })}
          {!visibleDetails.length && <tr><td colSpan="6">Chưa có dòng chi tiết trong tháng này.</td></tr>}</tbody>
        </table></div>
      </section>

      <section className="card">
        <h4>Chỉ tiêu số do Admin tạo</h4>
        <p className="hint">Tổng hợp theo đơn vị từ các báo cáo đã gửi hoặc đã duyệt trong tháng.</p>
        <div className="scroll"><table>
          <thead><tr><th>Kỳ</th><th>Đơn vị</th><th>Biểu mẫu / nhóm</th><th>Chỉ tiêu</th><th>Giá trị</th></tr></thead>
          <tbody>{visibleMetrics.map((metric) => (
            <tr key={`${metric.unit_id}-${metric.measure_id}`}>
              <td>{month}</td><td>{metric.unit_name}</td><td>{metric.template_name}<small>{metric.section_name}</small></td>
              <td>{metric.measure_name}</td><td>{fmt(metric.value, 2)} {metric.uom_code || ''}<small>{metric.source_tasks} báo cáo đã gửi/duyệt</small></td>
            </tr>
          ))}
          {!visibleMetrics.length && <tr><td colSpan="5">Chưa có chỉ tiêu số nào được gửi trong tháng này.</td></tr>}</tbody>
        </table></div>
      </section>
    </div>
  );
}

const nameCell = (u, depth) => <td style={{ paddingLeft: 8 + depth[u.id] * 18 }} className={u.is_reporting ? '' : 'strong'}>{u.name}</td>;

function Summary({ d, depth }) {
  const by = Object.fromEntries(d.summary.map((s) => [s.unitId, s]));
  const chart = d.units.filter((u) => u.is_reporting && by[u.id] && by[u.id].revPlan != null)
    .map((u) => ({ name: u.code, 'Lũy kế': Number((by[u.id].revYtd || 0).toFixed(2)), 'Kế hoạch': Number((by[u.id].revPlan || 0).toFixed(2)) }));
  return (
    <>
      <div className="scroll"><table className="dash">
        <thead>
          <tr><th rowSpan="2">Đơn vị</th><th colSpan="6">Kim ngạch (USD)</th><th colSpan="6">Doanh thu (tỷ đồng)</th></tr>
          <tr><th>Tuần</th><th>Lũy kế</th><th>Kế hoạch</th><th>% KH</th><th>Cùng kỳ</th><th>Chênh lệch</th>
              <th>Tuần</th><th>Lũy kế</th><th>Kế hoạch</th><th>% KH</th><th>Cùng kỳ</th><th>Chênh lệch</th></tr>
        </thead>
        <tbody>{d.units.map((u) => { const s = by[u.id]; return (
          <tr key={u.id}>{nameCell(u, depth)}
            <td>{fmt(s.usdWeek)}</td><td>{fmt(s.usdYtd)}</td><td>{fmt(s.usdPlan)}</td><td>{pct(s.usdPct)}</td><td>{fmt(s.usdPy)}</td><td className={s.usdDiff < 0 ? 'neg' : ''}>{fmt(s.usdDiff)}</td>
            <td>{fmt(s.revWeek, 2)}</td><td>{fmt(s.revYtd, 2)}</td><td>{fmt(s.revPlan, 2)}</td><td>{pct(s.revPct)}</td><td>{fmt(s.revPy, 2)}</td><td className={s.revDiff < 0 ? 'neg' : ''}>{fmt(s.revDiff, 2)}</td>
          </tr>); })}</tbody>
      </table></div>
      {!!chart.length && (
        <div className="card"><h4>Doanh thu lũy kế so với kế hoạch (tỷ đồng)</h4>
          <ResponsiveContainer width="100%" height={280}>
            <BarChart data={chart}><CartesianGrid strokeDasharray="3 3" /><XAxis dataKey="name" /><YAxis /><Tooltip /><Legend />
              <Bar dataKey="Lũy kế" fill="#2563eb" /><Bar dataKey="Kế hoạch" fill="#94a3b8" /></BarChart>
          </ResponsiveContainer></div>
      )}
    </>
  );
}

function NextPlan({ d, depth }) {
  const measures = [...new Map(d.nextPlan.map((r) => [r.measure_code, r.measure_name])).entries()];
  const values = new Map(d.nextPlan.map((r) => [`${r.org_unit_id}|${r.measure_code}`, r.value]));
  if (!measures.length) return <p>Chưa có kế hoạch tuần tới được gửi cho tuần này.</p>;
  return (
    <div className="scroll"><table className="dash">
      <thead><tr><th>Đơn vị</th>{measures.map(([code, name]) => <th key={code}>{name}</th>)}</tr></thead>
      <tbody>{d.units.map((u) => (
        <tr key={u.id}>{nameCell(u, depth)}
          {measures.map(([code]) => <td key={code}>{fmt(values.get(`${u.id}|${code}`))}</td>)}
        </tr>
      ))}</tbody>
    </table></div>
  );
}

function Commodity({ d, unitId, setUnitId, admin }) {
  const measures = [...new Map(d.commodity.map((r) => [r.measure_code, r.measure_name])).entries()];
  return (
    <>
      {admin && <label>Đơn vị <select value={unitId} onChange={(e) => setUnitId(Number(e.target.value))}>
        {d.units.map((u) => <option key={u.id} value={u.id}>{u.name}</option>)}</select></label>}
      {!measures.length && <p>Chưa có số liệu hàng hóa cho đơn vị / tuần này.</p>}
      {measures.map(([code, name]) => (
        <div key={code} className="scroll"><h4>{name}</h4>
          <table className="dash"><thead><tr><th>Mặt hàng</th><th>Loại hình</th><th>Tuần</th><th>Lũy kế</th><th>Kế hoạch</th><th>% KH</th></tr></thead>
            <tbody>{d.commodity.filter((r) => r.measure_code === code).map((r, i) => (
              <tr key={i}><td>{r.item_name}</td><td>{r.channel_name || 'Chung'}</td><td>{fmt(r.period_value, 1)}</td><td>{fmt(r.ytd_value, 1)}</td><td>{fmt(r.plan_value, 1)}</td><td>{pct(r.plan_value ? r.ytd_value / r.plan_value : null)}</td></tr>))}</tbody></table></div>
      ))}
    </>
  );
}

function Profit({ d, depth }) {
  const by = Object.fromEntries(d.profit.map((s) => [s.unitId, s]));
  return (
    <div className="scroll"><table className="dash">
      <thead>
        <tr><th rowSpan="2">Đơn vị</th><th colSpan="2">PAKD (tấn)</th><th colSpan="2">PAKD (LN, triệu đ)</th><th colSpan="2">Lợi nhuận</th><th colSpan="2">Chi phí</th><th colSpan="2">LN sau chi phí</th><th rowSpan="2">KH LN</th><th rowSpan="2">% KH</th><th rowSpan="2">So cùng kỳ</th></tr>
        <tr><th>Tuần</th><th>Lũy kế</th><th>Tuần</th><th>Lũy kế</th><th>Tuần</th><th>Lũy kế</th><th>Tuần</th><th>Lũy kế</th><th>Tuần</th><th>Lũy kế</th></tr>
      </thead>
      <tbody>{d.units.map((u) => { const p = by[u.id]; return (
        <tr key={u.id}>{nameCell(u, depth)}
          <td>{fmt(p.pakdQtyWeek, 1)}</td><td>{fmt(p.pakdQtyYtd, 1)}</td><td>{fmt(p.pakdProfitWeek)}</td><td>{fmt(p.pakdProfitYtd)}</td>
          <td>{fmt(p.profitWeek)}</td><td>{fmt(p.profitYtd)}</td><td>{fmt(p.costWeek)}</td><td>{fmt(p.costYtd)}</td>
          <td className={p.netWeek < 0 ? 'neg' : ''}>{fmt(p.netWeek)}</td><td className={p.netYtd < 0 ? 'neg' : ''}>{fmt(p.netYtd)}</td>
          <td>{fmt(p.planProfit)}</td><td>{pct(p.netPct)}</td><td className={p.netDiff < 0 ? 'neg' : ''}>{fmt(p.netDiff)}</td>
        </tr>); })}</tbody>
    </table></div>
  );
}

function Status({ d }) {
  return (
    <table><thead><tr><th>Đơn vị</th><th>Trạng thái</th><th>Hạn nộp</th><th>Gửi lúc</th></tr></thead>
      <tbody>{d.status.map((s) => (
        <tr key={s.id} className={s.is_overdue ? 'late' : ''}><td>{s.unit_name}</td><td><span className={'tag ' + s.status}>{STATUS[s.status]}</span>{s.is_overdue ? ' · quá hạn' : ''}</td>
          <td>{s.due_at ? new Date(s.due_at).toLocaleString('vi-VN') : ''}</td><td>{s.submitted_at ? new Date(s.submitted_at).toLocaleString('vi-VN') : ''}</td></tr>))}
        {!d.status.length && <tr><td colSpan="4">Tuần này chưa giao báo cáo.</td></tr>}</tbody></table>
  );
}
