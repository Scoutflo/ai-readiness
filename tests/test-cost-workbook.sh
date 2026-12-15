#!/bin/sh
# report-standard/cost-workbook.py on synthetic data only: the workbook, the one-page
# summary, the CSV fallback, the refusal on totals that do not tie out, and the
# customer-tracker reader (loose headers, context sheets, saved values only).
set -eu
ROOT=$(cd "$(dirname "$0")/.." && pwd)
W=$(mktemp -d); trap 'rm -rf "$W"' EXIT
PY="$ROOT/report-standard/cost-workbook.py"
fail() { echo "FAIL: $1"; exit 1; }
command -v python3 >/dev/null || { echo "SKIP: python3 not installed"; exit 0; }

RUN="$W/run"; mkdir -p "$RUN/sheets"
cat > "$RUN/findings.json" <<'JSON'
{"schema":"scoutflo-cost/v1","toolkit_version":"0.1.259","skill":"audit-cost","target":"cost",
 "run_date":"2026-01-15","generated_at":"2026-01-15T10:00:00Z","providers_covered":["aws"],
 "providers_excluded":[{"provider":"gcp","reason":"no billing export configured"}],
 "summary":{"opportunities_total":4,"opportunities_with_native_figure":1,"presence_fact_opportunities":3,
  "monthly_savings_identified_usd":400,"annual_savings_identified_usd":4800,
  "largest_single_lever":{"id":"COST-AWS-001","monthly_usd":400,"title":"Rightsize web servers"},
  "indicative_monthly_usd":0,
  "observed_monthly_spend":{"amount":10000,"currency":"USD","period":"2025-12","source":"cost explorer"},
  "savings_pct_of_spend":4.0,"unassessed_monthly_spend":null,"unit_economics":[],"deduplicated_overlaps":0,
  "report_status":"draft","scope_approved":null,
  "scope_coverage":[{"area":"Compute","share_of_bill_pct":60,"grade":"deep","evidence":"all servers read","clean_results":[],"not_done":[]},
                    {"area":"Storage","share_of_bill_pct":20,"grade":"partial","evidence":"volumes read","clean_results":[],"not_done":["object storage request metrics"]}],
  "savings_build_up":{"currency":"USD","low":400,"realistic":400,"stretch":900,"rows":2,"duplicates_excluded":1,
   "by_timing":{"this_quarter":{"low":400,"realistic":400,"stretch":400},"behind_commitment":{"low":0,"realistic":0,"stretch":500},"behind_retirement":{"low":0,"realistic":0,"stretch":0}},
   "target_monthly_bill":{"amount":9600,"basis":"observed spend minus realistic"}},
  "decisions_pending":[{"finding_id":"COST-AWS-002","question":"Keep 30 days of logs?","owner":"to name","due":"2026-02-01","holds_monthly_usd":500}],
  "reliability_risks":[{"title":"Data disk 94% full","affected":["vol-synthetic-1"],"evidence":"disk_used_percent max 94"}],
  "revisions":null},
 "findings":[
  {"id":"COST-AWS-001","title":"Rightsize web servers","provider":"aws","area":"cost-optimization","signal":"rightsizing","status":"validated-live",
   "affected":[{"id":"i-synthetic-1"}],"estimated_monthly_savings_usd":400,"savings_source":"aws-compute-optimizer",
   "evidence":[{"check":"COST-AWS-001","command":"aws compute-optimizer get-ec2-instance-recommendations","observed":"=HYPERLINK(\"x\") over-provisioned"}],
   "recommendation":"=cmd|' /C calc'!A0 move to one size smaller","savings_range":{"low":400,"realistic":400,"stretch":400,"currency":"USD","rule":"single-figure"},
   "figure_label":"provider-quoted","timing":"this-quarter","decision":null,"gate":null,"double_count_of":null},
  {"id":"COST-AWS-002","title":"Shorten log retention","provider":"aws","area":"cost-optimization","signal":"log-volume","status":"validated-live",
   "affected":[{"id":"/synthetic/app"}],"estimated_monthly_savings_usd":null,"savings_source":null,
   "evidence":[{"check":"COST-AWS-030","command":"aws logs describe-log-groups","observed":"retention never expires"}],
   "recommendation":"Set retention to the agreed window","savings_range":{"low":0,"realistic":0,"stretch":500,"currency":"USD","rule":"open-decision"},
   "figure_label":"measured","timing":"behind-commitment","decision":{"question":"Keep 30 days of logs?","owner":"to name","due":"2026-02-01","status":"open"},"gate":null,"double_count_of":null},
  {"id":"COST-AWS-003","title":"Same servers via Savings Plan view","provider":"aws","area":"cost-optimization","signal":"rightsizing","status":"validated-live",
   "affected":[{"id":"i-synthetic-1"}],"estimated_monthly_savings_usd":null,"savings_source":null,
   "evidence":[{"check":"COST-AWS-010","command":"aws ce get-savings-plans-coverage","observed":"covered"}],
   "recommendation":"Counted in COST-AWS-001","savings_range":{"low":100,"realistic":100,"stretch":100,"currency":"USD","rule":"single-figure"},
   "figure_label":"estimated","timing":"this-quarter","decision":null,"gate":null,"double_count_of":"COST-AWS-001"},
  {"id":"COST-UNIT-004","title":"No unit of delivered value declared","provider":"aws","area":"cost-optimization","signal":"unit-economics","status":"configured",
   "affected":[{"id":"estate"}],"estimated_monthly_savings_usd":null,"savings_source":null,
   "evidence":[{"check":"COST-UNIT-004","command":"read business context","observed":"no unit declared"}],
   "recommendation":"Declare a unit such as orders or active customers","savings_range":null,"figure_label":null,"timing":null,"decision":null,"gate":null,"double_count_of":null}]}
