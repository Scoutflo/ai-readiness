#!/usr/bin/env python3
"""audit-cost workbook, one-page summary and tracker reader. Python 3 standard library only.

  cost-workbook.py write <run_dir>
      Reads <run_dir>/findings.json (scoutflo-cost/v1) and any <run_dir>/sheets/*.csv.
      Writes the derived sheets as CSV beside them (the CSVs stay the source and the
      fallback), then <run_dir>/cost-workbook.xlsx and <run_dir>/cost-summary.pdf.
      Refuses (exit 2) when the build-up totals do not equal their counted rows.

  cost-workbook.py read-tracker <file.xlsx|file.csv>
      Prints the customer's own cost tracker as JSON: for each sheet, the rows with a
      resource, action, monthly amount, date and status found under loose headers.
      Sheets with no resource column are listed as context. Saved cell values only:
      formulas are never evaluated.

Read-only towards every cloud: it touches only local files.
"""
import csv
import io
import json
import math
import os
import re
import sys
import zipfile
from datetime import datetime, timedelta, timezone
from xml.etree import ElementTree as ET
from xml.sax.saxutils import escape

DERIVED = [
    ("priority-plan", "Priority plan"),
    ("findings", "Findings"),
    ("savings-build-up", "Savings build-up"),
    ("coverage", "Coverage"),
    ("decisions-pending", "Decisions pending"),
    ("reliability-risks", "Reliability risks"),
    ("tracker-comparison", "Tracker comparison"),
]
LABEL = {"done": "Done", "done-not-applied": "Marked done, not applied", "open": "Open", "keep": "Keep"}
INVENTORY = [
    ("servers", "Servers"),
    ("eks-workloads", "EKS workloads"),
    ("disks", "Disks"),
    ("s3-buckets", "S3 buckets"),
    ("databases", "Databases"),
    ("log-groups", "Log groups"),
    ("image-repos", "Image repos"),
    ("lambda", "Lambda"),
    ("aws-advisor", "AWS advisor"),
]
TIMING = {
    "this-quarter": "This quarter",
    "behind-commitment": "After a commitment changes",
    "behind-retirement": "After a legacy system retires",
}
MAX_ZIP_BYTES = 64 * 1024 * 1024
MAX_ROWS = 200000


class Refuse(Exception):
    pass


def num(v):
    if isinstance(v, bool) or v is None:
        return None
    if isinstance(v, (int, float)):
        return v if math.isfinite(v) else None
    try:
        f = float(str(v).replace(",", "").replace("$", "").strip())
    except ValueError:
        return None
    return f if math.isfinite(f) else None


def money(v):
    n = num(v)
    if n is None:
        return "-"
    return ("-$" if n < 0 else "$") + "{:,.0f}".format(abs(n))


def affected_text(f):
    out = []
    for a in f.get("affected") or []:
        if isinstance(a, dict):
            out.append(str(a.get("id") or a.get("name") or json.dumps(a, sort_keys=True)))
        else:
            out.append(str(a))
    return ", ".join(out)


def rng(f, key):
    r = f.get("savings_range")
    return r.get(key) if isinstance(r, dict) else None


def counted(f):
    return not f.get("double_count_of")


# ---------------------------------------------------------------- derived sheets

