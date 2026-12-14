import { useState } from 'react';
import { api } from '../api.js';

const emptyNumber = () => ({ type: 'NUMBER', sectionName: 'Thông tin', label: '', unit: '', required: false });
const emptyList = () => ({
  type: 'LIST', sectionName: 'Chi tiết', label: '', required: false,
  columns: [{ key: 'detail', label: 'Nội dung', type: 'text', required: false, optionsText: '' }],
});
const initialForm = () => ({ code: '', name: '', periodType: 'WEEK', fields: [emptyNumber()] });

export default function AdminForms() {
  const [form, setForm] = useState(initialForm);
  const [msg, setMsg] = useState(null);
  const [busy, setBusy] = useState(false);

  const updateField = (index, updates) => setForm((current) => ({
    ...current,
    fields: current.fields.map((field, i) => i === index ? { ...field, ...updates } : field),
  }));
  const updateColumn = (fieldIndex, columnIndex, updates) => setForm((current) => ({
    ...current,
    fields: current.fields.map((field, i) => i !== fieldIndex ? field : {
      ...field,
      columns: field.columns.map((column, j) => j === columnIndex ? { ...column, ...updates } : column),
    }),
  }));
  const addColumn = (fieldIndex) => setForm((current) => ({
    ...current,
    fields: current.fields.map((field, i) => i !== fieldIndex ? field : {
      ...field,
      columns: [...field.columns, { key: `column_${field.columns.length + 1}`, label: '', type: 'text', required: false, optionsText: '' }],
    }),
  }));
  const removeColumn = (fieldIndex, columnIndex) => setForm((current) => ({
    ...current,
    fields: current.fields.map((field, i) => i !== fieldIndex ? field : {
      ...field, columns: field.columns.filter((_, j) => j !== columnIndex),
    }),
  }));
  const addField = (type) => setForm((current) => ({
    ...current, fields: [...current.fields, type === 'LIST' ? emptyList() : emptyNumber()],
  }));
  const removeField = (index) => setForm((current) => ({
    ...current, fields: current.fields.filter((_, i) => i !== index),
  }));

  async function submit(event) {
    event.preventDefault();
    setBusy(true);
    setMsg(null);
    try {
      const payload = {
        ...form,
        fields: form.fields.map((field) => field.type !== 'LIST' ? field : ({
          ...field,
          columns: field.columns.map(({ optionsText, ...column }) => ({
            ...column,
            options: column.type === 'select'
              ? optionsText.split(/[\n,]/).map((option) => option.trim()).filter(Boolean)
              : [],
          })),
        })),
      };
      const created = await api('/admin/templates', { method: 'POST', body: payload });
      setMsg({ ok: true, text: `Đã tạo biểu mẫu ${created.code} (phiên bản ${created.versionNo}, ${created.fieldCount} trường). Cấu hình đã khóa; nếu cần thay đổi, hãy tạo biểu mẫu mới để không ảnh hưởng báo cáo cũ.` });
      setForm(initialForm());
    } catch (error) {
      setMsg({ ok: false, text: error.message });
    } finally {
      setBusy(false);
    }
  }

  return (
    <div>
      <h3>Thiết kế biểu mẫu</h3>
      <p className="hint">Tạo biểu mẫu mới từ các ô số liệu và danh sách chi tiết lặp lại. Biểu mẫu đã tạo không bị chỉnh sửa; hãy tạo mã mới cho cấu hình mới để giữ nguyên báo cáo đã giao.</p>
      <form onSubmit={submit}>
        <section className="card">
          <div className="bar">
            <label>Mã biểu mẫu <input required maxLength="50" value={form.code} onChange={(e) => setForm({ ...form, code: e.target.value })} placeholder="VDU-SANLUONG-MOI" /></label>
            <label>Tên biểu mẫu <input required maxLength="200" value={form.name} onChange={(e) => setForm({ ...form, name: e.target.value })} /></label>
            <label>Kỳ báo cáo <select value={form.periodType} onChange={(e) => setForm({ ...form, periodType: e.target.value })}>
              <option value="WEEK">Tuần</option><option value="MONTH">Tháng</option><option value="QUARTER">Quý</option><option value="YEAR">Năm</option>
            </select></label>
          </div>
        </section>

        {form.fields.map((field, fieldIndex) => (
          <section className="card form-builder-field" key={fieldIndex}>
            <div className="bar">
              <b>Trường {fieldIndex + 1} · {field.type === 'LIST' ? 'Danh sách lặp lại' : 'Số liệu'}</b>
              <span className="grow" />
              <button type="button" disabled={form.fields.length <= 1} onClick={() => removeField(fieldIndex)}>Xóa trường</button>
            </div>
            <div className="builder-grid">
              <label>Nhóm <input required maxLength="250" value={field.sectionName} onChange={(e) => updateField(fieldIndex, { sectionName: e.target.value })} /></label>
              <label>{field.type === 'LIST' ? 'Tên danh sách' : 'Tên chỉ tiêu'} <input required maxLength="200" value={field.label} onChange={(e) => updateField(fieldIndex, { label: e.target.value })} /></label>
              {field.type === 'NUMBER' && <label>Đơn vị tính <input maxLength="20" value={field.unit} onChange={(e) => updateField(fieldIndex, { unit: e.target.value })} placeholder="tấn, đồng…" /></label>}
              <label className="checkbox-label"><input type="checkbox" checked={field.required} onChange={(e) => updateField(fieldIndex, { required: e.target.checked })} /> Bắt buộc nhập trường này</label>
            </div>

            {field.type === 'LIST' && (
              <div className="scroll">
                <table className="builder-table">
                  <thead><tr><th>Mã cột</th><th>Tên cột hiển thị</th><th>Kiểu dữ liệu</th><th>Bắt buộc</th><th>Lựa chọn (phân cách bằng dấu phẩy)</th><th /></tr></thead>
                  <tbody>{field.columns.map((column, columnIndex) => (
                    <tr key={columnIndex}>
                      <td><input required maxLength="50" value={column.key} onChange={(e) => updateColumn(fieldIndex, columnIndex, { key: e.target.value })} placeholder="ma_hang" /></td>
                      <td><input required maxLength="200" value={column.label} onChange={(e) => updateColumn(fieldIndex, columnIndex, { label: e.target.value })} placeholder="Mã hàng" /></td>
                      <td><select value={column.type} onChange={(e) => updateColumn(fieldIndex, columnIndex, { type: e.target.value })}>
                        <option value="text">Văn bản</option><option value="number">Số thập phân</option><option value="integer">Số nguyên</option><option value="date">Ngày</option><option value="select">Danh sách lựa chọn</option>
                      </select></td>
                      <td><input type="checkbox" checked={column.required} onChange={(e) => updateColumn(fieldIndex, columnIndex, { required: e.target.checked })} aria-label={`Bắt buộc ${column.label || 'cột'}`} /></td>
                      <td>{column.type === 'select' && <input required value={column.optionsText} onChange={(e) => updateColumn(fieldIndex, columnIndex, { optionsText: e.target.value })} placeholder="Đang xử lý, Hoàn tất" />}</td>
                      <td><button type="button" disabled={field.columns.length <= 1} onClick={() => removeColumn(fieldIndex, columnIndex)}>Xóa</button></td>
                    </tr>
                  ))}</tbody>
                </table>
                <button type="button" onClick={() => addColumn(fieldIndex)}>+ Thêm cột</button>
              </div>
            )}
          </section>
        ))}

        <div className="bar">
          <button type="button" onClick={() => addField('NUMBER')}>+ Thêm ô số liệu</button>
          <button type="button" onClick={() => addField('LIST')}>+ Thêm danh sách chi tiết</button>
          <span className="grow" />
          <button className="primary" type="submit" disabled={busy}>{busy ? 'Đang tạo…' : 'Tạo biểu mẫu'}</button>
        </div>
      </form>
      {msg && <div role="status" className={msg.ok ? 'ok' : 'err'}>{msg.text}</div>}
    </div>
  );
}
