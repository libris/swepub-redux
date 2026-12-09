import copy
import unicodedata
import re
from collections import OrderedDict
from functools import lru_cache
import Levenshtein

from pipeline.swepublog import logger as log
from pipeline.publication import Contribution, Publication
from pipeline.util import is_autoclassified


CATEGORIES_TO_MERGE = ["https://id.kb.se/term/swepub/ArtisticWork"]

def mangle_contributor_for_comparison(name):
    undesired_name_separators = dict.fromkeys(map(ord, '-–_,.;:!?#\u00a0'), " ")
    name = name.translate(undesired_name_separators)

    # Separate double capital letters, like "JO" (Waldner), so that they can may be
    # considered initials and match against "Jan Ove Waldner" or "Jan-Ove Waldner"
    def separate_initials(word):
        if word.isupper() and len(word) <= 3:
            return ' '.join(list(word))
        return word

    name = ' '.join([separate_initials(w) for w in name.split()])

    name = name.lower()
    nfkd = unicodedata.normalize('NFKD', name)
    name = u"".join([c for c in nfkd if not unicodedata.combining(c)])
    return name

def equal_name_part(a, b):
    # Initials?
    if len(a) == 1 and a[0] == b[0]:
        return True
    if len(b) == 1 and a[0] == b[0]:
        return True

    # Longer names should be allowed a larger edit distance than short ones.
    allowed_max_distance = 0
    if min(len(a), len(b)) > 2:
        allowed_max_distance = 1
    if min(len(a), len(b)) > 4:
        allowed_max_distance = 2
    if min(len(a), len(b)) > 7:
        allowed_max_distance = 3
    if min(len(a), len(b)) > 14:
        allowed_max_distance = 4

    # Otherwise check edit distance
    if len(a) > 1 and len(b) > 1 and Levenshtein.distance(a, b) <= allowed_max_distance:
        return True
    return False


@lru_cache(maxsize=100_000)
def _name_words(name):
    return tuple(re.findall(r"\w+", mangle_contributor_for_comparison(name)))

def probably_same_name(a, b):
    name_words_a = _name_words(a)
    name_words_b = _name_words(b)
    
    # Make sure a has fewer "words" than b, so that
    # "agata beata cristine" can match "agata beta" (we should only check for 2 matches in this case)
    if len(name_words_a) > len(name_words_b):
        tmp = name_words_b
        name_words_b = name_words_a
        name_words_a = tmp
    
    # Check name by name against all of the other names, or initials ("agata b" should match "beata agata")
    for word_a in name_words_a:
        has_equal = False
        for word_b in name_words_b:
            if equal_name_part(word_a, word_b):
                has_equal = True
                break
        if not has_equal:
            return False
    return True

def probably_same_affiliation_name(a, b):
    undesired_name_separators = dict.fromkeys(map(ord, '-–_,.;:!?#\u00a0'), " ")
    a = a.translate(undesired_name_separators).lower()
    b = b.translate(undesired_name_separators).lower()
    name_words_a = re.findall(r"\w+", a)
    name_words_b = re.findall(r"\w+", b)

    if len(name_words_a) == 0 or len(name_words_b) == 0:
        return False

    # Make sure a has fewer "words" than b so that a shorter name can match against a longer one.
    # All parts of the shorter name must exist in the longer one.
    if len(name_words_a) > len(name_words_b):
        tmp = name_words_b
        name_words_b = name_words_a
        name_words_a = tmp

    # Check name by name against all of the other names
    for word_a in name_words_a:
        has_equal = False
        for word_b in name_words_b:
            if Levenshtein.distance(word_a, word_b) < 3:
                has_equal = True
        if not has_equal:
            return False
    return True


