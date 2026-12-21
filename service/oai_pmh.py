"""A minimal OAI-PMH 2.0 data provider for the records in the sqlite3 table 'original'.

See https://www.openarchives.org/OAI/openarchivesprotocol.html

Only what the protocol requires is implemented, plus resumption tokens:

- Sets are not supported (ListSets answers noSetHierarchy).
- Deleted records are not tracked (deletedRecord is "no"), since the
  harvester removes deleted records from 'original'.
- No compression, no <about> containers, no <description> in Identify.

A record's datestamp is original.modified (when the record was stored in the
database), with the granularity YYYY-MM-DDThh:mm:ssZ. The from and until
arguments may be given with either that granularity or YYYY-MM-DD.

Formats (metadataPrefix):

- swepub_mods: the stored MODS record, unmodified.
- mods:        swepub_mods -> MARCXML (swepub.xsl) -> MODS (MARC21slim2MODS3.xsl)
- oai_dc:      swepub_mods -> MARCXML (swepub.xsl) -> DC (MARC21slim2OAI_DC.xsl)

Note: the old Swepub OAI-PMH service uses the older swepub_single_record.xsl
instead of swepub.xsl, so its mods and oai_dc records differ from ours.
swepub.xsl is the later version, which (unlike swepub_single_record.xsl)
understands the kb.se outputType genres that current records use.

The XSLT stylesheets come from the old Swepub system and are kept, unmodified,
in resources/oai_pmh. swepub.xsl reads subject categories (MARC 650 fields) from
category files cat1.xml ... cat6.xml; we make those from resources/ssif.jsonld
instead (see service/utils/ssif.py) and serve them to it through an lxml resolver.

Resumption tokens hold everything needed to continue a list (no server side
state), as "metadataPrefix,from,until,modified,id": from and until in seconds
since the epoch (empty if not given), and modified and id of the last record
already returned. Records are listed ordered by (modified, id).
"""

import json
import re
from copy import deepcopy
from datetime import datetime, timezone
from functools import cache
from os import getenv, path
from pathlib import Path

from lxml import etree

from service.utils.ssif import make_marc_category_documents

RESOURCES_DIR = str(Path(__file__).parent.parent / "resources" / "oai_pmh")
SSIF_PATH = Path(__file__).parent.parent / "resources" / "ssif.jsonld"
# swepub.xsl reads the subject category files <this prefix><1-6>.xml (its catDocPath
# parameter); CategoryResolver answers URLs with this prefix.
CATEGORIES_URL_PREFIX = "ssif-categories:cat"

REPOSITORY_NAME = getenv("SWEPUB_OAI_REPOSITORY_NAME") or "Swepub"
ADMIN_EMAIL = getenv("SWEPUB_OAI_ADMIN_EMAIL") or "swepub@kb.se"

# Number of records (or headers) in each ListRecords (or ListIdentifiers) response
PAGE_SIZE = 100

OAI_NS = "http://www.openarchives.org/OAI/2.0/"
XSI_NS = "http://www.w3.org/2001/XMLSchema-instance"
MARC_NS = "http://www.loc.gov/MARC21/slim"
XSL_NS = "http://www.w3.org/1999/XSL/Transform"

# metadataPrefix -> (schema, metadataNamespace)
METADATA_FORMATS = {
    "swepub_mods": ("http://www.loc.gov/standards/mods/v3/mods-3-7.xsd", "http://www.loc.gov/mods/v3"),
    "mods": ("http://www.loc.gov/standards/mods/v3/mods-3-0.xsd", "http://www.loc.gov/mods/v3"),
    "oai_dc": ("http://www.openarchives.org/OAI/2.0/oai_dc.xsd", "http://www.openarchives.org/OAI/2.0/oai_dc/"),
}

# verb -> (required arguments, optional arguments, exclusive argument)
VERBS = {
    "Identify": ([], [], None),
    "ListMetadataFormats": ([], ["identifier"], None),
    "ListSets": ([], [], "resumptionToken"),
    "GetRecord": (["identifier", "metadataPrefix"], [], None),
    "ListIdentifiers": (["metadataPrefix"], ["from", "until", "set"], "resumptionToken"),
    "ListRecords": (["metadataPrefix"], ["from", "until", "set"], "resumptionToken"),
}