JSON
printf 'Name,Instance ID,Type,On-demand $/month,CPU avg %% (14d)\nweb-a,i-synthetic-1,m5.large,70.08,6.5\n=evil,i-synthetic-2,t3.small,15,-\n' > "$RUN/sheets/servers.csv"
printf 'Volume ID,GiB,State,List $/month\nvol-synthetic-1,100,in-use,8\n' > "$RUN/sheets/disks.csv"

# Opening an XLSX in our own reader below covers the round trip; the fixture must also
# pass the money validator, so the writer is exercised on a shape the skill can emit.
sh "$ROOT/report-standard/check-cost.sh" "$RUN/findings.json" >/dev/null 2>&1 || fail "synthetic fixture does not pass check-cost.sh"
cp "$RUN/findings.json" "$W/good.json"

out=$(python3 "$PY" write "$RUN") || fail "writer failed: $out"
for f in cost-workbook.xlsx cost-summary.pdf sheets/priority-plan.csv sheets/findings.csv sheets/savings-build-up.csv sheets/coverage.csv; do
  [ -s "$RUN/$f" ] || fail "missing $f"
done

python3 - "$RUN" <<'PY' || fail "workbook/PDF shape"
import sys, zipfile, re, csv
run = sys.argv[1]
z = zipfile.ZipFile(run + "/cost-workbook.xlsx")
wb = z.read("xl/workbook.xml").decode()
names = re.findall(r'<sheet name="([^"]+)"', wb)
want = ["Priority plan", "Findings", "Savings build-up", "Coverage", "Decisions pending", "Reliability risks", "Servers", "Disks"]
assert names == want, names
for n in z.namelist():
    if n.startswith("xl/worksheets/"):
        body = z.read(n).decode()
        assert "<f>" not in body and "<f " not in body, "a formula was written in " + n
        assert 'state="frozen"' in body, "header not frozen in " + n
