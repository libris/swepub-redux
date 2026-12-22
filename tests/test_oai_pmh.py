import sqlite3
import time
from datetime import datetime, timezone
from pathlib import Path

import pytest
from lxml import etree

from pipeline import storage
from service import oai_pmh

PROJECT_ROOT = Path(__file__).parent.parent
BASE_URL = "https://example.org/oai"
NS = {"o": oai_pmh.OAI_NS, "mods": "http://www.loc.gov/mods/v3", "dc": "http://purl.org/dc/elements/1.1/"}


def seconds(datestamp):
    return int(datetime.strptime(datestamp, "%Y-%m-%dT%H:%M:%SZ").replace(tzinfo=timezone.utc).timestamp())


def make_record(oai_id, title, extra=""):
    return (
        '<record xmlns="http://www.openarchives.org/OAI/2.0/">'
        f"<header><identifier>{oai_id}</identifier><datestamp>1999-01-01T00:00:00Z</datestamp><setSpec>x</setSpec></header>"
        '<metadata><mods xmlns="http://www.loc.gov/mods/v3" xmlns:xlink="http://www.w3.org/1999/xlink" version="3.7">'
        f"<titleInfo><title>{title}</title></titleInfo>{extra}"
        '<genre authority="kb.se" type="outputType">publication/journal-article</genre>'
        "<originInfo><dateIssued>2020</dateIssued></originInfo><typeOfResource>text</typeOfResource>"
        "</mods></metadata></record>"
    )


# (oai_id, modified, title), inserted in this order; note that 5 is inserted before 4
RECORDS = [
    ("oai:test:1", "2020-01-01T10:00:00Z", "One"),
    ("oai:test:2", "2020-01-02T10:00:00Z", "Two"),
    ("oai:test:3", "2020-01-02T10:00:00Z", "Three"),
    ("oai:test:5", "2021-06-01T00:00:00Z", "Five"),
    ("oai:test:4", "2020-01-02T23:59:59Z", "Four"),
]


def insert(connection, oai_id, modified, title, extra=""):
    connection.execute(
        "INSERT INTO original(source, source_subset, oai_id, accepted, data, modified) VALUES ('test', 'test', ?, 1, ?, ?)",
        (oai_id, make_record(oai_id, title, extra), seconds(modified)),
    )


@pytest.fixture
def connection():
    connection = sqlite3.connect(":memory:")
    with open(PROJECT_ROOT / "resources" / "schema.sql") as f:
        connection.executescript(f.read())
    for oai_id, modified, title in RECORDS:
        insert(connection, oai_id, modified, title)
    # A record in another table that must never be exposed
    connection.execute("INSERT INTO converted(oai_id, data) VALUES ('oai:test:converted', '{}')")
    yield connection
    connection.close()


def request(connection, **arguments):
    lists = {}
    for name in arguments:
        value = arguments[name]
        if isinstance(value, list):
            lists[name.rstrip("_")] = value
        else:
            lists[name.rstrip("_")] = [value]
    return etree.fromstring(oai_pmh.handle_request(connection, lists, BASE_URL))


def error_codes(root):
    return [e.get("code") for e in root.findall("o:error", NS)]


def identifiers(root):
    return [e.text for e in root.iterfind(".//o:header/o:identifier", NS)]


def test_identify(connection):
    root = request(connection, verb="Identify")
    assert root.findtext("o:request", namespaces=NS) == BASE_URL
    assert root.find("o:request", NS).get("verb") == "Identify"
    identify = root.find("o:Identify", NS)
    assert identify.findtext("o:baseURL", namespaces=NS) == BASE_URL
    assert identify.findtext("o:protocolVersion", namespaces=NS) == "2.0"
    assert identify.findtext("o:earliestDatestamp", namespaces=NS) == "2020-01-01T10:00:00Z"
    assert identify.findtext("o:deletedRecord", namespaces=NS) == "no"
    assert identify.findtext("o:granularity", namespaces=NS) == "YYYY-MM-DDThh:mm:ssZ"


