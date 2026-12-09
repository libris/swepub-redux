"""relatedItem host with a swepub:HostType genre (project, programme, grantAgreement, initiative, event, dataset)
end up in relatedTo, not isPartOf. Check downstream handling."""
import pytest

from pipeline.bibframesource import BibframeSource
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
          {related_items}
        </mods>
      </metadata>
    </record>
"""

JOURNAL = """
    <relatedItem type="host">
      <titleInfo><title>A journal</title></titleInfo>
      <identifier type="issn">0346-8755</identifier>
    </relatedItem>
"""


def host_type(genre, title, identifier=""):
    return f"""
    <relatedItem type="host">
      <genre>{genre}</genre>
      <titleInfo><title>{title}</title></titleInfo>
      {identifier}
    </relatedItem>
    """


def _convert(*related_items):
    return convert(RECORD.format(related_items="".join(related_items)))


@pytest.mark.parametrize("genre", ["project", "programme", "grantAgreement", "initiative", "event", "dataset"])
def test_publication_channel_ignores_host_type(genre):
    doc = _convert(host_type(genre, "Not a channel"), JOURNAL)
    assert BibframeSource(doc).publication_channel == "A journal"
    assert BibframeSource(_convert(host_type(genre, "Not a channel"))).publication_channel is None


@pytest.mark.parametrize("genre", ["project", "programme", "grantAgreement", "initiative", "event", "dataset"])
def test_legacy_drops_host_type(genre):
    # no identifiedBy on the publication, so relatedTo is not rebuilt from it
    doc = _convert(host_type(genre, "Not a host"), JOURNAL)
    assert not doc.get("identifiedBy")
    assert doc["relatedTo"]
    body = LegacyPublication(doc).body_with_required_legacy_search_fields
    assert all(r["@type"] == "Document" for r in body.get("relatedTo", []))
    assert [p["hasTitle"][0]["mainTitle"] for p in body["isPartOf"]] == ["A journal"]


def _merge(a, b):
    return PublicationMerger()._merge_related_to(Publication(a), Publication(b)).body["relatedTo"]


def test_merge_related_to_same_label():
    a = _convert(host_type("project", "A project"))
    b = _convert(host_type("project", "A PROJECT "), host_type("event", "An event"))
    merged = _merge(a, b)
    assert [(r["@type"], r["label"]) for r in merged] == [("Resource", "A project"), ("Resource", "An event")]


def test_merge_related_to_different_category_or_label():
    a = _convert(host_type("project", "A project"))
    b = _convert(host_type("programme", "A project"), host_type("project", "Another project"))
    assert len(_merge(a, b)) == 3


def test_merge_related_to_same_identifier():
    swecris = '<identifier type="swecris">2017-05336</identifier>'
    a = _convert(host_type("project", "A project", swecris))
    b = _convert(host_type("project", "Same project, other title", swecris))
    assert len(_merge(a, b)) == 1


def test_merge_related_to_dataset():
    doi = '<identifier type="doi">10.25678/000099</identifier>'
    a = _convert(host_type("dataset", "A dataset", doi))
    b = _convert(host_type("dataset", "A dataset (v2)", doi), host_type("dataset", "Another dataset"))
    merged = _merge(a, b)
    assert [r["hasTitle"][0]["mainTitle"] for r in merged] == ["A dataset", "Another dataset"]


def test_merge_related_to_only_in_candidate():
    a = _convert(JOURNAL)
    b = _convert(host_type("project", "A project"))
    assert [r["label"] for r in _merge(a, b)] == ["A project"]


def test_merge_related_to_none():
    a = _convert(JOURNAL)
    merged = PublicationMerger()._merge_related_to(Publication(a), Publication(_convert(JOURNAL)))
    assert "relatedTo" not in merged.body