DAY_PATTERN = re.compile(r"^\d\d\d\d-\d\d-\d\d$")
SECONDS_PATTERN = re.compile(r"^\d\d\d\d-\d\d-\d\dT\d\d:\d\d:\d\dZ$")
DATESTAMP_FORMAT = "%Y-%m-%dT%H:%M:%SZ"

# Parsed XSLT stylesheets, by file name. Loaded when first needed.
stylesheets = {}


class CategoryResolver(etree.Resolver):
    """Serve the subject category files that swepub.xsl reads, made from ssif.jsonld."""

    def resolve(self, url, public_id, context):
        documents = get_category_documents()
        if url in documents:
            return self.resolve_string(documents[url], context)
        return None


@cache
def get_category_documents():
    """Return the subject category documents for swepub.xsl, by URL."""
    with SSIF_PATH.open() as f:
        documents = make_marc_category_documents(json.load(f))
    return {f"{CATEGORIES_URL_PREFIX}{top}.xml": document.encode("utf-8") for top, document in documents.items()}


def handle_request(connection, arguments, base_url):
    """Answer one OAI-PMH request.

    connection: an sqlite3 connection to the Swepub database
    arguments:  dict of argument name -> list of values (all values given for that name)
    base_url:   the base URL of the OAI-PMH service

    Returns the response as a UTF-8 encoded XML document (bytes).
    """
    root = etree.Element(f"{{{OAI_NS}}}OAI-PMH", nsmap={None: OAI_NS, "xsi": XSI_NS})
    root.set(
        f"{{{XSI_NS}}}schemaLocation",
        f"{OAI_NS} http://www.openarchives.org/OAI/2.0/OAI-PMH.xsd",
    )
    add_element(root, "responseDate", datetime.now(timezone.utc).strftime(DATESTAMP_FORMAT))
    request_element = add_element(root, "request", base_url)

    errors = check_arguments(arguments)
    if errors:
        # For badVerb and badArgument, the request element must not have any attributes
        add_errors(root, errors)
        return to_bytes(root)

    for name in arguments:
        request_element.set(name, arguments[name][0])

    args = {}
    for name in arguments:
        args[name] = arguments[name][0]

    verb = args["verb"]
    if verb == "Identify":
        errors = identify(connection, root, base_url)
    elif verb == "ListMetadataFormats":
        errors = list_metadata_formats(connection, root, args)
    elif verb == "ListSets":
        errors = list_sets(args)
    elif verb == "GetRecord":
        errors = get_record(connection, root, args)
    elif verb == "ListIdentifiers":
        errors = list_records(connection, root, args, False)
    else:
        errors = list_records(connection, root, args, True)

    if errors:
        add_errors(root, errors)
    return to_bytes(root)


def check_arguments(arguments):
    """Return a list of (code, message) for badVerb/badArgument errors, or an empty list."""
    verbs = arguments.get("verb", [])
    if len(verbs) == 0:
        return [("badVerb", "The verb argument is missing.")]
    if len(verbs) > 1:
        return [("badVerb", "The verb argument is repeated.")]
    verb = verbs[0]
    if verb not in VERBS:
        return [("badVerb", f"'{verb}' is not a legal OAI-PMH verb.")]

    required, optional, exclusive = VERBS[verb]
    errors = []

    for name in arguments:
        if len(arguments[name]) > 1:
            errors.append(("badArgument", f"The argument '{name}' is repeated."))
        if name != "verb" and name not in required and name not in optional and name != exclusive:
            errors.append(("badArgument", f"'{name}' is not a legal argument for {verb}."))
    if errors:
        return errors

    if exclusive and exclusive in arguments:
        if len(arguments) != 2:
            return [("badArgument", f"'{exclusive}' is an exclusive argument; only verb may be given with it.")]
        return []

    for name in required:
        if name not in arguments:
            errors.append(("badArgument", f"The required argument '{name}' is missing."))
    if errors:
        return errors

    from_date = arguments.get("from", [""])[0]
    until_date = arguments.get("until", [""])[0]
    if "from" in arguments and parse_date_argument(from_date, False) is None:
        errors.append(("badArgument", "The 'from' argument must be of the form YYYY-MM-DD or YYYY-MM-DDThh:mm:ssZ."))
    if "until" in arguments and parse_date_argument(until_date, True) is None:
        errors.append(("badArgument", "The 'until' argument must be of the form YYYY-MM-DD or YYYY-MM-DDThh:mm:ssZ."))
    if errors:
        return errors
    if from_date and until_date:
        if len(from_date) != len(until_date):
            return [("badArgument", "The 'from' and 'until' arguments must have the same granularity.")]
        if parse_date_argument(from_date, False) > parse_date_argument(until_date, True):
            return [("badArgument", "The 'from' argument must not be later than the 'until' argument.")]

    return []


