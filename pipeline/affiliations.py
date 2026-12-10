"""Affiliations (hasAffiliation of contributions and funders): which ones are the same
organization, and merging them so that each organization occurs once.

The MODS-to-JSON-LD XSLT gives one affiliation per MODS affiliation element, with its parent
organizations (MODS authority = the parent's valueURI) nested in isPartOf, in a separate tree per
language: e.g. Geriatrik (sv) -> Linköpings universitet (sv), and Geriatrics (en) -> Linköping
University (en). An affiliation is
- identified: identifiedBy (ROR, kb.se URI, or a Local ID whose source code is the parent's
  valueURI), named by nameByLang (or name, if MODS has no lang), parents in isPartOf; or
- free text: no identifiedBy, just a name (or nameByLang); or
- a country: just an @id.

clean_affiliations merges the affiliations of one record (used by ModsFixer), merge_affiliations
those of the same person in duplicate records (used by PublicationMerger). Both
- merge an affiliation into the first one that is the same organization (see _same_organization),
  at any level, since an organization may already be another one's parent (isPartOf); their names
  and parents are merged the same way, and the order is kept;
- drop free-text affiliations that add nothing, such as "Chalmers" when there is an identified
  Chalmers (see _drop_redundant_freetext).
Neither modifies its input.
"""
import re
import unicodedata
from functools import lru_cache

import Levenshtein


def clean_affiliations(affiliations):
    """The affiliations of one record, with those that are the same organization (e.g. split up
    by language by the XSLT) merged."""
    return _merge([], affiliations, same_record=True)


def merge_affiliations(affiliations, others):
    """The affiliations of the same person in two records, merged."""
    return _merge(affiliations, others, same_record=False)


def _merge(affiliations, others, same_record):
    result = [_copy(affiliation, same_record) for affiliation in affiliations]
    for affiliation in others:
        # Across records, free-text names are written differently (see _merge_similar_freetext)
        _add(result, affiliation, same_record, similar_freetext=not same_record)
    result = _drop_top_level_parents(result, same_record)
    return _drop_redundant_freetext(result)


def _add(affiliations, affiliation, same_record, similar_freetext=False):
    """Adds a copy of affiliation to affiliations, unless the same organization is in it already
    (at any level): then affiliation is merged into that one."""
    same = _find_same(_flatten(affiliations), affiliation, same_record)
    if same is not None:
        _merge_into(same, affiliation, same_record)
    elif not (similar_freetext and _merge_similar_freetext(_flatten(affiliations), affiliation)):
        affiliations.append(_copy(affiliation, same_record))


def _merge_into(target, source, same_record):
    """Merges source's names and parents into target, which is the same organization."""
    _merge_names(target, source)
    for parent in source.get("isPartOf") or []:
        _add(target.setdefault("isPartOf", []), parent, same_record)


def _copy(affiliation, same_record):
    """A copy that can be modified without modifying affiliation, with duplicate parents merged."""
    copy = dict(affiliation)
    if isinstance(copy.get("nameByLang"), dict):
        copy["nameByLang"] = dict(copy["nameByLang"])
    if copy.get("isPartOf"):
        copy["isPartOf"] = []
        for parent in affiliation["isPartOf"]:
            _add(copy["isPartOf"], parent, same_record)
    return copy


def _flatten(affiliations):
    """The affiliations and all their parents (isPartOf)."""
    flat = []
    for affiliation in affiliations:
        flat.append(affiliation)
        flat.extend(_flatten(affiliation.get("isPartOf") or []))
    return flat


# Same organization


def _find_same(affiliations, affiliation, same_record):
    """The first of affiliations that is identical to affiliation, or else the same organization."""
    for other in affiliations:
        if other == affiliation:
            return other
    for other in affiliations:
        if _same_organization(other, affiliation, same_record):
            return other
    return None