def test_the_modified_index_is_used(connection):
    plan = connection.execute(
        "EXPLAIN QUERY PLAN SELECT id FROM original WHERE modified = ? AND id > ?", (0, 0)
    ).fetchall()
    assert "idx_original_modified" in str(plan)


def test_bad_verb(connection):
    assert error_codes(request(connection)) == ["badVerb"]
    assert error_codes(request(connection, verb="Nope")) == ["badVerb"]
    root = request(connection, verb=["Identify", "Identify"])
    assert error_codes(root) == ["badVerb"]
    # No attributes on the request element for badVerb
    assert root.find("o:request", NS).attrib == {}


@pytest.mark.parametrize(
    "arguments",
    [
        {"verb": "Identify", "foo": "bar"},
        {"verb": "GetRecord", "identifier": "oai:test:1"},
        {"verb": "ListRecords"},
        {"verb": "ListRecords", "metadataPrefix": ["swepub_mods", "mods"]},
        {"verb": "ListRecords", "metadataPrefix": "swepub_mods", "from": "2020-01-01T00:00:00"},
        {"verb": "ListRecords", "metadataPrefix": "swepub_mods", "from": "2020-01-01T00:00Z"},
        {"verb": "ListRecords", "metadataPrefix": "swepub_mods", "until": "2020-13-01"},
        {"verb": "ListRecords", "metadataPrefix": "swepub_mods", "from": "2021-01-01", "until": "2020-01-01"},
        {"verb": "ListRecords", "metadataPrefix": "swepub_mods", "from": "2020-01-01", "until": "2021-01-01T00:00:00Z"},
        {"verb": "ListRecords", "metadataPrefix": "swepub_mods", "resumptionToken": "x"},
        {"verb": "ListIdentifiers", "identifier": "oai:test:1", "metadataPrefix": "swepub_mods"},
    ],
)
def test_bad_argument(connection, arguments):
    root = request(connection, **arguments)
    assert set(error_codes(root)) == {"badArgument"}
    assert root.find("o:request", NS).attrib == {}


def test_list_metadata_formats(connection):
    root = request(connection, verb="ListMetadataFormats")
    prefixes = [e.text for e in root.iterfind(".//o:metadataPrefix", NS)]
    assert prefixes == ["swepub_mods", "mods", "oai_dc"]
    assert error_codes(request(connection, verb="ListMetadataFormats", identifier="oai:test:1")) == []
    assert error_codes(request(connection, verb="ListMetadataFormats", identifier="nope")) == ["idDoesNotExist"]


def test_list_sets(connection):
    assert error_codes(request(connection, verb="ListSets")) == ["noSetHierarchy"]
    assert error_codes(request(connection, verb="ListSets", resumptionToken="x")) == ["badResumptionToken"]


def test_get_record_swepub_mods(connection):
    root = request(connection, verb="GetRecord", identifier="oai:test:4", metadataPrefix="swepub_mods")
    assert error_codes(root) == []
    record = root.find("o:GetRecord/o:record", NS)
    assert record.findtext("o:header/o:identifier", namespaces=NS) == "oai:test:4"
    # The datestamp is original.modified, not the datestamp in the stored header
    assert record.findtext("o:header/o:datestamp", namespaces=NS) == "2020-01-02T23:59:59Z"
    # No sets, so no setSpec, even though the stored header has one
    assert record.find("o:header/o:setSpec", NS) is None
    stored = etree.fromstring(make_record("oai:test:4", "Four").encode())
    stored_mods = stored.find("o:metadata/mods:mods", NS)
    returned_mods = record.find("o:metadata/mods:mods", NS)
    # The same XML (namespace declarations may sit on different elements, hence exclusive C14N)
    assert etree.tostring(returned_mods, method="c14n", exclusive=True) == etree.tostring(
        stored_mods, method="c14n", exclusive=True
    )


def test_get_record_errors(connection):
    root = request(connection, verb="GetRecord", identifier="oai:test:1", metadataPrefix="marc")
    assert error_codes(root) == ["cannotDisseminateFormat"]
    root = request(connection, verb="GetRecord", identifier="oai:test:converted", metadataPrefix="swepub_mods")
    assert error_codes(root) == ["idDoesNotExist"]


