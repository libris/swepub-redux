from datetime import datetime

from pipeline.convert import convert
from pipeline.legacy_publication import Publication as LegacyPublication, _format_date_as_year
from pipeline.publication import Publication
from pipeline.publicationmerger import PublicationMerger
from pipeline.util import derived_from_created_or_generation_date, derived_from_ids, derived_from_orgs, full_timestamp, source_org

RECORD = """
    <record xmlns="http://www.openarchives.org/OAI/2.0/">
      <header><identifier>{oai_id}</identifier>{datestamp}</header>
      <metadata>
        <mods xmlns="http://www.loc.gov/mods/v3" version="3.2">
          {record_info}
          <titleInfo><title>{title}</title></titleInfo>
        </mods>
      </metadata>
    </record>
"""


def _xml(oai_id, source=None, title="A title", created=None, modified=None, datestamp=None):
    record_info = "".join([
        f"<recordContentSource>{source}</recordContentSource>" if source else "",
        f"<recordCreationDate>{created}</recordCreationDate>" if created else "",
        f"<recordChangeDate>{modified}</recordChangeDate>" if modified else "",
    ])
    return RECORD.format(
        oai_id=oai_id,
        record_info=f"<recordInfo>{record_info}</recordInfo>" if record_info else "",
        title=title,
        datestamp=f"<datestamp>{datestamp}</datestamp>" if datestamp else "",
    )


def _derived_from(oai_id, publisher=None):
    derived_from = {"@type": "Record", "identifiedBy": [{"@type": "Identifier", "value": oai_id}]}
    if publisher:
        derived_from["publisher"] = publisher
    return derived_from


def test_convert_links_known_source():
    doc = convert(_xml("oai:DiVA.org:kth-1", "kth"))
    assert "assigner" not in doc["meta"]
    assert doc["meta"]["derivedFrom"] == [
        _derived_from("oai:DiVA.org:kth-1", {"@id": "https://swepub.kb.se/source/kth"})
    ]
    assert source_org(doc) == "kth"


def test_convert_keeps_unknown_source_as_blank_org():
    doc = convert(_xml("oai:example:1", "nope"))
    assert doc["meta"]["derivedFrom"] == [
        _derived_from("oai:example:1", {"@type": "Organization", "code": "nope"})
    ]
    assert source_org(doc) == "nope"


def test_convert_without_record_content_source():
    doc = convert(_xml("oai:example:1"))
    assert doc["meta"]["derivedFrom"] == [_derived_from("oai:example:1")]
    assert source_org(doc) is None


def test_merge_puts_master_first():
    # The master is the record with most elements; its @id is not the alphabetically first one
    small = Publication(convert(_xml("oai:DiVA.org:aaa-1", "kth")))
    other = Publication(convert(_xml("oai:DiVA.org:bbb-1", "nope")))
    big = Publication(convert(_xml("oai:DiVA.org:zzz-1", "su")))
    big.body["instanceOf"]["subject"] = [{"@type": "Topic", "prefLabel": "x"}]

    merged = PublicationMerger().merge([small, other, big]).body

    assert merged["@id"] == "oai:DiVA.org:aaa-1"
    assert derived_from_ids(merged) == ["oai:DiVA.org:zzz-1", "oai:DiVA.org:aaa-1", "oai:DiVA.org:bbb-1"]
    assert derived_from_orgs(merged) == ["su", "kth", "nope"]
    assert source_org(merged) == "su"


def test_convert_keeps_timestamps():
    doc = convert(_xml("oai:DiVA.org:kth-1", "kth", created="2016-12-23", modified="2018-05-29",
                       datestamp="2018-05-30T08:00:00Z"))
    assert doc["meta"]["derivedFrom"] == [{
        **_derived_from("oai:DiVA.org:kth-1", {"@id": "https://swepub.kb.se/source/kth"}),
        "created": "2016-12-23T00:00:00+01:00",
        "modified": "2018-05-29T00:00:00+02:00",
        "generationDate": "2018-05-30T08:00:00Z",
    }]


def test_convert_timestamps_without_record_info():
    doc = convert(_xml("oai:example:1", datestamp="2018-05-30T08:00:00Z"))
    assert doc["meta"]["derivedFrom"] == [
        {**_derived_from("oai:example:1"), "generationDate": "2018-05-30T08:00:00Z"}
    ]


