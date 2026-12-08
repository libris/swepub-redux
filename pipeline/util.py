from aenum import Enum
from datetime import datetime
from pathlib import Path
from zoneinfo import ZoneInfo

from difflib import SequenceMatcher
from functools import lru_cache
import dateutil.parser
import jsonpath_rw
import re
import Levenshtein
import hashlib
import json
import os
from simplemma.langdetect import lang_detector
from unidecode import unidecode

from requests.adapters import Retry
from random import random
from lxml import etree

from pipeline.swepublog import logger as log

parse = lru_cache(maxsize=4096)(jsonpath_rw.parse)

ENRICHING_AUDITORS = [
    "AutoclassifierAuditor",
    "OAAuditor",
    "PublisherAdditionAuditor",
    "PublisherLocationAdditionAuditor",
    "PublishedPrintAdditionAuditor",
    "ProvisionActivityAdditionAuditor",
    "ISSNAdditionAuditor",
    "SummaryAdditionAuditor",
    "LicenseAdditionAuditor",
]

ENRICHING_AUDITORS_CODES = [
    "auto_classify",
    "add_oa",
    "add_publisher",
    "add_publisher_location",
    "add_published_print",
    "add_published_online",
    "add_issn",
    "add_summary",
    "add_license",
]

SWEPUB_CLASSIFIER_ID = "https://id.kb.se/generator/swepub-classifier"

SSIF_SCHEME = etree.parse(Path(__file__).parent / "../resources/ssif_scheme.xml").getroot().text
SSIF_BASE = f'{SSIF_SCHEME}/'

DEFAULT_SWEPUB_SOURCE_FILE = str(Path(__file__).parent / "../resources/sources.json")


@lru_cache(maxsize=1)
def _source_maps(source_file):
    """Returns ({code: @id}, {@id: code}) for the sources in source_file"""
    id_by_code = {}
    code_by_id = {}
    with open(source_file) as f:
        for source in json.load(f).values():
            id_by_code.setdefault(source["code"], source["@id"])
            code_by_id.setdefault(source["@id"], source["code"])
    return id_by_code, code_by_id


def _current_source_maps():
    return _source_maps(str(os.environ.get("SWEPUB_SOURCE_FILE", DEFAULT_SWEPUB_SOURCE_FILE)))


def source_code_by_id(source_id):
    """Map a source @id (as used in meta.derivedFrom[].publisher) to its code in sources.json."""
    return _current_source_maps()[1].get(source_id)


def source_id_by_code(code):
    """Map a source code (e.g. MODS recordContentSource) to its @id in sources.json."""
    return _current_source_maps()[0].get(code)


def derived_from_ids(body):
    """Ids of the source records listed in meta.derivedFrom"""
    return [
        id_by["value"]
        for record in body.get("meta", {}).get("derivedFrom", [])
        for id_by in record.get("identifiedBy", [])[:1]
    ]


def derived_from_org(derived_from):
    """Source org code of a meta.derivedFrom entry"""
    publisher = derived_from.get("publisher", {})
    # Known sources are linked by @id; unknown ones are blank nodes with just a code
    return source_code_by_id(publisher["@id"]) if "@id" in publisher else publisher.get("code")


def derived_from_orgs(body):
    """Source org codes (from sources.json) of the source records listed in meta.derivedFrom"""
    return [derived_from_org(d) for d in body.get("meta", {}).get("derivedFrom", [])]


def source_org(body):
    """
    The record's own org: that of its first meta.derivedFrom entry. For a merged record this is
    the org of the merge master (the record with the most elements).
    """
    derived_from = body.get("meta", {}).get("derivedFrom", [])
    return derived_from_org(derived_from[0]) if derived_from else None


def make_derived_from(record_id, partial):
    """
    A meta.derivedFrom entry describing the source record a record is derived from.
    Complete the partial entry made by the stylesheet (see convert.py) by
      - adding record ID
      - replacing the blank Organization in publisher with a link if the code is in sources.json
      - making created and modified full timestamps (see full_timestamp)
    """
    derived_from = {
        **partial,
        "@type": "Record",
        "identifiedBy": [{"@type": "Identifier", "value": record_id}],
    }

    for key in ("created", "modified"):
        if derived_from.get(key):
            derived_from[key] = full_timestamp(derived_from[key])

    publisher = derived_from.get("publisher")
    if publisher:
        source_id = source_id_by_code(publisher.get("code"))
        if source_id:
            derived_from["publisher"] = {"@id": source_id}

    return derived_from


STOCKHOLM = ZoneInfo("Europe/Stockholm")


