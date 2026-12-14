import { useState } from 'react';
import { api } from '../api.js';

export default function ChangePassword() {
  const [f, setF] = useState({ oldPassword: '', newPassword: '' });
  const [msg, setMsg] = useState(null);
  async function submit(e) {
    e.preventDefault();
    try { await api('/auth/change-password', { method: 'POST', body: f }); setMsg({ ok: true, t: 'Đã đổi mật khẩu' }); setF({ oldPassword: '', newPassword: '' }); }
    catch (ex) { setMsg({ ok: false, t: ex.message }); }
  }
  return (
    <form onSubmit={submit} className="card narrow">
      <h3>Đổi mật khẩu</h3>
      <label>Mật khẩu cũ<input type="password" value={f.oldPassword} onChange={(e) => setF({ ...f, oldPassword: e.target.value })} /></label>
      <label>Mật khẩu mới (tối thiểu 8 ký tự)<input type="password" value={f.newPassword} onChange={(e) => setF({ ...f, newPassword: e.target.value })} /></label>
      {msg && <div className={msg.ok ? 'ok' : 'err'}>{msg.t}</div>}
      <button className="primary">Lưu</button>
    </form>
  );
}
