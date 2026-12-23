"""In-memory, bounded statement rendering. No files, URLs or models as inputs."""

from dataclasses import dataclass
import http.client
from io import BytesIO
import json
import os
from pathlib import Path
import secrets


@dataclass(frozen=True)
class Attachment:
    ledger: object
    kind: str


def render(attachment):
    import reportlab
    from reportlab.pdfbase import pdfmetrics
    from reportlab.pdfbase.ttfonts import TTFont

    directory = Path(reportlab.__file__).parent / "fonts"
    faces = {"Regular": "Vera.ttf", "Bold": "VeraBd.ttf"}
    for face, filename in faces.items():
        if face not in pdfmetrics.getRegisteredFontNames():
            pdfmetrics.registerFont(TTFont(face, str(directory / filename)))
    stream = BytesIO()
    image = attachment.kind == "image"
    data = attachment.ledger.data()
    rows, summary = data["rows"], data["summary"]
    cap = 30 if image else 15
    width, scale = 620, 2
    if image:
        from PIL import Image, ImageDraw, ImageFont

        fonts = {}
    else:
        from reportlab.pdfgen.canvas import Canvas

        pdf = Canvas(stream, pageCompression=1)
        pdf.setTitle("Slice ledger")
        pdf.setAuthor("InsightFlow")

    def rect(x, y, w, h, color):
        if image:
            draw.rectangle(
                (x * scale, y * scale, (x + w) * scale, (y + h) * scale), fill=color
            )
        else:
            pdf.setFillColor(color)
            pdf.rect(x, height - y - h, w, h, fill=1, stroke=0)

    def label(x, y, value, size=10, bold=False, color="#142c3c", right=False, limit=0):
        face = "Bold" if bold else "Regular"
        value = str(value).replace("₹", "")
        # No markup or dynamic font names. Never silently substitute monetary digits.
        chars = pdfmetrics.getFont(face).face.charWidths
        value = "".join(c if ord(c) in chars else "?" for c in value)
        if limit and pdfmetrics.stringWidth(value, face, size) > limit:
            while value and pdfmetrics.stringWidth(value + "...", face, size) > limit:
                value = value[:-1]
            value += "..."
        if image:
            if (face, size) not in fonts:
                fonts[face, size] = ImageFont.truetype(
                    str(directory / faces[face]), size * scale
                )
            draw.text(
                (x * scale, y * scale),
                value,
                font=fonts[face, size],
                fill=color,
                anchor="rs" if right else "ls",
            )
        else:
            pdf.setFont(face, size)
            pdf.setFillColor(color)
            (pdf.drawRightString if right else pdf.drawString)(x, height - y, value)

    for start in range(0, len(rows), cap):
        page = rows[start : start + cap]
        bottom = 174 + 27 * len(page)
        height = bottom + 44 + (len(summary) - 4) * 23 if image else 850
        if image:
            canvas = Image.new("RGB", (width * scale, height * scale), "white")
            draw = ImageDraw.Draw(canvas)
        else:
            pdf.setPageSize((width, height))
        teal = "#086960"
        muted = "#465e6c"
        navy = "#102d40"
        rect(0, 0, width, 78, navy)
        rect(0, 0, 6, 78, "#41cbb7")
        label(24, 25, "INSIGHTFLOW    /    PERSONAL FINANCE", 9, True, "#89e5d5")
        label(24, 57, "Slice ledger", 23, True, "#ffffff")
        label(596, 29, data["source"], 11, True, "#ffffff", True)
        label(
            596,
            55,
            "INR     /     " + str(len(rows)) + " entries",
            10,
            False,
            "#d3e4ed",
            True,
        )
        for i, (name, value) in enumerate(summary[:4]):
            x = 24 + i * 144
            label(x, 101, name, 10, False, muted)
            label(
                x,
                120,
                value,
                12 if len(value) < 17 else 9,
                True,
                teal if i == 1 else navy,
            )
        rect(24, 136, 572, 25, "#dfece9")
        for x, name in [
            (32, "DATE"),
            (108, "DESCRIPTION"),
            (285, "TYPE"),
            (462, "AMOUNT"),
            (588, "BALANCE"),
        ]:
            label(x, 153, name, 9, True, teal, x > 400)
        for i, (day, desc, kind, amount, running) in enumerate(page):
            y = 161 + i * 27
            if i % 2 == 0:
                rect(24, y, 572, 27, "#f3f7f9")
            label(32, y + 18, day, 9, False, muted)
            label(108, y + 18, desc, 10, limit=169)
            label(285, y + 18, kind, 9, False, muted)
            label(
                462,
                y + 18,
                amount,
                10,
                True,
                "#a13724" if amount.startswith("-") else teal,
                True,
            )
            label(
                588, y + 18, running, 10 if len(running) < 19 else 8, False, navy, True
            )
        for i, (name, value) in enumerate(summary[4:]):
            y = bottom + 23 * i
            if i == 0:
                rect(24, y, 572, 23, navy)
            label(32, y + 16, name, 10, True, "#ffffff" if i == 0 else muted)
            label(588, y + 16, value, 11, True, "#ffffff" if i == 0 else navy, True)
        label(
            24,
            height - 15,
            "Based on your entries only. Spending reduces the net balance.",
            9,
            False,
            muted,
        )
        label(
            596,
            height - 15,
            "PRIVATE   /   "
            + str(1 + start // cap)
            + " of "
            + str((len(rows) + cap - 1) // cap),
            9,
            True,
            teal,
            True,
        )
        if image:
            canvas.save(stream, format="PNG")
        else:
            pdf.showPage()
    if not image:
        pdf.save()
    return stream.getvalue()


def deliver(owner, attachment):
    """Send once to the verified owner. Never log a bot URL, response or exception."""
    if str(owner) != os.environ.get("TELEGRAM_OWNER_ID") or attachment.kind not in (
        "pdf",
        "image",
    ):
        return False
    try:
        blob = render(attachment)
        if not 0 < len(blob) < 5 * 1024 * 1024:
            return False
        method, field, ext, mime = (
            ("sendPhoto", "photo", "png", "image/png")
            if attachment.kind == "image"
            else ("sendDocument", "document", "pdf", "application/pdf")
        )
        boundary = secrets.token_hex(24)
        fields = {
            "chat_id": str(owner),
            "protect_content": "true",
            "disable_notification": "true",
        }
        body = "".join(
            f'--{boundary}\r\nContent-Disposition: form-data; name="{k}"\r\n\r\n{v}\r\n'
            for k, v in fields.items()
        )
        body += f'--{boundary}\r\nContent-Disposition: form-data; name="{field}"; filename="slice-ledger.{ext}"\r\nContent-Type: {mime}\r\n\r\n'
        payload = body.encode() + blob + f"\r\n--{boundary}--\r\n".encode()
        conn = http.client.HTTPSConnection("api.telegram.org", timeout=8)
        try:
            conn.request(
                "POST",
                f"/bot{os.environ['TELEGRAM_BOT_TOKEN']}/{method}",
                body=payload,
                headers={"Content-Type": f"multipart/form-data; boundary={boundary}"},
            )
            response = conn.getresponse()
            return (
                response.status == 200
                and json.loads(response.read(32768)).get("ok") is True
            )
        finally:
            conn.close()
    except Exception:
        return False
