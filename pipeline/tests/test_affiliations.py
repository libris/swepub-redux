"""See also tests/auditors/test_modsfixer.py (clean_affiliations) and tests/deduplicator/test_merger.py (merge_affiliations)."""
import copy
import unicodedata

import pytest

from pipeline.affiliations import clean_affiliations, merge_affiliations


def _kb_liu(lang, name, **extra):
    return {
        "@type": "Organization",
        "nameByLang": {lang: name},
        "identifiedBy": [{"@type": "URI", "value": "liu.se", "source": {"@type": "Source", "code": "kb.se"}}],
        **extra,
    }


def test_merge_affiliations_does_not_modify_its_input():
    geriatrik = {
        "@type": "Organization",
        "nameByLang": {"sv": "Geriatrik"},
        "identifiedBy": [{"@type": "Local", "value": "G1", "source": {"@type": "Source", "code": "liu.se"}}],
        "isPartOf": [_kb_liu("sv", "Linköpings universitet")],
    }
    affiliations = [geriatrik, {"@type": "Organization", "name": "Geriatrik"}]
    others = [
        dict(geriatrik, nameByLang={"en": "Geriatrics"}, isPartOf=[_kb_liu("en", "Linköping University")]),
        _kb_liu("en", "Linköping University"),
    ]
    originals = copy.deepcopy((affiliations, others))
    merge_affiliations(affiliations, others)
    assert (affiliations, others) == originals


def test_names_are_compared_ignoring_unicode_normalization_form():
    decomposed = unicodedata.normalize("NFD", "Linköpings universitet")
    assert clean_affiliations(
        [_kb_liu("sv", "Linköpings universitet"), {"@type": "Organization", "name": decomposed}]
    ) == [_kb_liu("sv", "Linköpings universitet")]


def test_freetext_collaboration_is_not_dropped_for_an_organization_with_the_same_name():
    collaboration = {"@type": "Collaboration", "name": "Linköpings universitet"}
    assert clean_affiliations([_kb_liu("sv", "Linköpings universitet"), collaboration]) == [
        _kb_liu("sv", "Linköpings universitet"),
        collaboration,
    ]


def test_freetext_with_parent_organizations_is_not_dropped():
    # Dropping it would drop its parents too
    with_parent = {
        "@type": "Organization",
        "name": "Linköpings universitet",
        "isPartOf": [{"@type": "Organization", "name": "Something else"}],
    }
    assert len(clean_affiliations([_kb_liu("sv", "Linköpings universitet"), with_parent])) == 2


def _freetext(name):
    return {"@type": "Organization", "name": name}


@pytest.mark.parametrize(
    "name, other_name",
    [
        ("Linköpings universitet", "Linköping University"),
        ("Umeå universitet", "Umea universitet"),
        ("Karolinska Institutet", "Karolinska institutet (KI)"),
        ("Dept. of Medicine", "Dept of Medicine"),
        ("Geriatrik", "Linköpings universitet, Geriatrik"),
    ],
)
def test_merge_affiliations_merges_freetext_with_similar_names_keeping_the_longer_name(name, other_name):
    assert merge_affiliations([_freetext(name)], [_freetext(other_name)]) == [_freetext(max(name, other_name, key=len))]


@pytest.mark.parametrize(
    "name, other_name",
    [
        # Short words (acronyms, numbers) must be equal
        ("KI", "KTH"),
        ("SLU", "LiU"),
        ("Sektion 1", "Sektion 3"),
        ("Division IV", "Division VI"),
        ("SP", "Blekinge Institute of Technology"),
        # Longer ones may only differ a little
        ("Umeå universitet", "Luleå tekniska universitet"),
        ("Lund University", "Department of Nutrition and Food Sciences, Utah State University"),
    ],
)
def test_merge_affiliations_keeps_freetext_with_different_names(name, other_name):
    assert merge_affiliations([_freetext(name)], [_freetext(other_name)]) == [_freetext(name), _freetext(other_name)]


def _kb_chalmers():
    return {
        "@type": "Organization",
        "nameByLang": {"sv": "Chalmers tekniska högskola", "en": "Chalmers University of Technology"},
        "identifiedBy": [{"@type": "URI", "value": "chalmers.se", "source": {"@type": "Source", "code": "kb.se"}}],
    }


