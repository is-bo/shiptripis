"""No text a person can read uses 'deposit' (or its equivalents) or old brand names."""

from __future__ import annotations

import json
import re
from pathlib import Path
from types import SimpleNamespace

import pytest
from django.apps import apps

from apps.finance.models import PaymentOrder
from apps.finance.services import _checkout_description

REPO_ROOT = Path(__file__).resolve().parents[5]
MONOLITH_ROOT = Path(__file__).resolve().parents[3]

FORBIDDEN = re.compile(r"(?<!\w)(?:deposits?|dépôts?|acomptes?|(?:ال)?عربون|waçla|wacla)(?!\w)", re.IGNORECASE)

_STRIP_BLOCKS = re.compile(
    r"(?is)"
    r"<!--.*?-->"
    r"|\{%-?\s*comment\b.*?-%\}.*?\{%-?\s*endcomment\s*-?%\}"
    r"|\{#.*?#\}"
    r"|<script\b[^>]*>.*?</script>"
    r"|<style\b[^>]*>.*?</style>"
)
_STRIP_TAGS = re.compile(r"(?s)\{%.*?%\}|\{\{.*?\}\}|<[^>]+>")


def _visible_text(markup: str) -> str:
    return _STRIP_TAGS.sub(" ", _STRIP_BLOCKS.sub(" ", markup))


def _po_msgstrs(path: Path) -> list[str]:
    entries: list[str] = []
    collecting = False
    buf: list[str] = []
    for raw in path.read_text(encoding="utf-8").splitlines():
        line = raw.strip()
        if line.startswith("msgstr"):
            if collecting:
                entries.append("".join(buf))
            collecting = True
            buf = [json.loads(line.split(None, 1)[1])]
        elif collecting and line.startswith('"'):
            buf.append(json.loads(line))
        elif collecting:
            entries.append("".join(buf))
            collecting = False
            buf = []
    if collecting:
        entries.append("".join(buf))
    return entries


def _hits(text: str) -> list[str]:
    return [m.group(0) for m in FORBIDDEN.finditer(text)]


def test_mobile_arb_values():
    l10n = REPO_ROOT / "mobile" / "lib" / "l10n"
    if not l10n.is_dir():
        pytest.skip("mobile folder is not present in this environment")
    paths = sorted(l10n.glob("app_*.arb"))
    assert len(paths) == 3
    found = []
    for path in paths:
        data = json.loads(path.read_text(encoding="utf-8"))
        for key, value in data.items():
            if key.startswith("@") or not isinstance(value, str):
                continue
            for word in _hits(value):
                found.append(f"{path.name}:{key}: {word!r}")
    assert not found, "\n".join(found)


def test_templates_visible_text():
    templates = MONOLITH_ROOT / "templates"
    found = []
    for path in sorted(templates.rglob("*.html")):
        for word in _hits(_visible_text(path.read_text(encoding="utf-8"))):
            found.append(f"{path.relative_to(MONOLITH_ROOT)}: {word!r}")
    assert not found, "\n".join(found)


def test_locale_po_msgstrs():
    locale = MONOLITH_ROOT / "locale"
    paths = sorted(locale.glob("*/LC_MESSAGES/*.po"))
    assert paths
    found = []
    for path in paths:
        for text in _po_msgstrs(path):
            for word in _hits(text):
                found.append(f"{path.relative_to(MONOLITH_ROOT)}: {word!r} in {text!r}")
    assert not found, "\n".join(found)


def test_web_html_visible_text():
    web = REPO_ROOT / "web"
    if not web.is_dir():
        pytest.skip("web folder is not present in this environment")
    paths = sorted(web.glob("*.html"))
    assert paths
    found = []
    for path in paths:
        for word in _hits(_visible_text(path.read_text(encoding="utf-8"))):
            found.append(f"{path.name}: {word!r}")
    assert not found, "\n".join(found)


def test_checkout_description_labels():
    expected = {
        PaymentOrder.Purpose.POSTING_DEPOSIT: "Wassla delivery",
        PaymentOrder.Purpose.DEAL_BALANCE: "Wassla delivery",
        PaymentOrder.Purpose.BOOST: "Wassla delivery, extra reward",
        "other": "Wassla payment",
    }
    for purpose, label in expected.items():
        actual = _checkout_description(SimpleNamespace(purpose=purpose))
        assert actual == label
        assert not _hits(actual), (purpose, actual)


def test_finance_model_choice_labels():
    found = []
    for model in apps.get_app_config("finance").get_models():
        for field in model._meta.get_fields():
            flatchoices = getattr(field, "flatchoices", None)
            if not flatchoices:
                continue
            for value, label in flatchoices:
                text = str(label)
                for word in _hits(text):
                    found.append(f"{model.__name__}.{field.name}[{value!r}]={text!r}: {word!r}")
    assert not found, "\n".join(found)
