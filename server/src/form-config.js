const PERIOD_TYPES = new Set(['WEEK', 'MONTH', 'QUARTER', 'YEAR']);
const COLUMN_TYPES = new Set(['text', 'number', 'integer', 'date', 'select']);
const fail = (message) => { throw Object.assign(new Error(message), { status: 400 }); };
const text = (value) => typeof value === 'string' ? value.trim() : '';

function normalizeTemplatePayload(body) {
  if (!body || typeof body !== 'object' || Array.isArray(body)) fail('Thông tin biểu mẫu không hợp lệ');
  const code = text(body.code).toUpperCase();
  const name = text(body.name);
  const periodType = text(body.periodType).toUpperCase();
  if (!/^[A-Z0-9][A-Z0-9_-]{1,49}$/.test(code)) fail('Mã biểu mẫu gồm 2-50 ký tự chữ, số, _ hoặc -');
  if (!name || name.length > 200) fail('Tên biểu mẫu bắt buộc và tối đa 200 ký tự');
  if (!PERIOD_TYPES.has(periodType)) fail('Loại kỳ chỉ hỗ trợ tuần, tháng, quý hoặc năm');
  if (!Array.isArray(body.fields) || body.fields.length < 1 || body.fields.length > 100) fail('Biểu mẫu cần từ 1 đến 100 trường');

  const sectionCodes = new Map();
  const fields = body.fields.map((field, index) => {
    if (!field || typeof field !== 'object' || Array.isArray(field)) fail(`Trường ${index + 1} không hợp lệ`);
    const sectionName = text(field.sectionName);
    const label = text(field.label);
    const kind = text(field.type).toUpperCase();
    if (!sectionName || sectionName.length > 250) fail(`Tên nhóm của trường ${index + 1} bắt buộc và tối đa 250 ký tự`);
    if (!label || label.length > 200) fail(`Tên trường ${index + 1} bắt buộc và tối đa 200 ký tự`);
    if (field.required !== undefined && typeof field.required !== 'boolean') fail(`Trường ${index + 1}: cấu hình bắt buộc không hợp lệ`);
    if (!sectionCodes.has(sectionName)) sectionCodes.set(sectionName, `S${sectionCodes.size + 1}`);
    const required = field.required === true;

    if (kind === 'NUMBER') {
      const unit = text(field.unit);
      if (unit.length > 20) fail(`Đơn vị của trường ${index + 1} tối đa 20 ký tự`);
      return { kind, index, sectionName, sectionCode: sectionCodes.get(sectionName), label, unit, required };
    }

    if (kind !== 'LIST') fail(`Loại trường ${index + 1} không được hỗ trợ`);
    if (!Array.isArray(field.columns) || field.columns.length < 1 || field.columns.length > 20) {
      fail(`Danh sách "${label}" cần từ 1 đến 20 cột`);
    }
    const keys = new Set();
    const properties = {};
    const requiredKeys = [];
    for (let columnIndex = 0; columnIndex < field.columns.length; columnIndex += 1) {
      const column = field.columns[columnIndex];
      if (!column || typeof column !== 'object' || Array.isArray(column)) fail(`Cột ${columnIndex + 1} của "${label}" không hợp lệ`);
      const key = text(column.key);
      const title = text(column.label);
      const columnType = text(column.type).toLowerCase();
      if (column.required !== undefined && typeof column.required !== 'boolean') fail(`Cột "${title || key}" có cấu hình bắt buộc không hợp lệ`);
      if (!/^[a-z][a-z0-9_]{0,49}$/.test(key) || keys.has(key)) fail(`Mã cột "${key}" không hợp lệ hoặc bị lặp`);
      if (!title || title.length > 200) fail(`Tên cột ${columnIndex + 1} của "${label}" bắt buộc và tối đa 200 ký tự`);
      if (!COLUMN_TYPES.has(columnType)) fail(`Kiểu dữ liệu của cột "${title}" không được hỗ trợ`);
      keys.add(key);
      const property = { title };
      if (columnType === 'number' || columnType === 'integer') property.type = columnType;
      else if (columnType === 'date') { property.type = 'string'; property.format = 'date'; }
      else property.type = 'string';
      if (columnType === 'select') {
        const options = Array.isArray(column.options) ? column.options.map(text).filter(Boolean) : [];
        const uniqueOptions = [...new Set(options)];
        if (uniqueOptions.length < 1 || uniqueOptions.length > 50 || uniqueOptions.some((option) => option.length > 100)) {
          fail(`Cột "${title}" cần từ 1 đến 50 lựa chọn (tối đa 100 ký tự mỗi lựa chọn)`);
        }
        property.enum = uniqueOptions;
      }
      properties[key] = property;
      if (column.required === true) requiredKeys.push(key);
    }
    return {
      kind, index, sectionName, sectionCode: sectionCodes.get(sectionName), label, required,
      recordType: `CUSTOM_${index + 1}`,
      jsonSchema: JSON.stringify({
        title: label,
        addButtonLabel: `+ Thêm ${label}`,
        required: requiredKeys,
        additionalProperties: false,
        properties,
      }),
    };
  });
  return { code, name, periodType, fields };
}

