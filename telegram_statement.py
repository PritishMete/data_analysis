"""In-memory, bounded statement rendering. No files, URLs or models as inputs."""

from dataclasses import dataclass
import http.client
from io import BytesIO
import json
import os
import struct
import zlib
import secrets


@dataclass(frozen=True)
class Attachment:
    ledger: object
    kind: str


def _png(document):
    """Rasterize only our own single-page statement, never an uploaded PDF."""
    import pypdfium2 as pdfium

    def chunk(kind, data):
        return (
            struct.pack(">I", len(data))
            + kind
            + data
            + struct.pack(">I", zlib.crc32(kind + data))
        )

    with pdfium.PdfDocument(document) as pdf:
        page = pdf[0]
        bitmap = page.render(
            scale=2, rev_byteorder=True, force_bitmap_format=pdfium.raw.FPDFBitmap_BGR
        )
        try:
            header = struct.pack(">IIBBBBB", bitmap.width, bitmap.height, 8, 2, 0, 0, 0)
            pixels = memoryview(bitmap.buffer).cast("B")
            compressor = zlib.compressobj(4)
            body = BytesIO()
            for y in range(bitmap.height):
                start = y * bitmap.stride
                body.write(compressor.compress(b"\x00"))
                body.write(
                    compressor.compress(pixels[start : start + bitmap.width * 3])
                )
            body.write(compressor.flush())
            return (
                b"\x89PNG\r\n\x1a\n"
                + chunk(b"IHDR", header)
                + chunk(b"IDAT", body.getvalue())
                + chunk(b"IEND", b"")
            )
        finally:
            bitmap.close()
            page.close()


def render(attachment):
    from pdfme import PDF

    stream = BytesIO()
    image = attachment.kind == "image"
    data = attachment.ledger.data()
    rows, summary = data["rows"], data["summary"]
    cap = 30 if image else 15
    width = 620
    pdf = PDF(margin=0)
    fonts = [pdf.fonts.get_font("Helvetica", mode) for mode in ("n", "b")]
    refs = [font.add_font(pdf.base).id for font in fonts]

    def rgb(color):
        return " ".join(f"{v / 255:.4f}" for v in bytes.fromhex(color[1:])) + " rg"

    def rect(x, y, w, h, color):
        pdf.page.add(f"{rgb(color)} {x} {height - y - h} {w} {h} re f\n")

    def label(x, y, value, size=10, bold=False, color="#142c3c", right=False, limit=0):
        font = fonts[int(bold)]
        value = str(value).replace("₹", "")
        value = "".join(
            c if c in font.widths and c.isprintable() else "?" for c in value
        )
        if limit and font.get_text_width(value) * size > limit:
            while value and font.get_text_width(value + "...") * size > limit:
                value = value[:-1]
            value += "..."
        if right:
            x -= font.get_text_width(value) * size
        # Hex strings keep all user text opaque to the PDF content stream.
        encoded = value.encode("cp1252", errors="replace").hex()
        pdf.page.add(
            f"BT {rgb(color)} /{font.ref} {size} Tf {x:.2f} {height - y} Td <{encoded}> Tj ET\n"
        )

    for start in range(0, len(rows), cap):
        page = rows[start : start + cap]
        bottom = 174 + 27 * len(page)
        height = bottom + 44 + (len(summary) - 4) * 23 if image else 850
        pdf.add_page(page_size=(width, height))
        for font, ref in zip(fonts, refs):
            pdf.page.add_font(font.ref, ref)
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
    pdf.output(stream)
    document = stream.getvalue()
    return _png(document) if image else document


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
