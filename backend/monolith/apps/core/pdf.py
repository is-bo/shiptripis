"""Shared PDF safety checks for uploaded product proofs and bank documents."""

from __future__ import annotations

import logging
import re
from io import BytesIO

from django.views.decorators.debug import sensitive_variables
from pypdf import PasswordType, PdfReader, apply_configuration
from pypdf.generic import IndirectObject, NameObject, StreamObject

# pypdf warnings and errors can embed raw PDF bytes; keep them out of logs.
logging.getLogger("pypdf").setLevel(logging.CRITICAL + 1)

_PDF_HEADER = re.compile(rb"%PDF-(?:1\.[0-7]|2\.0)(?:\r\n|\r|\n)")

# Active, embedded, script, launch, remote/embedded go-to, form submit/import,
# associated-file, media, 3D, XFA and portfolio names. /A, /OpenAction,
# /Action and /URI are allowed on their own (layout attributes, glyph names,
# in-document openings, web links); dangerous actions are caught by their /S
# value anywhere reachable, including behind indirect refs and object streams.
ACTIVE_PDF_NAMES = frozenset(
    {
        "/3D",
        "/3DView",
        "/AA",
        "/AF",
        "/Collection",
        "/EF",
        "/EmbeddedFile",
        "/EmbeddedFiles",
        "/FileAttachment",
        "/Filespec",
        "/GoTo3DView",
        "/GoToE",
        "/GoToR",
        "/ImportData",
        "/JS",
        "/JavaScript",
        "/Launch",
        "/Movie",
        "/Rendition",
        "/RichMedia",
        "/RichMediaExecute",
        "/Screen",
        "/Sound",
        "/SubmitForm",
        "/XFA",
    }
)
# Product proofs additionally refuse forms (including signature widgets) and
# encryption; bank documents accept signed PDFs and owner-only encryption.
PROOF_PDF_NAMES = ACTIVE_PDF_NAMES | frozenset({"/AcroForm", "/Encrypt", "/Widget"})

_MAX_PDF_OBJECTS = 250_000
_MAX_UNINDEXED_REFS = 16
_MAX_OBJSTM_TOTAL_BYTES = 32 * 1024 * 1024
_PDF_LIMITS = {
    "maximum_declared_stream_length": 16 * 1024 * 1024,
    "array_based_stream_maximum_output_length": 8 * 1024 * 1024,
    "array_maximum_element_count": 20_000,
    "dictionary_maximum_element_count": 20_000,
    "jbig2_maximum_output_length": 8 * 1024 * 1024,
    "lzw_maximum_output_length": 8 * 1024 * 1024,
    "run_length_maximum_output_length": 8 * 1024 * 1024,
    "zlib_maximum_output_length": 8 * 1024 * 1024,
    "zlib_maximum_recovery_input_length": 2 * 1024 * 1024,
    "brotli_maximum_output_length": 8 * 1024 * 1024,
    "stream_decoding_work_maximum_length": 16 * 1024 * 1024,
    "page_tree_maximum_entries": 10_000,
    "page_tree_maximum_depth": 64,
    "page_tree_maximum_page_entries": 200_000,
}


def _is_indexed(reader: PdfReader, ref: tuple[int, int]) -> bool:
    idnum, generation = ref
    return (
        idnum in reader.xref.get(generation, ())
        or (generation == 0 and idnum in reader.xref_objStm)
        or (generation, idnum) in reader.resolved_objects
    )


@sensitive_variables()
def _assert_passive_pdf_objects(
    root,
    forbidden: frozenset[str] = PROOF_PDF_NAMES,
    *,
    reader: PdfReader | None = None,
) -> None:
    stack = [root]
    seen: set[int] = set()
    seen_refs: set[tuple[int, int]] = set()
    seen_objstms: set[int] = set()
    objstm_bytes = 0
    unindexed = 0
    visited = 0
    while stack:
        visited += 1
        if visited > _MAX_PDF_OBJECTS:
            raise ValueError("PDF has too many objects.")
        obj = stack.pop()
        while isinstance(obj, IndirectObject):
            ref = (obj.idnum, obj.generation)
            if ref in seen_refs:
                obj = None
                break
            seen_refs.add(ref)
            if reader is not None and obj.pdf is reader:
                if ref[1] == 0 and ref[0] in reader.xref_objStm:
                    stmnum = reader.xref_objStm[ref[0]][0]
                    if stmnum not in seen_objstms:
                        seen_objstms.add(stmnum)
                        if not _is_indexed(reader, (stmnum, 0)):
                            unindexed += 1
                            if unindexed > _MAX_UNINDEXED_REFS:
                                raise ValueError("PDF has too many unindexed references.")
                        stm_obj = IndirectObject(stmnum, 0, reader).get_object()
                        if isinstance(stm_obj, StreamObject):
                            objstm_bytes += len(stm_obj.get_data())
                            if objstm_bytes > _MAX_OBJSTM_TOTAL_BYTES:
                                raise ValueError("PDF object streams are too large.")
                elif not _is_indexed(reader, ref):
                    unindexed += 1
                    if unindexed > _MAX_UNINDEXED_REFS:
                        raise ValueError("PDF has too many unindexed references.")
            obj = obj.get_object()
        if isinstance(obj, NameObject):
            if obj in forbidden:
                raise ValueError("PDF uses an active or embedded feature.")
            continue
        if isinstance(obj, dict):
            if id(obj) in seen:
                continue
            seen.add(id(obj))
            for key, value in obj.items():
                if key in forbidden:
                    raise ValueError("PDF uses an active or embedded feature.")
                stack.append(value)
        elif isinstance(obj, list):
            if id(obj) in seen:
                continue
            seen.add(id(obj))
            stack.extend(obj)


@sensitive_variables()
def validate_pdf(body: bytes, *, strict: bool) -> None:
    """Validate a PDF before storing it.

    strict=True (product proofs): strict header/EOF and parser, refuses forms
    and encryption. strict=False (bank documents): non-strict parser, allows
    signed PDFs and owner-restricted encryption decryptable with "".
    """
    if strict:
        if _PDF_HEADER.match(body) is None:
            raise ValueError("Invalid PDF header.")
        tail = body.rstrip(b" \t\r\n\f")
        if not tail.endswith(b"%%EOF") or (
            len(tail) > 5 and tail[-6] not in b"\r\n"
        ):
            raise ValueError("Invalid PDF end marker.")
        forbidden = PROOF_PDF_NAMES
    else:
        if len(body) < 16 or not body.startswith(b"%PDF-"):
            raise ValueError("Invalid PDF header.")
        forbidden = ACTIVE_PDF_NAMES

    with apply_configuration(**_PDF_LIMITS):
        reader = PdfReader(
            BytesIO(body),
            strict=strict,
            root_object_recovery_limit=1_000,
            xref_stream_maximum_entries=100_000,
        )
        if reader.is_encrypted or "/Encrypt" in reader.trailer:
            if strict:
                raise ValueError("Encrypted PDFs are not accepted.")
            if reader.decrypt("") == PasswordType.NOT_DECRYPTED:
                raise ValueError("Password-protected PDFs are not accepted.")
        _assert_passive_pdf_objects(reader.trailer, forbidden, reader=reader)
        if len(reader.pages) == 0:
            raise ValueError("PDF has no pages.")