class PublicationMerger:
    def merge(self, publications):
        """Create a master publication by merging a list of publications."""
        master = self._get_master(publications)
        if master is None:
            return None
        # The master's own entry goes first: it decides the merged record's org (see util.source_org)
        master_derived_from = master.derived_from
        others = [d for pub in publications for d in pub.derived_from if d not in master_derived_from]
        for pub in publications:
            master = self._merge(master, pub)
        master.body.setdefault("meta", {})["derivedFrom"] = master_derived_from + sorted(
            others, key=lambda d: d["identifiedBy"][0]["value"]
        )
        return master

    @staticmethod
    def _get_master(publications):
        """Return the publication with most elements."""
        if not publications:
            return None
        master = max(publications, key=lambda pub: pub.elements_size)

        # Select an @id for the master record ("first" alpha-numeric alternative)
        oai_ids = []
        for publication in publications:
            root = publication.body
            if (root["@id"]):
                oai_ids.append(root["@id"])
        oai_ids.sort()
        selected_oai_id = oai_ids[0]

        master_data = copy.deepcopy(master.body)
        master_data["@id"] = selected_oai_id

        return Publication(master_data)

    def _merge(self, master, candidate):
        """Merge master and candidate publication"""
        if master is None:
            return candidate
        if candidate is None:
            return master
        if master == candidate:
            return master

        master = self._merge_contribution(master, candidate)
        master = self._merge_has_notes(master, candidate)
        master = self._merge_categories(master, candidate)
        master = self._merge_subjects(master, candidate)
        master = self._merge_classifications(master, candidate)
        master = self._merge_has_series(master, candidate)
        master = self._merge_identifiedby_ids(master, candidate)
        master = self._merge_indirectly_identifiedby_ids(master, candidate)
        master = self._merge_electronic_locators(master, candidate)
        master = self._merge_is_part_of(master, candidate)
        master = self._merge_related_to(master, candidate)
        master = self._merge_funders(master, candidate)
        master = self._merge_publication_information(master, candidate)
        master = self._merge_usage_and_access_policy(master, candidate)
        master = self._merge_copyright_date(master, candidate)
        return master

    @staticmethod
    def _merge_contribution(master, candidate):
        """If same contributions exist in both keep masters unless candidate has kb.se affiliation and master do not
        Otherwise add candidate contributions
        """
        
        master_contribs = master.contributions
        for candidate_contrib in list(candidate.contributions):
            candidate_contrib_name = candidate_contrib.agent_name
            if not candidate_contrib_name:
                continue
            exists_in_master = False
            for master_contrib in master_contribs:
                master_contrib_name = master_contrib.agent_name
                if not master_contrib_name:
                    continue

                # If this contribution also exists in the master (it is "overlapping")
                if probably_same_name(master_contrib_name, candidate_contrib_name):
                    if _should_replace_name_part(master_contrib, candidate_contrib):
                        master_contrib.update_name_part(candidate_contrib)

                    if _should_replace_affiliation(master_contrib, candidate_contrib):
                        # Even if we should replace master's affililations with the ones
                        # from the candidate, do keep master's ROR affiliations, if any.
                        master_contrib.affiliations = _merge_contrib_ror_affiliations(
                            candidate_contrib.affiliations, master_contrib.affiliations)
                    else:
                        master_contrib.affiliations = _merge_contrib_affiliations(
                            master_contrib.affiliations,
                            candidate_contrib.affiliations,
                        )
                    master_contrib.identified_bys = _merge_contrib_identified_by(
                        master_contrib.identified_bys,
                        candidate_contrib.identified_bys,
                        candidate_contrib.agent_type
                    )
                    exists_in_master = True
                    break
                
            # If this contribution does _not_ exist in master (it is "new")
            if not exists_in_master:
                master_contribs.append(candidate_contrib)
                master.contributions = master_contribs
        
        return master

    @staticmethod
    def _merge_has_notes(master, candidate):
        """Merge hasNotes by keeping publicationstatus and creator_count from master if it exists,
        otherwise try to get from candidate. Merge new notes from candidate.
        """
        if master.publication_status is None and candidate.publication_status is not None:
            master.publication_status = candidate.publication_status
        if master.has_worse_publication_status_ranking(candidate):
            master.publication_status = candidate.publication_status
        if master.creator_count is None and candidate.creator_count is not None:
            master.creator_count = candidate.creator_count
        master.add_notes(candidate.notes)
        return master

    def _merge_categories(self, master, candidate):
        """Merge category if both has CATEGORIES_TO_MERGE, currently artisticwork"""
        if self._should_merge_category(master) and self._should_merge_category(candidate):
            master.add_category(candidate.category)
        return master

    @staticmethod
    def _merge_has_series(master, candidate):
        """Merge seriesMembership.inSeries if different ISSN/IssueNumber or different maintitle"""
        master.add_series(candidate)
        return master

    def _merge_subjects(self, master, candidate):
        """Merge subjects if code or prefLabel is new"""
        master_subjects = master.subjects
        candidate_subjects = candidate.subjects

        for cs in candidate_subjects:
            if not self._subject_preflabel_exist_in_master(
                master_subjects, cs
            ) or not self._subject_code_exist_in_master(master_subjects, cs):
                master_subjects.append(cs)
        master.subjects = master_subjects
        return master

    def _merge_classifications(self, master, candidate):
        """Merge classifications if @id is new"""
        master_classifications = master.classifications
        candidate_classifications = candidate.classifications

        master_is_classified = master.is_classified
        master_is_autoclassified = master.is_autoclassified
        candidate_is_classified = candidate.is_classified
        candidate_is_autoclassified = candidate.is_autoclassified

        # Get rid of autoclassifications if one of the publications is 1) not autoclassified,
        # *and* 2) has level 3 classifications
        if master_is_classified and candidate_is_autoclassified and not master_is_autoclassified:
            candidate_classifications = self._remove_autoclassified(candidate_classifications)

        if candidate_is_classified and master_is_autoclassified and not candidate_is_autoclassified:
            master_classifications = self._remove_autoclassified(master_classifications)

        for cc in candidate_classifications:
            if not self._classification_id_exist_in_master(master_classifications, cc):
                master_classifications.append(cc)
        master.classifications = master_classifications
        return master

    @staticmethod
    def _remove_autoclassified(subjects):
        return list(filter(lambda d: not is_autoclassified(d), subjects))

    def _merge_identifiedby_ids(self, master, candidate):
        """Merge identifiedbyIds if its ISSN/ISBN or URI and do not exist in master"""
        master_identifiedby_ids = master.identifiedby_ids
        candidate_identifiedby_ids = candidate.identifiedby_ids

        for identifier in candidate_identifiedby_ids:
            master_identifiedby_ids = self._possibly_append_id(master_identifiedby_ids, identifier)

        if master_identifiedby_ids:
            master.identifiedby_ids = master_identifiedby_ids
        return master

    def _merge_indirectly_identifiedby_ids(self, master, candidate):
        """Merge indirectlyIdentifiedbyIds if its ISSN/ISBN or URI and do not exist in master"""
        master_indirectly_identifiedby_ids = master.indirectly_identifiedby_ids
        candidate_indirectly_identifiedby_ids = candidate.indirectly_identifiedby_ids

        for identifier in candidate_indirectly_identifiedby_ids:
            master_indirectly_identifiedby_ids = self._possibly_append_id(master_indirectly_identifiedby_ids, identifier)

        if master_indirectly_identifiedby_ids:
            master.indirectly_identifiedby_ids = master_indirectly_identifiedby_ids
        return master

    @staticmethod
    def _merge_electronic_locators(master, candidate):
        """Merge electronicLocator if new, if exist then merge only notes from candidate"""
        master_electronic_locators = master.electronic_locators
        candidate_electronic_locators = candidate.electronic_locators
        for e in candidate_electronic_locators:
            if e not in master_electronic_locators:
                master_electronic_locators.append(e)
            else:
                index = master_electronic_locators.index(e)
                master_electronic_locators[index].add_notes(e.notes)
        if master_electronic_locators:
            master.electronic_locators = master_electronic_locators
        return master

    @staticmethod
    def _merge_is_part_of(master, candidate):
        """Merge isPartOf if same identifier or
        (same isPartOf.hasTitle.mainTitle/subtitle/volumeNumber/issueNumber)."""
        master_is_part_ofs = master.is_part_of
        candidate_parts_of = candidate.is_part_of
        for c_p in candidate_parts_of:
            if c_p not in master_is_part_ofs:
                master_is_part_ofs.append(c_p)
            else:
                index = master_is_part_ofs.index(c_p)
                master_is_part_of = master_is_part_ofs[index]
                master_is_part_of.add_issns(c_p)
                master_is_part_of.add_isbns(c_p)
                master_is_part_of.add_series(c_p)
        master.is_part_of = master_is_part_ofs
        return master

    @staticmethod
    def _merge_funders(master, candidate):
        """Add swepub:funder from candidate unless already in master."""
        master_funders = master.funders
        for c_f in candidate.funders:
            if not any(_same_funder(m_f, c_f) for m_f in master_funders):
                master_funders.append(c_f)
        master.funders = master_funders
        return master

    @staticmethod
    def _merge_related_to(master, candidate):
        """Add relatedTo (projects, events, datasets etc.) from candidate unless already in master."""
        master_related_to = master.related_to
        for c_r in candidate.related_to:
            if not any(_same_related_to(m_r, c_r) for m_r in master_related_to):
                master_related_to.append(c_r)
        if master_related_to:
            master.related_to = master_related_to
        return master

    @staticmethod
    def _merge_publication_information(master, candidate):
        master_publication_information = master.publication_information
        candidate_publication_information = candidate.publication_information

        if not candidate.publication_information:
            return master

        if not master_publication_information and candidate.publication_information:
            master_publication_information = candidate_publication_information

        if not master_publication_information.agent and candidate.publication_information.agent:
            master_publication_information.agent = candidate_publication_information.agent

        if not master_publication_information.place and candidate.publication_information.place:
            master_publication_information.place = candidate_publication_information.place

        if not master_publication_information.date and candidate.publication_information.date:
            master_publication_information.date = candidate_publication_information.date

        master.publication_information = master_publication_information
        return master

    @staticmethod
    def _merge_usage_and_access_policy(master, candidate):
        if not candidate.usage_and_access_policy:
            return master

        if not master.usage_and_access_policy and candidate.usage_and_access_policy:
            master.usage_and_access_policy = candidate.usage_and_access_policy
            return master

        (
            m_access_policies,
            m_embargoes,
            m_links,
            m_others,
        ) = master.usage_and_access_policy_by_type
        (
            c_access_policies,
            c_embargoes,
            c_links,
            c_others,
        ) = candidate.usage_and_access_policy_by_type

        access_policies = []
        if m_access_policies and not c_access_policies:
            access_policies = m_access_policies
        elif c_access_policies and not m_access_policies:
            access_policies = c_access_policies
        else:
            # There can be more than one access policy in a publication.
            # Since we don't know anything about the order between
            # publications, we just stick swith default list order
            # and compare policies at the same index. `gratis` trumps
            # `restricted` (and everything else).
            if len(m_access_policies) < len(c_access_policies):
                shortest = m_access_policies
                longest = c_access_policies
            else:
                shortest = c_access_policies
                longest = m_access_policies
            for i in range(len(shortest)):
                item = m_access_policies[i]
                m_label = m_access_policies[i].get("label")
                c_label = c_access_policies[i].get("label")
                if m_label != "gratis" and c_label == "gratis":
                    item = c_access_policies[i]
                access_policies.insert(i, item)
            # Add any trailing policies without touching them
            access_policies.extend(longest[len(shortest):])

        embargoes = m_embargoes
        if not embargoes and c_embargoes:
            embargoes = c_embargoes

        # Quadratic, but these lists *should* never contain more than a few
        # elements.
        links = m_links
        for link in c_links:
            if link not in links:
                links.append(link)

        # Quadratic, but these lists *should* never contain more than a few
        # elements.
        others = m_others
        for other in c_others:
            if other not in others:
                others.append(other)

        master.usage_and_access_policy = access_policies + embargoes + links + others
        return master

    @staticmethod
    def _merge_copyright_date(master, candidate):
        master_copyright_date = master.copyright_date
        candidate_copyright_date = candidate.copyright_date

        if not candidate.copyright_date:
            return master

        if not master_copyright_date and candidate.copyright_date:
            master_copyright_date = candidate_copyright_date

        if master_copyright_date:
            master.copyright_date = master_copyright_date
        return master

    @staticmethod
    def _should_merge_category(publication):
        for categories_to_merge in CATEGORIES_TO_MERGE:
            if categories_to_merge in publication.category:
                return True
        return False

    @staticmethod
    def _subject_preflabel_exist_in_master(master_subjects, cs):
        return any(ms.get("prefLabel", None) == cs.get("prefLabel") for ms in master_subjects)

    @staticmethod
    def _subject_code_exist_in_master(master_subjects, cs):
        return any(
            ms.get("code", None) == cs.get("code")
            and ms.get("language", None) == cs.get("language")
            for ms in master_subjects
        )

    @staticmethod
    def _classification_id_exist_in_master(master_classifications, cs):
        return any(ms.get("@id", None) == cs.get("@id") for ms in master_classifications)

    @staticmethod
    def _possibly_append_id(master_ids, allowed_id):
        """ID is allowed to be added if its ISSN/ISBN, URI or does not already exist in master_ids.
        If ID has a qualifier but the existing ID in master_id doesn't have one, add the qualifier
        from the candidate (allowed_id) to the master ID."""
        id_type = allowed_id["@type"]
        if (id_type not in ["ISSN", "ISBN", "URI"]) and len(list(filter(lambda x: (x["@type"] == id_type), master_ids))) != 0:
            return master_ids

        allowed_id_temp = dict(allowed_id)
        allowed_id_qualifier = allowed_id_temp.pop("qualifier", None)
        # We need to ignore qualifier when comparing IDs, *but* if candidate has
        # a qualifier and master doesn't, add qualifier from candidate to master
        for master_id in master_ids:
            master_id_temp = dict(master_id)
            master_id_qualifier = master_id_temp.pop("qualifier", None)
            if allowed_id_temp == master_id_temp:
                if allowed_id_qualifier and not master_id_qualifier:
                    master_id["qualifier"] = allowed_id_qualifier
                return master_ids

        master_ids.append(allowed_id)
        return master_ids