def derived_tables(doc):
    s = doc.get("summary") or {}
    fs = doc.get("findings") or []
    plan = [["Rank", "When", "Action", "Resources", "Realistic $/month", "Low $/month",
             "Stretch $/month", "Figure", "Decision owner", "Waits on", "Finding"]]
    ranked = sorted([f for f in fs if counted(f) and rng(f, "stretch") is not None],
                    key=lambda f: -(num(rng(f, "realistic")) or 0))
    for i, f in enumerate(ranked, 1):
        d = f.get("decision") or {}
        waits = d.get("question") if d.get("status") == "open" else (f.get("gate") or "")
        plan.append([i, TIMING.get(f.get("timing"), f.get("timing") or "not set"),
                     f.get("recommendation") or f.get("title"), affected_text(f),
                     rng(f, "realistic"), rng(f, "low"), rng(f, "stretch"),
                     f.get("figure_label") or "unlabelled", d.get("owner") or "to name",
                     waits or "", f.get("id")])

    find = [["Finding", "Provider", "Signal", "Title", "Resources", "Evidence",
             "Provider-quoted $/month", "Low $/month", "Realistic $/month", "Stretch $/month",
             "Rule", "Figure", "When", "Counted in totals", "Status"]]
    for f in fs:
        ev = f.get("evidence") or []
        obs = ev[0].get("observed", "") if ev and isinstance(ev[0], dict) else ""
        find.append([f.get("id"), f.get("provider"), f.get("signal"), f.get("title"),
                     affected_text(f), str(obs)[:500], f.get("estimated_monthly_savings_usd"),
                     rng(f, "low"), rng(f, "realistic"), rng(f, "stretch"),
                     (f.get("savings_range") or {}).get("rule") if isinstance(f.get("savings_range"), dict) else None,
                     f.get("figure_label"), TIMING.get(f.get("timing"), f.get("timing")),
                     "no, overlaps " + f["double_count_of"] if f.get("double_count_of") else "yes",
                     f.get("status")])

    bu = s.get("savings_build_up") or {}
    build = [["When", "Saving line", "Finding", "Low $/month", "Realistic $/month", "Stretch $/month"]]
    rows = [f for f in fs if counted(f) and isinstance(f.get("savings_range"), dict)]
    tot = {"low": 0.0, "realistic": 0.0, "stretch": 0.0}
    for key in ["this-quarter", "behind-commitment", "behind-retirement", None]:
        grp = [f for f in rows if (f.get("timing") if f.get("timing") in TIMING else None) == key]
        for f in grp:
            build.append([TIMING.get(key, "not set"), f.get("title"), f.get("id"),
                          rng(f, "low"), rng(f, "realistic"), rng(f, "stretch")])
            for k in tot:
                tot[k] += num(rng(f, k)) or 0
    if bu:
        for k in tot:
            want = num(bu.get(k))
            if want is None or abs(want - tot[k]) > 0.01:
                raise Refuse("build-up %s is %s but its counted rows sum to %.2f; run check-cost.sh"
                             % (k, bu.get(k), tot[k]))
            for tk in TIMING:
                got = sum(num(rng(f, k)) or 0 for f in rows if f.get("timing") == tk)
                bt = (bu.get("by_timing") or {}).get(tk.replace("-", "_"))
                want = num(bt.get(k)) if isinstance(bt, dict) else None
                if want is None or abs(want - got) > 0.01:
                    raise Refuse("build-up by_timing %s %s does not equal its rows (%.2f); run check-cost.sh" % (tk, k, got))
        if bu.get("rows") != len(rows) or bu.get("duplicates_excluded") != len([f for f in fs if f.get("double_count_of")]):
            raise Refuse("build-up rows or duplicates_excluded do not match the findings; run check-cost.sh")
    build.append(["Total", "", "", tot["low"], tot["realistic"], tot["stretch"]])
    dup = [f for f in fs if f.get("double_count_of")]
    for f in dup:
        build.append(["Left out (overlap)", f.get("title"), f.get("id"), None, None, None])
    tb = bu.get("target_monthly_bill") if bu else None
    if isinstance(tb, dict):
        build.append(["Target monthly bill", tb.get("basis", ""), "", None, tb.get("amount"), None])

    cov = [["Area", "Share of bill %", "Depth", "Evidence", "Not done"]]
    for c in s.get("scope_coverage") or []:
        cov.append([c.get("area"), c.get("share_of_bill_pct"), c.get("grade"), c.get("evidence"),
                    "; ".join(str(x) for x in c.get("not_done") or [])])
    for p in doc.get("providers_excluded") or []:
        cov.append([p.get("provider"), None, "excluded", "", p.get("reason")])
    ua = s.get("unassessed_monthly_spend")
    if isinstance(ua, dict):
        cov.append(["Billed but not assessed", None, "none", ua.get("reason", ""),
                    "%s %s" % (ua.get("amount"), ua.get("currency", ""))])

    dec = [["Finding", "Decision", "Owner", "Needed by", "Holds $/month"]]
    for d in s.get("decisions_pending") or []:
        dec.append([d.get("finding_id"), d.get("question"), d.get("owner") or "to name",
                    d.get("due") or "", d.get("holds_monthly_usd")])
    risk = [["Risk", "Resources", "Evidence"]]
    for r in s.get("reliability_risks") or []:
        risk.append([r.get("title"), ", ".join(str(x) for x in r.get("affected") or []), r.get("evidence")])
    return {"priority-plan": plan, "findings": find, "savings-build-up": build,
            "coverage": cov, "decisions-pending": dec, "reliability-risks": risk,
            "tracker-comparison": [["Tracker row"]]}


def tracker_table(doc, tc):
    """The customer's tracker beside our findings. Re-checks the combined range it prints."""
    bu = (doc.get("summary") or {}).get("savings_build_up") or {}
    items = tc.get("items")
    if not isinstance(items, list):
        raise Refuse("tracker-comparison.json items must be a list; run check-tracker.sh")
    for i in items:
        if not isinstance(i, dict) or i.get("label") not in LABEL or not isinstance(i.get("resource"), str):
            raise Refuse("a tracker item has no valid label or resource; run check-tracker.sh")
        for k in ("tracker_monthly_usd", "extra_monthly_usd"):
            if i.get(k) is not None and num(i.get(k)) is None:
                raise Refuse("tracker item %r: %s is not a number; run check-tracker.sh" % (i.get("resource"), k))
    if tc.get("findings_run_date") != doc.get("run_date"):
        raise Refuse("tracker-comparison.json belongs to run %s, not %s; run check-tracker.sh"
                     % (tc.get("findings_run_date"), doc.get("run_date")))
    undecided = {f.get("id") for f in doc.get("findings") or []
                 if isinstance(f.get("decision"), dict) and f["decision"].get("status") == "open"}
    c = sum(num(i.get("extra_monthly_usd")) or 0 for i in items if i.get("confirmed"))
    p = sum(num(i.get("extra_monthly_usd")) or 0 for i in items if not i.get("confirmed"))
    ph = sum(num(i.get("extra_monthly_usd")) or 0 for i in items
             if not i.get("confirmed") and i.get("our_finding") not in undecided)
    want = {"low": (num(bu.get("low")) or 0) + c, "realistic": (num(bu.get("realistic")) or 0) + c + ph / 2,
            "stretch": (num(bu.get("stretch")) or 0) + c + p}
    cr = tc.get("combined_range") or {}
    for k, v in want.items():
        got = num(cr.get(k))
        if got is None or abs(got - v) > 0.01:
            raise Refuse("tracker combined_range %s is %s but the build-up plus tracker extra gives %.2f; run check-tracker.sh"
                         % (k, cr.get(k), v))
    rows = [["Tracker row", "Resource", "Action", "Tracker $/month", "Tracker status", "Checked live as",
             "Live read", "Our finding", "Extra beyond ours $/month", "Owner-confirmed", "Note"]]
    for i in items:
        rows.append([i.get("tracker_row"), i.get("resource"), i.get("action"), i.get("tracker_monthly_usd"),
                     i.get("tracker_status"), LABEL.get(i.get("label"), i.get("label")) + ("" if i.get("label") != "done" or i.get("verified") else " (claimed, not checked)"),
                     i.get("live") or "", i.get("our_finding") or "", i.get("extra_monthly_usd"),
                     "yes" if i.get("confirmed") else "no", i.get("note") or ""])
    # Every total printed here is computed from the items, never taken as typed.
    amt = lambda pred: sum(num(i.get("tracker_monthly_usd")) or 0 for i in items if pred(i))
    tot = {"done": amt(lambda i: i["label"] == "done"),
           "done_verified": amt(lambda i: i["label"] == "done" and i.get("verified") is True),
           "done_not_applied": amt(lambda i: i["label"] == "done-not-applied"),
           "open": amt(lambda i: i["label"] == "open"),
           "counts": {k.replace("-", "_"): len([i for i in items if i["label"] == k]) for k in LABEL}}
    rows.append(["Totals", "", "Done since (verified)", tot.get("done_verified"), "", "", "", "", None, "", ""])
    rows.append(["", "", "Marked done, not applied", tot.get("done_not_applied"), "", "", "", "", None, "", ""])
    rows.append(["", "", "Still open", tot.get("open"), "", "", "", "", None, "", ""])
    rows.append(["", "", "Tracker extra: confirmed", None, "", "", "", "", c, "", ""])
    rows.append(["", "", "Tracker extra: pending", None, "", "", "", "", p, "", ""])
    rows.append(["Combined", "", "low / realistic / stretch $/month", None, "", "", "",
                 "%s / %s / %s" % (money(want["low"]), money(want["realistic"]), money(want["stretch"])), None, "", ""])
    for d in tc.get("disagreements") or []:
        rows.append(["Disagreement", d.get("resource"), "Ours: %s" % d.get("ours"), None, "Theirs: %s" % d.get("theirs"),
                     "", "", "", None, "", d.get("why")])
    return rows, want, tot


