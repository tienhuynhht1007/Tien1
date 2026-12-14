import { useEffect, useState } from 'react';
import { api, dt, STATUS } from '../api.js';

export default function Tasks({ onOpen }) {
  const [rows, setRows] = useState(null);
  const [err, setErr] = useState('');
  const [filter, setFilter] = useState('todo');
  useEffect(() => { api('/tasks').then(setRows).catch((e) => setErr(e.message)); }, []);
  if (err) return <div className="err">{err}</div>;
  if (!rows) return <p>Đang tải…</p>;
  const groups = [
    { id: 'todo', label: 'Cần nhập / chỉnh sửa', statuses: ['ASSIGNED', 'DRAFT', 'RETURNED'] },
    { id: 'submitted', label: 'Đã gửi, chờ duyệt', statuses: ['SUBMITTED'] },
    { id: 'completed', label: 'Đã duyệt', statuses: ['COMPLETED'] },
    { id: 'all', label: 'Tất cả công việc', statuses: Object.keys(STATUS) },
  ];
  const selected = groups.find((group) => group.id === filter) || groups[0];
  const visibleRows = rows.filter((task) => selected.statuses.includes(task.status));
  return (
    <div>
      <h3>Công việc báo cáo</h3>
      <p className="hint">Mỗi dòng là một báo cáo được Admin giao. Bản nháp chưa được tính vào Dashboard; báo cáo chỉ được tính sau khi gửi.</p>
      <div className="bar">
        {groups.map((group) => (
          <button key={group.id} className={filter === group.id ? 'on' : ''} onClick={() => setFilter(group.id)}>
            {group.label} ({rows.filter((task) => group.statuses.includes(task.status)).length})
          </button>
        ))}
      </div>
      <table>
        <thead><tr><th>Kỳ báo cáo</th><th>Công việc</th><th>Hạn nộp</th><th>Trạng thái / bước tiếp theo</th><th>Ghi chú</th><th /></tr></thead>
        <tbody>
          {visibleRows.map((t) => (
            <tr key={t.id} className={t.is_overdue ? 'late' : ''}>
              <td>{t.period_name}</td><td>{t.template_name}</td><td>{dt(t.due_at)}{t.is_overdue ? ' (quá hạn)' : ''}</td>
              <td><span className={'tag ' + t.status}>{STATUS[t.status]}</span>
                <small>{t.status === 'SUBMITTED' ? 'Chờ Admin duyệt' : t.status === 'COMPLETED' ? 'Đã hoàn tất' : t.status === 'RETURNED' ? 'Cần chỉnh sửa rồi gửi lại' : 'Cần nhập và gửi báo cáo'}</small>
              </td>
              <td>{t.status === 'RETURNED' ? t.return_reason : ''}</td>
              <td><button onClick={() => onOpen(t.id)}>{t.status === 'ASSIGNED' ? 'Bắt đầu nhập' : ['DRAFT', 'RETURNED'].includes(t.status) ? 'Tiếp tục nhập' : 'Xem báo cáo'}</button></td>
            </tr>
          ))}
          {!visibleRows.length && <tr><td colSpan="6">{rows.length ? 'Không có công việc trong nhóm này.' : 'Chưa có báo cáo nào được giao.'}</td></tr>}
        </tbody>
      </table>
    </div>
  );
}
