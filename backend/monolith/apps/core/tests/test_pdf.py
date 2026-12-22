"""Shared PDF safety checks for product proofs and bank documents."""

from __future__ import annotations

import logging
import random
import time
import zlib
from io import BytesIO
from unittest.mock import patch

import pytest
from pypdf import PdfWriter
from pypdf.generic import (
    ArrayObject,
    DictionaryObject,
    NameObject,
    NumberObject,
    StreamObject,
    TextStringObject,
)

from apps.core.pdf import ACTIVE_PDF_NAMES, validate_pdf


def _build_pdf(change=None, *, encrypt=None) -> bytes:
    writer = PdfWriter()
    page = writer.add_blank_page(200, 200)
    if change is not None:
        change(writer, page)
    if encrypt is not None:
        user_pw, owner_pw, algo = encrypt
        writer.encrypt(user_password=user_pw, owner_password=owner_pw, algorithm=algo)
    out = BytesIO()
    writer.write(out)
    return out.getvalue()


def _xref_pdf(objs: list[tuple[int, bytes]], *, root_id: int = 1) -> bytes:
    body = bytearray(b"%PDF-1.4\n")
    offs: dict[int, int] = {}
    max_id = max(i for i, _ in objs)
    for i, content in objs:
        offs[i] = len(body)
        body += f"{i} 0 obj\n".encode() + content + b"\nendobj\n"
    xref_off = len(body)
    body += f"xref\n0 {max_id + 1}\n0000000000 65535 f \n".encode()
    for i in range(1, max_id + 1):
        row = f"{offs[i]:010d} 00000 n \n" if i in offs else "0000000000 65535 f \n"
        body += row.encode()
    body += (
        f"trailer\n<< /Size {max_id + 1} /Root {root_id} 0 R >>\n"
        f"startxref\n{xref_off}\n%%EOF\n"
    ).encode()
    return bytes(body)


def _objstm_pdf(action_bytes: bytes, *, extra_stms: list[bytes] = ()) -> bytes:
    """Build a PDF 1.5 file referencing object 10 inside an /ObjStm."""
    body = bytearray(b"%PDF-1.5\n")
    offs: dict[int, int] = {}

    def add_obj(num: int, data: bytes) -> None:
        offs[num] = len(body)
        body.extend(f"{num} 0 obj\n".encode() + data + b"\nendobj\n")

    refs = " ".join(f"{11 + i} 0 R" for i in range(len(extra_stms)))
    extra_key = f" /Extra [{refs}]" if refs else ""
    add_obj(1, f"<< /Type /Catalog /Pages 2 0 R /OpenAction 10 0 R{extra_key} >>".encode())
    add_obj(2, b"<< /Type /Pages /Kids [3 0 R] /Count 1 >>")
    add_obj(3, b"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 100 100] >>")

    def add_objstm(stm_num: int, obj_num: int, payload: bytes) -> None:
        header = f"{obj_num} 0 ".encode()
        comp = zlib.compress(header + payload, level=9)
        add_obj(
            stm_num,
            (
                f"<< /Type /ObjStm /N 1 /First {len(header)} "
                f"/Filter /FlateDecode /Length {len(comp)} >>\nstream\n"
            ).encode()
            + comp
            + b"\nendstream",
        )

    add_objstm(4, 10, action_bytes)
    next_stm = 40  # Clear of the packed objects, which start at 11.
    for idx, payload in enumerate(extra_stms):
        add_objstm(next_stm, 11 + idx, payload)
        next_stm += 1

    size = max(10 + len(extra_stms), next_stm) + 1
    xref_off = len(body)
    offs[5] = xref_off
    entries = bytearray(b"\x00\x00\x00\x00\x00\xff\xff")
    objstm_map = {10: 4}
    for idx in range(len(extra_stms)):
        objstm_map[11 + idx] = 40 + idx
    for num in range(1, size):
        if num in objstm_map:
            entries += b"\x02" + objstm_map[num].to_bytes(4, "big") + b"\x00\x00"
        elif num in offs:
            entries += b"\x01" + offs[num].to_bytes(4, "big") + b"\x00\x00"
        else:
            entries += b"\x00\x00\x00\x00\x00\xff\xff"
    xcomp = zlib.compress(bytes(entries))
    body += (
        f"5 0 obj\n<< /Type /XRef /Size {size} /Root 1 0 R /W [1 4 2] "
        f"/Filter /FlateDecode /Length {len(xcomp)} >>\nstream\n"
    ).encode()
    body += xcomp + f"\nendstream\nendobj\nstartxref\n{xref_off}\n%%EOF\n".encode()
    return bytes(body)