def parse_date_argument(value, is_until):
    """Return a from/until argument as seconds since the epoch, or None if it is invalid.

    A date without time means the start of that day (from) or the end of that day (until).
    """
    if DAY_PATTERN.match(value):
        date_format = "%Y-%m-%d"
    elif SECONDS_PATTERN.match(value):
        date_format = DATESTAMP_FORMAT
    else:
        return None
    try:
        parsed = datetime.strptime(value, date_format).replace(tzinfo=timezone.utc)
    except ValueError:
        return None
    seconds = int(parsed.timestamp())
    if is_until and date_format == "%Y-%m-%d":
        seconds = seconds + 24 * 60 * 60 - 1
    return seconds


def format_datestamp(seconds):
    return datetime.fromtimestamp(seconds, timezone.utc).strftime(DATESTAMP_FORMAT)


def identify(connection, root, base_url):
    earliest = connection.execute("SELECT min(modified) FROM original").fetchone()[0]
    if earliest is None:
        earliest = 0

    element = add_element(root, "Identify")
    add_element(element, "repositoryName", REPOSITORY_NAME)
    add_element(element, "baseURL", base_url)
    add_element(element, "protocolVersion", "2.0")
    add_element(element, "adminEmail", ADMIN_EMAIL)
    add_element(element, "earliestDatestamp", format_datestamp(earliest))
    add_element(element, "deletedRecord", "no")
    add_element(element, "granularity", "YYYY-MM-DDThh:mm:ssZ")
    return []


def list_metadata_formats(connection, root, args):
    # All formats are available for all records
    if "identifier" in args:
        row = connection.execute("SELECT id FROM original WHERE oai_id = ?", (args["identifier"],)).fetchone()
        if row is None:
            return [("idDoesNotExist", f"No record with identifier '{args['identifier']}'.")]

    element = add_element(root, "ListMetadataFormats")
    for prefix in METADATA_FORMATS:
        schema, namespace = METADATA_FORMATS[prefix]
        format_element = add_element(element, "metadataFormat")
        add_element(format_element, "metadataPrefix", prefix)
        add_element(format_element, "schema", schema)
        add_element(format_element, "metadataNamespace", namespace)
    return []


def list_sets(args):
    if "resumptionToken" in args:
        # We never hand out resumption tokens for ListSets
        return [("badResumptionToken", "The resumption token is invalid.")]
    return [("noSetHierarchy", "This repository does not support sets.")]


def get_record(connection, root, args):
    prefix = args["metadataPrefix"]
    if prefix not in METADATA_FORMATS:
        return [("cannotDisseminateFormat", f"The metadata format '{prefix}' is not supported.")]

    row = connection.execute(
        "SELECT oai_id, modified, data FROM original WHERE oai_id = ?",
        (args["identifier"],),
    ).fetchone()
    if row is None:
        return [("idDoesNotExist", f"No record with identifier '{args['identifier']}'.")]

    oai_id, modified, data = row
    metadata = make_metadata(data, prefix)
    if metadata is None:
        return [("cannotDisseminateFormat", f"The record cannot be disseminated in the format '{prefix}'.")]

    element = add_element(root, "GetRecord")
    add_record(element, oai_id, modified, metadata)
    return []


