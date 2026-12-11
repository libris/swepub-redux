import copy

from pipeline.affiliations import clean_affiliations
from pipeline.auditors.modsfixer import ModsFixer
from pipeline.publication import Publication

modsfixer = ModsFixer()

body = {
    "instanceOf": {
        "contribution": [
            {
                "@type": "Contribution",
                "agent": {
                    "@type": "Person",
                    "familyName": "Bar",
                    "givenName": "Foo",
                },
                "hasAffiliation": [
                    {
                        "@type": "Organization",
                        "identifiedBy": [
                            {
                                "@type": "URI",
                                "source": {"@type": "Source", "code": "kb.se"},
                                "value": "example.com",
                            }
                        ],
                        "nameByLang": {"sv": "authority kb.se, svenska"},
                    },
                    {
                        "@type": "Organization",
                        "identifiedBy": [
                            {
                                "@type": "URI",
                                "source": {"@type": "Source", "code": "kb.se"},
                                "value": "example.com",
                            }
                        ],
                        "nameByLang": {"en": "authority kb.se, English"},
                    },
                    {
                        "@type": "Organization",
                        "identifiedBy": [
                            {"@type": "ROR", "value": "https://ror.org/12345"}
                        ],
                        "nameByLang": {"en": "ROR org in English"},
                    },
                    {
                        "@type": "Organization",
                        "identifiedBy": [
                            {"@type": "ROR", "value": "https://ror.org/12345"}
                        ],
                        "nameByLang": {"sv": "ROR-org på svenska"},
                    },
                    {"@type": "Organization", "name": "Org without language specified"},
                ],
            }
        ]
    }
}


def test_should_merge_identical_ror_ids():
    publication = Publication(
        {
            "instanceOf": {
                "contribution": [
                    {
                        "@type": "Contribution",
                        "agent": {
                            "@type": "Person",
                            "familyName": "Bar",
                            "givenName": "Foo",
                        },
                        "hasAffiliation": [
                            {
                                "@type": "Organization",
                                "identifiedBy": [
                                    {"@type": "ROR", "value": "https://ror.org/12345"}
                                ],
                                "nameByLang": {"en": "ROR org in English"},
                            },
                            {
                                "@type": "Organization",
                                "identifiedBy": [
                                    {"@type": "ROR", "value": "https://ror.org/12345"}
                                ],
                                "nameByLang": {"sv": "ROR-org på svenska"},
                            },
                            {
                                "@type": "Organization",
                                "name": "Org without language specified",
                            },
                        ],
                    }
                ]
            }
        }
    )

    new_publication, _audit_events = modsfixer.audit(publication, [], None, None)

    assert new_publication.contributions[0].affiliations == [
        {
            "@type": "Organization",
            "nameByLang": {"en": "ROR org in English", "sv": "ROR-org på svenska"},
            "identifiedBy": [{"@type": "ROR", "value": "https://ror.org/12345"}],
        },
        {"@type": "Organization", "name": "Org without language specified"},
    ]


def test_should_not_merge_nonidentical_ror_ids():
    publication = Publication(
        {
            "instanceOf": {
                "contribution": [
                    {
                        "@type": "Contribution",
                        "agent": {
                            "@type": "Person",
                            "familyName": "Bar",
                            "givenName": "Foo",
                        },
                        "hasAffiliation": [
                            {
                                "@type": "Organization",
                                "identifiedBy": [
                                    {"@type": "ROR", "value": "https://ror.org/12345"}
                                ],
                                "nameByLang": {"en": "ROR org in English"},
                            },
                            {
                                "@type": "Organization",
                                "identifiedBy": [
                                    {"@type": "ROR", "value": "https://ror.org/67890"}
                                ],
                                "nameByLang": {"sv": "ROR-org på svenska"},
                            },
                        ],
                    }
                ]
            }
        }
    )

    new_publication, _audit_events = modsfixer.audit(publication, [], None, None)

    assert new_publication.contributions[0].affiliations == [
        {
            "@type": "Organization",
            "nameByLang": {"en": "ROR org in English"},
            "identifiedBy": [{"@type": "ROR", "value": "https://ror.org/12345"}],
        },
        {
            "@type": "Organization",
            "nameByLang": {"sv": "ROR-org på svenska"},
            "identifiedBy": [{"@type": "ROR", "value": "https://ror.org/67890"}],
        },
    ]


