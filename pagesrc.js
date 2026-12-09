// Test helper (node): page source with the extracted /js/*.js scripts put back inline. See pagesrc.py.
const fs = require('fs'), path = require('path');
exports.pageText = name => {
  const html = fs.readFileSync(path.join(__dirname, 'static', name.endsWith('.html') ? name : name + '.html'), 'utf8');
  // الملف المضمّن ممكن يحتوي على وسم إغلاق سكريبت داخل تعليق/نص (community-admin.js) —
  // لازم يتهرّب وإلا التقسيم يقطع البلوك ويطلع SyntaxError في الهارنس (المتصفح بيحمّل الملف خارجيًا فمش متأثر).
  const esc = t => t.replace(/<\/script/gi, '<\\/script');
  return html.replace(/<script src="\/js\/([A-Za-z0-9._-]+)"><\/script>/g, (_, f) => '<script>' + esc(fs.readFileSync(path.join(__dirname, 'static', 'js', f), 'utf8')) + '</script>');
};