def full_timestamp(value):
    """
    `value` as an ISO 8601 timestamp with date, time and UTC offset. A missing time is midnight and
    a missing offset is Stockholm time (e.g. "2016-12-23" -> "2016-12-23T00:00:00+01:00").
    A value that already is a full ISO 8601 timestamp is kept as is; one that can't be parsed too.
    """
    try:
        if datetime.fromisoformat(value).tzinfo is not None:
            return value
    except ValueError:
        pass
    try:
        # default: missing month/day is the first, missing time is midnight
        parsed = dateutil.parser.parse(value, default=datetime(2000, 1, 1))
    except (ValueError, OverflowError):
        return value
    if parsed.tzinfo is None:
        parsed = parsed.replace(tzinfo=STOCKHOLM)
    return parsed.isoformat()


def derived_from_created_or_generation_date(body):
    """
    The first meta.derivedFrom created (MODS recordCreationDate), or failing that the first
    generationDate (OAI-PMH datestamp). Entries are searched in order, so the record's own source
    record (the merge master for a merged record, see source_org) wins.
    """
    derived_from = body.get("meta", {}).get("derivedFrom", [])
    for key in ("created", "generationDate"):
        for d in derived_from:
            if d.get(key):
                return d[key]
    return None


class Validation(Enum):
    INVALID = 0
    VALID = 1
    PENDING = 2

    def __str__(self):
        return self.name.lower()

    def __int__(self):
        return self.value


class Enrichment(Enum):
    UNCHANGED = 0
    ENRICHED = 1
    UNSUCCESSFUL = 2

    def __str__(self):
        return self.name.lower()

    def __int__(self):
        return self.value


class Normalization(Enum):
    UNCHANGED = 0
    NORMALIZED = 1

    def __str__(self):
        return self.name.lower()

    def __int__(self):
        return self.value


class Level(Enum):
    _init_ = 'value string'

    NONE = None, ""
    NONPEERREVIEWED = 0, "https://id.kb.se/term/swepub/swedishlist/non-peer-reviewed"
    PEERREVIEWED = 1, "https://id.kb.se/term/swepub/swedishlist/peer-reviewed"

    def __int__(self):
        return self.value

    def __str__(self):
        return self.string


class FieldMeta:
    def __init__(self, path="", id_type="", value=None, validation_status=Validation.PENDING, normalization_status=Normalization.UNCHANGED, enrichment_status=Enrichment.UNCHANGED):
        self.id_type = id_type
        self.path = path
        self.initial_value = value
        self.value = value
        self.validation_status = validation_status
        self.enrichment_status = enrichment_status
        self.normalization_status = normalization_status
        self.events = []

    def is_enriched(self):
        return self.enrichment_status == Enrichment.ENRICHED


def chunker(seq, size):
    return (seq[pos:pos + size] for pos in range(0, len(seq), size))


def update_at_path(root, path, new_value):
    base_path, key = path.rsplit('.', 1)
    found = parse(base_path).find(root)
    parent_object = found[0].value
    #print(f"Replacing {parent_object[key]} with {new_value} at {path}")
    parent_object[key] = new_value

# Remove the value at path and clear any (now) empty containing structures for that value.
# _additionally_ clean min_prune_levels above it (even it they're not empty).
def remove_at_path(root, path, min_prune_level):
    _steps = path.split('.')
    steps = []
    stack = []
    current = root
    for step in _steps:
        if '[' in step:
            steps.append(int(step[1:-1]))
        else:
            steps.append(step)
    #print (f"steps: {steps}")

    for step in steps:
        stack.append(current)
        #print (f"*   Will now access {step} of {current}:")
        current = current[step]
    
    current = stack.pop()
    key = steps.pop()
    del current[key]

    prune_level = 0
    while stack:
        current = stack.pop()
        key = steps.pop()

        #print(f" * now considering deleting key {key} from obj: {current} if it is empty")
        if prune_level < min_prune_level or len(current[key]) == 0:
            #print(f"   now deleting key {key} from obj: {current}")
            del current[key]
        prune_level += 1

def add_sibling_at_path(root, path, type, value):
    base_path, _, _ = path.rsplit('.', 2)
    found = parse(base_path).find(root)
    found[0].value.append({"@type": type, "value": value})
    # Figure out and return the path for the new sibling (surely there is a better
    # way to do this...)
    return f"{base_path}.[{len(found[0].value) - 1}].value"


def get_at_path(root, path):
    if path == "":
        return root
    found = parse(path).find(root)[0].value
    return found