def test_should_merge_kb_se_authority_if_different_languages():
    publication = Publication(
        {
            "instanceOf": {
                "contribution": [
                    {
                        "@type": "Contribution",
                        "agent": {
                            "@type": "Person",
                            "familyName": "Bar",
                            "givenName": "Foo",
                        },
                        "hasAffiliation": [
                            {
                                "@type": "Organization",
                                "identifiedBy": [
                                    {
                                        "@type": "URI",
                                        "source": {"@type": "Source", "code": "kb.se"},
                                        "value": "example.com",
                                    }
                                ],
                                "nameByLang": {"sv": "authority kb.se, svenska"},
                            },
                            {
                                "@type": "Organization",
                                "identifiedBy": [
                                    {
                                        "@type": "URI",
                                        "source": {"@type": "Source", "code": "kb.se"},
                                        "value": "example.com",
                                    }
                                ],
                                "nameByLang": {"en": "authority kb.se, English"},
                            },
                        ],
                    }
                ]
            }
        }
    )

    new_publication, _audit_events = modsfixer.audit(publication, [], None, None)

    assert new_publication.contributions[0].affiliations == [
        {
            "@type": "Organization",
            "nameByLang": {
                "sv": "authority kb.se, svenska",
                "en": "authority kb.se, English",
            },
            "identifiedBy": [
                {
                    "@type": "URI",
                    "source": {"@type": "Source", "code": "kb.se"},
                    "value": "example.com",
                }
            ],
        }
    ]


def test_should_not_merge_kb_se_authority_if_same_language():
    publication = Publication(
        {
            "instanceOf": {
                "contribution": [
                    {
                        "@type": "Contribution",
                        "agent": {
                            "@type": "Person",
                            "familyName": "Bar",
                            "givenName": "Foo",
                        },
                        "hasAffiliation": [
                            {
                                "@type": "Organization",
                                "identifiedBy": [
                                    {
                                        "@type": "URI",
                                        "source": {"@type": "Source", "code": "kb.se"},
                                        "value": "example.com",
                                    }
                                ],
                                "nameByLang": {"sv": "en institution"},
                            },
                            {
                                "@type": "Organization",
                                "identifiedBy": [
                                    {
                                        "@type": "URI",
                                        "source": {"@type": "Source", "code": "kb.se"},
                                        "value": "example.com",
                                    }
                                ],
                                "nameByLang": {"sv": "en annan institution"},
                            },
                        ],
                    }
                ]
            }
        }
    )

    new_publication, _audit_events = modsfixer.audit(publication, [], None, None)

    assert new_publication.contributions[0].affiliations == [
        {
            "@type": "Organization",
            "identifiedBy": [
                {
                    "@type": "URI",
                    "source": {"@type": "Source", "code": "kb.se"},
                    "value": "example.com",
                }
            ],
            "nameByLang": {"sv": "en institution"},
        },
        {
            "@type": "Organization",
            "identifiedBy": [
                {
                    "@type": "URI",
                    "source": {"@type": "Source", "code": "kb.se"},
                    "value": "example.com",
                }
            ],
            "nameByLang": {"sv": "en annan institution"},
        },
    ]