# ---------------------------------------------------------------- CSV

def csv_cell(v):
    if v is None:
        return ""
    if isinstance(v, str) and (v[:1] in ("\t", "\r") or v.lstrip()[:1] in ("=", "+", "-", "@", "\uff1d", "\uff0b", "\uff0d", "\uff20")) and num(v) is None:
        return "'" + v  # a spreadsheet must never read a cell as a formula
    return v


def write_csv(path, rows):
    with open(path, "w", newline="", encoding="utf-8") as fh:
        w = csv.writer(fh)
        for r in rows:
            w.writerow([csv_cell(c) for c in r])


csv.field_size_limit(4 * 1024 * 1024)


def read_csv_rows(path):
    with open(path, newline="", encoding="utf-8-sig") as fh:
        rows = []
        for i, r in enumerate(csv.reader(fh)):
            if i >= MAX_ROWS:
                break
            rows.append(r)
        return rows


# ---------------------------------------------------------------- XLSX writer

def col_name(i):
    s = ""
    i += 1
    while i:
        i, r = divmod(i - 1, 26)
        s = chr(65 + r) + s
    return s


XML_BAD = re.compile("[\x00-\x08\x0b\x0c\x0e-\x1f]")
PLAIN_NUMBER = re.compile(r"-?(0|[1-9]\d{0,14})(\.\d{0,14}[1-9])?")
CELL_MAX = 32767


def cell_number(v):
    """A number to store as a number, or None to keep the value as text (IDs, versions, zeros)."""
    if isinstance(v, bool) or v is None:
        return None
    if isinstance(v, int):
        return v if abs(v) < 10 ** 15 else None
    if isinstance(v, float):
        return v if math.isfinite(v) else None
    s = str(v).strip()
    return float(s) if PLAIN_NUMBER.fullmatch(s) else None


def x(v):
    return escape(XML_BAD.sub("", str(v)), {'"': "&quot;"})


def sheet_xml(rows, money_cols):
    widths = {}
    out = []
    for ri, r in enumerate(rows, 1):
        cells = []
        for ci, v in enumerate(r):
            ref = col_name(ci) + str(ri)
            n = cell_number(v) if ri > 1 else None
            if v is None or v == "":
                continue
            if ri == 1:
                cells.append('<c r="%s" t="inlineStr" s="1"><is><t>%s</t></is></c>' % (ref, x(v)))
                text = str(v)
            elif n is not None and not isinstance(v, bool):
                style = ' s="2"' if ci in money_cols else ""
                cells.append('<c r="%s"%s><v>%s</v></c>' % (ref, style, repr(n)))
                text = money(n) if ci in money_cols else str(n)
            else:
                text = str(v)
                if len(text) > CELL_MAX:
                    text = text[:CELL_MAX - 40] + " [cut: full value in sheets/*.csv]"
                cells.append('<c r="%s" t="inlineStr"><is><t xml:space="preserve">%s</t></is></c>' % (ref, x(text)))
            widths[ci] = max(widths.get(ci, 8), min(60, len(text) + 2))
        out.append('<row r="%d">%s</row>' % (ri, "".join(cells)))
    cols = "".join('<col min="%d" max="%d" width="%d" customWidth="1"/>' % (c + 1, c + 1, w)
                   for c, w in sorted(widths.items()))
    pane = ('<sheetViews><sheetView workbookViewId="0"><pane ySplit="1" topLeftCell="A2" '
            'activePane="bottomLeft" state="frozen"/></sheetView></sheetViews>')
    return ('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
            '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
            + pane + ("<cols>%s</cols>" % cols if cols else "")
            + "<sheetData>%s</sheetData></worksheet>" % "".join(out))