def test_get_record_mods_and_oai_dc(connection):
    root = request(connection, verb="GetRecord", identifier="oai:test:1", metadataPrefix="mods")
    assert error_codes(root) == []
    assert root.findtext(".//o:metadata/mods:mods/mods:titleInfo/mods:title", namespaces=NS) == "One"

    root = request(connection, verb="GetRecord", identifier="oai:test:1", metadataPrefix="oai_dc")
    assert error_codes(root) == []
    assert root.findtext(".//o:metadata/{http://www.openarchives.org/OAI/2.0/oai_dc/}dc/dc:title", namespaces=NS) == "One"


@pytest.mark.parametrize("authority", ["hsv", "uka.se"])
def test_subjects_come_from_ssif(connection, authority):
    subject = f'<subject lang="eng" authority="{authority}" xlink:href="10101"><topic>Natural Sciences</topic></subject>'
    insert(connection, "oai:test:subject", "2020-01-01T00:00:00Z", "Subject", subject)

    root = request(connection, verb="GetRecord", identifier="oai:test:subject", metadataPrefix="mods")
    assert error_codes(root) == []
    topics = [e.text for e in root.iterfind(".//mods:subject/mods:topic", NS)]
    assert {"Naturvetenskap", "Matematik", "Matematisk analys"} <= set(topics)
    assert {"Natural sciences", "Mathematical sciences", "Mathematical Analysis"} <= set(topics)

    root = request(connection, verb="GetRecord", identifier="oai:test:subject", metadataPrefix="oai_dc")
    assert error_codes(root) == []
    assert "Naturvetenskap" in [e.text for e in root.findall(".//dc:subject", NS)]


@pytest.mark.parametrize("code, swedish, english", [
    # New in SSIF 2025
    ("10210", "Artificiell intelligens", "Artificial Intelligence"),
    # Deprecated in SSIF 2025: only a Swedish label, below the levels its code gives
    ("10602", "Biokemi och molekylärbiologi", None),
])
def test_subjects_new_and_deprecated(connection, code, swedish, english):
    subject = f'<subject lang="swe" authority="uka.se" xlink:href="{code}"><topic>X</topic></subject>'
    insert(connection, "oai:test:subject", "2020-01-01T00:00:00Z", "Subject", subject)

    root = request(connection, verb="GetRecord", identifier="oai:test:subject", metadataPrefix="mods")
    assert error_codes(root) == []
    topics = [e.text for e in root.iterfind(".//mods:subject/mods:topic", NS)]
    assert swedish in topics
    assert "Naturvetenskap" in topics
    if english:
        assert english in topics
        assert "Natural sciences" in topics
    else:
        assert "Natural sciences" not in topics


def test_mods_uses_the_output_type_and_the_header(connection):
    # swepub.xsl maps the kb.se outputType genre to a publication type, and takes the
    # identifier and change date from the OAI-PMH header of the stored record
    root = request(connection, verb="GetRecord", identifier="oai:test:1", metadataPrefix="mods")
    assert root.findtext(".//mods:recordInfo/mods:recordIdentifier", namespaces=NS) == "oai:test:1"
    assert root.findtext(".//mods:recordInfo/mods:recordChangeDate", namespaces=NS) == "19990101"
    # No "[Elektronisk resurs]" (general material designation) added to the title
    assert root.findtext(".//mods:titleInfo/mods:title", namespaces=NS) == "One"


def test_list_identifiers(connection):
    root = request(connection, verb="ListIdentifiers", metadataPrefix="swepub_mods")
    # Ordered by (modified, id)
    assert identifiers(root) == ["oai:test:1", "oai:test:2", "oai:test:3", "oai:test:4", "oai:test:5"]
    # A complete list in one response has no resumption token
    assert root.find(".//o:resumptionToken", NS) is None