def append_at_path(root, path, type, new_value):
    found = parse(path).find(root)
    found[0].value.append({"@type": type, "value": new_value})
    return f"{path}.[{len(found[0].value) - 1}].value"


# source: the code from sources.json (e.g. "kth", "uniarts")
# id_by: identifiedBy dict for a person: id_by["source"]["code"] is typically (but not necessarily)
# the same as the source code from sources.json; id_by["value"] is the local ID for the person
# (e.g. "hfn", "foobar99"); name is FamilynameGivenname, e.g. "DoeJane", "DoeJohn".
def get_localid_cache_key(id_by, name, source):
    cleaned_name = unidecode(name).lower()[:32]
    return f"{source}_{id_by.get('source', {}).get('code')}_{id_by.get('value')}_{cleaned_name}"

# This is a heuristic, not an exact algorithm.
# The idea is to first find the longest substring (loosely defined) shared between both a and b.
# What is returned, a float within (0.0, 1.0), is then the length of that substring
# (in words) divided by the length of the longest input string (in words).
# Further: Words need not match exactly, a "short" edit distance is considered enough to match.
# Further yet: Starting in the "middle" and working your way out in search of a shared string
# is "cheating" in the sense the longest shared string might actually be in the beginning of
# a and the end of b, which we will then miss. However: This does not matter _to us_ because
# we are only interested in matchings that are more than a 50% match, and a shared substring
# _cannot_ exceed 50% of the original string without also overlapping in the middle. This makes
# the middle-out search "ok". And doing it this way is dramatically faster than traditional
# shared substring algorithms.
undesired_chars = dict.fromkeys(map(ord, '-–_,.;:’\'!?”“#\u00a0'), " ")
def get_common_substring_factor(a, b, allowed_misses = 0):
    a = a.translate(undesired_chars).lower()
    b = b.translate(undesired_chars).lower()

    # Turn strings into word lists
    a = re.findall(r"\w+", a)
    b = re.findall(r"\w+", b)

    # Make sure a is the shorter list
    if len(a) > len(b):
        tmp = b
        b = a
        a = tmp

    # Find the middlemost unique word of 'a' that also exists in 'b' (start_word)
    already_found = set()
    not_suitable = set()
    for word in a:
        if word in already_found or word not in b:
            not_suitable.add(word)
        else:
            already_found.add(word)
    a_filtered = [x for x in a if x not in not_suitable]
    if len(a_filtered) == 0: # Could not find a common word to start on
        return 0.0
    af_index = len(a_filtered) // 2
    start_word = a_filtered[af_index]

    # Find the index of start_word in a and b
    start_index_a = a.index(start_word)
    start_index_b = b.index(start_word)

    # Count substring length from start_word, backwards and forwards
    count = 1 # start_word itself is part of the shared substring and counts as 1
    
    # Check backwards
    ia = 0
    ib = 0
    misses = 0
    while start_index_a + ia > 0 and start_index_b + ib > 0: # Don't move beyond beginning of list
        ia -= 1
        ib -= 1
        if Levenshtein.distance(a[start_index_a + ia], b[start_index_b + ib]) < 4:
            count += 1
        # The two elif cases are here to counter words that are "särstavade", basically
        # try again with the next word added to the previous one
        elif start_index_a + ia > 0 and Levenshtein.distance(a[start_index_a + ia - 1] + a[start_index_a + ia], b[start_index_b + ib]) < 4:
            count += 1
            ia -= 1
        elif start_index_b + ib > 0 and Levenshtein.distance(a[start_index_a + ia], b[start_index_b + ib - 1] + b[start_index_b + ib]) < 4:
            count += 2 # We're eating two words out of B which is what we'll divide by in a second
            ib -= 1
        else:
            if misses > allowed_misses:
                break
            misses += 1
            ia -= 1

    # Check forwards
    ia = 0
    ib = 0
    misses = 0
    while start_index_a + ia < len(a)-1 and start_index_b + ib < len(b)-1: # Don't move beyond end of list
        ia += 1
        ib += 1
        if Levenshtein.distance(a[start_index_a + ia], b[start_index_b + ib]) < 4:
            count += 1
        # The two elif cases are here to counter words that are "särstavade", basically
        # try again with the next word added to the previous one
        elif start_index_a + ia < len(a) - 2 and Levenshtein.distance(a[start_index_a + ia] + a[start_index_a + ia + 1], b[start_index_b + ib]) < 4:
            count += 1
            ia += 1
        elif start_index_b + ib < len(b) - 2 and Levenshtein.distance(a[start_index_a + ia], b[start_index_b + ib] + b[start_index_b + ib + 1]) < 4:
            count += 2 # We're eating two words out of B which is what we'll divide by in a second
            ib += 1
        else:
            if misses > allowed_misses:
                break
            misses += 1
            ia -= 1
    
    return count / len(b)