def test_should_merge_multiple_orgs_split_by_language():
    publication = Publication(
        {
            "instanceOf": {
                "contribution": [
                    {
                        "@type": "Contribution",
                        "agent": {
                            "@type": "Person",
                            "familyName": "Bar",
                            "givenName": "Foo",
                        },
                        "hasAffiliation": [
                            {
                                "@type": "Organization",
                                "identifiedBy": [
                                    {
                                        "@type": "URI",
                                        "source": {"@type": "Source", "code": "kb.se"},
                                        "value": "example.com",
                                    }
                                ],
                                "nameByLang": {"swe": "Exempeluniversitetet"},
                            },
                            {
                                "@type": "Organization",
                                "identifiedBy": [
                                    {
                                        "@type": "URI",
                                        "source": {"@type": "Source", "code": "kb.se"},
                                        "value": "example.com",
                                    }
                                ],
                                "nameByLang": {"eng": "Example University"},
                            },
                            {
                                "@type": "Organization",
                                "identifiedBy": [
                                    {
                                        "@type": "URI",
                                        "source": {"@type": "Source", "code": "kb.se"},
                                        "value": "other.com",
                                    }
                                ],
                                "nameByLang": {"swe": "Annat universitet"},
                            },
                            {
                                "@type": "Organization",
                                "identifiedBy": [
                                    {
                                        "@type": "URI",
                                        "source": {"@type": "Source", "code": "kb.se"},
                                        "value": "other.com",
                                    }
                                ],
                                "nameByLang": {"eng": "Other University"},
                            },
                        ],
                    }
                ]
            }
        }
    )

    new_publication, _audit_events = modsfixer.audit(publication, [], None, None)

    assert new_publication.contributions[0].affiliations == [
        {
            "@type": "Organization",
            "nameByLang": {"swe": "Exempeluniversitetet", "eng": "Example University"},
            "identifiedBy": [
                {
                    "@type": "URI",
                    "source": {"@type": "Source", "code": "kb.se"},
                    "value": "example.com",
                }
            ],
        },
        {
            "@type": "Organization",
            "nameByLang": {"swe": "Annat universitet", "eng": "Other University"},
            "identifiedBy": [
                {
                    "@type": "URI",
                    "source": {"@type": "Source", "code": "kb.se"},
                    "value": "other.com",
                }
            ],
        },
    ]


def test_should_merge_funder_affiliations():
    publication = Publication(
        {
            "instanceOf": {"contribution": []},
            "swepub:funder": [
                {
                    "@type": "Organization",
                    "name": "Funder",
                    "hasAffiliation": [
                        {
                            "@type": "Organization",
                            "identifiedBy": [{"@type": "ROR", "value": "https://ror.org/12345"}],
                            "nameByLang": {"en": "ROR org in English"},
                        },
                        {
                            "@type": "Organization",
                            "identifiedBy": [{"@type": "ROR", "value": "https://ror.org/12345"}],
                            "nameByLang": {"sv": "ROR-org på svenska"},
                        },
                    ],
                },
                {"@type": "Organization", "name": "Funder without affiliation"},
            ],
        }
    )

    new_publication, _audit_events = modsfixer.audit(publication, [], None, None)

    assert new_publication.body["swepub:funder"] == [
        {
            "@type": "Organization",
            "name": "Funder",
            "hasAffiliation": [
                {
                    "@type": "Organization",
                    "nameByLang": {"en": "ROR org in English", "sv": "ROR-org på svenska"},
                    "identifiedBy": [{"@type": "ROR", "value": "https://ror.org/12345"}],
                }
            ],
        },
        {"@type": "Organization", "name": "Funder without affiliation"},
    ]


def _liu_sub_org(name):
    liu = {
        "@type": "Organization",
        "nameByLang": {"sv": "Linköpings universitet"},
        "identifiedBy": [
            {"@type": "URI", "value": "liu.se", "source": {"code": "kb.se", "@type": "Source"}}
        ],
    }
    return {
        "@type": "Organization",
        "isPartOf": [dict(liu), dict(liu)],
        "nameByLang": {"sv": name},
        "identifiedBy": [
            {"@type": "Local", "value": name, "source": {"code": "liu.se", "@type": "Source"}}
        ],
    }


def _contribution_with(affiliations):
    return Publication(
        {
            "instanceOf": {
                "contribution": [
                    {
                        "@type": "Contribution",
                        "agent": {"@type": "Person", "familyName": "Bar", "givenName": "Foo"},
                        "hasAffiliation": affiliations,
                    }
                ]
            }
        }
    )


