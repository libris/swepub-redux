"""Funders (mods:name with role fnd) are mapped to swepub:funder, not contribution. Check downstream handling."""
from pipeline.convert import convert
from pipeline.legacy_publication import Publication as LegacyPublication
from pipeline.publication import Publication
from pipeline.publicationmerger import PublicationMerger

RECORD = """
    <record xmlns="http://www.openarchives.org/OAI/2.0/">
      <header><identifier>oai:example:1</identifier></header>
      <metadata>
        <mods xmlns="http://www.loc.gov/mods/v3" version="3.2">
          <titleInfo><title>A title</title></titleInfo>
          <genre authority="svep" type="publicationType">art</genre>
          {names}
        </mods>
      </metadata>
    </record>
"""


def funder(name, extra=""):
    return f"""
      <name type="corporate">
        {name}
        {extra}
        <role><roleTerm type="code" authority="marcrelator">fnd</roleTerm></role>
      </name>
    """


def funding_only_host(name):
    return f"""<relatedItem type="host">{funder(name)}</relatedItem>"""


def _convert(*names):
    return convert(RECORD.format(names="".join(names)))


def _merge(a, b):
    return PublicationMerger()._merge_funders(Publication(a), Publication(b)).body


def test_funder_on_record_and_from_funding_only_host():
    doc = _convert(funder("<namePart>Formas</namePart>"), funding_only_host("<namePart>Vinnova</namePart>"))
    assert doc["swepub:funder"] == [
        {"@type": "Organization", "name": "Formas"},
        {"@type": "Organization", "name": "Vinnova"},
    ]
    assert doc["instanceOf"]["contribution"] == []


def test_merge_funders():
    a = _convert(funder("<namePart>Formas</namePart>"))
    b = _convert(
        funder("<namePart>FORMAS </namePart>"),
        funder('<namePart lang="swe">Vetenskapsrådet</namePart><namePart>Swedish Research Council</namePart>'),
    )
    c = _convert(funder("<namePart>Vetenskapsrådet</namePart>"))
    merged = _merge(_merge(a, b), c)
    assert merged["swepub:funder"] == [
        {"@type": "Organization", "name": "Formas"},
        {"@type": "Organization", "name": "Swedish Research Council", "nameByLang": {"sv": "Vetenskapsrådet"}},
    ]


def test_merge_funders_same_identifier():
    fundref = '<nameIdentifier type="fundref">501100001862</nameIdentifier>'
    a = _convert(funder("<namePart>VR</namePart>", fundref))
    b = _convert(funder("<namePart>Swedish Research Council</namePart>", fundref))
    assert [f["name"] for f in _merge(a, b)["swepub:funder"]] == ["VR"]


def test_merge_funders_only_in_candidate():
    a = _convert()
    b = _convert(funder("<namePart>Formas</namePart>"))
    assert _merge(a, b)["swepub:funder"] == [{"@type": "Organization", "name": "Formas"}]


def test_merge_no_funders():
    assert "swepub:funder" not in _merge(_convert(), _convert())


def test_legacy_drops_funders():
    doc = _convert(funder("<namePart>Formas</namePart>"))
    body = LegacyPublication(doc).body_with_required_legacy_search_fields
    assert "swepub:funder" not in body
    assert all(
        r.get("code") != "fnd"
        for c in body["instanceOf"].get("contribution", [])
        for r in c.get("role", [])
    )


def test_merge_funders_merges_affiliations():
    a = _convert(funder("<namePart>VR</namePart>", "<affiliation>Stockholm</affiliation>"))
    b = _convert(
        funder("<namePart>VR</namePart>", "<affiliation>Stockholm</affiliation><affiliation>Sweden</affiliation>")
    )
    assert _merge(a, b)["swepub:funder"] == [
        {
            "@type": "Organization",
            "name": "VR",
            "hasAffiliation": [
                {"@type": "Organization", "name": "Stockholm"},
                {"@type": "Organization", "name": "Sweden"},
            ],
        }
    ]