def sheet_names(titles):
    """Excel rules: 1-31 characters, none of []*?/\\:, no leading or trailing apostrophe,
    not "History", unique ignoring case."""
    out, seen = [], set()
    for t in titles:
        base = re.sub(r"[\[\]\*\?/\\:]", " ", XML_BAD.sub("", str(t))).strip().strip("'").strip() or "Sheet"
        if base.lower() == "history":
            base = "History sheet"
        name, n = base[:31].rstrip(), 2
        while name.lower() in seen:
            suffix = " (%d)" % n
            name, n = base[:31 - len(suffix)].rstrip() + suffix, n + 1
        seen.add(name.lower())
        out.append(name)
    return out


def write_xlsx(path, sheets, stamp):
    """sheets: list of (title, rows). Values only: no formula is ever written."""
    ns_r = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"
    ct = ['<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
          '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
          '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
          '<Default Extension="xml" ContentType="application/xml"/>'
          '<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>'
          '<Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>'
          '<Override PartName="/docProps/core.xml" ContentType="application/vnd.openxmlformats-package.core-properties+xml"/>']
    wb_sheets, wb_rels = [], []
    files = {}
    names = sheet_names([title for title, _ in sheets])
    for i, (title, rows) in enumerate(sheets, 1):
        hdr = [str(h) for h in (rows[0] if rows else [])]
        mc = {j for j, h in enumerate(hdr) if "$" in h}
        files["xl/worksheets/sheet%d.xml" % i] = sheet_xml(rows, mc)
        ct.append('<Override PartName="/xl/worksheets/sheet%d.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>' % i)
        wb_sheets.append('<sheet name="%s" sheetId="%d" r:id="rId%d"/>' % (x(names[i - 1]), i, i))
        wb_rels.append('<Relationship Id="rId%d" Type="%s/worksheet" Target="worksheets/sheet%d.xml"/>' % (i, ns_r, i))
    n = len(sheets) + 1
    wb_rels.append('<Relationship Id="rId%d" Type="%s/styles" Target="styles.xml"/>' % (n, ns_r))
    ct.append("</Types>")
    files["[Content_Types].xml"] = "".join(ct)
    files["_rels/.rels"] = ('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
                            '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
                            '<Relationship Id="rId1" Type="%s/officeDocument" Target="xl/workbook.xml"/>'
                            '<Relationship Id="rId2" Type="http://schemas.openxmlformats.org/package/2006/relationships/metadata/core-properties" Target="docProps/core.xml"/>'
                            '</Relationships>' % ns_r)
    files["docProps/core.xml"] = ('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
                                  '<cp:coreProperties xmlns:cp="http://schemas.openxmlformats.org/package/2006/metadata/core-properties" '
                                  'xmlns:dc="http://purl.org/dc/elements/1.1/" xmlns:dcterms="http://purl.org/dc/terms/" '
                                  'xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance">'
                                  '<dc:title>Cloud cost review</dc:title><dc:creator>Scoutflo AI Readiness</dc:creator>'
                                  '%s</cp:coreProperties>' % (('<dcterms:created xsi:type="dcterms:W3CDTF">%s</dcterms:created>' % x(stamp)) if stamp else ""))
    files["xl/workbook.xml"] = ('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
                                '<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="%s">'
                                '<sheets>%s</sheets></workbook>' % (ns_r, "".join(wb_sheets)))
    files["xl/_rels/workbook.xml.rels"] = ('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
                                           '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">%s</Relationships>'
                                           % "".join(wb_rels))
    files["xl/styles.xml"] = ('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
                              '<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
                              '<numFmts count="1"><numFmt numFmtId="164" formatCode="&quot;$&quot;#,##0"/></numFmts>'
                              '<fonts count="2"><font><sz val="11"/><name val="Calibri"/></font><font><b/><sz val="11"/><name val="Calibri"/></font></fonts>'
                              '<fills count="3"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill>'
                              '<fill><patternFill patternType="solid"><fgColor rgb="FFEEF3F8"/></patternFill></fill></fills>'
                              '<borders count="1"><border/></borders>'
                              '<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>'
                              '<cellXfs count="3"><xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>'
                              '<xf numFmtId="0" fontId="1" fillId="2" borderId="0" xfId="0" applyFont="1" applyFill="1"/>'
                              '<xf numFmtId="164" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1"/></cellXfs>'
                              '</styleSheet>')
    tmp = path + ".tmp"
    with zipfile.ZipFile(tmp, "w", zipfile.ZIP_DEFLATED) as z:
        for name in ["[Content_Types].xml", "_rels/.rels", "docProps/core.xml", "xl/workbook.xml",
                     "xl/_rels/workbook.xml.rels", "xl/styles.xml"] + sorted(k for k in files if k.startswith("xl/worksheets/")):
            z.writestr(name, files[name])
    os.replace(tmp, path)


# ---------------------------------------------------------------- one-page PDF

