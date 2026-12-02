"""Regression for the full Daira review: report reasons, penalty/appeal UI wiring, labels, area status."""
import pathlib, re
root = pathlib.Path(__file__).resolve().parent.parent
js = root.joinpath("static/js/community.js").read_text(encoding="utf-8")
adm = root.joinpath("static/js/community-admin.js").read_text(encoding="utf-8")
py = root.joinpath("community.py").read_text(encoding="utf-8")
m = re.search(r'REPORT_REASONS = \[(.*?)\]', py).group(1)
reasons = set(re.findall(r'"(\w+)"', m))
sel = re.search(r'id="rp-reason">(.*?)</select>', js, re.S).group(1)
vals = set(re.findall(r'value="(\w+)"', sel))
assert vals and vals <= reasons, "report select values must be valid API reasons: %s" % (vals - reasons)
assert 'name="resolution" required><option value="dismiss"' in adm and "uphold" in adm and "false_report" in adm
assert "penalty:pt?{type:pt" in adm, "penalty must be sent as an object {type,days,reason}"
assert 'value="warning"' in adm
assert 'p["appealable"] =' in py and 'p["appealed"] =' in py, "penalties/mine must say appealable"
assert "open: 'قيد النظر'" in js
assert 'a["ops_week"] =' in py and '"area_status":' in py
assert "CAT_AR" in js and "FIELD_AR" in js and "LQ-XXXX" not in js
assert "ME = await api('/me')" in js.replace("try { ", "")
assert "tbl(['رقم','الكنية'" in adm and "const _dt=t=>" in adm
assert "const tsMs" in js and "Africa/Cairo" in js and "fdt(r.created_at)" in js, "timestamps are UTC: parse as UTC, show Cairo time"
assert "نوع" and "const SRL=" in adm and "w[i.name]=num(i.value)" in adm
print("OK test_community_review")