def test_should_dedupe_parent_organizations():
    publication = _contribution_with([_liu_sub_org("Geriatrik"), _liu_sub_org("Hälsouniversitetet")])
    result, _ = modsfixer.audit(publication, [], None, None)
    affiliations = result.contributions[0].affiliations
    assert len(affiliations) == 2
    for affiliation in affiliations:
        assert affiliation["isPartOf"] == [
            {
                "@type": "Organization",
                "nameByLang": {"sv": "Linköpings universitet"},
                "identifiedBy": [
                    {"@type": "URI", "value": "liu.se", "source": {"code": "kb.se", "@type": "Source"}}
                ],
            }
        ]


def test_should_drop_exact_duplicate_affiliations():
    publication = _contribution_with([{"@type": "Organization", "name": "X"}, {"@type": "Organization", "name": "X"}])
    result, _ = modsfixer.audit(publication, [], None, None)
    assert result.contributions[0].affiliations == [{"@type": "Organization", "name": "X"}]


def test_should_merge_local_ids_split_by_language():
    def lu(lang, name):
        return {
            "@type": "Organization",
            "nameByLang": {lang: name},
            "identifiedBy": [
                {
                    "@type": "Local",
                    "value": "fa76bcc4-c16d-4aee-b63d-bd86bbefd84d",
                    "source": {"code": "lu.se", "@type": "Source"},
                }
            ],
        }

    publication = _contribution_with([lu("en", "Neurology, Lund"), lu("sv", "Neurologi, Lund")])
    result, _ = modsfixer.audit(publication, [], None, None)
    affiliations = result.contributions[0].affiliations
    assert len(affiliations) == 1
    assert affiliations[0]["nameByLang"] == {"en": "Neurology, Lund", "sv": "Neurologi, Lund"}


def test_should_not_merge_local_ids_with_same_language():
    def org(name):
        return {
            "@type": "Organization",
            "nameByLang": {"sv": name},
            "identifiedBy": [{"@type": "Local", "value": "1", "source": {"code": "x.se", "@type": "Source"}}],
        }

    publication = _contribution_with([org("A"), org("B")])
    result, _ = modsfixer.audit(publication, [], None, None)
    assert len(result.contributions[0].affiliations) == 2


def test_should_drop_freetext_affiliation_matching_identified_one():
    geriatrik = _liu_sub_org("Geriatrik")
    publication = _contribution_with(
        [
            geriatrik,
            {"@type": "Organization", "name": "geriatrik "},
            {"@type": "Organization", "name": "Linköpings  universitet"},
            # Only words of Geriatrik and its parent Linköpings universitet
            {"@type": "Organization", "name": "Geriatrik, Linköping"},
            {"@type": "Organization", "name": "Geriatrik, Region Östergötland"},
        ]
    )
    result, _ = modsfixer.audit(publication, [], None, None)
    affiliations = result.contributions[0].affiliations
    assert len(affiliations) == 2
    assert affiliations[0]["nameByLang"] == {"sv": "Geriatrik"}
    assert affiliations[1] == {"@type": "Organization", "name": "Geriatrik, Region Östergötland"}


def test_should_keep_freetext_affiliation_without_identified_match():
    publication = _contribution_with([{"@type": "Organization", "name": "X"}, {"@type": "Organization", "name": "Y"}])
    result, _ = modsfixer.audit(publication, [], None, None)
    assert len(result.contributions[0].affiliations) == 2


def _kb_liu(lang, name):
    return {
        "@type": "Organization",
        "nameByLang": {lang: name},
        "identifiedBy": [{"@type": "URI", "value": "liu.se", "source": {"code": "kb.se", "@type": "Source"}}],
    }


def _local_geriatrik(lang, name, parents):
    return {
        "@type": "Organization",
        "nameByLang": {lang: name},
        "isPartOf": parents,
        "identifiedBy": [{"@type": "Local", "value": "G1", "source": {"code": "liu.se", "@type": "Source"}}],
    }