@pytest.mark.parametrize("name", ["Chalmers", "Chalmers University", "chalmers tekniska hogskola"])
def test_freetext_that_adds_nothing_to_an_identified_organization_is_dropped(name):
    assert merge_affiliations([_freetext(name)], [_kb_chalmers()]) == [_kb_chalmers()]
    assert merge_affiliations([_kb_chalmers()], [_freetext(name)]) == [_kb_chalmers()]
    assert clean_affiliations([_freetext(name), _kb_chalmers()]) == [_kb_chalmers()]


def test_freetext_naming_a_parent_of_an_identified_organization_is_dropped():
    geriatrik = {
        "@type": "Organization",
        "nameByLang": {"sv": "Geriatrik"},
        "identifiedBy": [{"@type": "Local", "value": "G1", "source": {"@type": "Source", "code": "liu.se"}}],
        "isPartOf": [_kb_liu("en", "Linköping University")],
    }
    assert merge_affiliations([geriatrik], [_freetext("Linkoping University")]) == [geriatrik]


@pytest.mark.parametrize(
    "name",
    [
        "Chalmers Univ Technol, Dept Elect Engn, Gothenburg, Sweden",
        "Ericsson AB; Chalmers tekniska högskola",
        "Chalmers Industriteknik",
    ],
)
def test_freetext_that_adds_something_to_an_identified_organization_is_kept(name):
    assert merge_affiliations([_freetext(name)], [_kb_chalmers()]) == [_freetext(name), _kb_chalmers()]
    assert merge_affiliations([_kb_chalmers()], [_freetext(name)]) == [_kb_chalmers(), _freetext(name)]


def test_freetext_is_kept_even_if_an_identified_organization_without_language_is_part_of_its_name():
    # An identified organization's name being part of the free text doesn't make them the same
    liu = {
        "@type": "Organization",
        "name": "Linköpings universitet",
        "identifiedBy": [{"@type": "URI", "value": "liu.se", "source": {"@type": "Source", "code": "kb.se"}}],
    }
    freetext = _freetext("Ericsson AB; Linköpings universitet")
    assert merge_affiliations([liu], [freetext]) == [liu, freetext]


def _uu_konstvetenskap():
    # As in oai:DiVA.org:uu-173896
    return {
        "@type": "Organization",
        "nameByLang": {"sv": "Konstvetenskapliga institutionen"},
        "identifiedBy": [
            {"@type": "Local", "value": "Konstvetenskapliga institutionen", "source": {"@type": "Source", "code": "uu.se"}}
        ],
        "isPartOf": [
            {
                "@type": "Organization",
                "nameByLang": {"sv": "Uppsala universitet"},
                "identifiedBy": [{"@type": "URI", "value": "uu.se", "source": {"@type": "Source", "code": "kb.se"}}],
            }
        ],
    }


@pytest.mark.parametrize(
    "name",
    [
        "Uppsala universitet, Konstvetenskapliga institutionen",  # as in oai:DiVA.org:sh-18416
        "Konstvetenskapliga institutionen, Uppsala universitet",
        "Uppsala universitet; Konstvetenskapliga institutionen; Uppsala",
    ],
)
def test_freetext_with_only_words_of_an_identified_organization_and_its_parents_is_dropped(name):
    assert merge_affiliations([_uu_konstvetenskap()], [_freetext(name)]) == [_uu_konstvetenskap()]
    assert merge_affiliations([_freetext(name)], [_uu_konstvetenskap()]) == [_uu_konstvetenskap()]
    assert clean_affiliations([_freetext(name), _uu_konstvetenskap()]) == [_uu_konstvetenskap()]


@pytest.mark.parametrize(
    "name",
    [
        "Uppsala universitet, Institutionen för musikvetenskap",
        "Region Uppsala, Konstvetenskapliga institutionen",
    ],
)
def test_freetext_with_other_words_than_an_identified_organization_and_its_parents_is_kept(name):
    assert merge_affiliations([_uu_konstvetenskap()], [_freetext(name)]) == [_uu_konstvetenskap(), _freetext(name)]