def _same_organization(a, b, same_record):
    """Affiliations are the same organization if they share
    - a ROR ID, or
    - a kb.se URI, unless their names differ in a language they share (then they probably express
      specific institutions, such as departments of the kb.se organization), or
    - a Local ID, with the same condition. Local IDs are only valid within one source (their source
      code is just the parent's valueURI, e.g. "liu.se" but also "v1000041", which other sources may
      use too), and affiliations don't say which source they came from, so across records they must
      also belong to the same kb.se organization.
    In any case, a name without language must be one of the other one's names (see _compatible_names).
    """
    shared_ids = _ids(a) & _ids(b)
    if not shared_ids:
        return False
    if any(id_[0] == "ROR" for id_ in shared_ids):
        return _compatible_names(a, b, ignore_differing_languages=True)
    if all(id_[0] == "Local" for id_ in shared_ids) and not same_record:
        if not _kb_se_ancestors(a) & _kb_se_ancestors(b):
            return False
    return _compatible_names(a, b)


def _ids(affiliation):
    """The identifiers that identify the affiliation's organization."""
    ids = set()
    for id_by in affiliation.get("identifiedBy") or []:
        if not isinstance(id_by, dict) or not id_by.get("value"):
            continue
        id_type = id_by.get("@type", "")
        source_code = (id_by.get("source") or {}).get("code", "")
        if id_type == "ROR":
            ids.add(("ROR", id_by["value"]))
        elif id_type == "URI" and source_code == "kb.se":
            ids.add(("kb.se", id_by["value"]))
        elif id_type == "Local" and source_code:
            ids.add(("Local", source_code, id_by["value"]))
    return ids


def _kb_se_ancestors(affiliation):
    """The kb.se URIs of the affiliation's parent organizations, at any level."""
    return {id_[1] for parent in _flatten(affiliation.get("isPartOf") or []) for id_ in _ids(parent) if id_[0] == "kb.se"}


# Names


def _normalize(name):
    """For exact but forgiving name comparison: ignoring case, whitespace and Unicode normalization form."""
    return " ".join(unicodedata.normalize("NFC", name).casefold().split())


def _names_by_language(affiliation):
    """The affiliation's own non-empty names, normalized, by language. A name without language
    (name, from a MODS affiliation without lang) gets the language ""."""
    names = {}
    if isinstance(affiliation.get("nameByLang"), dict):
        for language, name in affiliation["nameByLang"].items():
            if isinstance(name, str) and name.strip():
                names[language] = _normalize(name)
    if isinstance(affiliation.get("name"), str) and affiliation["name"].strip():
        names[""] = _normalize(affiliation["name"])
    return names


def _all_names(affiliations):
    """The normalized names of the affiliations and their parents."""
    return {name for affiliation in _flatten(affiliations) for name in _names_by_language(affiliation).values()}


def _compatible_names(a, b, ignore_differing_languages=False):
    """False if the names differ in a language a and b share (unless ignore_differing_languages).
    A name without language has an unknown language, so it must be one of the other's names:
    otherwise e.g. a department name could be lost when merging."""
    a_names = _names_by_language(a)
    b_names = _names_by_language(b)
    if not a_names or not b_names:
        return True
    for names, other_names in ((a_names, b_names), (b_names, a_names)):
        if "" in names and names[""] not in other_names.values():
            return False
    if ignore_differing_languages:
        return True
    return all(a_names[language] == b_names[language] for language in a_names.keys() & b_names.keys())


def _merge_names(target, source):
    """Adds source's nameByLang names in the languages target lacks. If target only has a name
    without language, which is one of source's names, target gets source's nameByLang instead."""
    source_names = {language: name for language, name in (source.get("nameByLang") or {}).items() if name}
    if not source_names:
        return
    if isinstance(target.get("nameByLang"), dict):
        for language, name in source_names.items():
            if not target["nameByLang"].get(language):
                target["nameByLang"][language] = name
    elif isinstance(target.get("name"), str):
        if _normalize(target["name"]) in {_normalize(name) for name in source_names.values()}:
            del target["name"]
            target["nameByLang"] = source_names


# Free text


def _is_freetext(affiliation):
    """A free-text organization: no identifiedBy (nor parents)."""
    return (
        affiliation.get("@type") == "Organization"
        and not affiliation.get("identifiedBy")
        and not affiliation.get("isPartOf")
        and bool(_names_by_language(affiliation))
    )