class UnicodeAsciiTranslator:
    def __init__(self):
        pass

    def __getitem__(self, item):
        if item < 128:
            raise LookupError
        if item == ord(u'\u2044'):
            return '/'
        if item == ord(u'\u2013'):
            return '-'
        return None


def unicode_translate(input_string):
    return input_string.translate(UnicodeAsciiTranslator())


def make_event(event_type=None, code=None, result=None, initial_value=None, value=None):
    result = {
        "type": event_type,
        "code": code,
        "result": result,
        "initial_value": initial_value,
        "value": value
    }

    return {k: v for k, v in result.items() if v is not None}


def make_audit_event(event_type=None, code=None, result=None, initial_value=None, value=None, name=None):
    return {
        "type": event_type,
        "code": code,
        "result": result,
        "initial_value": initial_value,
        "value": value,
        "name": name
    }


def split_title_subtitle_first_colon(title):
    try:
        parts = title.split(':', 1)
        maintitle = parts[0]
        subtitle = None
        if len(parts) == 2:
            subtitle = parts[1]
            subtitle = subtitle.strip()
        return maintitle, subtitle
    except AttributeError:
        return title, None


def empty_string(s):
    if s and isinstance(s, str):
        if not s.strip():
            return True
        else:
            return False
    return True


def compare_text(master_text, candidate_text, match_ratio, max_length_string_to_compare=1000):
    if empty_string(master_text) and empty_string(candidate_text):
        return True
    if empty_string(master_text) or empty_string(candidate_text):
        return False
    master_text = master_text[0:max_length_string_to_compare]
    candidate_text = candidate_text[0:max_length_string_to_compare]
    master_text = master_text.lower()
    candidate_text = candidate_text.lower()
    sequence_matcher = SequenceMatcher(a=master_text,
                                       b=candidate_text)
    sequence_matcher_ratio = sequence_matcher.quick_ratio()
    return sequence_matcher_ratio >= match_ratio


def get_combined_title(body):
    """Return the main title with and subtitle appended."""
    has_title_array = body.get('hasTitle', [])
    for h_t in has_title_array:
        if isinstance(h_t, dict) and h_t.get('@type') == 'Title':
            main_title = h_t.get('mainTitle')
            sub_title = h_t.get('subtitle')
            combined = ""
            if not empty_string(main_title):
                combined = main_title
            if not empty_string(sub_title):
                combined += " " + sub_title
            return combined
    return ""


def get_is_part_of(body):
    """ Return array of IsPartOf objects from isPartOf """
    is_part_of = []
    is_part_of_json_array = body.get('isPartOf', [])
    if is_part_of_json_array is not None:
        for p in is_part_of_json_array:
            if isinstance(p, dict):
                is_part_of.append(p)
    return is_part_of


def part_of_main_title(body):
    """Return value for hasTitle[?(@.@type=="Title")].mainTitle, None if not exist """
    main_title_array = body.get('hasTitle', [])
    for m_t in main_title_array:
        if isinstance(m_t, dict) and m_t.get('@type') == 'Title':
            return m_t.get('mainTitle')
    return None


def category(body):
    """ Return array of values from instanceOf.category.[*].@id """
    categories = []
    category_array = body.get('instanceOf', {}).get('category', [])
    for g_f in category_array:
        if isinstance(g_f, dict):
            categories.append(g_f.get('@id'))
    return [gf for gf in categories if gf]


def get_ids(body, path, id_type):
    if id_type:
        ids = []
        ids_array = body.get(path, [])
        for identifier in ids_array:
            if isinstance(identifier, dict) and identifier.get('@type') == id_type:
                ids.append(identifier.get('value'))
        return [identifier for identifier in ids if identifier]
    else:
        if body.get(path):
            return body[path]
    return []


def get_identifiedby_ids(body, identifier=''):
    """Return either identifiedBy ids values if identifier is set otherwise whole identifiedBy array """
    return get_ids(body, 'identifiedBy', identifier)


def get_indirectly_identifiedby_ids(body, identifier=''):
    """Return either indirectlyIdentifiedBy ids values if identifier is set
    otherwise whole indirectlyIdentifiedBy array """
    return get_ids(body, 'indirectlyIdentifiedBy', identifier)


def same_ids(master_ids, candidate_ids):
    if len(master_ids) == 0 or len(candidate_ids) == 0:
        return False
    return set(master_ids) == set(candidate_ids)