def _same_funder(a, b):
    """Same funder if identical, a shared identifier or a shared name (in any language)."""
    if a == b:
        return True

    def names(f):
        name = f.get("name")
        result = list(name) if isinstance(name, list) else [name]
        if isinstance(f.get("nameByLang"), dict):
            result.extend(f["nameByLang"].values())
        return {n.strip().casefold() for n in result if isinstance(n, str) and n.strip()}

    def ids(f):
        return {(i.get("@type"), i.get("value")) for i in f.get("identifiedBy", []) if i.get("value")}

    return bool(names(a) & names(b)) or bool(ids(a) & ids(b))


def _same_related_to(a, b):
    """Same relatedTo if identical, or same type and category with the same label/main title or a shared identifier."""
    if a == b:
        return True
    if a.get("@type") != b.get("@type"):
        return False
    if sorted(c.get("@id", "") for c in a.get("category", [])) != sorted(c.get("@id", "") for c in b.get("category", [])):
        return False

    def titles(r):
        if isinstance(r.get("label"), str):
            return {r["label"].strip().casefold()}
        return {t["mainTitle"].strip().casefold() for t in r.get("hasTitle", []) if isinstance(t.get("mainTitle"), str)}

    def ids(r):
        return {(i.get("@type"), i.get("value")) for i in r.get("identifiedBy", []) if i.get("value")}

    return bool(titles(a) & titles(b) - {""}) or bool(ids(a) & ids(b))