def _signed_like_pdf() -> bytes:
    def sign(writer: PdfWriter, page) -> None:
        sig = writer._add_object(
            DictionaryObject(
                {
                    NameObject("/Type"): NameObject("/Annot"),
                    NameObject("/Subtype"): NameObject("/Widget"),
                    NameObject("/FT"): NameObject("/Sig"),
                    NameObject("/Rect"): ArrayObject([NumberObject(0)] * 4),
                    NameObject("/T"): TextStringObject("Signature1"),
                }
            )
        )
        page[NameObject("/Annots")] = ArrayObject([sig])
        writer._root_object[NameObject("/AcroForm")] = DictionaryObject(
            {
                NameObject("/Fields"): ArrayObject([sig]),
                NameObject("/SigFlags"): NumberObject(3),
            }
        )

    return _build_pdf(sign)


def _embed_action(
    writer: PdfWriter,
    page,
    position: str,
    action_name: str,
) -> None:
    if position == "indirect_s":
        s_value = writer._add_object(NameObject(action_name))
    elif position == "chained_indirect_s":
        target = writer._add_object(NameObject(action_name))
        s_value = writer._add_object(target)
    else:
        s_value = NameObject(action_name)
    action = DictionaryObject({NameObject("/S"): s_value})

    if position == "A":
        link = DictionaryObject(
            {
                NameObject("/Type"): NameObject("/Annot"),
                NameObject("/Subtype"): NameObject("/Link"),
                NameObject("/Rect"): ArrayObject([NumberObject(0)] * 4),
                NameObject("/A"): action,
            }
        )
        page[NameObject("/Annots")] = ArrayObject([link])
    elif position in ("OpenAction", "indirect_s", "chained_indirect_s"):
        writer._root_object[NameObject("/OpenAction")] = action
    elif position == "AA":
        page[NameObject("/AA")] = DictionaryObject({NameObject("/O"): action})
    elif position == "Names":
        writer._root_object[NameObject("/Names")] = DictionaryObject(
            {
                NameObject("/Dests"): DictionaryObject(
                    {NameObject("/Names"): ArrayObject([TextStringObject("x"), action])}
                )
            }
        )
    elif position == "indirect":
        writer._root_object[NameObject("/OpenAction")] = writer._add_object(action)
    else:
        raise AssertionError(position)


DANGEROUS_ACTIONS = (
    "/JavaScript",
    "/Launch",
    "/SubmitForm",
    "/ImportData",
    "/GoToR",
    "/GoToE",
    "/Rendition",
    "/Movie",
    "/Sound",
    "/RichMediaExecute",
    "/GoTo3DView",
)
POSITIONS = ("A", "OpenAction", "AA", "Names", "indirect", "indirect_s", "chained_indirect_s")


