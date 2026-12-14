const assert = require('assert');
const { normalizeTemplatePayload, validateRecordItems } = require('../src/form-config');

const config = normalizeTemplatePayload({
  code: 'weekly-custom',
  name: 'Báo cáo công việc',
  periodType: 'WEEK',
  fields: [
    { type: 'NUMBER', sectionName: 'Kết quả', label: 'Sản lượng', unit: 'tấn', required: true },
    {
      type: 'LIST', sectionName: 'Chi tiết', label: 'Hợp đồng',
      columns: [
        { key: 'contract_no', label: 'Số hợp đồng', type: 'text', required: true },
        { key: 'quantity', label: 'Khối lượng', type: 'number' },
        { key: 'status', label: 'Trạng thái', type: 'select', options: ['Mới', 'Xong'] },
        { key: 'delivery_date', label: 'Ngày giao', type: 'date' },
      ],
    },
  ],
});

assert.strictEqual(config.code, 'WEEKLY-CUSTOM');
assert.strictEqual(config.fields[0].sectionCode, 'S1');
assert.strictEqual(normalizeTemplatePayload({
  code: 'annual-plan',
  name: 'Kế hoạch năm',
  periodType: 'YEAR',
  fields: [{ type: 'NUMBER', sectionName: 'Kế hoạch', label: 'Sản lượng', unit: 'tấn' }],
}).periodType, 'YEAR');
const schema = JSON.parse(config.fields[1].jsonSchema);
assert.strictEqual(schema.properties.quantity.type, 'number');
assert.strictEqual(schema.properties.status.enum.length, 2);
assert.deepStrictEqual(validateRecordItems(schema, [{
  contract_no: 'C-1', quantity: '12.5', status: 'Mới', delivery_date: '2026-12-07',
}])[0], {
  contract_no: 'C-1', quantity: 12.5, status: 'Mới', delivery_date: '2026-12-07',
});
assert.deepStrictEqual(validateRecordItems(schema, [{ quantity: '12.5' }], 'Hợp đồng', { requireRequired: false }), [{ quantity: 12.5 }]);
assert.throws(() => validateRecordItems(schema, [{ quantity: '12.5' }]), /thiếu trường/);

assert.throws(() => normalizeTemplatePayload({ ...config, fields: [{ type: 'LIST', sectionName: 'x', label: 'x', columns: [] }] }), /cần từ 1 đến 20 cột/);
assert.throws(() => validateRecordItems(schema, [{ contract_no: 'C-2', quantity: 'not-a-number' }]), /phải là số/);
assert.throws(() => validateRecordItems(schema, [{ contract_no: 'C-2', status: 'khác' }]), /không hợp lệ/);
assert.throws(() => validateRecordItems(schema, [{ contract_no: 'C-3', quantity: 1.2, delivery_date: '2026-02-31' }]), /ngày hợp lệ/);
assert.throws(() => validateRecordItems(schema, [{ contract_no: 'C-4', unexpected: 'x' }]), /không thuộc biểu mẫu/);
console.log('form config tests passed');
