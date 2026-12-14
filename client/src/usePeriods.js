import { useEffect, useState } from 'react';
import { api } from './api.js';

export const localDate = (d = new Date()) => [d.getFullYear(), String(d.getMonth() + 1).padStart(2, '0'), String(d.getDate()).padStart(2, '0')].join('-');
export const localMonth = (d = new Date()) => localDate(d).slice(0, 7);

/** Chọn tháng -> danh sách tuần của tháng -> tuần đang chọn (mặc định tuần hiện tại hoặc tuần gần nhất đã qua). */
export function useWeeks() {
  const [weeks, setWeeks] = useState([]);
  const [sel, setSel] = useState(null);
  const [month, setMonth] = useState(localMonth);
  const [error, setError] = useState('');
  useEffect(() => {
    let live = true;
    const y = Number(month.slice(0, 4)), m = Number(month.slice(5, 7));
    if (!y || m < 1 || m > 12) { setWeeks([]); setSel(null); return () => { live = false; }; }
    setError('');
    api('/periods?type=WEEK').then((all) => {
      const start = month + '-01', end = localDate(new Date(y, m, 0));
      const list = all.filter((w) => w.start_date.slice(0, 10) <= end && w.end_date.slice(0, 10) >= start);
      if (!live) return;
      setWeeks(list);
      const today = localDate();
      const cur = list.find((w) => w.start_date.slice(0, 10) <= today && w.end_date.slice(0, 10) >= today);
      const past = list.filter((w) => w.end_date.slice(0, 10) < today);
      setSel((cur || past[past.length - 1] || list[0] || {}).id || null);
    }).catch((e) => { if (live) { setWeeks([]); setSel(null); setError(e.message); } });
    return () => { live = false; };
  }, [month]);
  return { weeks, sel, setSel, month, setMonth, error };
}
