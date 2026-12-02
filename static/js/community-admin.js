/* community-admin.js — خطاف مجموعة «المجتمع» في لوحة الإدارة (stub للدمج؛ تستبدله الحزمة C).
   يسجّل تبويباته في TABS/NAV_GROUPS/V بعد تحميل admin.js، بدون تعديل أي ملف موجود. */
(function(){try{
if(typeof TABS==='undefined'||typeof NAV_GROUPS==='undefined')return;
const CTABS={community_metrics:'لوحة المقاييس',community_invites:'الدعوات والبذور',community_idq:'طابور البطاقات',community_members:'دليل الأعضاء',community_areas:'إدارة المناطق',community_pickup:'محلات التسليم',community_requests:'مراقب الطلبات',community_reports:'البلاغات والعقوبات',community_titles:'الألقاب والكبراء',community_trust:'رصيد الثقة وأوزانه',community_money:'الرسوم والصندوق',community_templates:'قوالب الطلبات',community_settings:'إعدادات المجتمع',community_audit:'تدقيق المجتمع',community_team:'فريق الإدارة'};
Object.assign(TABS,CTABS);
NAV_GROUPS.push(['المجتمع',Object.keys(CTABS)]);
if(typeof V==='object'&&V){for(const k of Object.keys(CTABS))if(!V[k])V[k]=async()=>{v('<div class="card"><b>'+esc(CTABS[k])+'</b><p>شاشة المجتمع — الحزمة C لم تُدمج بعد.</p></div>')}}
}catch(e){console.warn('community-admin stub',e)}})();