# Helvetica advance widths (1/1000 em) for ASCII 32..126, from the standard AFM.
HELV = [278, 278, 355, 556, 556, 889, 667, 191, 333, 333, 389, 584, 278, 333, 278, 278, 556, 556, 556,
        556, 556, 556, 556, 556, 556, 556, 278, 278, 584, 584, 584, 556, 1015, 667, 667, 722, 722, 667,
        611, 778, 722, 278, 500, 667, 556, 833, 722, 778, 667, 778, 722, 667, 611, 722, 667, 944, 667,
        667, 611, 278, 278, 278, 469, 556, 333, 556, 556, 500, 556, 556, 278, 556, 556, 222, 222, 500,
        222, 833, 556, 556, 556, 556, 333, 500, 278, 556, 500, 722, 500, 500, 500, 334, 260, 334, 584]


def tw(s, size):
    return sum(HELV[ord(c) - 32] if 32 <= ord(c) <= 126 else 556 for c in s) * size / 1000.0


def ascii_text(s):
    s = str(s).replace("—", "-").replace("–", "-").replace("’", "'").replace("‘", "'")
    s = s.replace("“", '"').replace("”", '"').replace("…", "...").replace("→", "->")
    out = []
    for c in s:
        try:
            ok = ord(c) >= 32 and len(c.encode("cp1252")) == 1
        except UnicodeEncodeError:
            ok = False
        out.append(c if ok else "?")
    return "".join(out)


def wrap(s, size, width):
    words, lines, cur = ascii_text(s).split(), [], ""
    for w in words:
        t = (cur + " " + w).strip()
        if tw(t, size) <= width:
            cur = t
        else:
            if cur:
                lines.append(cur)
            while tw(w, size) > width:
                cut = len(w)
                while cut > 1 and tw(w[:cut], size) > width:
                    cut -= 1
                lines.append(w[:cut])
                w = w[cut:]
            cur = w
    if cur:
        lines.append(cur)
    return lines or [""]


def pdf_esc(s):
    return s.replace("\\", "\\\\").replace("(", "\\(").replace(")", "\\)")


class Page:
    W, H, M = 595.0, 842.0, 40.0  # A4 points

    def __init__(self):
        self.y = self.H - self.M
        self.ops = []
        self.cut = 0

    def room(self, h):
        return self.y - h >= self.M + 14

    def text(self, s, size=9, bold=False, x=None, color=(0.11, 0.15, 0.19)):
        f = "F2" if bold else "F1"
        self.ops.append("%.3f %.3f %.3f rg BT /%s %.1f Tf %.1f %.1f Td (%s) Tj ET"
                        % (color + (f, size, x if x is not None else self.M, self.y, pdf_esc(ascii_text(s)))))

    def para(self, s, size=9, bold=False, indent=0, gap=2, color=(0.11, 0.15, 0.19)):
        lines = wrap(s, size, self.W - 2 * self.M - indent)
        if not self.room(len(lines) * (size + 2)):
            self.cut += 1
            return False
        for ln in lines:
            self.y -= size + 2
            self.text(ln, size, bold, self.M + indent, color)
        self.y -= gap
        return True

    def heading(self, s):
        if not self.room(30):
            self.cut += 1
            return False
        self.y -= 8
        ok = self.para(s, 11, True, color=(0.04, 0.24, 0.38))
        if not ok:
            return False
        self.ops.append("0.85 0.89 0.93 RG 1 w %.1f %.1f m %.1f %.1f l S" % (self.M, self.y, self.W - self.M, self.y))
        self.y -= 3
        return ok

    def bytes(self):
        stream = "\n".join(self.ops).encode("cp1252")
        objs = [b"<< /Type /Catalog /Pages 2 0 R >>",
                b"<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
                ("<< /Type /Page /Parent 2 0 R /MediaBox [0 0 %d %d] /Resources << /Font << /F1 4 0 R /F2 5 0 R >> >> /Contents 6 0 R >>"
                 % (self.W, self.H)).encode(),
                b"<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica /Encoding /WinAnsiEncoding >>",
                b"<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica-Bold /Encoding /WinAnsiEncoding >>",
                b"<< /Length %d >>\nstream\n" % len(stream) + stream + b"\nendstream"]
        out = bytearray(b"%PDF-1.4\n")
        offs = []
        for i, o in enumerate(objs, 1):
            offs.append(len(out))
            out += b"%d 0 obj\n" % i + o + b"\nendobj\n"
        xref = len(out)
        out += b"xref\n0 %d\n0000000000 65535 f \n" % (len(objs) + 1)
        for o in offs:
            out += b"%010d 00000 n \n" % o
        out += b"trailer\n<< /Size %d /Root 1 0 R >>\nstartxref\n%d\n%%%%EOF\n" % (len(objs) + 1, xref)
        return bytes(out)


