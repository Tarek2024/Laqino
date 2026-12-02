"""Regression: areas screen shows the area id and reads the API's `members` count."""
import pathlib
root = pathlib.Path(__file__).resolve().parent.parent
js = root.joinpath("static/js/community-admin.js").read_text(encoding="utf-8")
py = root.joinpath("community.py").read_text(encoding="utf-8")
assert 'a["members"] = scalar(' in py, "API areas list must expose `members`"
assert "a.members_count??a.members" in js, "areas screen must fall back to API `members`"
assert "tbl(['#','المنطقة'" in js and "<code>'+_esc(a.id)+'</code>" in js, "areas table must show the id column"
print("OK test_community_areas_display")
