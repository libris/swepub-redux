import json

from pipeline.libris import clean
from pipeline.util import SSIF_BASE


def _term(code, broader=None, **extra):
    term = {
        "@id": f"{SSIF_BASE}{code}",
        "@type": "Classification",
        "inScheme": {"@id": SSIF_BASE.rstrip("/")},
        "code": code,
        "prefLabelByLang": {"sv": f"sv {code}", "en": f"en {code}"},
        **extra,
    }
    if broader:
        term["broader"] = broader
    return term


def test_clean_replaces_ssif_definitions_with_links_for_all_levels():
    top = _term("1")
    mid = _term("106", broader=top)
    record = {
        "@context": "whatever",
        "instanceOf": {
            "classification": [
                _term("10616", broader=mid),
                _term("10615", broader=_term("106", broader=_term("1"))),
                _term("203", broader=_term("2"),
                      **{"@annotation": {"assigner": {"@id": "https://id.kb.se/generator/swepub-classifier"}}}),
                {"@type": "Classification", "code": "xyz", "prefLabel": "Not SSIF"},
            ]
        },
    }

    cleaned = json.loads(clean("oai:test:1", json.dumps(record)))

    assert "@context" not in cleaned
    assert cleaned["@id"] == "https://swepub.kb.se/bib/swepub:oai:test:1"
    assert cleaned["instanceOf"]["classification"] == [
        {"@id": f"{SSIF_BASE}10616"},
        {"@id": f"{SSIF_BASE}106"},
        {"@id": f"{SSIF_BASE}1"},
        {"@id": f"{SSIF_BASE}10615"},
        {"@id": f"{SSIF_BASE}203"},
        {"@id": f"{SSIF_BASE}2"},
        {"@type": "Classification", "code": "xyz", "prefLabel": "Not SSIF"},
    ]


def test_clean_without_classification():
    record = {"instanceOf": {"@type": "Text"}}
    cleaned = json.loads(clean("x", json.dumps(record)))
    assert "classification" not in cleaned["instanceOf"]


OA_GRATIS = "https://id.kb.se/policy/oa/gratis"


def _clean(record):
    return json.loads(clean("x", json.dumps(record)))


def _free_document(note="free"):
    return {"@type": "Document", "uri": ["http://example.org/fulltext.pdf"],
            "hasNote": [{"@type": "Note", "label": note}]}


def test_clean_stamps_open_access_from_free_document_note():
    cleaned = _clean({"electronicLocator": [_free_document()]})
    assert cleaned["usageAndAccessPolicy"] == [{"@id": OA_GRATIS}]


def test_clean_stamps_open_access_from_media_object_and_keeps_policies():
    other = {"@type": "AccessPolicy", "label": "some licence text"}
    record = {
        "usageAndAccessPolicy": [other],
        "electronicLocator": [{"@type": "MediaObject", "uri": "http://example.org/oa",
                               "usageAndAccessPolicy": [{"@id": OA_GRATIS}]}],
    }
    cleaned = _clean(record)
    assert cleaned["usageAndAccessPolicy"] == [other, {"@id": OA_GRATIS}]


def test_clean_does_not_duplicate_existing_oa_gratis():
    cleaned = _clean({"usageAndAccessPolicy": [{"@id": OA_GRATIS}]})
    assert cleaned["usageAndAccessPolicy"] == [{"@id": OA_GRATIS}]


def test_clean_does_not_stamp_record_without_oa_signal():
    cleaned = _clean({"instanceOf": {"@type": "Text"}})
    assert "usageAndAccessPolicy" not in cleaned


def test_clean_does_not_stamp_embargoed_record():
    record = {"usageAndAccessPolicy": [{"@type": "Embargo"}],
              "electronicLocator": [_free_document()]}
    cleaned = _clean(record)
    assert cleaned["usageAndAccessPolicy"] == [{"@type": "Embargo"}]


def test_clean_does_not_stamp_future_free_date():
    cleaned = _clean({"electronicLocator": [_free_document("free/2999-01-01")]})
    assert "usageAndAccessPolicy" not in cleaned


def test_clean_removes_swedish_list_categories():
    output_type = {"@id": "https://id.kb.se/term/swepub/output/publication/journal-article"}
    cleaned = _clean({"instanceOf": {"category": [
        {"@id": "https://id.kb.se/term/swepub/swedishlist/peer-reviewed"},
        output_type,
        {"@id": "https://id.kb.se/term/swepub/swedishlist/non-peer-reviewed"},
    ]}})
    assert cleaned["instanceOf"]["category"] == [output_type]
