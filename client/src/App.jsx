import { lazy, Suspense, useEffect, useState } from 'react';
import { api, setUnauthorizedHandler } from './api.js';
import Login from './pages/Login.jsx';
import Tasks from './pages/Tasks.jsx';
import TaskForm from './pages/TaskForm.jsx';
import AdminTasks from './pages/AdminTasks.jsx';
import Users from './pages/Users.jsx';
import AdminForms from './pages/AdminForms.jsx';
import ChangePassword from './pages/ChangePassword.jsx';
import ReportView from './pages/ReportView.jsx';
import AdminCatalog from './pages/AdminCatalog.jsx';
import AdminReportDesigner from './pages/AdminReportDesigner.jsx';

const Dashboard = lazy(() => import('./pages/Dashboard.jsx'));

export default function App() {
  const [user, setUser] = useState(() => JSON.parse(sessionStorage.getItem('user') || 'null'));
  const [page, setPage] = useState({ name: null });

  const logout = () => { sessionStorage.removeItem('token'); sessionStorage.removeItem('user'); setUser(null); };
  useEffect(() => { setUnauthorizedHandler(logout); }, []);
  useEffect(() => { if (user) setPage({ name: user.role === 'ADMIN' ? 'dash' : 'tasks' }); }, [user]);

  if (!user) return <Login onLogin={(r) => { sessionStorage.setItem('token', r.token); sessionStorage.setItem('user', JSON.stringify(r.user)); setUser(r.user); }} />;

  const admin = user.role === 'ADMIN';
  const nav = admin
    ? [['dash', 'Dashboard'], ['tracking', 'Theo dõi nộp & chi tiết'], ['admintasks', 'Giao & duyệt báo cáo'], ['adminforms', 'Thiết kế biểu mẫu'], ['reportdesign', 'Thiết kế dashboard'], ['catalog', 'Danh mục'], ['users', 'Tài khoản']]
    : [['tasks', 'Báo cáo của đơn vị'], ['dash', 'Dashboard đơn vị']];
  const go = (name, extra = {}) => setPage({ name, ...extra });

  return (
    <div className="app">
      <header className="top">
        <b>VDU · Báo cáo tuần</b>
        <nav>{nav.map(([k, l]) => <button key={k} className={page.name === k ? 'on' : ''} onClick={() => go(k)}>{l}</button>)}</nav>
        <span className="grow" />
        <span className="who">{user.fullName} · {admin ? 'Admin' : user.unitName}</span>
        <button onClick={() => go('pw')}>Đổi mật khẩu</button>
        <button onClick={logout}>Đăng xuất</button>
      </header>
      <main>
        {page.name === 'dash' && <ReportView key={page.code || 'default'} initialCode={page.code} />}
        {page.name === 'tracking' && <Suspense fallback={<p>Đang tải…</p>}><Dashboard admin={admin} onOpen={(id) => go('task', { id, back: 'tracking' })} /></Suspense>}
        {page.name === 'reportdesign' && <AdminReportDesigner onView={(code) => go('dash', { code })} />}
        {page.name === 'catalog' && <AdminCatalog />}
        {page.name === 'admintasks' && <AdminTasks onOpen={(id) => go('task', { id, back: 'admintasks' })} />}
        {page.name === 'adminforms' && <AdminForms />}
        {page.name === 'users' && <Users />}
        {page.name === 'tasks' && <Tasks onOpen={(id) => go('task', { id, back: 'tasks' })} />}
        {page.name === 'task' && <TaskForm id={page.id} onBack={() => go(page.back)} />}
        {page.name === 'pw' && <ChangePassword />}
      </main>
    </div>
  );
}