def test_should_keep_all_parent_languages_when_merging_local_ids():
    parents = lambda: [_kb_liu("sv", "Linköpings universitet"), _kb_liu("en", "Linköping University")]
    publication = _contribution_with(
        [_local_geriatrik("sv", "Geriatrik", parents()), _local_geriatrik("en", "Geriatrics", parents())]
    )
    result, _ = modsfixer.audit(publication, [], None, None)
    affiliations = result.contributions[0].affiliations
    assert len(affiliations) == 1
    assert affiliations[0]["nameByLang"] == {"sv": "Geriatrik", "en": "Geriatrics"}
    assert affiliations[0]["isPartOf"] == [
        {
            "@type": "Organization",
            "nameByLang": {"sv": "Linköpings universitet", "en": "Linköping University"},
            "identifiedBy": [{"@type": "URI", "value": "liu.se", "source": {"code": "kb.se", "@type": "Source"}}],
        }
    ]


def test_should_be_idempotent():
    affiliations = [
        _kb_liu("sv", "Linköpings universitet"),
        _kb_liu("en", "Linköping University"),
        _local_geriatrik("sv", "Geriatrik", [_kb_liu("sv", "Linköpings universitet")]),
        _local_geriatrik("en", "Geriatrics", [_kb_liu("en", "Linköping University")]),
        {"@type": "Organization", "name": "Something else"},
    ]
    once, _ = modsfixer.audit(_contribution_with(copy.deepcopy(affiliations)), [], None, None)
    once_affiliations = copy.deepcopy(once.contributions[0].affiliations)
    twice, _ = modsfixer.audit(_contribution_with(copy.deepcopy(once_affiliations)), [], None, None)
    assert twice.contributions[0].affiliations == once_affiliations
    # Merging an already merged list with itself shouldn't lose anything either
    doubled, _ = modsfixer.audit(_contribution_with(copy.deepcopy(once_affiliations) * 2), [], None, None)
    assert doubled.contributions[0].affiliations == once_affiliations


def test_should_drop_exact_duplicate_local_affiliations():
    parents = lambda: [_kb_liu("sv", "Linköpings universitet")]
    publication = _contribution_with(
        [_local_geriatrik("sv", "Geriatrik", parents()), _local_geriatrik("sv", "Geriatrik", parents())]
    )
    result, _ = modsfixer.audit(publication, [], None, None)
    assert result.contributions[0].affiliations == [_local_geriatrik("sv", "Geriatrik", parents())]


def test_should_keep_affiliation_order():
    ki = {
        "@type": "Organization",
        "nameByLang": {"sv": "Karolinska Institutet"},
        "identifiedBy": [{"@type": "URI", "value": "ki.se", "source": {"code": "kb.se", "@type": "Source"}}],
    }
    publication = _contribution_with(
        [
            {"@type": "Organization", "name": "Free text first"},
            _local_geriatrik("sv", "Geriatrik", [_kb_liu("sv", "Linköpings universitet")]),
            ki,
            _local_geriatrik("en", "Geriatrics", [_kb_liu("en", "Linköping University")]),
        ]
    )
    result, _ = modsfixer.audit(publication, [], None, None)
    affiliations = result.contributions[0].affiliations
    assert affiliations[0] == {"@type": "Organization", "name": "Free text first"}
    assert affiliations[1]["nameByLang"] == {"sv": "Geriatrik", "en": "Geriatrics"}
    assert affiliations[2] == ki
    assert len(affiliations) == 3


def test_should_merge_affiliation_into_the_same_parent_organization():
    # The XSLT doesn't give these, but the merger can, so it's handled the same way
    publication = _contribution_with(
        [
            _local_geriatrik("sv", "Geriatrik", [_kb_liu("sv", "Linköpings universitet")]),
            _kb_liu("en", "Linköping University"),
        ]
    )
    result, _ = modsfixer.audit(publication, [], None, None)
    assert result.contributions[0].affiliations == [
        _local_geriatrik(
            "sv",
            "Geriatrik",
            [
                {
                    "@type": "Organization",
                    "nameByLang": {"sv": "Linköpings universitet", "en": "Linköping University"},
                    "identifiedBy": [{"@type": "URI", "value": "liu.se", "source": {"code": "kb.se", "@type": "Source"}}],
                }
            ],
        )
    ]


def _kb_sub_org(lang, name, parents):
    return {
        "@type": "Organization",
        "nameByLang": {lang: name},
        "isPartOf": parents,
        "identifiedBy": [{"@type": "URI", "value": "liu.se/ime", "source": {"code": "kb.se", "@type": "Source"}}],
    }