def write_pdf(path, doc, tables, tracker=None):
    s = doc.get("summary") or {}
    bu = s.get("savings_build_up") or {}
    p = Page()
    status = s.get("report_status") or "draft"
    p.para("Cloud cost review - %s" % doc.get("run_date", ""), 17, True, color=(0.04, 0.24, 0.38))
    p.para("Report status: %s.%s" % (status, " Figures may still change." if status != "final" else " Figures are frozen."), 8.5,
           color=(0.4, 0.45, 0.5))
    p.heading("Headline")
    p.para("Provider-quoted savings: %s a month (%s a year)." % (money(s.get("monthly_savings_identified_usd")),
                                                                 money(s.get("annual_savings_identified_usd"))), 10.5, True)
    if bu:
        p.para("Savings range from the build-up: low %s, realistic %s, stretch %s a month. A choice still open counts as zero in realistic."
               % (money(bu.get("low")), money(bu.get("realistic")), money(bu.get("stretch"))), 9.5)
        bt = bu.get("by_timing") or {}

        def when(k):
            v = bt.get(k)
            return money(v.get("realistic")) + " to " + money(v.get("stretch")) if isinstance(v, dict) else money(v)
        p.para("When it lands (realistic to stretch, a month): this quarter %s; after a commitment changes %s; after a legacy system retires %s."
               % (when("this_quarter"), when("behind_commitment"), when("behind_retirement")), 9)
        tb = bu.get("target_monthly_bill")
        if isinstance(tb, dict):
            p.para("Target monthly bill: %s (%s)." % (money(tb.get("amount")), tb.get("basis", "")), 9)
    sp = s.get("observed_monthly_spend")
    if isinstance(sp, dict):
        pct = s.get("savings_pct_of_spend")
        amt = money(sp.get("amount")) if sp.get("currency", "USD") == "USD" else "%s %s" % (sp.get("amount"), sp.get("currency"))
        p.para("Observed spend: %s for %s%s." % (amt, sp.get("period", ""),
                                                    "" if pct is None else ", so the provider-quoted savings are %.1f%% of it" % pct), 9)
    else:
        p.para("Observed spend: not read this run, so the savings have no denominator.", 9)
    ua = s.get("unassessed_monthly_spend")
    if isinstance(ua, dict):
        p.para("Billed but not assessed: %s %s (%s)." % (ua.get("amount"), ua.get("currency", ""), ua.get("reason", "")), 9)
    if (s.get("indicative_monthly_usd") or 0) > 0:
        p.para("Indicative, list price, before your discounts (not in the totals): %s a month." % money(s.get("indicative_monthly_usd")), 8.5)

    if tracker:
        tc, want, tot = tracker
        cnt = tot["counts"]
        p.heading("With your own tracker (%s)" % tc.get("source", ""))
        p.para("Combined remaining potential, counting each saving once: low %s, realistic %s, stretch %s a month."
               % (money(want["low"]), money(want["realistic"]), money(want["stretch"])), 9.5, True)
        p.para("Already done since your tracker started: %s a month, %s of it checked live. Marked done but not applied yet: %d item(s), %s a month. Still open: %d item(s)."
               % (money(tot.get("done")), money(tot.get("done_verified")), cnt.get("done_not_applied", 0),
                  money(tot.get("done_not_applied")), cnt.get("open", 0)), 9)
        if tc.get("disagreements"):
            p.para("Where we differ: %d item(s), listed on the Tracker comparison sheet." % len(tc["disagreements"]), 9)

    def listing(title, rows, fmt, limit):
        body = rows[1:]
        if not body:
            return
        p.heading(title)
        shown = 0
        for r in body[:limit]:
            if not p.para(fmt(r), 8.8, indent=6, gap=1):
                break
            shown += 1
        if len(body) > shown:
            p.para("+%d more in the workbook." % (len(body) - shown), 8, color=(0.4, 0.45, 0.5))

    listing("Top actions", tables["priority-plan"],
            lambda r: "%s. %s - %s a month (%s to %s, %s). Owner: %s.%s" % (
                r[0], r[2], money(r[4]), money(r[5]), money(r[6]), r[7], r[8], (" Waits on: " + str(r[9])) if r[9] else ""), 6)
    listing("Decisions pending", tables["decisions-pending"],
            lambda r: "%s - %s Owner: %s, needed by %s, holds %s a month." % (r[0], r[1], r[2], r[3] or "date to set", money(r[4])), 4)
    listing("Reliability risks found on the way (not priced)", tables["reliability-risks"],
            lambda r: "%s%s" % (r[0], (" - " + r[1]) if r[1] else ""), 4)
    limits = [r for r in tables["coverage"][1:] if r[2] in ("partial", "none", "excluded")]
    if limits:
        p.heading("Limits of this review")
        shown = 0
        for r in limits[:4]:
            if not p.para("%s: %s. %s" % (r[0], r[2], r[4] or ""), 8.5, indent=6, gap=1):
                break
            shown += 1
        if len(limits) > shown:
            p.para("+%d more on the Coverage sheet." % (len(limits) - shown), 8, color=(0.4, 0.45, 0.5))
    p.y = p.M
    p.text("Generated by Scoutflo AI Readiness %s from findings.json. Full detail: cost-workbook.xlsx."
           % doc.get("toolkit_version", ""), 7.5, color=(0.5, 0.5, 0.5))
    tmp = path + ".tmp"
    with open(tmp, "wb") as fh:
        fh.write(p.bytes())
    os.replace(tmp, path)
    return p.cut


