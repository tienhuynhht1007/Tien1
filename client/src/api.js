const API_BASE = (import.meta.env.VITE_API_URL || '').replace(/\/$/, '');
let onUnauthorized = () => {};
export const setUnauthorizedHandler = (fn) => { onUnauthorized = fn; };
export const getToken = () => sessionStorage.getItem('token');

export async function api(path, { method = 'GET', body } = {}) {
  const res = await fetch(API_BASE + '/api' + path, {
    method,
    headers: { 'Content-Type': 'application/json', ...(getToken() ? { Authorization: 'Bearer ' + getToken() } : {}) },
    body: body === undefined ? undefined : JSON.stringify(body),
  });
  const data = await res.json().catch(() => ({}));
  if (res.status === 401 && path !== '/auth/login') onUnauthorized();
  if (!res.ok) throw new Error(data.error || 'Lỗi ' + res.status);
  return data;
}

export const fmt = (v, d = 0) => (v == null || v === '' ? '' : Number(v).toLocaleString('vi-VN', { minimumFractionDigits: d, maximumFractionDigits: d }));
export const pct = (v) => (v == null ? '' : (v * 100).toLocaleString('vi-VN', { maximumFractionDigits: 1 }) + '%');
export const dt = (v) => (v ? new Date(v).toLocaleString('vi-VN') : '');
export const STATUS = { ASSIGNED: 'Chờ nhập', DRAFT: 'Đang nhập', SUBMITTED: 'Đã gửi', COMPLETED: 'Đã duyệt', RETURNED: 'Bị trả lại' };
