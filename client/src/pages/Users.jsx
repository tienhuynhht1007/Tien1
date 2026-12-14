import { useEffect, useState } from 'react';
import { api } from '../api.js';

export default function Users() {
  const [users, setUsers] = useState([]);
  const [units, setUnits] = useState([]);
  const [f, setF] = useState({ username: '', fullName: '', email: '', role: 'USER', orgUnitId: '' });
  const [msg, setMsg] = useState(null);
  const [secret, setSecret] = useState(null);   // mật khẩu hiện 1 lần

  const load = () => api('/admin/users').then(setUsers);
  useEffect(() => { load(); api('/admin/units').then((u) => { setUnits(u); setF((x) => ({ ...x, orgUnitId: String((u.find((y) => y.is_reporting) || u[0] || {}).id || '') })); }); }, []);
  const run = async (fn) => { setMsg(null); try { await fn(); await load(); } catch (e) { setMsg(e.message); } };

  return (
    <div>
      {secret && <div className="ok">Mật khẩu của <b>{secret.username}</b>: <code>{secret.password}</code> — chỉ hiển thị một lần, hãy gửi cho đơn vị và yêu cầu đổi mật khẩu.
        <button onClick={() => setSecret(null)}>Đóng</button></div>}
      {msg && <div className="err">{msg}</div>}
      <div className="card"><h4>Tạo tài khoản</h4>
        <div className="bar">
          <input placeholder="tên đăng nhập" value={f.username} onChange={(e) => setF({ ...f, username: e.target.value })} />
          <input placeholder="họ tên / tên tài khoản" value={f.fullName} onChange={(e) => setF({ ...f, fullName: e.target.value })} />
          <input placeholder="email (tuỳ chọn)" value={f.email} onChange={(e) => setF({ ...f, email: e.target.value })} />
          <select value={f.role} onChange={(e) => setF({ ...f, role: e.target.value })}><option value="USER">Đơn vị (USER)</option><option value="ADMIN">Admin</option></select>
          <select value={f.orgUnitId} onChange={(e) => setF({ ...f, orgUnitId: e.target.value })}>{units.map((u) => <option key={u.id} value={u.id}>{u.name}</option>)}</select>
          <button className="primary" onClick={() => run(async () => { setSecret(await api('/admin/users', { method: 'POST', body: f })); setF({ ...f, username: '', fullName: '', email: '' }); })}>Tạo</button>
        </div>
      </div>
      <table>
        <thead><tr><th>Tên đăng nhập</th><th>Họ tên</th><th>Vai trò</th><th>Đơn vị</th><th>Trạng thái</th><th /></tr></thead>
        <tbody>{users.map((u) => (
          <tr key={u.id} className={u.is_active ? '' : 'late'}>
            <td>{u.username}</td><td>{u.full_name}</td><td>{u.user_role}</td><td>{u.unit_name}</td>
            <td>{u.is_active ? 'Hoạt động' : 'Đã khóa'}{u.has_password ? '' : ' · chưa có mật khẩu'}</td>
            <td className="nowrap">
              <button onClick={() => run(async () => setSecret(await api(`/admin/users/${u.id}/reset-password`, { method: 'POST' })))}>Cấp lại mật khẩu</button>{' '}
              <button onClick={() => run(() => api('/admin/users/' + u.id, { method: 'PATCH', body: { isActive: !u.is_active } }))}>{u.is_active ? 'Khóa' : 'Mở khóa'}</button>
            </td>
          </tr>))}</tbody>
      </table>
    </div>
  );
}