def cmd_write(run_dir):
    sheets_dir = os.path.join(run_dir, "sheets")
    # A refusal must never leave last run's workbook beside this run's findings.
    for stale in [os.path.join(run_dir, "cost-workbook.xlsx"), os.path.join(run_dir, "cost-summary.pdf")] + \
            [os.path.join(sheets_dir, slug + ".csv") for slug, _ in DERIVED]:
        if os.path.isfile(stale):
            os.remove(stale)

    def no_constant(c):
        raise Refuse("findings.json contains %s, which is not a number" % c)
    with open(os.path.join(run_dir, "findings.json"), encoding="utf-8") as fh:
        doc = json.load(fh, parse_constant=no_constant)
    if doc.get("schema") != "scoutflo-cost/v1":
        raise Refuse("findings.json is not scoutflo-cost/v1")
    tables = derived_tables(doc)
    tracker = None
    tpath = os.path.join(run_dir, "tracker-comparison.json")
    if os.path.isfile(tpath):
        with open(tpath, encoding="utf-8") as fh:
            tc = json.load(fh, parse_constant=no_constant)
        if tc.get("schema") != "scoutflo-cost-tracker/v1":
            raise Refuse("tracker-comparison.json is not scoutflo-cost-tracker/v1")
        tables["tracker-comparison"], want, tot = tracker_table(doc, tc)
        tracker = (tc, want, tot)
    os.makedirs(sheets_dir, exist_ok=True)
    for slug, _ in DERIVED:
        write_csv(os.path.join(sheets_dir, slug + ".csv"), tables[slug])
    sheets = [(title, tables[slug]) for slug, title in DERIVED
              if slug in ("priority-plan", "findings", "savings-build-up", "coverage") or len(tables[slug]) > 1]
    known = {slug for slug, _ in DERIVED + INVENTORY}
    extra = sorted(f[:-4] for f in os.listdir(sheets_dir) if f.endswith(".csv") and f[:-4] not in known)
    for slug, title in INVENTORY + [(e, e.replace("-", " ").capitalize()) for e in extra]:
        path = os.path.join(sheets_dir, slug + ".csv")
        if os.path.isfile(path):
            sheets.append((title, read_csv_rows(path)))
    write_xlsx(os.path.join(run_dir, "cost-workbook.xlsx"), sheets, doc.get("generated_at") or "")
    cut = write_pdf(os.path.join(run_dir, "cost-summary.pdf"), doc, tables, tracker)
    print("cost-workbook.xlsx: %d sheets; cost-summary.pdf: 1 page%s; CSVs in sheets/"
          % (len(sheets), "" if not cut else " (%d section(s) shortened to fit)" % cut))


# ---------------------------------------------------------------- tracker reader

SYN = {
    "resource": ["resource id", "resource", "instance id", "volume id", "arn", "bucket", "log group", "function",
                 "repository", "workload", "id", "instance", "resource name", "name", "cluster", "service"],
    "action": ["action", "recommendation", "task", "item", "description", "what", "change", "opportunity"],
    "monthly_saving_usd": ["saving $/month", "savings $/month", "savings", "saving", "$/month", "per month", "monthly"],
    "date": ["done on", "due", "date", "eta", "target", "deadline", "when"],
    "status": ["status", "state", "done", "progress"],
}
# A header that names a property, not the resource; or a cost, not a saving.
NOT_FOR = {
    "resource": ("type", "class", "family", "size", "count", "owner", "region", "zone"),
    "monthly_saving_usd": ("cost", "spend", "price", "bill", "on-demand", "list"),
}


def norm(h):
    return re.sub(r"\s+", " ", str(h or "").strip().lower())


def map_header(row):
    """Return {field: column index} for a candidate header row, best synonym first."""
    cols, used = {}, set()
    cells = [norm(c) for c in row]
    for field, syns in SYN.items():
        best = None
        for rank, syn in enumerate(syns):
            for i, c in enumerate(cells):
                if i in used or not c:
                    continue
                if any(w in c for w in NOT_FOR.get(field, ())) and "sav" not in c:
                    continue
                if c == syn or (len(syn) > 2 and syn in c):
                    if best is None or rank < best[0]:
                        best = (rank, i)
            if best:
                break
        if best:
            cols[field] = best[1]
            used.add(best[1])
    return cols


def tracker_sheet(name, rows, hidden=False):
    best = (0, None, {})
    for ri, r in enumerate(rows[:15]):
        m = map_header(r)
        score = len(m) + (2 if "resource" in m else 0)
        if score > best[0]:
            best = (score, ri, m)
    _, hr, cols = best
    info = {"name": name, "hidden": hidden, "row_count": len(rows)}
    if hr is None or "resource" not in cols:
        info["kind"] = "context"
        return info
    info.update(kind="items", header_row=hr + 1,
                columns={k: str(rows[hr][v]) for k, v in cols.items()}, rows=[])
    for ri in range(hr + 1, len(rows)):
        r = rows[ri]
        get = lambda f: (r[cols[f]] if f in cols and cols[f] < len(r) else None)
        res = get("resource")
        if res in (None, ""):
            continue
        info["rows"].append({"row": ri + 1, "resource": str(res), "action": get("action"),
                             "monthly_saving_usd": num(get("monthly_saving_usd")), "date": get("date"), "status": get("status")})
    return info


def safe_xml(z, name):
    data = z.read(name)
    head = data[:200]
    if data[:2] in (b"\xff\xfe", b"\xfe\xff") or b"\x00" in data[:400] or \
            re.search(rb'encoding\s*=\s*["\'](?!utf-8["\'])', head, re.I):
        raise Refuse("%s is not UTF-8 XML; save the file again from a spreadsheet app as .xlsx" % name)
    if b"<!DOCTYPE" in data or b"<!ENTITY" in data:
        raise Refuse("%s declares a DOCTYPE or ENTITY; refusing to parse it" % name)
    return ET.fromstring(data)


DATE_FMT_IDS = set(range(14, 23)) | {45, 46, 47}


