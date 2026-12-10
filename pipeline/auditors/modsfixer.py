from pipeline.affiliations import clean_affiliations
from pipeline.auditors import BaseAuditor


class ModsFixer(BaseAuditor):
    """A class to do things that should've ideally been done in the MODS-to-JSON-LD XSLT, but weren't possible for some reason."""


    def __init__(self):
        self.name = ModsFixer.__name__


    def audit(self, publication, audit_events, _harvest_cache, _session):
        # The XSLT splits up affiliations by language, see pipeline.affiliations
        for contribution in publication.contributions:
            contribution.affiliations = clean_affiliations(contribution.affiliations)
        for funder in publication.funders:
            if funder.get("hasAffiliation"):
                funder["hasAffiliation"] = clean_affiliations(funder["hasAffiliation"])
        return publication, audit_events