@pytest.mark.parametrize("strict", [True, False])
def test_plain_and_harmless_office_pdfs_are_accepted(strict):
    # Plain PDF
    validate_pdf(_build_pdf(), strict=strict)

    # /A as layout attribute dictionary (ISO 32000-1 14.7.6)
    def layout_attr(writer, _page):
        elem = DictionaryObject(
            {
                NameObject("/Type"): NameObject("/StructElem"),
                NameObject("/S"): NameObject("/P"),
                NameObject("/A"): DictionaryObject(
                    {NameObject("/O"): NameObject("/Layout"), NameObject("/TextAlign"): NameObject("/Start")}
                ),
            }
        )
        writer._root_object[NameObject("/StructTreeRoot")] = DictionaryObject(
            {NameObject("/Type"): NameObject("/StructTreeRoot"), NameObject("/K"): ArrayObject([elem])}
        )

    validate_pdf(_build_pdf(layout_attr), strict=strict)

    # /A as a font glyph name
    def glyph_a(_writer, page):
        page[NameObject("/Resources")] = DictionaryObject(
            {
                NameObject("/Font"): DictionaryObject(
                    {
                        NameObject("/F1"): DictionaryObject(
                            {
                                NameObject("/Type"): NameObject("/Font"),
                                NameObject("/Subtype"): NameObject("/Type1"),
                                NameObject("/BaseFont"): NameObject("/Helvetica"),
                                NameObject("/Encoding"): DictionaryObject(
                                    {
                                        NameObject("/Type"): NameObject("/Encoding"),
                                        NameObject("/Differences"): ArrayObject(
                                            [NumberObject(65), NameObject("/A"), NameObject("/B")]
                                        ),
                                    }
                                ),
                            }
                        )
                    }
                )
            }
        )

    validate_pdf(_build_pdf(glyph_a), strict=strict)

    # /URI web link annotation
    def uri_link(_writer, page):
        page[NameObject("/Annots")] = ArrayObject(
            [
                DictionaryObject(
                    {
                        NameObject("/Type"): NameObject("/Annot"),
                        NameObject("/Subtype"): NameObject("/Link"),
                        NameObject("/Rect"): ArrayObject([NumberObject(0)] * 4),
                        NameObject("/A"): DictionaryObject(
                            {
                                NameObject("/S"): NameObject("/URI"),
                                NameObject("/URI"): TextStringObject("https://example.com"),
                            }
                        ),
                    }
                )
            ]
        )

    validate_pdf(_build_pdf(uri_link), strict=strict)

    # /OpenAction to an in-document page (destination array and /S /GoTo)
    def open_dest(writer, page):
        writer._root_object[NameObject("/OpenAction")] = ArrayObject(
            [page.indirect_reference, NameObject("/Fit")]
        )

    def open_goto(writer, page):
        writer._root_object[NameObject("/OpenAction")] = DictionaryObject(
            {
                NameObject("/S"): NameObject("/GoTo"),
                NameObject("/D"): ArrayObject([page.indirect_reference, NameObject("/Fit")]),
            }
        )

    validate_pdf(_build_pdf(open_dest), strict=strict)
    validate_pdf(_build_pdf(open_goto), strict=strict)


def test_random_compressed_bytes_with_js_markers_accepted_and_8mb_is_fast():
    raw = (
        b"/js /javascript /launch /embeddedfile /openaction "
        + random.Random(7).randbytes(8 * 1024 * 1024 - 1024)
    )

    def image_stream(writer, page):
        stream = StreamObject()
        stream[NameObject("/Subtype")] = NameObject("/Image")
        stream[NameObject("/Filter")] = NameObject("/DCTDecode")
        stream._data = raw
        page[NameObject("/Resources")] = DictionaryObject(
            {NameObject("/XObject"): DictionaryObject({NameObject("/Im0"): writer._add_object(stream)})}
        )

    body = _build_pdf(image_stream)
    t0 = time.monotonic()
    validate_pdf(body, strict=False)
    elapsed = time.monotonic() - t0
    assert elapsed < 2.0, f"8 MB PDF took {elapsed:.2f}s"
    validate_pdf(body, strict=True)


def test_signed_acroform_accepted_for_bank_and_refused_for_proof():
    signed = _signed_like_pdf()
    validate_pdf(signed, strict=False)
    with pytest.raises(ValueError):
        validate_pdf(signed, strict=True)


@pytest.mark.parametrize("algo", ["RC4-128", "AES-128", "AES-256"])
def test_owner_only_encrypted_pdf_bank_accepted_proof_refused(algo):
    owner_only = _build_pdf(encrypt=("", "bank-owner-secret", algo))
    validate_pdf(owner_only, strict=False)
    with pytest.raises(ValueError):
        validate_pdf(owner_only, strict=True)