def read_xlsx(path):
    ns = {"m": "http://schemas.openxmlformats.org/spreadsheetml/2006/main"}
    rid = "{http://schemas.openxmlformats.org/officeDocument/2006/relationships}id"
    M = "{%s}" % ns["m"]
    warnings = []
    with zipfile.ZipFile(path) as z:
        if sum(i.file_size for i in z.infolist()) > MAX_ZIP_BYTES:
            raise Refuse("workbook expands past %d MB; refusing" % (MAX_ZIP_BYTES // 1048576))
        names = set(z.namelist())
        shared = []
        if "xl/sharedStrings.xml" in names:
            for si in safe_xml(z, "xl/sharedStrings.xml").findall("m:si", ns):
                parts = si.findall("m:t", ns) + si.findall("m:r/m:t", ns)  # never the phonetic rPh text
                shared.append("".join(t.text or "" for t in parts))
        date_styles = set()
        if "xl/styles.xml" in names:
            st = safe_xml(z, "xl/styles.xml")
            custom = {}
            nf = st.find("m:numFmts", ns)
            for f in (nf if nf is not None else []):
                code = re.sub(r'"[^"]*"|\[[^\]]*\]', "", f.get("formatCode", "").lower())
                custom[int(f.get("numFmtId"))] = bool(re.search(r"[dy]|mm(?!:)", code)) and "0.0" not in code
            xfs = st.find("m:cellXfs", ns)
            for i, xf in enumerate(xfs if xfs is not None else []):
                fid = int(xf.get("numFmtId", "0"))
                if fid in DATE_FMT_IDS or custom.get(fid):
                    date_styles.add(i)
        wb = safe_xml(z, "xl/workbook.xml")
        date1904 = (wb.find("m:workbookPr", ns) is not None and wb.find("m:workbookPr", ns).get("date1904") in ("1", "true"))
        rels = safe_xml(z, "xl/_rels/workbook.xml.rels")
        target = {r.get("Id"): r.get("Target") for r in rels}
        out = []
        for sh in wb.find("m:sheets", ns):
            t = target.get(sh.get(rid), "")
            t = t.lstrip("/") if t.startswith("/") else "xl/" + t
            if t not in names:
                warnings.append("sheet %r has no part; skipped" % sh.get("name"))
                continue
            root = safe_xml(z, t)
            if root.find("m:sheetData", ns) is None:
                warnings.append("sheet %r holds no cells (a chart or dialog sheet); skipped" % sh.get("name"))
                continue
            rows = []
            formula_blank = 0
            for r in root.find("m:sheetData", ns).findall("m:row", ns):
                if len(rows) >= MAX_ROWS:
                    warnings.append("sheet %r cut at %d rows" % (sh.get("name"), MAX_ROWS))
                    break
                ri = int(r.get("r", len(rows) + 1))
                while len(rows) < ri - 1:
                    rows.append([])
                vals = []
                for c in r.findall("m:c", ns):
                    ref = c.get("r", "")
                    letters = re.match(r"[A-Z]+", ref)
                    ci = 0
                    if letters:
                        for ch in letters.group(0):
                            ci = ci * 26 + ord(ch) - 64
                        ci -= 1
                    else:
                        ci = len(vals)
                    while len(vals) < ci:
                        vals.append(None)
                    v, typ = c.find("m:v", ns), c.get("t")
                    if c.find("m:f", ns) is not None and v is None:
                        formula_blank += 1
                        val = None
                    elif typ == "s" and v is not None:
                        k = int(v.text)
                        val = shared[k] if 0 <= k < len(shared) else None
                        if val is None:
                            warnings.append("sheet %r cell %s points past the shared strings; read as empty" % (sh.get("name"), ref))
                    elif typ == "inlineStr":
                        val = "".join(tt.text or "" for tt in c.iter(M + "t"))
                    elif typ == "b" and v is not None:
                        val = v.text == "1"
                    elif typ in ("str", "e") and v is not None:
                        val = v.text
                    elif v is not None and v.text is not None:
                        f = float(v.text)
                        if int(c.get("s", "0")) in date_styles and 0 <= f < 2958466:
                            base = datetime(1904, 1, 1) if date1904 else datetime(1899, 12, 30)
                            val = (base + timedelta(days=f)).date().isoformat()
                        else:
                            val = int(f) if f.is_integer() else f
                    else:
                        val = None
                    vals.append(val)
                rows.append(vals)
            if formula_blank:
                warnings.append("sheet %r: %d formula cell(s) had no saved value; read as empty (open and save the file in a spreadsheet app to keep them)"
                                % (sh.get("name"), formula_blank))
            out.append(tracker_sheet(sh.get("name"), rows, sh.get("state") in ("hidden", "veryHidden")))
    return out, warnings


def cmd_read_tracker(path):
    low = path.lower()
    if low.endswith(".csv"):
        sheets, warnings = [tracker_sheet(os.path.basename(path), read_csv_rows(path))], []
    elif low.endswith((".xlsx", ".xlsm")):
        if not zipfile.is_zipfile(path):
            raise Refuse("not a readable .xlsx file")
        sheets, warnings = read_xlsx(path)
    else:
        raise Refuse("tracker must be .xlsx or .csv (save .xls or Google Sheets as .xlsx or .csv first)")
    items = sum(len(s.get("rows", [])) for s in sheets)
    json.dump({"source": os.path.basename(path), "item_rows": items, "sheets": sheets, "warnings": warnings},
              sys.stdout, indent=1, default=str)
    sys.stdout.write("\n")


def main(argv):
    if len(argv) != 3 or argv[1] not in ("write", "read-tracker"):
        sys.stderr.write(__doc__)
        return 64
    try:
        if argv[1] == "write":
            cmd_write(argv[2])
        else:
            cmd_read_tracker(argv[2])
    except Refuse as e:
        sys.stderr.write("cost-workbook: refused: %s\n" % e)
        return 2
    except (OSError, ValueError, KeyError, IndexError, AttributeError, OverflowError, TypeError, csv.Error,
            zipfile.BadZipFile, ET.ParseError) as e:
        sys.stderr.write("cost-workbook: failed: %s: %s\n" % (type(e).__name__, e))
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