def list_records(connection, root, args, include_metadata):
    """ListRecords (include_metadata=True) or ListIdentifiers (include_metadata=False)."""
    if "resumptionToken" in args:
        token = parse_resumption_token(args["resumptionToken"])
        if token is None:
            return [("badResumptionToken", "The resumption token is invalid.")]
        prefix, from_seconds, until_seconds, last_modified, last_id = token
    else:
        prefix = args["metadataPrefix"]
        from_seconds = None
        until_seconds = None
        if "from" in args:
            from_seconds = parse_date_argument(args["from"], False)
        if "until" in args:
            until_seconds = parse_date_argument(args["until"], True)
        last_modified = None
        last_id = None
        if prefix not in METADATA_FORMATS:
            return [("cannotDisseminateFormat", f"The metadata format '{prefix}' is not supported.")]
        if "set" in args:
            return [("noSetHierarchy", "This repository does not support sets.")]

    rows = fetch_page(connection, from_seconds, until_seconds, last_modified, last_id, include_metadata)

    has_more = len(rows) > PAGE_SIZE
    if has_more:
        rows = rows[:PAGE_SIZE]

    if include_metadata:
        element = etree.Element(f"{{{OAI_NS}}}ListRecords")
    else:
        element = etree.Element(f"{{{OAI_NS}}}ListIdentifiers")

    count = 0
    for row in rows:
        record_id, oai_id, modified, data = row
        if include_metadata:
            metadata = make_metadata(data, prefix)
            if metadata is None:
                # The record could not be converted to the requested format; leave it out.
                continue
            add_record(element, oai_id, modified, metadata)
        else:
            add_header(element, oai_id, modified)
        count += 1

    if count == 0 and not has_more:
        return [("noRecordsMatch", "No records match the request.")]

    if has_more:
        last_record_id, _, last_record_modified, _ = rows[-1]
        new_token = ",".join(
            [
                prefix,
                number_or_empty(from_seconds),
                number_or_empty(until_seconds),
                str(last_record_modified),
                str(last_record_id),
            ]
        )
        add_element(element, "resumptionToken", new_token)
    elif "resumptionToken" in args:
        # The last part of a list must have an empty resumption token
        add_element(element, "resumptionToken", "")

    root.append(element)
    return []


def fetch_page(connection, from_seconds, until_seconds, last_modified, last_id, include_metadata):
    """Return up to PAGE_SIZE + 1 rows of (id, oai_id, modified, data), in (modified, id) order.

    If last_modified/last_id are given, only rows after (last_modified, last_id) are returned.
    data is None unless include_metadata is True.
    """
    if include_metadata:
        columns = "id, oai_id, modified, data"
    else:
        columns = "id, oai_id, modified, NULL"
    limit = PAGE_SIZE + 1
    rows = []

    # First, the rest of the records with the same modified as the last one returned.
    # (This is done as a separate query because sqlite can then use the index efficiently.)
    if last_modified is not None:
        rows = connection.execute(
            f"SELECT {columns} FROM original WHERE modified = ? AND id > ? ORDER BY id LIMIT ?",
            (last_modified, last_id, limit),
        ).fetchall()
        if len(rows) >= limit:
            return rows

    conditions = []
    parameters = []
    if last_modified is not None:
        conditions.append("modified > ?")
        parameters.append(last_modified)
    if from_seconds is not None:
        conditions.append("modified >= ?")
        parameters.append(from_seconds)
    if until_seconds is not None:
        conditions.append("modified <= ?")
        parameters.append(until_seconds)
    where = ""
    if conditions:
        where = "WHERE " + " AND ".join(conditions)
    parameters.append(limit - len(rows))

    more_rows = connection.execute(
        f"SELECT {columns} FROM original {where} ORDER BY modified, id LIMIT ?",
        parameters,
    ).fetchall()
    return rows + more_rows


def number_or_empty(number):
    if number is None:
        return ""
    return str(number)