plan = list(csv.reader(open(run + "/sheets/priority-plan.csv")))
assert [r[-1] for r in plan[1:]] == ["COST-AWS-001", "COST-AWS-002"], plan  # overlap row left out, ranked by realistic
assert plan[1][2].startswith("'="), "formula-looking text not neutralised in CSV: " + plan[1][2]
bu = list(csv.reader(open(run + "/sheets/savings-build-up.csv")))
tot = [r for r in bu if r[0] == "Total"][0]
assert [float(x) for x in tot[3:6]] == [400.0, 400.0, 900.0], tot
assert any(r[0] == "Left out (overlap)" and r[2] == "COST-AWS-003" for r in bu)
srv = list(csv.reader(open(run + "/sheets/servers.csv")))
assert srv[2][0] == "=evil"  # inventory CSV is the skill's own file; the XLSX stores it as text
s7 = z.read("xl/worksheets/sheet7.xml").decode()
assert 't="inlineStr"><is><t xml:space="preserve">=evil' in s7, "inventory text not stored as text"
pdf = open(run + "/cost-summary.pdf", "rb").read()
assert pdf.startswith(b"%PDF-1.4") and pdf.rstrip().endswith(b"%%EOF")
assert pdf.count(b"/Type /Page ") == 1 and b"/Count 1" in pdf
start = int(pdf.rsplit(b"startxref", 1)[1].split()[0])
assert pdf[start:start + 4] == b"xref", "xref offset wrong"
for m in re.finditer(rb"(\d{10}) 00000 n", pdf[start:]):
    o = int(m.group(1)); assert re.match(rb"\d+ 0 obj", pdf[o:o + 12]), "object offset wrong"
for needle in [b"Provider-quoted savings: $400 a month", b"low $400, realistic $400, stretch $900", b"Keep 30 days of logs?", b"Data disk 94% full", b"gcp: excluded"]:
    assert needle in pdf, needle
PY

# Round trip: the reader must find the Servers sheet's resources in our own workbook.
python3 "$PY" read-tracker "$RUN/cost-workbook.xlsx" > "$W/rt.json" || fail "reader failed on our own workbook"
python3 - "$W/rt.json" <<'PY' || fail "round trip"
import json, sys
d = json.load(open(sys.argv[1]))
srv = [s for s in d["sheets"] if s["name"] == "Servers"][0]
assert srv["kind"] == "items" and [r["resource"] for r in srv["rows"]] == ["i-synthetic-1", "i-synthetic-2"], srv
assert srv["rows"][0]["monthly_saving_usd"] is None, "an on-demand price was read as a saving"
PY

# Totals that do not tie out: refuse, write nothing new.
python3 - "$RUN/findings.json" <<'PY'
import json, sys
d = json.load(open(sys.argv[1])); d["summary"]["savings_build_up"]["realistic"] = 999
json.dump(d, open(sys.argv[1], "w"))
PY
rm -f "$RUN/cost-workbook.xlsx"
if python3 "$PY" write "$RUN" 2>"$W/err"; then fail "writer accepted a build-up that does not tie out"; fi
grep -q "refused: build-up realistic" "$W/err" || fail "refusal did not name the total: $(cat "$W/err")"
[ ! -e "$RUN/cost-workbook.xlsx" ] || fail "a workbook was written despite the refusal"