function validateRecordItems(schema, items, label = 'Danh sách', { requireRequired = true } = {}) {
  if (!Array.isArray(items)) fail(`${label}: danh sách dòng không hợp lệ`);
  if (items.length > 5000) fail(`${label}: quá nhiều dòng`);
  const properties = schema && schema.properties && typeof schema.properties === 'object' ? schema.properties : {};
  const required = Array.isArray(schema && schema.required) ? schema.required : [];
  const rows = [];

  for (const item of items) {
    if (!item || typeof item !== 'object' || Array.isArray(item)) fail(`${label}: dòng dữ liệu không hợp lệ`);
    const row = { ...item };
    const hasValue = Object.values(row).some((value) => String(value ?? '').trim() !== '');
    if (!hasValue) continue;

    if (requireRequired) {
      for (const key of required) {
        if (row[key] === undefined || row[key] === null || String(row[key]).trim() === '') {
          fail(`${label}: thiếu trường "${key}"`);
        }
      }
    }
    for (const [key, value] of Object.entries(row)) {
      if (schema && schema.additionalProperties === false && !Object.prototype.hasOwnProperty.call(properties, key)) {
        fail(`${label}: trường "${key}" không thuộc biểu mẫu`);
      }
      if (value === undefined || value === null || String(value).trim() === '') continue;
      const property = properties[key];
      if (!property) continue;
      if (Array.isArray(property.enum) && !property.enum.includes(value)) {
        fail(`${label}: giá trị "${value}" không hợp lệ cho "${property.title || key}"`);
      }
      if (property.type === 'number' || property.type === 'integer') {
        const numeric = typeof value === 'number' ? value : Number(value);
        if (!Number.isFinite(numeric) || (property.type === 'integer' && !Number.isInteger(numeric))) {
          fail(`${label}: "${property.title || key}" phải là ${property.type === 'integer' ? 'số nguyên' : 'số'}`);
        }
        row[key] = numeric;
      } else if (property.format === 'date') {
        const parsedDate = typeof value === 'string' && /^\d{4}-\d{2}-\d{2}$/.test(value)
          ? new Date(`${value}T00:00:00Z`) : null;
        if (!parsedDate || Number.isNaN(parsedDate.getTime()) || parsedDate.toISOString().slice(0, 10) !== value) {
          fail(`${label}: "${property.title || key}" phải là ngày hợp lệ`);
        }
      } else if (property.type === 'string' && typeof value !== 'string') {
        fail(`${label}: "${property.title || key}" phải là văn bản`);
      }
    }
    rows.push(row);
  }
  return rows;
}

module.exports = { normalizeTemplatePayload, validateRecordItems };
