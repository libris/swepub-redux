def make_mappings(data):
    mappings = {}
    for term in data['@graph']:
        if term.get("owl:deprecated", "") == True or term.get("@type", "") != "Classification":
            continue

        if term.get("prefLabelByLang", {}).get("sv"):
            mappings[term["code"]] = {
                "eng": term["prefLabelByLang"]["en"],
                "swe": term["prefLabelByLang"]["sv"],
            }
            if "broader" in term:
                mappings[term["code"]]["broader"] = term['broader']['@id'].rsplit('/', 1)[-1]
            else:
                mappings[term["code"]]["broader"] = None
    return mappings


def build_tree_form(mappings):
    tree = {code: term.copy() for code, term in mappings.items()}

    for code, term in list(tree.items()):
        broader = term.get('broader')
        if broader:
            tree[broader].setdefault('subcategories', {})[code] = term

    for code in list(tree):
        if tree[code].pop('broader') is not None:
            del tree[code]

    return tree


def get_top_labels(tree):
    return {int(code): f"{code} {term['swe']}" for code, term in tree.items()}


def make_marc_category_documents(data):
    """Return the subject category documents that swepub.xsl (resources/oai_pmh) reads, made
    from the SSIF data: a dict of top level code ("1" to "6") -> XML document (str).

    Each document holds one MARC 650 field per category, in Swedish and in English:

        <categories>
          <sv>
            <datafield tag="650" ind1=" " ind2="7">
              <subfield code="a">Naturvetenskap</subfield>   (top level)
              <subfield code="x">Matematik</subfield>        (each level below it)
              <subfield code="2">hsv//swe</subfield>
              <subfield code="0">(SwePub)101</subfield>
            </datafield>
            ...
          </sv>
          <en>... (the same with English labels and hsv//eng)</en>
        </categories>

    Deprecated categories are included, since older records still use them. They have
    only a Swedish label and no broader category, so they get only a Swedish field, with
    the levels above them taken from the code (10602 is below 106, which is below 1).
    """
    from xml.sax.saxutils import escape

    terms = {}
    for term in data["@graph"]:
        if term.get("@type") == "Classification" and term.get("code"):
            terms[term["code"]] = term

    def label(term, lang):
        return term.get("prefLabelByLang", {}).get(lang) or term.get("labelByLang", {}).get(lang)

    def ancestors(code):
        term = terms[code]
        if "broader" in term:
            broader = term["broader"]["@id"].rsplit("/", 1)[-1]
        else:
            broader = next((code[:n] for n in (3, 1) if n < len(code) and code[:n] in terms), None)
        return ancestors(broader) + [code] if broader else [code]

    def field(code, lang, cataloguing_lang):
        labels = [label(terms[c], lang) for c in ancestors(code)]
        if None in labels:
            return None
        subfields = [("a", labels[0])] + [("x", text) for text in labels[1:]]
        subfields += [("2", f"hsv//{cataloguing_lang}"), ("0", f"(SwePub){code}")]
        lines = ['<datafield tag="650" ind1=" " ind2="7">']
        lines += [f'<subfield code="{c}">{escape(text)}</subfield>' for c, text in subfields]
        lines.append("</datafield>")
        return "\n".join(lines)

    documents = {}
    for top in "123456":
        codes = sorted(code for code in terms if code.startswith(top))
        parts = ['<?xml version="1.0" encoding="utf-8"?>', "<categories>"]
        for lang, cataloguing_lang in (("sv", "swe"), ("en", "eng")):
            parts.append(f"<{lang}>")
            parts += filter(None, (field(code, lang, cataloguing_lang) for code in codes))
            parts.append(f"</{lang}>")
        parts.append("</categories>")
        documents[top] = "\n".join(parts) + "\n"
    return documents