def _should_replace_affiliation(master_contrib, candidate_contrib):
    is_better_affil = has_kb_se_affiliation(candidate_contrib) and not has_kb_se_affiliation(
        master_contrib
    )
    no_master_affils = has_affiliations(candidate_contrib) and not has_affiliations(master_contrib)
    return is_better_affil or no_master_affils


def has_kb_se_affiliation(affiliations):
    if not affiliations:
        return False
    if isinstance(affiliations, Contribution):
        return has_kb_se_affiliation(affiliations.affiliations)
    for affiliation in affiliations:
        if affiliation.get("@type") == "Organization":
            for id_by in affiliation.get("identifiedBy", []):
                if (
                    id_by.get("@type", "") == "URI"
                    and id_by.get("source", {}).get("@type", "") == "Source"
                    and id_by.get("source", {}).get("code", "") == "kb.se"
                ):
                    return True
        nested_affiliations = affiliation.get("isPartOf", [])
        if has_kb_se_affiliation(nested_affiliations):
            return True
    return False


def has_affiliations(affiliations):
    if isinstance(affiliations, Contribution):
        return has_affiliations(affiliations.affiliations)
    if affiliations and len(affiliations) > 0:
        return True
    return False


def _should_replace_name_part(master_contrib, candidate_contrib):
    if _has_local_id(candidate_contrib) and not _has_local_id(master_contrib):
        return True
    if len(candidate_contrib.agent_name) > len(master_contrib.agent_name):
        return True
    return False