# A customer tracker: header on row 3 with loose names, a formula with and without a
# saved value, a date cell, a notes sheet with no resource column, and a hidden sheet.
T="$W/tracker"; mkdir -p "$T/_rels" "$T/xl/_rels" "$T/xl/worksheets"
cat > "$T/[Content_Types].xml" <<'X'
<?xml version="1.0" encoding="UTF-8"?><Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/></Types>
X
cat > "$T/_rels/.rels" <<'X'
<?xml version="1.0" encoding="UTF-8"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/></Relationships>
X
cat > "$T/xl/workbook.xml" <<'X'
<?xml version="1.0" encoding="UTF-8"?><workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"><sheets><sheet name="Tracker" sheetId="1" r:id="rId1"/><sheet name="Notes" sheetId="2" r:id="rId2"/><sheet name="Old" sheetId="3" state="hidden" r:id="rId3"/></sheets></workbook>
X
cat > "$T/xl/_rels/workbook.xml.rels" <<'X'
<?xml version="1.0" encoding="UTF-8"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/><Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet2.xml"/><Relationship Id="rId3" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet3.xml"/><Relationship Id="rId4" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/sharedStrings" Target="sharedStrings.xml"/><Relationship Id="rId5" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/></Relationships>
X
cat > "$T/xl/sharedStrings.xml" <<'X'
<?xml version="1.0" encoding="UTF-8"?><sst xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><si><t>Cost tracker</t></si><si><t>Instance / Resource ID</t></si><si><t>What to do</t></si><si><t>Est. saving ($/month)</t></si><si><t>Done on</t></si><si><t>Status</t></si><si><t>i-synthetic-1</t></si><si><t>Rightsize</t></si><si><t>Done</t></si><si><t>vol-synthetic-9</t></si><si><t>Delete</t></si><si><t>Open</t></si><si><t>Meeting notes</t></si></sst>
X
cat > "$T/xl/styles.xml" <<'X'
<?xml version="1.0" encoding="UTF-8"?><styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><cellXfs count="2"><xf numFmtId="0"/><xf numFmtId="14"/></cellXfs></styleSheet>
X
cat > "$T/xl/worksheets/sheet1.xml" <<'X'
<?xml version="1.0" encoding="UTF-8"?><worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><sheetData>
<row r="1"><c r="A1" t="s"><v>0</v></c></row>
<row r="3"><c r="A3" t="s"><v>1</v></c><c r="B3" t="s"><v>2</v></c><c r="C3" t="s"><v>3</v></c><c r="D3" t="s"><v>4</v></c><c r="E3" t="s"><v>5</v></c></row>
<row r="4"><c r="A4" t="s"><v>6</v></c><c r="B4" t="s"><v>7</v></c><c r="C4"><f>40*3</f><v>120</v></c><c r="D4" s="1"><v>46037</v></c><c r="E4" t="s"><v>8</v></c></row>
<row r="5"><c r="A5" t="s"><v>9</v></c><c r="B5" t="s"><v>10</v></c><c r="C5"><f>X9*2</f></c><c r="E5" t="s"><v>11</v></c></row>
</sheetData></worksheet>
X
cat > "$T/xl/worksheets/sheet2.xml" <<'X'
<?xml version="1.0" encoding="UTF-8"?><worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><sheetData><row r="1"><c r="A1" t="s"><v>12</v></c></row></sheetData></worksheet>
X
cp "$T/xl/worksheets/sheet1.xml" "$T/xl/worksheets/sheet3.xml"
(cd "$T" && python3 -c 'import zipfile,os,sys
z=zipfile.ZipFile(sys.argv[1],"w")
for d,_,fs in os.walk("."):
    for f in fs: z.write(os.path.join(d,f), os.path.relpath(os.path.join(d,f),"."))' "$W/tracker.xlsx")
python3 "$PY" read-tracker "$W/tracker.xlsx" > "$W/tr.json" || fail "reader failed on a tracker"
python3 - "$W/tr.json" <<'PY' || fail "tracker reading"
import json, sys
d = json.load(open(sys.argv[1]))
t = [s for s in d["sheets"] if s["name"] == "Tracker"][0]
assert t["kind"] == "items" and t["header_row"] == 3, t
assert t["columns"]["resource"] == "Instance / Resource ID" and t["columns"]["monthly_saving_usd"] == "Est. saving ($/month)", t["columns"]
r1, r2 = t["rows"]
assert r1 == {"row": 4, "resource": "i-synthetic-1", "action": "Rightsize", "monthly_saving_usd": 120, "date": "2026-01-15", "status": "Done"}, r1
assert r2["resource"] == "vol-synthetic-9" and r2["monthly_saving_usd"] is None, r2
n = [s for s in d["sheets"] if s["name"] == "Notes"][0]
assert n["kind"] == "context", n
assert [s for s in d["sheets"] if s["name"] == "Old"][0]["hidden"] is True
assert d["item_rows"] == 4
assert any("formula cell(s) had no saved value" in w for w in d["warnings"]), d["warnings"]
PY

printf 'ID,Action,Monthly,Status\ni-synthetic-1,Rightsize,"$1,200",done\n' > "$W/tracker.csv"
python3 "$PY" read-tracker "$W/tracker.csv" | python3 -c 'import json,sys; d=json.load(sys.stdin); r=d["sheets"][0]["rows"][0]; assert r["monthly_saving_usd"]==1200 and r["resource"]=="i-synthetic-1", r' || fail "CSV tracker"

# A DOCTYPE in any part is refused before parsing.
sed -i.bak 's#<?xml version="1.0" encoding="UTF-8"?>#<?xml version="1.0"?><!DOCTYPE x [<!ENTITY a "aaaa">]>#' "$T/xl/sharedStrings.xml"
rm -f "$W/tracker.xlsx" "$T/xl/sharedStrings.xml.bak"
(cd "$T" && python3 -c 'import zipfile,os,sys
z=zipfile.ZipFile(sys.argv[1],"w")
for d,_,fs in os.walk("."):
    for f in fs: z.write(os.path.join(d,f), os.path.relpath(os.path.join(d,f),"."))' "$W/tracker.xlsx")
if python3 "$PY" read-tracker "$W/tracker.xlsx" >/dev/null 2>"$W/err"; then fail "a DOCTYPE was parsed"; fi
grep -q "DOCTYPE" "$W/err" || fail "DOCTYPE refusal not named"

# Review-round regressions (each failed before its fix).
R2="$W/run2"; mkdir -p "$R2/sheets"
sed -n '1,$p' "$W/good.json" > "$R2/findings.json"
printf 'Name,Instance ID,Version,Disk GiB,Note\nweb,0123456789,5.10,08,%s\n' "$(python3 -c 'print("x"*40000)')" > "$R2/sheets/servers.csv"
printf 'Resource\nr1\n' > "$R2/sheets/kubernetes-node-pool-inventory-east.csv"
printf 'Resource\nr2\n' > "$R2/sheets/kubernetes-node-pool-inventory-west.csv"
printf 'Resource\nr3\n' > "$R2/sheets/history.csv"
printf 'Resource\nr4\n' > "$R2/sheets/priority plan.csv"
python3 "$PY" write "$R2" >/dev/null || fail "writer failed on the regression fixture"
python3 - "$R2" <<'PY' || fail "review regressions (numbers, sheet names, long cells)"
import sys, zipfile, re
z = zipfile.ZipFile(sys.argv[1] + "/cost-workbook.xlsx")
names = re.findall(r'<sheet name="([^"]+)"', z.read("xl/workbook.xml").decode())
low = [n.lower() for n in names]
assert len(set(low)) == len(low), names
assert all(1 <= len(n) <= 31 and n.lower() != "history" for n in names), names
srv = z.read("xl/worksheets/sheet%d.xml" % (names.index("Servers") + 1)).decode()
for text in (">0123456789<", ">5.10<", ">08<"):
    assert text in srv, "kept as text: " + text
assert "[cut: full value in sheets/*.csv]" in srv
assert max(len(m) for m in re.findall(r"<t[^>]*>([^<]*)</t>", srv)) <= 32767
PY

# NaN in findings.json is refused, and an old workbook never survives a refusal.
python3 "$PY" write "$R2" >/dev/null
sed 's/"share_of_bill_pct":60/"share_of_bill_pct":NaN/' "$W/good.json" > "$R2/findings.json"
if python3 "$PY" write "$R2" 2>/dev/null; then fail "NaN accepted"; fi
[ ! -e "$R2/cost-workbook.xlsx" ] && [ ! -e "$R2/cost-summary.pdf" ] && [ ! -e "$R2/sheets/priority-plan.csv" ] || fail "a stale workbook survived a refusal"

# A by_timing bucket that does not tie out is refused, like check-cost.sh refuses it.
python3 - "$W/good.json" "$R2/findings.json" <<'PY'
import json, sys
d = json.load(open(sys.argv[1])); d["summary"]["savings_build_up"]["by_timing"]["this_quarter"]["stretch"] = 999
json.dump(d, open(sys.argv[2], "w"))
PY
if python3 "$PY" write "$R2" 2>"$W/err"; then fail "a wrong by_timing bucket was accepted"; fi
grep -q "by_timing this-quarter" "$W/err" || fail "by_timing refusal not named: $(cat "$W/err")"

# Tracker: a cost column is not a saving, an instance type is not a resource, and
# a UTF-16 part (which could hide an ENTITY from a byte search) is refused.
printf 'Service,Instance type,Monthly cost,Est. savings,Status\nweb-a,m5.large,300,120,open\n' > "$W/t2.csv"
python3 "$PY" read-tracker "$W/t2.csv" | python3 -c 'import json,sys; d=json.load(sys.stdin); s=d["sheets"][0]; c=s["columns"]
assert c["resource"]=="Service" and c["monthly_saving_usd"]=="Est. savings", c
assert s["rows"][0]["monthly_saving_usd"]==120, s["rows"]' || fail "tracker column choice"
python3 - "$T" <<'PY'
import sys
p = sys.argv[1] + "/xl/sharedStrings.xml"
open(p, "wb").write('<?xml version="1.0" encoding="UTF-16"?><sst xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><si><t>x</t></si></sst>'.encode("utf-16"))
PY
rm -f "$W/tracker.xlsx"
(cd "$T" && python3 -c 'import zipfile,os,sys
z=zipfile.ZipFile(sys.argv[1],"w")
for d,_,fs in os.walk("."):
    for f in fs: z.write(os.path.join(d,f), os.path.relpath(os.path.join(d,f),"."))' "$W/tracker.xlsx")
if python3 "$PY" read-tracker "$W/tracker.xlsx" >/dev/null 2>"$W/err"; then fail "a UTF-16 part was parsed"; fi
grep -q "not UTF-8" "$W/err" || fail "UTF-16 refusal not named: $(cat "$W/err")"

# A chart sheet and a bad shared-string index give warnings, never a traceback.
printf '%s' '<?xml version="1.0" encoding="UTF-8"?><sst xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><si><t>Resource ID</t></si><si><t>Status</t></si></sst>' > "$T/xl/sharedStrings.xml"
printf '%s' '<?xml version="1.0" encoding="UTF-8"?><worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><sheetData><row r="1"><c r="A1" t="s"><v>0</v></c><c r="B1" t="s"><v>1</v></c></row><row r="2"><c r="A2" t="s"><v>99</v></c></row></sheetData></worksheet>' > "$T/xl/worksheets/sheet1.xml"
printf '%s' '<?xml version="1.0" encoding="UTF-8"?><chartsheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"/>' > "$T/xl/worksheets/sheet2.xml"
rm -f "$W/tracker.xlsx"
(cd "$T" && python3 -c 'import zipfile,os,sys
z=zipfile.ZipFile(sys.argv[1],"w")
for d,_,fs in os.walk("."):
    for f in fs: z.write(os.path.join(d,f), os.path.relpath(os.path.join(d,f),"."))' "$W/tracker.xlsx")
python3 "$PY" read-tracker "$W/tracker.xlsx" > "$W/tr3.json" 2>"$W/err" || fail "reader crashed: $(cat "$W/err")"
grep -q "chart or dialog sheet" "$W/tr3.json" && grep -q "points past the shared strings" "$W/tr3.json" || fail "robustness warnings missing"

echo "PASS: cost workbook, one-page summary, CSV fallback, refusal and tracker reader"