def _merge_similar_freetext(affiliations, affiliation):
    """Across records, free-text names are written differently: if affiliation's name is probably
    the same as that of a free-text one of affiliations, keep the more detailed (longer) one of them.
    (Free text that an identified organization names is dropped by _drop_redundant_freetext.)"""
    name = affiliation.get("name")
    if not _is_freetext(affiliation) or not isinstance(name, str):
        return False
    for other in affiliations:
        other_name = other.get("name")
        if _is_freetext(other) and isinstance(other_name, str) and _probably_same_name(name, other_name):
            if len(name) > len(other_name):
                other["name"] = name
            return True
    return False


def _drop_redundant_freetext(affiliations):
    """Drops free-text affiliations that add nothing:
    - those whose every name is (part of) the name of an identified organization, or one of its
      parents, if written a little differently (see _part_of_name): e.g. "Chalmers" or "Linkoping
      University" when there is a kb.se "Chalmers tekniska högskola" or "Linköping University";
    - those whose names another affiliation that isn't free text has too (e.g. a Collaboration);
    - those without language whose name a free-text one with language has, or an earlier one.
    The same goes for parents (isPartOf)."""
    identified_names = {
        name
        for affiliation in _flatten(affiliations)
        if affiliation.get("@type") == "Organization" and affiliation.get("identifiedBy")
        for name in _names_by_language(affiliation).values()
    }
    known_names = _all_names([a for a in affiliations if not _is_freetext(a)])
    names_with_language = known_names | _all_names([a for a in affiliations if _is_freetext(a) and "name" not in a])
    seen_names = set()
    result = []
    for affiliation in affiliations:
        if affiliation.get("isPartOf"):
            affiliation["isPartOf"] = _drop_redundant_freetext(affiliation["isPartOf"])
        if _is_freetext(affiliation):
            names = set(_names_by_language(affiliation).values())
            if names <= known_names or all(_part_of_any_name(name, identified_names) for name in names):
                continue
            if "name" in affiliation:  # without language
                if names <= names_with_language | seen_names:
                    continue
                seen_names |= names
        result.append(affiliation)
    return result


# Approximate names


def _probably_same_name(a, b):
    """Whether the name with fewer words is probably part of the other one (see _part_of_name)."""
    if len(_words(a)) > len(_words(b)):
        a, b = b, a
    return _part_of_name(a, b)


def _part_of_any_name(part, names):
    return any(_part_of_name(part, name) for name in names)


def _part_of_name(part, name):
    """Whether every word of part is similar to a word of name, e.g. "Linköping University" of
    "Linköpings universitet, Institutionen för medicin" (but not the other way around)."""
    part_words = _words(part)
    name_words = _words(name)
    return bool(part_words and name_words) and all(
        any(_similar_words(part_word, name_word) for name_word in name_words) for part_word in part_words
    )


@lru_cache(maxsize=100_000)
def _words(name):
    """The name's words, in lowercase and without diacritics (e.g. "Umeå" and "Umea" are the same)."""
    name = unicodedata.normalize("NFKD", name.casefold())
    return tuple(re.findall(r"[^\W_]+", "".join(char for char in name if not unicodedata.combining(char))))


def _similar_words(a, b):
    """Short words, such as acronyms (KI, KTH) and numbers (Sektion 1, Division IV), must be equal.
    Longer ones may differ a little, e.g. "Linköpings" and "Linköping", or "universitet" and "university"."""
    shortest = min(len(a), len(b))
    allowed_distance = 0 if shortest <= 3 else 1 if shortest <= 7 else 2
    return Levenshtein.distance(a, b) <= allowed_distance


def _drop_top_level_parents(affiliations, same_record):
    """Drops affiliations that are also a parent of another one (at any level), after merging them
    into that one. The XSLT never gives those (an organization that is another one's parent isn't a
    top-level affiliation), but merging e.g. [LiU] with [Geriatrik -> LiU] would otherwise keep both,
    unlike the other way around."""
    result = list(affiliations)
    for affiliation in affiliations:
        others = [other for other in result if other is not affiliation]
        same = _find_same(_flatten([p for other in others for p in other.get("isPartOf") or []]), affiliation, same_record)
        if same is not None:
            _merge_into(same, affiliation, same_record)
            result = others
    return result