@pytest.mark.parametrize("strict", [True, False])
def test_user_password_and_encrypted_active_pdfs_are_refused(strict):
    user_pw = _build_pdf(encrypt=("user-secret", "owner-secret", "AES-256"))
    with pytest.raises(ValueError):
        validate_pdf(user_pw, strict=strict)

    def js(writer, _page):
        writer._root_object[NameObject("/OpenAction")] = DictionaryObject(
            {NameObject("/S"): NameObject("/JavaScript"), NameObject("/JS"): TextStringObject("1")}
        )

    owner_js = _build_pdf(js, encrypt=("", "owner-secret", "AES-256"))
    with pytest.raises(ValueError):
        validate_pdf(owner_js, strict=strict)


@pytest.mark.parametrize("action_name", DANGEROUS_ACTIONS)
@pytest.mark.parametrize("position", POSITIONS)
@pytest.mark.parametrize("strict", [True, False])
def test_dangerous_actions_refused_in_every_position(action_name, position, strict):
    body = _build_pdf(lambda w, p: _embed_action(w, p, position, action_name))
    with pytest.raises(ValueError):
        validate_pdf(body, strict=strict)


@pytest.mark.parametrize("action_name", DANGEROUS_ACTIONS)
@pytest.mark.parametrize("strict", [True, False])
def test_dangerous_actions_refused_inside_object_stream(action_name, strict):
    body = _objstm_pdf(f"<< /S {action_name} >>".encode())
    with pytest.raises(ValueError):
        validate_pdf(body, strict=strict)


@pytest.mark.parametrize(
    "name", sorted(ACTIVE_PDF_NAMES - set(DANGEROUS_ACTIONS))
)
@pytest.mark.parametrize("strict", [True, False])
def test_other_active_and_embedded_names_are_refused(name, strict):
    body = _build_pdf(lambda w, _p: w._root_object.__setitem__(NameObject(name), NameObject("/X")))
    with pytest.raises(ValueError):
        validate_pdf(body, strict=strict)


@pytest.mark.parametrize("strict", [True, False])
def test_hex_escaped_forbidden_name_is_refused(strict):
    body = _xref_pdf(
        [
            (1, b"<< /Type /Catalog /Pages 2 0 R /OpenAction << /S /#4aavaScript >> >>"),
            (2, b"<< /Type /Pages /Kids [3 0 R] /Count 1 >>"),
            (3, b"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 100 100] >>"),
        ]
    )
    with pytest.raises(ValueError):
        validate_pdf(body, strict=strict)


def test_zero_pages_and_non_strict_eof():
    empty = _build_pdf()
    empty_writer = PdfWriter()
    out = BytesIO()
    empty_writer.write(out)
    for strict in (True, False):
        with pytest.raises(ValueError):
            validate_pdf(out.getvalue(), strict=strict)

    sloppy = empty.rstrip(b"\r\n")[:-5] + b" %%EOF"
    validate_pdf(sloppy, strict=False)
    with pytest.raises(ValueError):
        validate_pdf(sloppy, strict=True)


