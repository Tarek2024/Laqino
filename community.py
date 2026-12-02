# community.py — مجتمع «لاقينو الريف» (خطة التنفيذ خ6+). كل الجداول ببادئة community_ وإضافية فقط.
# هذا الملف نسخة الدمج المبدئية (stub): الترحيل والمخطط كاملان، وhandle() سيستبدل بملف الحزمة A كاملًا.
import json, time, sqlite3

# ملاحظات مخطط: community_id_documents.path = تخزين مستقل (مجلد 0700 بأسماء عشوائية) لا علاقة له بجدول files.
# code_hash = HMAC-SHA256 بسر الخادم (community_code_secret)؛ الكود لا يُخزَّن نصيًا أبدًا.
SCHEMA = """
CREATE TABLE IF NOT EXISTS community_areas(id INTEGER PRIMARY KEY, name TEXT NOT NULL, bundle TEXT NOT NULL DEFAULT 'village' CHECK(bundle IN('village','town','city')),
 status TEXT NOT NULL DEFAULT 'locked' CHECK(status IN('locked','collecting','active','frozen')), required_members INTEGER NOT NULL DEFAULT 20,
 required_verified INTEGER NOT NULL DEFAULT 5, settings TEXT, created_at INTEGER NOT NULL, activated_at INTEGER);
CREATE TABLE IF NOT EXISTS community_members(id INTEGER PRIMARY KEY, user_id INTEGER UNIQUE NOT NULL REFERENCES users(id), nickname TEXT NOT NULL,
 area_id INTEGER NOT NULL REFERENCES community_areas(id), stage TEXT NOT NULL DEFAULT 'basic' CHECK(stage IN('basic','id')),
 status TEXT NOT NULL DEFAULT 'active' CHECK(status IN('active','suspended','banned','left')), title TEXT NOT NULL DEFAULT 'جار',
 trust INTEGER NOT NULL DEFAULT 0, gender TEXT CHECK(gender IN('m','f')), invited_by INTEGER REFERENCES community_members(id),
 is_area_lead INTEGER NOT NULL DEFAULT 0, id_status TEXT NOT NULL DEFAULT 'none' CHECK(id_status IN('none','pending','approved','rejected')),
 id_reviewed_by INTEGER, id_review_reason TEXT, last_post_day TEXT, posts_today INTEGER NOT NULL DEFAULT 0,
 invites_left INTEGER NOT NULL DEFAULT 2, suspended_until INTEGER, created_at INTEGER NOT NULL, UNIQUE(area_id, nickname));
CREATE TABLE IF NOT EXISTS community_invites(id INTEGER PRIMARY KEY, code TEXT UNIQUE NOT NULL, area_id INTEGER NOT NULL REFERENCES community_areas(id),
 creator_member_id INTEGER REFERENCES community_members(id), created_by_admin INTEGER, used_by_member_id INTEGER REFERENCES community_members(id),
 status TEXT NOT NULL DEFAULT 'open' CHECK(status IN('open','used','revoked')), created_at INTEGER NOT NULL, used_at INTEGER);
CREATE TABLE IF NOT EXISTS community_id_documents(member_id INTEGER NOT NULL REFERENCES community_members(id), kind TEXT NOT NULL CHECK(kind IN('id_front','id_back','selfie')),
 path TEXT NOT NULL, created_at INTEGER NOT NULL, PRIMARY KEY(member_id, kind));
CREATE TABLE IF NOT EXISTS community_templates(id INTEGER PRIMARY KEY, name TEXT NOT NULL, category TEXT NOT NULL,
 audience TEXT NOT NULL DEFAULT 'all' CHECK(audience IN('all','id','women')), women_only INTEGER NOT NULL DEFAULT 0,
 active INTEGER NOT NULL DEFAULT 1, sort INTEGER NOT NULL DEFAULT 0, created_at INTEGER NOT NULL);
CREATE TABLE IF NOT EXISTS community_template_versions(id INTEGER PRIMARY KEY, template_id INTEGER NOT NULL REFERENCES community_templates(id),
 version INTEGER NOT NULL, fields TEXT NOT NULL, created_by INTEGER, created_at INTEGER NOT NULL, UNIQUE(template_id, version));
CREATE TABLE IF NOT EXISTS community_template_areas(template_id INTEGER NOT NULL REFERENCES community_templates(id), area_id INTEGER NOT NULL REFERENCES community_areas(id),
 active INTEGER NOT NULL DEFAULT 1, PRIMARY KEY(template_id, area_id));
CREATE TABLE IF NOT EXISTS community_requests(id INTEGER PRIMARY KEY, area_id INTEGER NOT NULL REFERENCES community_areas(id),
 member_id INTEGER NOT NULL REFERENCES community_members(id), template_id INTEGER REFERENCES community_templates(id), template_version_id INTEGER REFERENCES community_template_versions(id), request_key TEXT,
 category TEXT, title TEXT, data TEXT, budget REAL, status TEXT NOT NULL DEFAULT 'open' CHECK(status IN('open','accepted','delivered','confirmed','cancelled','review','rejected','frozen','hidden')),
 needs_review INTEGER NOT NULL DEFAULT 0, created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL);
CREATE TABLE IF NOT EXISTS community_request_messages(id INTEGER PRIMARY KEY, request_id INTEGER NOT NULL REFERENCES community_requests(id),
 member_id INTEGER NOT NULL REFERENCES community_members(id), kind TEXT NOT NULL CHECK(kind IN('ask','reply')), body TEXT NOT NULL, created_at INTEGER NOT NULL);
CREATE TABLE IF NOT EXISTS community_acceptances(request_id INTEGER PRIMARY KEY REFERENCES community_requests(id), member_id INTEGER NOT NULL REFERENCES community_members(id), at INTEGER NOT NULL);
CREATE TABLE IF NOT EXISTS community_deliveries(request_id INTEGER PRIMARY KEY REFERENCES community_requests(id), code_hash TEXT NOT NULL,
 attempts INTEGER NOT NULL DEFAULT 0, regens INTEGER NOT NULL DEFAULT 0, delivered_at INTEGER, confirmed_at INTEGER, confirm_notified INTEGER NOT NULL DEFAULT 0, created_at INTEGER NOT NULL);
CREATE TABLE IF NOT EXISTS community_trust_events(id INTEGER PRIMARY KEY, member_id INTEGER NOT NULL REFERENCES community_members(id),
 delta INTEGER NOT NULL, reason TEXT NOT NULL, ref_type TEXT, ref_id TEXT, created_at INTEGER NOT NULL);
CREATE TABLE IF NOT EXISTS community_reports(id INTEGER PRIMARY KEY, reporter_member_id INTEGER NOT NULL REFERENCES community_members(id),
 target_type TEXT NOT NULL CHECK(target_type IN('request','member')), target_id INTEGER NOT NULL, reason TEXT NOT NULL, body TEXT NOT NULL,
 image_path TEXT, area_id INTEGER REFERENCES community_areas(id),
 status TEXT NOT NULL DEFAULT 'open' CHECK(status IN('open','escalated','resolved','rejected')), resolution TEXT, resolved_by INTEGER, created_at INTEGER NOT NULL, resolved_at INTEGER);
CREATE TABLE IF NOT EXISTS community_penalties(id INTEGER PRIMARY KEY, member_id INTEGER NOT NULL REFERENCES community_members(id),
 kind TEXT NOT NULL CHECK(kind IN('warning','suspension','ban')), days INTEGER, reason TEXT NOT NULL, created_by INTEGER NOT NULL,
 created_at INTEGER NOT NULL, ends_at INTEGER, lifted_at INTEGER);
CREATE TABLE IF NOT EXISTS community_appeals(id INTEGER PRIMARY KEY, penalty_id INTEGER NOT NULL REFERENCES community_penalties(id),
 member_id INTEGER NOT NULL REFERENCES community_members(id), body TEXT NOT NULL, status TEXT NOT NULL DEFAULT 'pending' CHECK(status IN('pending','accepted','rejected')),
 decided_by INTEGER, decided_at INTEGER, decision_reason TEXT, created_at INTEGER NOT NULL);
CREATE TABLE IF NOT EXISTS community_fees_shadow(id INTEGER PRIMARY KEY, request_id INTEGER NOT NULL, category TEXT, amount REAL NOT NULL DEFAULT 0, created_at INTEGER NOT NULL);
CREATE TABLE IF NOT EXISTS community_fund_ledger(id INTEGER PRIMARY KEY, kind TEXT NOT NULL CHECK(kind IN('contribution','coverage','adjustment')),
 amount REAL NOT NULL, ref_type TEXT, ref_id TEXT, note TEXT, status TEXT NOT NULL DEFAULT 'pending' CHECK(status IN('pending','approved','rejected')),
 created_by INTEGER NOT NULL, approved_by INTEGER, created_at INTEGER NOT NULL, approved_at INTEGER);
CREATE TABLE IF NOT EXISTS community_pickup_points(id INTEGER PRIMARY KEY, area_id INTEGER NOT NULL REFERENCES community_areas(id),
 shop_id INTEGER NOT NULL, status TEXT NOT NULL DEFAULT 'pending' CHECK(status IN('pending','approved','suspended')), ops_count INTEGER NOT NULL DEFAULT 0, created_at INTEGER NOT NULL);
CREATE TABLE IF NOT EXISTS community_team_roles(user_id INTEGER NOT NULL REFERENCES users(id), role TEXT NOT NULL CHECK(role IN('manager','id_reviewer','moderator','area_lead','finance','observer')),
 created_by INTEGER, created_at INTEGER NOT NULL, PRIMARY KEY(user_id, role));
CREATE TABLE IF NOT EXISTS community_notification_prefs(user_id INTEGER PRIMARY KEY REFERENCES users(id), prefs TEXT NOT NULL DEFAULT '{}');
CREATE INDEX IF NOT EXISTS ix_cm_area ON community_members(area_id, status);
CREATE INDEX IF NOT EXISTS ix_cr_area ON community_requests(area_id, status, created_at);
CREATE UNIQUE INDEX IF NOT EXISTS ux_cr_reqkey ON community_requests(member_id, request_key) WHERE request_key IS NOT NULL;
CREATE INDEX IF NOT EXISTS ix_crm_req ON community_request_messages(request_id);
CREATE INDEX IF NOT EXISTS ix_cte_member ON community_trust_events(member_id);
CREATE INDEX IF NOT EXISTS ix_crep_status ON community_reports(status);
"""
FLAGS = (("community_enabled", "0"), ("community_pilot_regions", ""), ("community_daily_post_limit", "1"),
         ("community_id_grace_days", "7"), ("community_fee_type", "fixed"), ("community_fee_value", "0"),
         ("community_limit_stage1", "300"), ("community_limit_stage2", "700"), ("community_appeal_hours", "48"),
         ("community_code_attempts", "3"), ("community_confirm_hours", "72"), ("community_owner_user_id", ""),
         ("community_trust_weights", '{"op_new":6,"op_repeat":1,"vouch":3,"id_verified":10,"clean_week":1,"report_confirmed":-15,"vouched_offender":-8,"idle_week":-1}'))

def cfg(c, key, default=""):
    r = c.execute("SELECT value FROM settings WHERE key=?", (key,)).fetchone()
    return r["value"] if r else default

def migrate(c):
    import secrets as _s
    c.executescript(SCHEMA)
    for k, v in FLAGS:
        c.execute("INSERT OR IGNORE INTO settings(key,value) VALUES(?,?)", (k, v))
    c.execute("INSERT OR IGNORE INTO settings(key,value) VALUES('community_code_secret', ?)", (_s.token_hex(32),))
    if not cfg(c, "community_owner_user_id"):
        r = c.execute("SELECT MIN(id) AS i FROM users WHERE role='admin'").fetchone()
        if r and r["i"]:
            c.execute("UPDATE settings SET value=? WHERE key='community_owner_user_id'", (str(r["i"]),))
    c.commit()

def handle(h, c, u, method, path, q):
    return False  # stub: تستبدله الحزمة A بالتنفيذ الكامل حسب العقد