@pytest.mark.parametrize(
    "from_date, until_date, expected",
    [
        # Day granularity: until includes the whole day
        ("2020-01-02", "2020-01-02", ["oai:test:2", "oai:test:3", "oai:test:4"]),
        ("2020-01-03", None, ["oai:test:5"]),
        # Seconds granularity: from and until are inclusive
        ("2020-01-02T10:00:00Z", "2020-01-02T23:59:58Z", ["oai:test:2", "oai:test:3"]),
        ("2020-01-02T10:00:01Z", None, ["oai:test:4", "oai:test:5"]),
        (None, "2020-01-01T10:00:00Z", ["oai:test:1"]),
    ],
)
def test_list_records_selective(connection, from_date, until_date, expected):
    arguments = {"verb": "ListRecords", "metadataPrefix": "swepub_mods"}
    if from_date:
        arguments["from_"] = from_date
    if until_date:
        arguments["until"] = until_date
    root = request(connection, **arguments)
    assert identifiers(root) == expected
    assert len(root.findall(".//o:record/o:metadata/mods:mods", NS)) == len(expected)


def test_list_records_errors(connection):
    root = request(connection, verb="ListRecords", metadataPrefix="swepub_mods", until="2020-01-01T09:59:59Z")
    assert error_codes(root) == ["noRecordsMatch"]

    root = request(connection, verb="ListRecords", metadataPrefix="swepub_mods", set_="x")
    assert error_codes(root) == ["noSetHierarchy"]

    root = request(connection, verb="ListRecords", metadataPrefix="marc")
    assert error_codes(root) == ["cannotDisseminateFormat"]


@pytest.mark.parametrize("verb", ["ListIdentifiers", "ListRecords"])
def test_resumption(connection, monkeypatch, verb):
    monkeypatch.setattr(oai_pmh, "PAGE_SIZE", 2)
    root = request(connection, verb=verb, metadataPrefix="swepub_mods", from_="2020-01-01", until="2020-12-31")
    seen = identifiers(root)
    token = root.findtext(f"o:{verb}/o:resumptionToken", namespaces=NS)
    pages = 1
    while token:
        root = request(connection, verb=verb, resumptionToken=token)
        assert error_codes(root) == []
        seen += identifiers(root)
        token = root.findtext(f"o:{verb}/o:resumptionToken", namespaces=NS)
        pages += 1
    assert pages == 2
    assert seen == ["oai:test:1", "oai:test:2", "oai:test:3", "oai:test:4"]
    # The last response of a list has an empty resumption token
    assert root.find(f"o:{verb}/o:resumptionToken", NS) is not None


def test_resumption_within_the_same_second(connection, monkeypatch):
    monkeypatch.setattr(oai_pmh, "PAGE_SIZE", 1)
    for i in range(5):
        insert(connection, f"oai:test:same-{i}", "2022-01-01T00:00:00Z", "Same")
    root = request(connection, verb="ListIdentifiers", metadataPrefix="swepub_mods", from_="2022-01-01")
    seen = identifiers(root)
    token = root.findtext("o:ListIdentifiers/o:resumptionToken", namespaces=NS)
    while token:
        root = request(connection, verb="ListIdentifiers", resumptionToken=token)
        seen += identifiers(root)
        token = root.findtext("o:ListIdentifiers/o:resumptionToken", namespaces=NS)
    assert seen == [f"oai:test:same-{i}" for i in range(5)]


@pytest.mark.parametrize(
    "token",
    ["", "garbage", "marc,,,0,1", "swepub_mods,,,0,x", "swepub_mods,2020-01-01,,0,1", "swepub_mods,,,,1"],
)
def test_bad_resumption_token(connection, token):
    root = request(connection, verb="ListRecords", resumptionToken=token)
    assert error_codes(root) == ["badResumptionToken"]


def test_store_original_sets_modified(connection):
    before = int(time.time())
    storage.store_original("oai:test:new", False, make_record("oai:test:new", "New"), "test", None, True,
                           connection, True, [], "harvest-id")
    modified = connection.execute("SELECT modified FROM original WHERE oai_id = 'oai:test:new'").fetchone()[0]
    assert before <= modified <= int(time.time())