def _has_local_id(contrib):
    for id_by in contrib.identified_bys:
        if id_by.get("@type") == "Local" and id_by.get("value") and id_by.get("source", {}).get("code"):
            return True
    return False


def _merge_contrib_identified_by(master_contrib_identified_bys, candidate_contrib_identified_bys, candidate_contrib_agent_type):
    candidate_contrib_relevant_identified_bys = [
        x for x in candidate_contrib_identified_bys if x.get("@type") == "ORCID" or (x.get("@type") == "Local" and candidate_contrib_agent_type == "Person")
    ]
    for candidate_contrib_relevant_identified_by in candidate_contrib_relevant_identified_bys:
        if candidate_contrib_relevant_identified_by not in master_contrib_identified_bys:
            master_contrib_identified_bys.append(candidate_contrib_relevant_identified_by)
    return master_contrib_identified_bys


def _merge_contrib_affiliations(master_contrib_affiliations, candidate_contrib_affiliations):
    # Affiliations nested under isPartOf must be considered too, so that an
    # org that already exists (possibly only as a parent of another org)
    # isn't added again at the top level.
    all_master_affiliations = _flatten_affiliations(master_contrib_affiliations)
    for candidate_contrib_affiliation in candidate_contrib_affiliations:
        # Not a "fritextaffiliering": Should be handled as; add if not the same organization
        if "identifiedBy" in candidate_contrib_affiliation:
            same_affiliation = _find_identified_affiliation(
                all_master_affiliations, candidate_contrib_affiliation
            )
            if same_affiliation is None:
                all_master_affiliations.append(candidate_contrib_affiliation)
                master_contrib_affiliations.append(candidate_contrib_affiliation)
            else:
                _merge_affiliation_name_by_lang(same_affiliation, candidate_contrib_affiliation)
        else:
            candidate_name = candidate_contrib_affiliation.get("name", "")
            has_match = False
            for master_contrib_affiliation in all_master_affiliations:
                master_name = master_contrib_affiliation.get("name", "")
                if probably_same_affiliation_name(candidate_name, master_name):
                    has_match = True

                    # We want as detailed names as possible, so if A and B match,
                    # use whichever name was longer.
                    if "identifiedBy" not in master_contrib_affiliation and len(candidate_name) > len(master_name):
                        master_contrib_affiliation["name"] = candidate_name

                    break
            if not has_match:
                all_master_affiliations.append(candidate_contrib_affiliation)
                master_contrib_affiliations.append(candidate_contrib_affiliation)
    return master_contrib_affiliations