def test_merge_keeps_timestamps_per_source_record():
    small = Publication(convert(_xml("oai:DiVA.org:aaa-1", "kth", created="2011-01-01", datestamp="2011-01-02T00:00:00Z")))
    big = Publication(convert(_xml("oai:DiVA.org:zzz-1", "su", created="2012-01-01", modified="2013-01-01")))
    big.body["instanceOf"]["subject"] = [{"@type": "Topic", "prefLabel": "x"}]

    merged = PublicationMerger().merge([small, big]).body

    assert [
        {k: d.get(k) for k in ("created", "modified", "generationDate")}
        for d in merged["meta"]["derivedFrom"]
    ] == [
        {"created": "2012-01-01T00:00:00+01:00", "modified": "2013-01-01T00:00:00+01:00", "generationDate": None},
        {"created": "2011-01-01T00:00:00+01:00", "modified": None, "generationDate": "2011-01-02T00:00:00Z"},
    ]


def test_legacy_008_created_from_master_record():
    small = Publication(convert(_xml("oai:DiVA.org:aaa-1", "kth", created="2011-01-01")))
    big = Publication(convert(_xml("oai:DiVA.org:zzz-1", "su", created="2012-03-04T11:16:21+01:00")))
    big.body["instanceOf"]["subject"] = [{"@type": "Topic", "prefLabel": "x"}]
    merged = PublicationMerger().merge([small, big]).body

    legacy = LegacyPublication(merged).body_with_required_legacy_search_fields

    assert legacy["meta"]["created"] == "120304"


def test_created_or_generation_date_prefers_any_created():
    body = {"meta": {"derivedFrom": [
        {"generationDate": "2010-01-01T00:00:00Z"},
        {"created": "2011-01-01", "generationDate": "2012-01-01T00:00:00Z"},
        {"created": "2013-01-01"},
    ]}}
    assert derived_from_created_or_generation_date(body) == "2011-01-01"


def test_created_or_generation_date_falls_back_to_generation_date():
    body = {"meta": {"derivedFrom": [{}, {"generationDate": "2012-01-01T00:00:00Z"}]}}
    assert derived_from_created_or_generation_date(body) == "2012-01-01T00:00:00Z"
    assert derived_from_created_or_generation_date({"meta": {"derivedFrom": [{}]}}) is None
    assert derived_from_created_or_generation_date({}) is None


def test_legacy_008_created_from_generation_date():
    doc = convert(_xml("oai:DiVA.org:kth-1", "kth", datestamp="2018-05-30T08:00:00Z"))
    legacy = LegacyPublication(doc).body_with_required_legacy_search_fields
    assert legacy["meta"]["created"] == "180530"


def test_full_timestamp():
    # date only: midnight Stockholm time, summer or winter
    assert full_timestamp("2016-12-23") == "2016-12-23T00:00:00+01:00"
    assert full_timestamp("2018-05-29") == "2018-05-29T00:00:00+02:00"
    # no offset: Stockholm time
    assert full_timestamp("2018-05-29T11:56:32") == "2018-05-29T11:56:32+02:00"
    # full timestamps are kept as is
    assert full_timestamp("2018-05-29T11:56:32+02:00") == "2018-05-29T11:56:32+02:00"
    assert full_timestamp("2018-05-30T08:00:00Z") == "2018-05-30T08:00:00Z"
    # sloppy offset is normalized
    assert full_timestamp("2016-12-23T11:16:21+1:00") == "2016-12-23T11:16:21+01:00"
    # garbage is kept as is
    assert full_timestamp("not a date") == "not a date"


def test_convert_makes_time_zoned_timestamps():
    doc = convert(_xml("oai:example:1", created="2016-12-23T11:16:21", modified="2018-05-29T11:56:32+2:00"))
    derived_from = doc["meta"]["derivedFrom"][0]
    assert derived_from["created"] == "2016-12-23T11:16:21+01:00"
    assert derived_from["modified"] == "2018-05-29T11:56:32+02:00"


def test_format_date_as_year():
    assert _format_date_as_year("2016") == "2016"
    assert _format_date_as_year("2016-12-23") == "2016"
    assert _format_date_as_year("2016-12-23T00:00:00+01:00") == "2016"
    assert _format_date_as_year("2016-12-23T11:16:21Z") == "2016"
    assert _format_date_as_year("2016-12-23T11:16:21") == "2016"
    current_year = str(datetime.today().year)
    assert _format_date_as_year("garbage") == current_year
    assert _format_date_as_year(None) == current_year
