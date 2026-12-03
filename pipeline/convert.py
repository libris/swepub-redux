import re
from io import StringIO
from os import path

from pipeline.util import make_derived_from
from lxml.etree import parse, XSLT, XMLParser, Resolver, fromstring, LxmlError, XMLSyntaxError


# mods_to_xjsonld.xsl loads a couple of files from disk with document() on *every*
# transformation, so let's cache them.
class _CachingResolver(Resolver):
    def __init__(self):
        super().__init__()
        self._cache = {}

    def resolve(self, url, pubid, context):
        if url not in self._cache:
            if not path.isfile(url):
                return None
            with open(url, "rb") as f:
                self._cache[url] = f.read()
        return self.resolve_string(self._cache[url], context, base_url=url)


def _xsl_parser():
    parser = XMLParser()
    parser.resolvers.add(_CachingResolver())
    return parser


class ModsParser(object):
    IDENTIFIER = "{http://www.openarchives.org/OAI/2.0/}identifier"
    DATESTAMP = "{http://www.openarchives.org/OAI/2.0/}datestamp"
    MODS = "{http://www.loc.gov/mods/v3}mods"
    PARSED_XSL = parse(
        path.join(path.dirname(path.abspath(__file__)), "../resources/mods_to_xjsonld.xsl"),
        _xsl_parser(),
    )
    _convert = XSLT(PARSED_XSL)
    match = re.compile("&(?!(#\\d+|\\w+);)")

    def _xjson(self, x):
        if x.tag == "string":
            return "".join([y for y in x.itertext()])
        elif x.tag == "array":
            return [self._xjson(y) for y in x]
        elif x.tag == "dict":
            return {y.attrib["key"]: self._xjson(y) for y in x}

        return None

    def _components(self, xml, encode_ampsersand=False):
        """The OAI-PMH header identifier and datestamp, and the MODS element, of a record"""
        myid = None
        datestamp = None
        mods = None
        if encode_ampsersand:
            elems = parse(StringIO(self.match.sub("&amp;", xml))).getroot()
        else:
            elems = parse(StringIO(xml)).getroot()
        for elem in elems:
            for c in elem:
                if c.tag == ModsParser.IDENTIFIER:
                    myid = c.text
                elif c.tag == ModsParser.DATESTAMP:
                    datestamp = c.text
                elif c.tag == ModsParser.MODS:
                    mods = c
                    break

            if None not in (myid, mods):
                break

        return myid, datestamp, mods

    def parse_mods(self, xml, encode_ampersand=False):
        try:
            myid, datestamp, elem = self._components(xml, encode_ampersand)

            if elem is not None and len(elem):
                doc = self._xjson(fromstring(str(self._convert(elem))))
            else:
                doc = {}

            doc["@id"] = myid
            if datestamp and datestamp.strip():
                meta = doc.setdefault("meta", {"@type": "AdminMetadata"})
                derived_from = meta.setdefault("derivedFrom", [{"@type": "Record"}])
                derived_from[0]["generationDate"] = datestamp
            doc = self.strip(doc)

            # return {'publication': doc, 'events': {'mods_converter_version': self.PARSED_XSL.getroot().get('version')}}
            return doc
        except (LxmlError, XMLSyntaxError) as e:
            # logger.exception(e)
            raise e

    def strip(self, node):
        if isinstance(node, dict):
            return {k: self.strip(v) for k, v in node.items()}
        elif isinstance(node, list):
            return [self.strip(v) for v in node]
        elif isinstance(node, str):
            return node.strip()
        return node


def convert(body):
    doc = ModsParser().parse_mods(body)
    meta = doc.setdefault("meta", {})
    # The stylesheet gives us a single partial entry:
    # - publisher as a blank Organization with the recordContentSource code
    # - record timestamps from MODS and OAI-PMH
    meta["derivedFrom"] = [make_derived_from(doc["@id"], d) for d in meta.get("derivedFrom") or [{}]]
    return doc