def test_hostile_pdfs_fail_fast_without_hanging():
    # Deeply nested arrays
    nested = _xref_pdf(
        [
            (1, b"<< /Type /Catalog /Pages 2 0 R /X 4 0 R >>"),
            (2, b"<< /Type /Pages /Kids [3 0 R] /Count 1 >>"),
            (3, b"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 100 100] >>"),
            (4, b"[" * 2000 + b"]" * 2000),
        ]
    )
    # Cyclic dict
    cyclic_dict = _xref_pdf(
        [
            (1, b"<< /Type /Catalog /Pages 2 0 R /Self 1 0 R >>"),
            (2, b"<< /Type /Pages /Kids [3 0 R] /Count 1 /Cycle 2 0 R >>"),
            (3, b"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 100 100] >>"),
        ]
    )
    # Cyclic indirect ref chain
    cyclic_chain = _xref_pdf(
        [
            (1, b"<< /Type /Catalog /Pages 2 0 R /X 4 0 R >>"),
            (2, b"<< /Type /Pages /Kids [3 0 R] /Count 1 >>"),
            (3, b"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 100 100] >>"),
            (4, b"5 0 R"),
            (5, b"4 0 R"),
        ]
    )
    # Deep page tree (depth 80 > 64)
    deep_pages = [(1, b"<< /Type /Catalog /Pages 2 0 R >>")]
    for i in range(2, 82):
        parent = f"/Parent {i - 1} 0 R" if i > 2 else ""
        deep_pages.append((i, f"<< /Type /Pages {parent} /Kids [{i + 1} 0 R] /Count 1 >>".encode()))
    deep_pages.append((82, b"<< /Type /Page /Parent 81 0 R /MediaBox [0 0 100 100] >>"))
    # Cyclic page tree
    cyclic_pages = _xref_pdf(
        [
            (1, b"<< /Type /Catalog /Pages 2 0 R >>"),
            (2, b"<< /Type /Pages /Kids [3 0 R] /Count 1 >>"),
            (3, b"<< /Type /Pages /Parent 2 0 R /Kids [2 0 R] /Count 1 >>"),
        ]
    )
    # DAG page tree (2^20 virtual pages)
    dag_pages = [(1, b"<< /Type /Catalog /Pages 2 0 R >>")]
    for i in range(2, 22):
        parent = f"/Parent {i - 1} 0 R" if i > 2 else ""
        dag_pages.append(
            (i, f"<< /Type /Pages {parent} /Kids [{i + 1} 0 R {i + 1} 0 R] /Count {2 ** (22 - i)} >>".encode())
        )
    dag_pages.append((22, b"<< /Type /Page /Parent 21 0 R /MediaBox [0 0 100 100] >>"))
    # Single ObjStm decompression bomb (50 MB spaces)
    single_bomb = _objstm_pdf(b" " * (50 * 1024 * 1024) + b"<< /S /GoTo >>")
    # Multi-ObjStm bomb (6 * 7 MB = 42 MB > 32 MB total limit)
    multi_bomb = _objstm_pdf(
        b"<< /S /GoTo >>",
        extra_stms=[b"(" + b"A" * (7 * 1024 * 1024) + b")" for _ in range(6)],
    )
    # 8 MB PDF with 100 dangling indirect refs in non-strict mode
    padding = random.Random(1).randbytes(8 * 1024 * 1024 - 2048)
    dangling = b" ".join(f"{1000 + i} 0 R".encode() for i in range(100))
    dangling_pdf = _xref_pdf(
        [
            (1, b"<< /Type /Catalog /Pages 2 0 R /D [" + dangling + b"] >>"),
            (2, b"<< /Type /Pages /Kids [3 0 R] /Count 1 >>"),
            (3, b"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 100 100] >>"),
            (4, f"<< /Length {len(padding)} >>\nstream\n".encode() + padding + b"\nendstream"),
        ]
    )

    # Cyclic dict is benign and completes immediately.
    validate_pdf(cyclic_dict, strict=False)
    for label, payload in (
        ("nested", nested),
        ("cyclic_chain", cyclic_chain),
        ("deep_pages", _xref_pdf(deep_pages)),
        ("cyclic_pages", cyclic_pages),
        ("dag_pages", _xref_pdf(dag_pages)),
        ("single_bomb", single_bomb),
        ("multi_bomb", multi_bomb),
        ("dangling_pdf", dangling_pdf),
    ):
        t0 = time.monotonic()
        with pytest.raises(Exception):
            validate_pdf(payload, strict=False)
        elapsed = time.monotonic() - t0
        assert elapsed < 10.0, f"{label} took {elapsed:.2f}s"


def test_pypdf_warnings_are_silenced(caplog):
    marker = "PRIVATE-BANK-PDF-MARKER-99"

    def fail_with_logs(*args, **kwargs):
        logging.getLogger("pypdf._reader").warning("raw: %s", marker)
        raise ValueError(marker)

    with (
        patch("apps.core.pdf.PdfReader", side_effect=fail_with_logs),
        caplog.at_level(logging.WARNING),
    ):
        with pytest.raises(ValueError):
            validate_pdf(_build_pdf(), strict=False)
    assert marker not in caplog.text
