"""Statistics export (xlsx via openpyxl, pdf via reportlab) built from the same data as /admin/statistics."""
import io
from typing import Any, Dict, Tuple


def build(fmt: str, data: Dict[str, Any], title: str) -> Tuple[bytes, str, str]:
    rows = [["Indicator", "Value"]] + [[s[0], str(s[1])] for s in data["stats"]]
    cats = [["Category", "Requests", "Share %"]] + [[c["name"], c["count"], c["pct"]] for c in data["categories"]]
    orgs = [["Organization", "Received", "Fulfilled", "Delivered"]] + [[o["name"], o["received"], o["fulfilled"], o["value"]] for o in data["organizations"]]
    if fmt == "xlsx":
        from openpyxl import Workbook
        wb = Workbook()
        ws = wb.active
        ws.title = "Summary"
        ws.append([title])
        for r in rows:
            ws.append(r)
        for name, tbl in (("Categories", cats), ("Organizations", orgs)):
            sh = wb.create_sheet(name)
            for r in tbl:
                sh.append(r)
        buf = io.BytesIO()
        wb.save(buf)
        return buf.getvalue(), "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet", "inqad-report.xlsx"
    from reportlab.lib import colors
    from reportlab.lib.pagesizes import A4
    from reportlab.lib.styles import getSampleStyleSheet
    from reportlab.platypus import Paragraph, SimpleDocTemplate, Spacer, Table, TableStyle
    buf = io.BytesIO()
    doc = SimpleDocTemplate(buf, pagesize=A4, title=title)
    st = getSampleStyleSheet()
    flow = [Paragraph(title, st["Title"])]
    for name, tbl in (("Summary", rows), ("Request categories", cats), ("Organizations", orgs)):
        if len(tbl) > 1:
            flow += [Spacer(1, 12), Paragraph(name, st["Heading2"])]
            t = Table([[str(c) for c in r] for r in tbl], repeatRows=1)
            t.setStyle(TableStyle([("BACKGROUND", (0, 0), (-1, 0), colors.lightgrey), ("GRID", (0, 0), (-1, -1), 0.25, colors.grey)]))
            flow.append(t)
    doc.build(flow)
    return buf.getvalue(), "application/pdf", "inqad-report.pdf"