def has_same_ids(a, b):
    """ True if one of ids DOI, PMID, ISI, ScopusID and ISBN are the same for identifiedBy
    or if ISBN id are the same for indirectlyIdentifiedBy"""
    if same_ids(get_identifiedby_ids(a, 'DOI'), get_identifiedby_ids(b, 'DOI')):
        return True
    if same_ids(get_identifiedby_ids(a, 'PMID'), get_identifiedby_ids(b, 'PMID')):
        return True
    if same_ids(get_identifiedby_ids(a, 'ISI'), get_identifiedby_ids(b, 'ISI')):
        return True
    if same_ids(clean_scopus_ids(get_identifiedby_ids(a, 'ScopusID')), clean_scopus_ids(get_identifiedby_ids(b, 'ScopusID'))):
        return True
    if same_ids(get_identifiedby_ids(a, 'ISBN'), get_identifiedby_ids(b, 'ISBN')):
        return True
    if same_ids(get_indirectly_identifiedby_ids(a, 'ISBN'), get_indirectly_identifiedby_ids(b, 'ISBN')):
        return True
    return False


# Special handling to clean ScopusID, because we don't (yet) validate/enrich it.
# A Scopus ID seems to be 10 or 11 digits. A Scopus _EID_ seems to be the prefix
# "2-s2.0-" followed by the Scopus ID. For purposes of comparison, this function
# removes the prefix.
def clean_scopus_ids(scopus_ids):
    prefix = "2-s2.0-"
    return [s[len(prefix):] if s.startswith(prefix) else s for s in scopus_ids]


def get_summary(body):
    """ Return value for instanceOf.summary[?(@.@type=="Summary")].label if it exists, None otherwise"""
    summary_array = body.get('instanceOf', {}).get('summary', [])
    for s in summary_array:
        if isinstance(s, dict) and s.get('@type') == 'Summary':
            return s.get('label')
    return None


def get_publication_information(body):
    """ Return first occurrence of PublicationInformation from publication field"""
    for p in body.get('publication', []):
        if isinstance(p, dict) and p.get('@type') == 'Publication':
            return p
    return None


def get_publication_date(body):
    """ Return value for publication[?(@.@type=="Publication")].date if it exists, None otherwise"""
    pub_info = get_publication_information(body)
    if pub_info:
        return pub_info.get("date")
    return None


def get_language(body):
    """ Return value for instanceOf.summary[?(@.@type=="Summary")].label if it exists, None otherwise"""
    language_array = body.get('instanceOf', {}).get('language', [])
    for l in language_array:
        if isinstance(l, dict) and l.get('@type') == 'Language':
            return l.get('code')
    return None

# language: e.g en or sv
def get_title_by_language(publication, language):
    # Some records have both a mainTitle and a variantTitle, with
    # no language code; sometimes mainTitle is in English and variantTitle
    # is in Swedish, and vice versa.
    title = ""
    for t in publication.body.get('hasTitle', []):
        whole_title = t.get("mainTitle", "").strip()
        sub_title = t.get("subtitle", "").strip()
        if sub_title:
            whole_title = f"{whole_title} {sub_title}"
        predicted_lang, lang_score = lang_detector(whole_title, lang=("sv", "en"))[0]
        if predicted_lang != language or lang_score < 0.5:
            continue
        title = whole_title
        break
    return title

# language: e.g en or sv
def get_summary_by_language(publication, language):
    # Some records have summaries (abstracts) tagged with a language, most (?)
    # do not. First try to get a language-specific summary. If that fails, try to
    # get the untagged one.
    summary = ""
    if language == "en":
        summary = publication.get_english_summary()
    if language == "sv":
        summary = publication.get_swedish_summary()

    if not summary:
        summary = publication.summary or ""

    # Remove summary if summary not in target language. We check all summaries
    # (even the language-tagged ones) because we don't trust input.
    predicted_lang, lang_score = lang_detector(summary, lang=("sv", "en"))[0]
    if predicted_lang != language or lang_score < 0.5:
        summary = ""

    return summary


# https://stackoverflow.com/a/73665856
class RandomisedRetry(Retry):
    def get_backoff_time(self):
        return random() * super().get_backoff_time()


def is_autoclassified(term):
    annot = term.get("@annotation", {})
    return annot.get("assigner", {}).get("@id") == SWEPUB_CLASSIFIER_ID


def is_ssif_classification(term):
    return (
        term.get("@id", "").startswith(SSIF_BASE)
        and term.get("@type", "") == "Classification"
    )


def remove_prefix(string, prefix):
    if string.startswith(prefix):
        return string[len(prefix):]
    return string