def test_should_keep_is_part_of_when_grouping_kb_se_affiliations():
    publication = _contribution_with(
        [
            _kb_sub_org("sv", "Institutionen för medicin", [_kb_liu("sv", "Linköpings universitet")]),
            _kb_sub_org("en", "Department of Medicine", [_kb_liu("en", "Linköping University")]),
        ]
    )
    result, _ = modsfixer.audit(publication, [], None, None)
    affiliations = result.contributions[0].affiliations
    assert len(affiliations) == 1
    assert affiliations[0]["nameByLang"] == {"sv": "Institutionen för medicin", "en": "Department of Medicine"}
    assert affiliations[0]["isPartOf"] == [
        {
            "@type": "Organization",
            "nameByLang": {"sv": "Linköpings universitet", "en": "Linköping University"},
            "identifiedBy": [{"@type": "URI", "value": "liu.se", "source": {"code": "kb.se", "@type": "Source"}}],
        }
    ]


def test_should_keep_is_part_of_when_grouping_ror_affiliations():
    def ror(lang, name):
        return {
            "@type": "Organization",
            "nameByLang": {lang: name},
            "isPartOf": [{"@type": "Organization", "name": "Parent"}],
            "identifiedBy": [{"@type": "ROR", "value": "https://ror.org/05ynxx418"}],
        }

    result, _ = modsfixer.audit(_contribution_with([ror("sv", "A"), ror("en", "B")]), [], None, None)
    affiliations = result.contributions[0].affiliations
    assert len(affiliations) == 1
    assert affiliations[0]["nameByLang"] == {"sv": "A", "en": "B"}
    assert affiliations[0]["isPartOf"] == [{"@type": "Organization", "name": "Parent"}]


def test_should_not_modify_input_affiliations():
    affiliations = [
        _local_geriatrik("sv", "Geriatrik", [_kb_liu("sv", "Linköpings universitet"), _kb_liu("en", "Linköping University")]),
        _local_geriatrik("en", "Geriatrics", [_kb_liu("en", "Linköping University")]),
        {"@type": "Organization", "name": "Geriatrik"},
    ]
    original = copy.deepcopy(affiliations)
    clean_affiliations(affiliations)
    assert affiliations == original


def test_should_drop_freetext_differing_only_in_case_and_whitespace():
    publication = _contribution_with(
        [
            {"@type": "Organization", "name": "Institutionen för X"},
            {"@type": "Organization", "name": "institutionen  för x "},
            {"@type": "Organization", "name": "Institutionen för Y"},
        ]
    )
    result, _ = modsfixer.audit(publication, [], None, None)
    assert result.contributions[0].affiliations == [
        {"@type": "Organization", "name": "Institutionen för X"},
        {"@type": "Organization", "name": "Institutionen för Y"},
    ]


def test_should_drop_redundant_freetext_in_parent_organizations():
    publication = _contribution_with(
        [
            _local_geriatrik(
                "sv",
                "Geriatrik",
                [
                    _kb_liu("sv", "Linköpings universitet"),
                    {"@type": "Organization", "name": "Linköpings universitet"},
                    {"@type": "Organization", "name": "Hälsouniversitetet"},
                ],
            )
        ]
    )
    result, _ = modsfixer.audit(publication, [], None, None)
    assert result.contributions[0].affiliations[0]["isPartOf"] == [
        _kb_liu("sv", "Linköpings universitet"),
        {"@type": "Organization", "name": "Hälsouniversitetet"},
    ]


def _kb_liu_without_language(name):
    # MODS affiliation without lang: name instead of nameByLang
    return {
        "@type": "Organization",
        "name": name,
        "identifiedBy": [{"@type": "URI", "value": "liu.se", "source": {"code": "kb.se", "@type": "Source"}}],
    }


def test_should_merge_kb_se_names_differing_only_in_case_and_whitespace():
    publication = _contribution_with([_kb_liu("sv", "Linköpings universitet"), _kb_liu("sv", "linköpings  universitet ")])
    result, _ = modsfixer.audit(publication, [], None, None)
    assert result.contributions[0].affiliations == [_kb_liu("sv", "Linköpings universitet")]