def parse_resumption_token(token):
    """Return (prefix, from, until, last_modified, last_id), or None if the token is invalid.

    from and until are None if they were not given in the original request.
    """
    parts = token.split(",")
    if len(parts) != 5:
        return None
    prefix, from_seconds, until_seconds, last_modified, last_id = parts
    if prefix not in METADATA_FORMATS:
        return None
    if from_seconds != "" and not from_seconds.isdigit():
        return None
    if until_seconds != "" and not until_seconds.isdigit():
        return None
    if not last_modified.isdigit() or not last_id.isdigit():
        return None

    from_number = None
    if from_seconds != "":
        from_number = int(from_seconds)
    until_number = None
    if until_seconds != "":
        until_number = int(until_seconds)
    return prefix, from_number, until_number, int(last_modified), int(last_id)


def make_metadata(data, prefix):
    """Return the metadata element of a stored record in the given format, or None on failure."""
    try:
        record = etree.fromstring(data.encode("utf-8"))
    except etree.XMLSyntaxError:
        return None

    mods = None
    for metadata in record.iter(f"{{{OAI_NS}}}metadata"):
        for child in metadata:
            if isinstance(child.tag, str):
                mods = child
                break
        break
    if mods is None:
        return None

    if prefix == "swepub_mods":
        return mods

    # swepub.xsl expects a whole OAI-PMH ListRecords response, as harvested (it takes the
    # MARC 001 and 005 fields from the record's OAI-PMH header)
    wrapper = etree.Element(f"{{{OAI_NS}}}OAI-PMH", nsmap={None: OAI_NS})
    list_records_element = etree.SubElement(wrapper, f"{{{OAI_NS}}}ListRecords")
    list_records_element.append(record)

    try:
        marc = get_stylesheet("swepub.xsl")(wrapper, catDocPath=etree.XSLT.strparam(CATEGORIES_URL_PREFIX))
    except etree.XSLTError:
        return None
    if marc.getroot() is None:
        return None

    # swepub.xsl puts the MARC elements in no namespace (except the outer <collection>), and
    # so are the subject fields it copies from the category documents, but the MARC21slim2*
    # stylesheets expect them in the MARCXML namespace.
    for element in marc.iter():
        if isinstance(element.tag, str) and not element.tag.startswith("{"):
            element.tag = f"{{{MARC_NS}}}{element.tag}"

    if prefix == "mods":
        stylesheet = get_stylesheet("MARC21slim2MODS3.xsl")
    else:
        stylesheet = get_stylesheet("MARC21slim2OAI_DC.xsl")
    try:
        result = stylesheet(marc)
    except etree.XSLTError:
        return None
    if result.getroot() is None:
        return None
    return result.getroot()


def get_stylesheet(name):
    """Return the XSLT stylesheet in RESOURCES_DIR with the given file name."""
    if name in stylesheets:
        return stylesheets[name]

    parser = etree.XMLParser()
    # Resolvers of the parser of a stylesheet also resolve its document() calls
    parser.resolvers.add(CategoryResolver())
    document = etree.parse(path.join(RESOURCES_DIR, name), parser)
    # Some stylesheets include others using absolute paths from the old Swepub
    # installation; look for those next to the including stylesheet instead.
    for element in document.getroot():
        if element.tag == f"{{{XSL_NS}}}include" or element.tag == f"{{{XSL_NS}}}import":
            element.set("href", path.basename(element.get("href")))
    stylesheet = etree.XSLT(document)
    stylesheets[name] = stylesheet
    return stylesheet


def add_record(parent, oai_id, modified, metadata):
    record = etree.SubElement(parent, f"{{{OAI_NS}}}record")
    add_header(record, oai_id, modified)
    metadata_element = etree.SubElement(record, f"{{{OAI_NS}}}metadata")
    metadata_element.append(deepcopy(metadata))


def add_header(parent, oai_id, modified):
    header = etree.SubElement(parent, f"{{{OAI_NS}}}header")
    add_element(header, "identifier", oai_id)
    add_element(header, "datestamp", format_datestamp(modified))


def add_errors(root, errors):
    for code, message in errors:
        error = add_element(root, "error", message)
        error.set("code", code)


def add_element(parent, name, text=None):
    element = etree.SubElement(parent, f"{{{OAI_NS}}}{name}")
    if text is not None:
        element.text = text
    return element


def to_bytes(root):
    return etree.tostring(root, xml_declaration=True, encoding="UTF-8")