def _flatten_affiliations(affiliations):
    flat = []
    for affiliation in affiliations:
        flat.append(affiliation)
        flat.extend(_flatten_affiliations(affiliation.get("isPartOf") or []))
    return flat


def _kb_se_uri(affiliation):
    for id_by in affiliation.get("identifiedBy", []):
        if (
            id_by.get("@type", "") == "URI"
            and id_by.get("source", {}).get("code", "") == "kb.se"
        ):
            return id_by.get("value")
    return None


def _find_identified_affiliation(existing_affiliations, candidate_affiliation):
    candidate_uri = _kb_se_uri(candidate_affiliation)
    for existing_affiliation in existing_affiliations:
        if existing_affiliation == candidate_affiliation:
            return existing_affiliation
        if candidate_uri is not None and _kb_se_uri(existing_affiliation) == candidate_uri:
            # Same kb.se URI: the same organization, unless their names differ
            # in a language they share, in which case they probably express
            # specific institutions (same reasoning as in ModsFixer).
            if _same_affiliation_names(existing_affiliation, candidate_affiliation):
                return existing_affiliation
    return None


def _same_affiliation_names(existing_affiliation, candidate_affiliation):
    existing_name_by_lang = existing_affiliation.get("nameByLang", {})
    candidate_name_by_lang = candidate_affiliation.get("nameByLang", {})
    shared_languages = set(existing_name_by_lang) & set(candidate_name_by_lang)
    return all(
        existing_name_by_lang[language] == candidate_name_by_lang[language]
        for language in shared_languages
    )


def _merge_affiliation_name_by_lang(existing_affiliation, candidate_affiliation):
    candidate_name_by_lang = candidate_affiliation.get("nameByLang")
    existing_name_by_lang = existing_affiliation.get("nameByLang")
    if not candidate_name_by_lang or not isinstance(existing_name_by_lang, dict):
        return
    for language, name in candidate_name_by_lang.items():
        existing_name_by_lang.setdefault(language, name)


def _merge_contrib_ror_affiliations(master_contrib_affiliations, candidate_contrib_affiliations):
    for candidate_contrib_affiliation in candidate_contrib_affiliations:
        if (
            "identifiedBy" in candidate_contrib_affiliation
            and isinstance(candidate_contrib_affiliation["identifiedBy"], list)
            and len(candidate_contrib_affiliation["identifiedBy"]) > 0
        ):
            if isinstance(candidate_contrib_affiliation["identifiedBy"][0], dict):
                if candidate_contrib_affiliation["identifiedBy"][0].get("@type", "") == "ROR":
                    master_contrib_affiliations.append(candidate_contrib_affiliation)
    return master_contrib_affiliations