def test_should_merge_identified_affiliation_without_language_into_its_language_twin():
    publication = _contribution_with(
        [
            _kb_liu("sv", "Linköpings universitet"),
            _kb_liu("en", "Linköping University"),
            _kb_liu_without_language("Linköping  University"),
        ]
    )
    result, _ = modsfixer.audit(publication, [], None, None)
    assert result.contributions[0].affiliations == [
        {
            "@type": "Organization",
            "nameByLang": {"sv": "Linköpings universitet", "en": "Linköping University"},
            "identifiedBy": [{"@type": "URI", "value": "liu.se", "source": {"code": "kb.se", "@type": "Source"}}],
        }
    ]


def test_should_give_identified_affiliation_without_language_the_languages_of_its_twin():
    publication = _contribution_with(
        [_kb_liu_without_language("Linköpings universitet"), _kb_liu("sv", "Linköpings universitet")]
    )
    result, _ = modsfixer.audit(publication, [], None, None)
    assert result.contributions[0].affiliations == [_kb_liu("sv", "Linköpings universitet")]


def test_should_not_merge_identified_affiliation_without_language_with_other_names():
    # The names can't be compared by language, so merging could lose e.g. a department name
    affiliations = [
        _kb_liu("sv", "Linköpings universitet"),
        _kb_liu_without_language("Institutionen för X"),
        _kb_liu_without_language("Institutionen för Y"),
    ]
    result, _ = modsfixer.audit(_contribution_with(copy.deepcopy(affiliations)), [], None, None)
    assert result.contributions[0].affiliations == affiliations


def test_should_not_merge_ror_affiliation_without_language_with_other_names():
    def ror(name_key, name):
        return {
            "@type": "Organization",
            name_key: name,
            "identifiedBy": [{"@type": "ROR", "value": "https://ror.org/05ynxx418"}],
        }

    affiliations = [ror("nameByLang", {"sv": "Linköpings universitet"}), ror("name", "LiU")]
    result, _ = modsfixer.audit(_contribution_with(copy.deepcopy(affiliations)), [], None, None)
    assert result.contributions[0].affiliations == affiliations


def test_should_merge_converted_affiliations_with_parent_without_language():
    from pipeline.convert import convert

    record = """
        <record xmlns="http://www.openarchives.org/OAI/2.0/">
          <header><identifier>oai:example:1</identifier></header>
          <metadata>
            <mods xmlns="http://www.loc.gov/mods/v3" version="3.2">
              <titleInfo><title>A title</title></titleInfo>
              <genre authority="svep" type="publicationType">art</genre>
              <name type="personal">
                <namePart type="family">Bar</namePart>
                <namePart type="given">Foo</namePart>
                <role><roleTerm type="code" authority="marcrelator">aut</roleTerm></role>
                <affiliation authority="kb.se" valueURI="lu.se">Lunds universitet</affiliation>
                <affiliation lang="swe" authority="lu.se" valueURI="v1000032">Humanistiska och teologiska fakulteterna</affiliation>
                <affiliation lang="eng" authority="lu.se" valueURI="v1000032">Joint Faculties of Humanities and Theology</affiliation>
              </name>
            </mods>
          </metadata>
        </record>
    """
    result, _ = modsfixer.audit(Publication(convert(record)), [], None, None)
    assert result.contributions[0].affiliations == [
        {
            "@type": "Organization",
            "nameByLang": {
                "sv": "Humanistiska och teologiska fakulteterna",
                "en": "Joint Faculties of Humanities and Theology",
            },
            "identifiedBy": [{"@type": "Local", "value": "v1000032", "source": {"@type": "Source", "code": "lu.se"}}],
            "isPartOf": [
                {
                    "@type": "Organization",
                    "name": "Lunds universitet",
                    "identifiedBy": [{"@type": "URI", "value": "lu.se", "source": {"@type": "Source", "code": "kb.se"}}],
                }
            ],
        }
    ]
