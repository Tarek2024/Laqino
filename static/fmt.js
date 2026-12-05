// تنسيق سعر الإعلانات/المنتجات الموحّد (نفس شكل الصفحة الرئيسية): أرقام عربية بفاصل آلاف + «ج».
(function(){
  window.fmtPrice = function(v){ return Number(v).toLocaleString("ar-EG") + " ج"; };
})();
