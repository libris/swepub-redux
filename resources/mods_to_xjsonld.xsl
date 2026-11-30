<?xml version="1.0" encoding="UTF-8"?>
<xsl:stylesheet
    xmlns:xsl="http://www.w3.org/1999/XSL/Transform"
    xmlns:mods="http://www.loc.gov/mods/v3"
    xmlns:xlink="http://www.w3.org/1999/xlink"
    xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance"
    version="1.0"
    xmlns:exsl="http://exslt.org/common"
    xmlns:set="http://exslt.org/sets"
    extension-element-prefixes="exsl set">

    <xsl:output indent="yes" encoding="UTF-8"/>

    <xsl:variable name="ssif_scheme" select="document('ssif_scheme.xml')/value" />
    <xsl:variable name="langmap" select="document('langmap.xml')/langmap/lang"/>

    <xsl:template match="/">
        <xsl:apply-templates select="*"/>
    </xsl:template>

    <xsl:template match="mods:mods">
        <!-- classify relatedItems: some type = host are actually not hosts but end up as relatedTo or funding contributions -->
        <!-- swepub:HostType genres (see definitions swepub/terms.ttl): not actual hosts, mapped to relatedTo.
             dataset keeps the Instance shape, the others become a Resource with a label. -->
        <xsl:variable name="is_part_of" select="mods:relatedItem[@type = 'host'][not(mods:genre = 'dataset' or mods:genre = 'project' or mods:genre = 'programme' or mods:genre = 'grantAgreement' or mods:genre = 'initiative' or mods:genre = 'event')][not(mods:name/mods:role/mods:roleTerm = 'fnd' and not(mods:genre))]"/>
        <xsl:variable name="related_to" select="mods:relatedItem[@type = 'host'][mods:genre = 'dataset' or mods:genre = 'project' or mods:genre = 'programme' or mods:genre = 'grantAgreement' or mods:genre = 'initiative' or mods:genre = 'event']"/>
        <xsl:variable name="funding_only" select="mods:relatedItem[@type = 'host'][not(mods:genre)][mods:name/mods:role/mods:roleTerm = 'fnd']"/>
        <xsl:variable name="series" select="mods:relatedItem[@type = 'series']"/>
        <xsl:variable name="constituents" select="mods:relatedItem[@type = 'constituent']"/>

        <dict>
            <string key="@context">https://id.kb.se/context.jsonld</string>
            <string key="@id"/>
            <xsl:choose>
                <xsl:when test="mods:physicalDescription/mods:form">
                    <xsl:apply-templates select="mods:physicalDescription/mods:form" mode="instance-type"/>
                </xsl:when>
                <xsl:otherwise>
                    <string key="@type">Instance</string>
                     <xsl:variable name="componentPart">
                        <xsl:call-template name="component-part"/>
                    </xsl:variable>
                    <xsl:if test="string($componentPart) != ''">
                        <array key="category">
                            <xsl:copy-of select="$componentPart"/>
                        </array>
                    </xsl:if>
                </xsl:otherwise>
            </xsl:choose>
            <dict key="instanceOf">
                <string key="@type">Monograph</string>
                <array key="category">
                    <xsl:call-template name="work_type"/>
                    <xsl:call-template name="type"/>
                    <xsl:call-template name="type_valueuri"/>
                </array>
                <xsl:call-template name="content_type"/>
                <array key="language">
                    <xsl:for-each select="mods:language/mods:languageTerm[@type = 'code']">
                        <dict>
                            <string key="@type">Language</string>
                            <string key="@id">https://id.kb.se/language/<xsl:value-of select="."/></string>
                            <string key="code"><xsl:value-of select="."/></string>
                            <string key="langCode"><xsl:value-of select="."/></string>
                            <dict key="source">
                                <string key="@type">Source</string>
                                <string key="code"><xsl:value-of select="@authority"/></string>
                            </dict>
                        </dict>
                    </xsl:for-each>
                    <xsl:for-each select="mods:language/mods:languageTerm[not(@type)]">
                        <dict>
                            <string key="@type">Language</string>
                            <string key="@id">https://id.kb.se/language/<xsl:value-of select="text()"/></string>
                            <string key="code"><xsl:value-of select="text()"/></string>
                        </dict>
                    </xsl:for-each>
                </array>
                
                <xsl:if test="mods:abstract">
                    <array key="summary">
                        <xsl:for-each select="mods:abstract">
                            <dict>
                                <string key="@type">Summary</string>
                                <string key="label"><xsl:value-of select="text()"/></string>
                                <xsl:if test="@lang">
                                    <dict key="language">
                                        <string key="@type">Language</string>
                                        <string key="@id">https://id.kb.se/language/<xsl:value-of select="@lang"/></string>
                                        <string key="code"><xsl:value-of select="@lang"/></string>
                                    </dict>
                                </xsl:if>
                            </dict>
                        </xsl:for-each>
                    </array>
                </xsl:if>
                <array key="contribution">
                    <xsl:call-template name="names"/>
                     <xsl:for-each select="$funding_only">
                        <xsl:call-template name="names"/>
                    </xsl:for-each>
                </array>
                <xsl:if test="mods:subject[(@authority != 'uka.se') or not(@authority)]">
                    <array key="keyword">
                        <xsl:call-template name="subjects"/>
                    </array>
                </xsl:if>
                <xsl:if test="mods:classification | mods:subject[@authority = 'uka.se' and @xlink:href]">
                    <array key="classification">
                        <xsl:apply-templates select="mods:classification"/>
                        <xsl:call-template name="uka_subjects_as_classification"/>
                    </array>
                </xsl:if>
                <array key="hasNote">
                    <xsl:if test="mods:note[@type = 'creatorCount']">
                        <dict>
                            <string key="@type">CreatorCount</string>
                            <string key="label"><xsl:value-of select="mods:note[@type = 'creatorCount']"/></string>
                        </dict>
                    </xsl:if>
                    <dict>
                        <string key="@type">PublicationStatus</string>
                        <xsl:choose>
                            <xsl:when test="mods:note[@type = 'publicationStatus' and @valueURI]">
                                <string key="@id"><xsl:value-of select="mods:note[@type = 'publicationStatus' and @valueURI]/@valueURI"/></string>
                            </xsl:when>
                            <xsl:when test="mods:note[@type = 'publicationStatus'] = 'Published'">
                                <string key="@id">https://id.kb.se/term/swepub/Published</string>
                            </xsl:when>
                            <xsl:when test="not(mods:note[@type = 'publicationStatus'])">
                                <string key="@id">https://id.kb.se/term/swepub/Published</string>
                            </xsl:when>
                            <xsl:when test="mods:note[@type = 'publicationStatus'] = 'Preprint'">
                                <string key="@id">https://id.kb.se/term/swepub/Preprint</string>
                            </xsl:when>
                            <xsl:when test="mods:note[@type = 'publicationStatus'] = 'Submitted'">
                                <string key="@id">https://id.kb.se/term/swepub/Submitted</string>
                            </xsl:when>
                            <xsl:when test="mods:note[@type = 'publicationStatus'] = 'Accepted'">
                                <string key="@id">https://id.kb.se/term/swepub/Accepted</string>
                            </xsl:when>
                            <xsl:when test="mods:note[@type = 'publicationStatus'] = 'In press'">
                                <string key="@id">https://id.kb.se/term/swepub/InPress</string>
                            </xsl:when>
                            <xsl:when test="mods:note[@type = 'publicationStatus'] = 'Epub ahead of print/Online first'">
                                <string key="@id">https://id.kb.se/term/swepub/EpubAheadOfPrintOnlineFirst</string>
                            </xsl:when>
                            <xsl:when test="mods:note[@type = 'publicationStatus'] = 'Retracted'">
                                <string key="@id">https://id.kb.se/term/swepub/Retracted</string>
                            </xsl:when>
                            <xsl:when test="mods:note[@type = 'publicationStatus']">
                                <string key="label"><xsl:value-of select="mods:note[@type = 'publicationStatus']"/></string>
                            </xsl:when>
                        </xsl:choose>
                    </dict>
                    <xsl:for-each select="mods:note[not(@type)]">
                        <dict>
                            <string key="@type">Note</string>
                            <string key="label"><xsl:value-of select="."/></string>
                        </dict>
                    </xsl:for-each>
                </array>
            </dict>
            <array key="hasTitle">
                <xsl:apply-templates select="mods:titleInfo"/>
            </array>
            
            <xsl:call-template name="part">
                <xsl:with-param name="hosts" select="$is_part_of"/>
            </xsl:call-template>
            
            <xsl:if test="mods:physicalDescription/mods:extent">
                <dict key="extent">
                    <string key="@type">Extent</string>
                    <string key="label"><xsl:value-of select="mods:physicalDescription/mods:extent"/></string>
                </dict>
            </xsl:if>

            <xsl:call-template name="identifiers"/>

            <xsl:call-template name="funders">
                <xsl:with-param name="names" select="mods:name[mods:role/mods:roleTerm = 'fnd'] | $funding_only/mods:name[mods:role/mods:roleTerm = 'fnd']"/>
            </xsl:call-template>

            <xsl:if test="$is_part_of">
                <array key="isPartOf">
                    <xsl:for-each select="$is_part_of">
                        <dict>
                            <xsl:call-template name="relatedItem">
                                <xsl:with-param name="relatedItem" select="." />
                            </xsl:call-template>
                            <xsl:if test="$series">
                                <xsl:call-template name="seriesMembership">
                                    <xsl:with-param name="series" select="$series"/>
                                </xsl:call-template>
                            </xsl:if>
                        </dict>
                    </xsl:for-each>
                </array>
            </xsl:if>

            <!-- With no hosting publication, series memberships go directly on the publication -->
            <xsl:if test="$series and not($is_part_of)">
                <xsl:call-template name="seriesMembership">
                    <xsl:with-param name="series" select="$series"/>
                </xsl:call-template>
            </xsl:if>

            <xsl:if test="$related_to">
                <array key="relatedTo">
                    <xsl:for-each select="$related_to">
                        <dict>
                            <xsl:choose>
                                <xsl:when test="mods:genre = 'dataset'">
                                    <xsl:call-template name="relatedItem">
                                        <xsl:with-param name="relatedItem" select="." />
                                    </xsl:call-template>
                                </xsl:when>
                                <xsl:otherwise>
                                    <xsl:call-template name="relatedResource"/>
                                </xsl:otherwise>
                            </xsl:choose>
                        </dict>
                    </xsl:for-each>
                </array>
            </xsl:if>

            <xsl:if test="$constituents">
                <array key="hasPart">
                    <xsl:for-each select="$constituents">
                        <dict>
                            <xsl:call-template name="relatedItem">
                                <xsl:with-param name="relatedItem" select="." />
                            </xsl:call-template>
                        </dict>
                    </xsl:for-each>
                </array>
            </xsl:if>
            <xsl:if test="mods:recordInfo">
                <dict key="meta">
                    <string key="@type">AdminMetadata</string>
                    <xsl:if test="mods:recordInfo/mods:recordContentSource">
                        <!-- derivedFrom is completed by pipeline/convert.py -->
                        <array key="derivedFrom">
                            <dict>
                                <string key="@type">Record</string>
                                <dict key="publisher">
                                    <string key="@type">Organization</string>
                                    <string key="code"><xsl:value-of select="mods:recordInfo/mods:recordContentSource"/></string>
                                </dict>
                            </dict>
                        </array>
                    </xsl:if>
                    <xsl:if test="mods:recordInfo/mods:recordContentSource/@authority">
                        <dict key="source">
                            <string key ="@type">Source</string>
                            <string key="value"><xsl:value-of select="mods:recordInfo/mods:recordContentSource/@authority"/></string>
                        </dict>
                    </xsl:if>
                    <xsl:if test="mods:recordInfo/mods:recordCreationDate">
                        <string key="creationDate">
                            <xsl:call-template name="date">
                                 <xsl:with-param name="date" select="mods:recordInfo/mods:recordCreationDate" />
                            </xsl:call-template>
                        </string>
                    </xsl:if>
                    <xsl:if test="mods:recordInfo/mods:recordChangeDate">
                        <string key="changeDate">
                            <xsl:call-template name="date">
                                 <xsl:with-param name="date" select="mods:recordInfo/mods:recordChangeDate" />
                            </xsl:call-template>
                        </string>
                    </xsl:if>
                </dict>
            </xsl:if>

            <xsl:if test="mods:originInfo">
                <!-- If originInfo has *no* attributes *and* certain elements, *or* the attribute eventType='publication' and certain elements, consider it to be a publication -->
                <xsl:if test="((mods:originInfo[not(@*)] or mods:originInfo[@eventType = 'publication']) and (mods:originInfo/mods:publisher or mods:originInfo/mods:place or mods:originInfo/mods:dateIssued)) or (mods:originInfo[@eventType = 'publication'] and (mods:originInfo/mods:agent/mods:role/mods:roleTerm[.='pbl'] or mods:originInfo/mods:agent/mods:role/mods:roleTerm[@valueURI = 'http://id.loc.gov/vocabulary/relators/pbl']))">
                    <array key="publication">
                        <xsl:for-each select="mods:originInfo[not(@*) or @eventType = 'publication']">
                            <xsl:if test="mods:publisher or mods:place or mods:dateIssued or (@eventType = 'publication' and (mods:agent/mods:role/mods:roleTerm[.='pbl'] or mods:agent/mods:role/mods:roleTerm[@valueURI = 'http://id.loc.gov/vocabulary/relators/pbl']))">
                                <dict>
                                    <string key="@type">Publication</string>
                                    <xsl:if test="mods:publisher">
                                        <dict key="agent">
                                            <string key="@type">Agent</string>
                                            <string key="label"><xsl:value-of select="mods:publisher"/></string>
                                        </dict>
                                    </xsl:if>
                                    <xsl:if test="mods:agent/mods:namePart">
                                        <dict key="agent">
                                            <string key="@type">Agent</string>
                                            <string key="label"><xsl:value-of select="mods:agent/mods:namePart"/></string>
                                        </dict>
                                    </xsl:if>
                                    <xsl:if test="mods:place/mods:placeTerm">
                                        <dict key="place">
                                            <string key="@type">Place</string>
                                            <string key="label"><xsl:value-of select="mods:place/mods:placeTerm"/></string>
                                        </dict>
                                    </xsl:if>
                                    <xsl:if test="mods:dateIssued">
                                        <string key="date">
                                            <xsl:call-template name="date">
                                                <xsl:with-param name="date" select="mods:dateIssued" />
                                            </xsl:call-template>
                                        </string>
                                    </xsl:if>
                                </dict>
                            </xsl:if>
                        </xsl:for-each>
                    </array>
                </xsl:if>

                <xsl:if test="mods:originInfo[@eventType = 'manufacture'] and (mods:originInfo/mods:agent/mods:role/mods:roleTerm[.='mfr'] or mods:originInfo/mods:agent/mods:role/mods:roleTerm[@valueURI = 'http://id.loc.gov/vocabulary/relators/mfr'])">
                    <array key="manufacture">
                        <xsl:for-each select="mods:originInfo[@eventType = 'manufacture']">
                            <xsl:if test="mods:agent/mods:role/mods:roleTerm[.='mfr'] or mods:agent/mods:role/mods:roleTerm[@valueURI = 'http://id.loc.gov/vocabulary/relators/mfr']">
                                <dict>
                                    <string key="@type">Manufacture</string>
                                    <xsl:if test="mods:agent/mods:namePart">
                                        <dict key="agent">
                                            <string key="@type">Agent</string>
                                            <string key="label"><xsl:value-of select="mods:agent/mods:namePart"/></string>
                                        </dict>
                                    </xsl:if>
                                    <xsl:if test="mods:place/mods:placeTerm">
                                        <dict key="place">
                                            <string key="@type">Place</string>
                                            <string key="label"><xsl:value-of select="mods:place/mods:placeTerm"/></string>
                                        </dict>
                                    </xsl:if>
                                </dict>
                            </xsl:if>
                        </xsl:for-each>
                    </array>
                </xsl:if>

                <xsl:if test="mods:originInfo[@eventType = 'distribution'] and (mods:originInfo/mods:agent/mods:role/mods:roleTerm[.='dst'] or mods:originInfo/mods:agent/mods:role/mods:roleTerm[@valueURI = 'http://id.loc.gov/vocabulary/relators/dst'])">
                    <array key="distribution">
                        <xsl:for-each select="mods:originInfo[@eventType = 'distribution']">
                            <xsl:if test="mods:agent/mods:role/mods:roleTerm[.='dst'] or mods:agent/mods:role/mods:roleTerm[@valueURI = 'http://id.loc.gov/vocabulary/relators/dst']">
                                <dict>
                                    <string key="@type">Distribution</string>
                                    <xsl:if test="mods:agent/mods:namePart">
                                        <dict key="agent">
                                            <string key="@type">Agent</string>
                                            <string key="label"><xsl:value-of select="mods:agent/mods:namePart"/></string>
                                        </dict>
                                    </xsl:if>
                                    <xsl:if test="mods:place/mods:placeTerm">
                                        <dict key="place">
                                            <string key="@type">Place</string>
                                            <string key="label"><xsl:value-of select="mods:place/mods:placeTerm"/></string>
                                        </dict>
                                    </xsl:if>
                                </dict>
                            </xsl:if>
                        </xsl:for-each>
                    </array>
                </xsl:if>

                <xsl:if test="mods:originInfo[@eventType = 'production'] and (mods:originInfo/mods:agent/mods:role/mods:roleTerm[.='pro'] or mods:originInfo/mods:agent/mods:role/mods:roleTerm[@valueURI = 'http://id.loc.gov/vocabulary/relators/pro'])">
                    <array key="production">
                        <xsl:for-each select="mods:originInfo[@eventType = 'production']">
                            <xsl:if test="mods:agent/mods:role/mods:roleTerm[.='pro'] or mods:agent/mods:role/mods:roleTerm[@valueURI = 'http://id.loc.gov/vocabulary/relators/pro']">
                                <dict>
                                    <string key="@type">Production</string>
                                    <xsl:if test="mods:agent/mods:namePart">
                                        <dict key="agent">
                                            <string key="@type">Agent</string>
                                            <string key="label"><xsl:value-of select="mods:agent/mods:namePart"/></string>
                                        </dict>
                                    </xsl:if>
                                    <xsl:if test="mods:place/mods:placeTerm">
                                        <dict key="place">
                                            <string key="@type">Place</string>
                                            <string key="label"><xsl:value-of select="mods:place/mods:placeTerm"/></string>
                                        </dict>
                                    </xsl:if>
                                </dict>
                            </xsl:if>
                        </xsl:for-each>
                    </array>
                </xsl:if>

                <!-- Yes, this is a mess. -->
                <xsl:variable name="hasContribution">
                    <xsl:for-each select="mods:originInfo">
                        <xsl:variable name="roleTerm" select="mods:agent/mods:role/mods:roleTerm" />
                        <xsl:variable name="roleTermValueURI" select="mods:agent/mods:role/mods:roleTerm[@valueURI]" />
                        <xsl:if test="
                            mods:agent/mods:role/mods:roleTerm
                            and not($roleTerm = 'pbl' or $roleTerm = 'mfr' or $roleTerm = 'dst' or $roleTerm = 'pro')
                            and not($roleTermValueURI = 'http://id.loc.gov/vocabulary/relators/pbl' or $roleTermValueURI = 'http://id.loc.gov/vocabulary/relators/mfr' or $roleTermValueURI = 'http://id.loc.gov/vocabulary/relators/dst' or $roleTermValueURI = 'http://id.loc.gov/vocabulary/relators/pro')
                        ">
                            <xsl:value-of select="'true'"/>
                        </xsl:if>
                    </xsl:for-each>
                </xsl:variable>

                <xsl:if test="$hasContribution = 'true'">
                    <array key="contribution">
                        <xsl:for-each select="mods:originInfo">
                            <xsl:variable name="roleTerm" select="mods:agent/mods:role/mods:roleTerm" />
                            <xsl:variable name="roleTermValueURI" select="mods:agent/mods:role/mods:roleTerm[@valueURI]" />
                            <xsl:if test="
                                mods:agent/mods:role/mods:roleTerm
                                and not($roleTerm = 'pbl' or $roleTerm = 'mfr' or $roleTerm = 'dst' or $roleTerm = 'pro')
                                and not($roleTermValueURI = 'http://id.loc.gov/vocabulary/relators/pbl' or $roleTermValueURI = 'http://id.loc.gov/vocabulary/relators/mfr' or $roleTermValueURI = 'http://id.loc.gov/vocabulary/relators/dst' or $roleTermValueURI = 'http://id.loc.gov/vocabulary/relators/pro')
                            ">
                                <dict>
                                    <string key="@type">Contribution</string>
                                    <xsl:if test="mods:agent/mods:namePart">
                                        <dict key="agent">
                                            <string key="@type">Agent</string>
                                            <string key="label"><xsl:value-of select="mods:agent/mods:namePart"/></string>
                                            <array key="role">
                                                <dict>
                                                    <xsl:if test="mods:agent/mods:role/mods:roleTerm">
                                                        <string key="@id">http://id.kb.se/relator/<xsl:value-of select="mods:agent/mods:role/mods:roleTerm"/></string>
                                                    </xsl:if>
                                                    <xsl:if test="mods:agent/mods:role/mods:roleTerm[@valueURI]">
                                                        <string key="@id"><xsl:value-of select="mods:agent/mods:role/mods:roleTerm/@valueURI"/></string>
                                                    </xsl:if>
                                                </dict>
                                            </array>
                                        </dict>
                                    </xsl:if>
                                    <xsl:if test="mods:place/mods:placeTerm">
                                        <dict key="place">
                                            <string key="@type">Place</string>
                                            <string key="label"><xsl:value-of select="mods:place/mods:placeTerm"/></string>
                                        </dict>
                                    </xsl:if>
                                </dict>
                            </xsl:if>
                        </xsl:for-each>
                    </array>
                </xsl:if>

                <xsl:if test="mods:originInfo/mods:dateOther">
                    <xsl:for-each select="mods:originInfo/mods:dateOther[@type = 'defence']">
                        <array key="dissertation">
                            <dict>
                                <string key="@type">Dissertation</string>
                                <string key="date">
                                    <xsl:call-template name="date">
                                        <xsl:with-param name="date" select="current()" />
                                    </xsl:call-template>
                                </string>
                            </dict>
                        </array>>
                    </xsl:for-each>
                    <xsl:if test="mods:originInfo/mods:dateOther[@type != 'defence']">
                        <array key="provisionActivity">
                            <xsl:for-each select="mods:originInfo/mods:dateOther[@type != 'defence']">
                                    <dict>
                                        <xsl:choose>
                                            <xsl:when test="@type = 'available'">
                                                <string key="@type">Availability</string>
                                            </xsl:when>
                                            <xsl:when test="@type = 'digitized'">
                                                <string key="@type">Digitization</string>
                                            </xsl:when>
                                            <xsl:when test="@type = 'online'">
                                                <string key="@type">OnlineAvailability</string>
                                            </xsl:when>
                                            <xsl:when test="@type = 'openAccess'">
                                                <string key="@type">OpenAccessAvailability</string>
                                            </xsl:when>
                                        </xsl:choose>
                                        <xsl:choose>
                                            <xsl:when test="current()[@point = 'start']">
                                                <string key="startDate">
                                                    <xsl:call-template name="date">
                                                        <xsl:with-param name="date" select="current()" />
                                                    </xsl:call-template>
                                                </string>
                                            </xsl:when>
                                            <xsl:otherwise>
                                                <string key="date">
                                                    <xsl:call-template name="date">
                                                        <xsl:with-param name="date" select="current()" />
                                                    </xsl:call-template>
                                                </string>
                                            </xsl:otherwise>
                                        </xsl:choose>
                                    </dict>
                            </xsl:for-each>
                        </array>
                    </xsl:if>
                </xsl:if>
                <xsl:if test="mods:originInfo/mods:edition">
                    <string key="editionStatement">
                        <xsl:value-of select="mods:originInfo/mods:edition"/>
                    </string>
                </xsl:if>
            </xsl:if>

            <xsl:if test="mods:location">
                <array key="electronicLocator">
                    <xsl:for-each select="mods:location/*">
                      <dict>
                          <string key="@type">Document</string>
                        <string key="uri"><xsl:value-of select="text()"/></string>
                        <xsl:if test="@displayLabel != ''">
                            <string key="label"><xsl:value-of select="@displayLabel"/></string>
                        </xsl:if>
                        <xsl:if test="@note != '' or @usage = 'primary' or @access != ''">
                            <array key="hasNote">
                              <xsl:for-each select=".">
                                <xsl:if test="@usage = 'primary'">
                                  <dict>
                                    <string key="@type">Note</string>
                                    <string key="noteType">URL usage</string>
                                    <string key="label">primary</string>
                                  </dict>
                                </xsl:if>
                                <xsl:if test="@access != ''">
                                    <dict>
                                        <string key="@type">Note</string>
                                        <xsl:choose>
                                            <xsl:when test="@access = 'preview'">
                                                <string key="label">Preview</string>
                                            </xsl:when>
                                        </xsl:choose>
                                        <xsl:choose>
                                            <xsl:when test="@access = 'raw object'">
                                                <string key="label">Raw object</string>
                                            </xsl:when>
                                        </xsl:choose>
                                        <xsl:choose>
                                            <xsl:when test="@access = 'object in context'">
                                                <string key="label">Object in context</string>
                                            </xsl:when>
                                        </xsl:choose>
                                    </dict>
                                </xsl:if>
                                <xsl:if test="@note != ''">
                                  <dict>
                                    <string key="@type">Note</string>
                                    <string key="label"><xsl:value-of select="@note"/></string>
                                  </dict>
                                </xsl:if>
                              </xsl:for-each>
                            </array>
                        </xsl:if>
                      </dict>
                    </xsl:for-each>
                  </array>
                </xsl:if>
            <xsl:if test="mods:accessCondition">
                <array key="usageAndAccessPolicy">
                    <xsl:for-each select="mods:accessCondition">
                        <dict>
                            <xsl:choose>
                                <xsl:when test="@type = 'use and reproduction' and @xlink:href != ''">
                                     <string key="@id"><xsl:value-of select="@xlink:href"/></string>
                                </xsl:when>
                                <xsl:when test="@type = 'restriction on access' and @displayLabel = 'embargo'">
                                    <string key="@type">Embargo</string>
                                    <xsl:if test="text() != ''">
                                        <string key="endDate"><xsl:value-of select="text()"/></string>
                                    </xsl:if>
                                </xsl:when>
                                <xsl:when test="@valueURI">
                                    <string key="@id"><xsl:value-of select="@valueURI"/></string>
                                </xsl:when>
                                <xsl:when test="text() = 'gratis'">
                                    <string key="@id">https://id.kb.se/policy/oa/gratis</string>
                                </xsl:when>
                                <xsl:when test="text() = 'restricted'">
                                    <string key="@id">https://id.kb.se/policy/oa/restricted</string>
                                </xsl:when>
                                <xsl:otherwise>
                                    <string key="@type">AccessPolicy</string>
                                    <string key="label"><xsl:value-of select="text()"/></string>
                                </xsl:otherwise>
                            </xsl:choose>
                        </dict>
                    </xsl:for-each>
                </array>
            </xsl:if>
            <xsl:if test="mods:originInfo/mods:copyrightDate">
                <array key="copyright">
                    <dict>
                        <string key="@type">Copyright</string>
                        <string key="date"><xsl:value-of select="mods:originInfo/mods:copyrightDate"/></string>
                    </dict>
                </array>
            </xsl:if>
        </dict>
    </xsl:template>
    <xsl:template match="mods:physicalDescription/mods:form[@authority = 'marcform' and normalize-space(.) = 'print']" mode="instance-type">
        <string key="@type">PhysicalResource</string>
        <array key="category">
            <dict>
                <string key="@id">https://id.kb.se/term/saobf/Print</string>
            </dict>
            <xsl:call-template name="component-part"/>
        </array>
    </xsl:template>

    <xsl:template match="mods:physicalDescription/mods:form[@authority = 'marcform' and normalize-space(.) = 'electronic']" mode="instance-type">
        <string key="@type">DigitalResource</string>
        <array key="category">
            <dict>
                <string key="@id">https://id.kb.se/term/rda/OnlineResource</string>
            </dict>
            <xsl:call-template name="component-part"/>
        </array>
    </xsl:template>

    <xsl:template match="mods:physicalDescription/mods:form" mode="instance-type" priority="-1">
        <string key="@type">Instance</string>
        <array key="category">
            <dict>
                <string key="@type">CarrierType</string>
                <string key="label"><xsl:value-of select="."/></string>
                <xsl:if test="@authority = 'marcform'">
                    <dict key="source">
                        <string key="@type">Source</string>
                        <string key="code"><xsl:value-of select="@authority"/></string>
                    </dict>
                </xsl:if>
            </dict>
        </array>
    </xsl:template>

    <xsl:template name="component-part">
        <xsl:variable name="genre" select="ancestor-or-self::mods:mods/mods:genre"/>
        <xsl:variable name="outputType" select="$genre[@type = 'outputType' and @authority = 'kb.se']"/>
        <xsl:variable name="contentType" select="$genre[@type = 'contentType' and @authority = 'svep']"/>
        <xsl:if test="
            ($genre[@type = 'publicationType' and @authority = 'svep'] = 'art'
            and not($outputType)
            and ($contentType = 'ref' or $contentType = 'vet' or $contentType = 'pop'))
            or $outputType = 'publication/journal-article'
            or $outputType = 'publication/magazine-article'
            or $outputType = 'publication/newspaper-article'">
            <dict>
                <string key="@id">https://id.kb.se/term/saobf/ComponentPart</string>
            </dict>
        </xsl:if>
    </xsl:template>

    <xsl:template name="type">
        <xsl:for-each select="mods:genre[@type = 'outputType' and @authority = 'kb.se' and not(@valueURI)]">
            <dict>
                <xsl:choose>
                    <xsl:when test="../mods:genre[@type = 'outputType' and @authority = 'kb.se'] and text() = 'ArtisticPerformance/VisualArtworks'">
                        <string key="@id">https://id.kb.se/term/swepub/ArtisticWork</string>
                    </xsl:when>
                    <xsl:when test="../mods:genre[@type = 'outputType' and @authority = 'kb.se'] and text() = 'artistic-work/curated-exhibition-or-event'">
                        <string key="@id">https://id.kb.se/term/swepub/output/artistic-work/original-creative-work</string>
                    </xsl:when>
                    <xsl:when test="../mods:genre[@type = 'outputType' and @authority = 'kb.se'] and text() = 'publication/translation'">
                        <string key="@id">https://id.kb.se/term/swepub/output/publication/critical-edition</string>
                    </xsl:when>
                    <xsl:otherwise>
                        <string key="@id">https://id.kb.se/term/swepub/output/<xsl:value-of select="."/></string>
                    </xsl:otherwise>
                </xsl:choose>
            </dict>
        </xsl:for-each>
        <xsl:for-each select="mods:genre[@type = 'publicationType' and @authority = 'svep' and not(@valueURI)]">
            <xsl:choose>
                <xsl:when test="current()/@valueURI">
                    <dict>
                        <string key="@id"><xsl:value-of select="current()/@valueURI"/></string>
                    </dict>
                </xsl:when>
                <xsl:when test="text() = 'art'">
                    <xsl:if test="not(../mods:genre[@type = 'outputType' and @authority = 'kb.se'])">
                        <xsl:choose>
                            <xsl:when test="../mods:genre[@type = 'contentType' and @authority = 'svep'] = 'ref'">
                                <dict>
                                    <string key="@id">https://id.kb.se/term/swepub/output/publication/journal-article</string>
                                </dict>
                            </xsl:when>
                            <xsl:when test="../mods:genre[@type = 'contentType' and @authority = 'svep'] = 'vet'">
                                <dict>
                                    <string key="@id">https://id.kb.se/term/swepub/output/publication/magazine-article</string>
                                </dict>
                            </xsl:when>
                            <xsl:when test="../mods:genre[@type = 'contentType' and @authority = 'svep'] = 'pop'">
                                <dict>
                                    <string key="@id">https://id.kb.se/term/swepub/output/publication/newspaper-article</string>
                                </dict>
                            </xsl:when>
                        </xsl:choose>
                    </xsl:if>
                </xsl:when>
                <xsl:when test="text() = 'bok'">
                    <xsl:if test="not(../mods:genre[@type = 'outputType' and @authority = 'kb.se'])">
                        <dict>
                            <string key="@id">https://id.kb.se/term/swepub/output/publication/book</string>
                        </dict>
                    </xsl:if>
                </xsl:when>
                <xsl:when test="text() = 'kon'">
                    <xsl:if test="not(../mods:genre[@type = 'outputType' and @authority = 'kb.se'])">
                        <dict>
                            <string key="@id">https://id.kb.se/term/swepub/output/conference</string>
                        </dict>
                    </xsl:if>
                </xsl:when>
                <xsl:when test="text() = 'kap'">
                    <xsl:if test="not(../mods:genre[@type = 'outputType' and @authority = 'kb.se'])">
                        <dict>
                            <string key="@id">https://id.kb.se/term/swepub/output/publication/book-chapter</string>
                        </dict>
                    </xsl:if>
                </xsl:when>
                <xsl:when test="text() = 'dok'">
                    <xsl:if test="not(../mods:genre[@type = 'outputType' and @authority = 'kb.se'])">
                        <dict>
                            <string key="@id">https://id.kb.se/term/swepub/output/publication/doctoral-thesis</string>
                        </dict>
                    </xsl:if>
                </xsl:when>
                <xsl:when test="text() = 'rap'">
                    <xsl:if test="not(../mods:genre[@type = 'outputType' and @authority = 'kb.se'])">
                        <dict>
                            <string key="@id">https://id.kb.se/term/swepub/output/publication/report</string>
                        </dict>
                    </xsl:if>
                </xsl:when>
                <xsl:when test="text() = 'rec'">
                    <xsl:if test="not(../mods:genre[@type = 'outputType' and @authority = 'kb.se'])">
                        <dict>
                            <string key="@id">https://id.kb.se/term/swepub/output/publication/book-review</string>
                        </dict>
                    </xsl:if>
                </xsl:when>
                <xsl:when test="text() = 'sam'">
                    <xsl:if test="not(../mods:genre[@type = 'outputType' and @authority = 'kb.se'])">
                        <dict>
                            <string key="@id">https://id.kb.se/term/swepub/output/publication/edited-book</string>
                        </dict>
                    </xsl:if>
                </xsl:when>
                <xsl:when test="text() = 'for'">
                    <xsl:if test="not(../mods:genre[@type = 'outputType' and @authority = 'kb.se'])">
                        <dict>
                            <string key="@id">https://id.kb.se/term/swepub/output/publication/review-article</string>
                        </dict>
                    </xsl:if>
                </xsl:when>
                <xsl:when test="text() = 'kfu'">
                    <xsl:if test="not(../mods:genre[@type = 'outputType' and @authority = 'kb.se'])">
                        <dict>
                            <string key="@id">https://id.kb.se/term/swepub/output/artistic-work</string>
                        </dict>
                    </xsl:if>
                </xsl:when>
                <xsl:when test="text() = 'lic'">
                    <xsl:if test="not(../mods:genre[@type = 'outputType' and @authority = 'kb.se'])">
                        <dict>
                            <string key="@id">https://id.kb.se/term/swepub/output/publication/licentiate-thesis</string>
                        </dict>
                    </xsl:if>
                </xsl:when>
                <xsl:when test="text() = 'pat'">
                    <xsl:if test="not(../mods:genre[@type = 'outputType' and @authority = 'kb.se'])">
                        <dict>
                            <string key="@id">https://id.kb.se/term/swepub/output/intellectual-property/patent</string>
                        </dict>
                    </xsl:if>
                </xsl:when>
                <xsl:when test="text() = 'pro'">
                    <xsl:if test="not(../mods:genre[@type = 'outputType' and @authority = 'kb.se'])">
                        <dict>
                            <string key="@id">https://id.kb.se/term/swepub/output/conference/proceeding</string>
                        </dict>
                    </xsl:if>
                </xsl:when>
                <xsl:when test="text() = 'ovr'">
                    <xsl:if test="not(../mods:genre[@type = 'outputType' and @authority = 'kb.se'])">
                        <dict>
                            <string key="@id">https://id.kb.se/term/swepub/output/publication</string>
                        </dict>
                    </xsl:if>
                </xsl:when>
            </xsl:choose>
        </xsl:for-each>
    </xsl:template>

    <xsl:template name="work_type">
        <xsl:choose>
            <xsl:when test="mods:typeOfResource = 'text'">
                <dict>
                    <string key="@id">https://id.kb.se/term/rda/Text</string>
                </dict>
            </xsl:when>
            <xsl:when test="mods:typeOfResource = 'stillimage'">
                <dict>
                    <string key="@id">https://id.kb.se/term/rda/StillImage</string>
                </dict>
                <dict>
                    <string key="@id">https://id.kb.se/term/saogf/Bilder</string>
                </dict>
            </xsl:when>
            <xsl:when test="mods:typeOfResource = 'sound recording - nonmusical'">
                <dict>
                    <string key="@id">https://id.kb.se/term/rda/Sounds</string>
                </dict>
            </xsl:when>
            <xsl:when test="mods:typeOfResource = 'sound recording - musical'">
                <dict>
                    <string key="@id">https://id.kb.se/term/rda/PerformedMusic</string>
                </dict>
                <dict>
                    <string key="@id">https://id.kb.se/term/saogf/Musik</string>
                </dict>
            </xsl:when>
            <xsl:when test="mods:typeOfResource = 'sound recording'">
                <dict>
                    <string key="@id">https://id.kb.se/term/ktg/Audio</string>
                </dict>
            </xsl:when>
            <xsl:when test="mods:typeOfResource = 'software, multimedia'">
                <dict>
                    <string key="@id">https://id.kb.se/term/ktg/Software</string>
                </dict>
            </xsl:when>
            <xsl:when test="mods:typeOfResource = 'notated music'">
                <dict>
                    <string key="@id">https://id.kb.se/term/rda/NotatedMusic</string>
                </dict>
            </xsl:when>
            <xsl:when test="mods:typeOfResource = 'mixed material'">
                <dict>
                    <string key="@id">https://id.kb.se/term/ktg/MixedMaterial</string>
                </dict>
            </xsl:when>
            <xsl:when test="mods:typeOfResource = 'cartographic'">
                <dict>
                    <string key="@id">https://id.kb.se/term/saogf/Kartografiskt%20material</string>
                </dict>
            </xsl:when>
            <xsl:when test="mods:typeOfResource = 'three dimensional object'">
                <dict>
                    <string key="@id">https://id.kb.se/term/rda/ThreeDimensionalForm</string>
                </dict>
            </xsl:when>
            <xsl:when test="mods:typeOfResource = 'moving image'">
                <dict>
                    <string key="@id">https://id.kb.se/term/ktg/MovingImage</string>
                </dict>
            </xsl:when>
            <xsl:otherwise>
                <dict>
                    <string key="@id">https://id.kb.se/term/rda/Text</string>
                </dict>
            </xsl:otherwise>
        </xsl:choose>
    </xsl:template>

    <!--
        Content types (svep:ref, svep:vet, svep:pop) go in instanceOf.swepub:contentType.
        Accepted either as a plain code (<genre authority="svep" type="contentType">ref</genre>)
        or as a full URI (<genre valueURI="https://id.kb.se/term/swepub/svep/ref">).
        Each content type is emitted at most once, in the fixed order ref, vet, pop.
    -->
    <xsl:template name="content_type">
        <xsl:variable name="svep" select="'https://id.kb.se/term/swepub/svep/'"/>
        <xsl:variable name="plain" select="mods:genre[@type = 'contentType' and @authority = 'svep' and not(@valueURI)]"/>
        <xsl:variable name="uris" select="mods:genre[@valueURI]"/>
        <xsl:if test="$plain[. = 'ref' or . = 'vet' or . = 'pop'] or $uris[normalize-space(@valueURI) = concat($svep, 'ref') or normalize-space(@valueURI) = concat($svep, 'vet') or normalize-space(@valueURI) = concat($svep, 'pop')]">
            <array key="swepub:contentType">
                <xsl:if test="$plain[. = 'ref'] or $uris[normalize-space(@valueURI) = concat($svep, 'ref')]">
                    <dict><string key="@id"><xsl:value-of select="concat($svep, 'ref')"/></string></dict>
                </xsl:if>
                <xsl:if test="$plain[. = 'vet'] or $uris[normalize-space(@valueURI) = concat($svep, 'vet')]">
                    <dict><string key="@id"><xsl:value-of select="concat($svep, 'vet')"/></string></dict>
                </xsl:if>
                <xsl:if test="$plain[. = 'pop'] or $uris[normalize-space(@valueURI) = concat($svep, 'pop')]">
                    <dict><string key="@id"><xsl:value-of select="concat($svep, 'pop')"/></string></dict>
                </xsl:if>
            </array>
        </xsl:if>
    </xsl:template>

    <!-- svep content type URIs are handled by content_type; unknown svep URIs are dropped. -->
    <xsl:template name="type_valueuri">
        <xsl:for-each select="mods:genre[@valueURI and not(starts-with(normalize-space(@valueURI), 'https://id.kb.se/term/swepub/svep/'))]">
            <dict>
                <string key="@id"><xsl:value-of select="current()/@valueURI"/></string>
            </dict>
        </xsl:for-each>
    </xsl:template>

    <xsl:template name="date">
        <xsl:param name="date" />
        <string><xsl:value-of select="$date"/></string>
    </xsl:template>

     <xsl:template name="seriesMembership">
        <xsl:param name="series"/>
        <array key="seriesMembership">
            <xsl:for-each select="$series">
                <dict>
                    <string key="@type">SeriesMembership</string>
                    <dict key="inSeries">
                        <xsl:call-template name="relatedItem">
                            <xsl:with-param name="relatedItem" select="."/>
                        </xsl:call-template>
                    </dict>
                </dict>
            </xsl:for-each>
        </array>
    </xsl:template>

     <xsl:template name="relatedItem">
         <xsl:param name="relatedItem" />
        
         <dict key="instanceOf">
             <string key="@type">Work</string>
             <xsl:if test="mods:name[not(mods:role/mods:roleTerm) or mods:role/mods:roleTerm != 'fnd']">
                 <array key="contribution">
                     <xsl:call-template name="names"/>
                 </array>
             </xsl:if>
         </dict>
         <string key="@type">Instance</string>
        <xsl:if test="mods:genre">
            <array key="category">
                <xsl:apply-templates select="mods:genre"/>
            </array>
        </xsl:if>
        
        <xsl:call-template name="relatedItemTitle"/>
        <xsl:if test="mods:identifier">
            <xsl:choose>
                <xsl:when test="@type = 'series'">
                    <xsl:call-template name="identifiers">
                        <xsl:with-param name="elements" select="mods:identifier[@type != 'issue number']"/>
                    </xsl:call-template>
                </xsl:when>
                <xsl:otherwise>
                    <xsl:call-template name="identifiers"/>
                </xsl:otherwise>
            </xsl:choose>
        </xsl:if>

        <xsl:call-template name="relatedItemNotes"/>
        <xsl:call-template name="funders"/>

        <xsl:variable name="vol"   select="normalize-space(mods:part/mods:detail[@level='1' or @type='volume']/mods:number)"/>
        <xsl:variable name="issue" select="normalize-space(mods:part/mods:detail[@level='2' or @type='issue']/mods:number)"/>
        <xsl:variable name="artNo" select="normalize-space(mods:part/mods:detail[@type='artNo']/mods:number)"/>
        <xsl:variable name="start" select="normalize-space(mods:part/mods:extent[@unit='page' or not(@unit)]/mods:start)"/>
        <xsl:variable name="end"   select="normalize-space(mods:part/mods:extent[@unit='page' or not(@unit)]/mods:end)"/>

        <xsl:if test="$vol != ''">
            <string key="volumeNumber"><xsl:value-of select="$vol"/></string>
        </xsl:if>
        <xsl:if test="$issue != ''">
            <string key="issueNumber"><xsl:value-of select="$issue"/></string>
        </xsl:if>
        <xsl:if test="$artNo != ''">
            <string key="articleNumber"><xsl:value-of select="$artNo"/></string>
        </xsl:if>
        <xsl:if test="$start != '' and $start != '-'">
            <string key="_pages">
                <xsl:value-of select="$start"/>
            <xsl:if test="$end != '' and $end != '-'">
                <xsl:value-of select="concat('-', $end)"/>
            </xsl:if>
            </string>
        </xsl:if>
    </xsl:template>

    <!-- relatedItem host with a swepub:HostType genre (project, programme etc.), not an actual host.
         Context: mods:relatedItem -->
    <xsl:template name="relatedResource">
        <string key="@type">Resource</string>
        <array key="category">
            <xsl:apply-templates select="mods:genre"/>
        </array>
        <!-- label from the first (non-alternative if any) title -->
        <xsl:variable name="mainTitleInfo" select="mods:titleInfo[not(@type = 'alternative')][normalize-space(mods:title) != ''][1]"/>
        <xsl:variable name="titleInfo" select="$mainTitleInfo | mods:titleInfo[not($mainTitleInfo)][normalize-space(mods:title) != ''][1]"/>
        <xsl:if test="$titleInfo">
            <string key="label">
                <xsl:value-of select="normalize-space($titleInfo/mods:title)"/>
                <xsl:if test="normalize-space($titleInfo/mods:subTitle) != ''">
                    <xsl:value-of select="concat(' : ', normalize-space($titleInfo/mods:subTitle))"/>
                </xsl:if>
            </string>
        </xsl:if>
        <xsl:if test="mods:name[not(mods:role/mods:roleTerm) or mods:role/mods:roleTerm != 'fnd']">
            <array key="contribution">
                <xsl:call-template name="names"/>
            </array>
        </xsl:if>
        <xsl:call-template name="funders"/>
        <xsl:if test="mods:identifier">
            <xsl:call-template name="identifiers"/>
        </xsl:if>
        <xsl:call-template name="relatedItemNotes"/>
    </xsl:template>

    <!-- Context: mods:relatedItem -->
    <xsl:template name="relatedItemNotes">
        <xsl:if test="mods:note or mods:part/mods:detail[@type = 'citation']/mods:caption or mods:part/mods:citation/mods:caption">
            <array key="hasNote">
                <xsl:for-each select="mods:note">
                    <xsl:choose>
                        <xsl:when test="current()[@type = 'sfo']">
                            <dict>
                                <string key="@type">SFO</string>
                                <string key="label"><xsl:value-of select="." /></string>
                            </dict>
                        </xsl:when>
                        <xsl:otherwise>
                            <dict>
                                <string key="@type">Note</string>
                                <string key="label"><xsl:value-of select="." /></string>
                            </dict>
                        </xsl:otherwise>
                    </xsl:choose>
                </xsl:for-each>
                <xsl:for-each select="mods:part/mods:detail[@type = 'citation']/mods:caption | mods:part/mods:citation/mods:caption">
                    <dict>
                        <string key="@type">Note</string>
                        <string key="noteType">partText</string>
                        <string key="label"><xsl:value-of select="." /></string>
                    </dict>
                </xsl:for-each>
            </array>
        </xsl:if>
    </xsl:template>

    <xsl:template name="relatedItemTitle">
               <xsl:if test="mods:titleInfo/*">
                    <array key="hasTitle">
                        <xsl:for-each select="mods:titleInfo">
                            <dict>
                                <xsl:choose>
                                    <xsl:when test="@type = 'alternative'"><string key="@type">VariantTitle</string></xsl:when>
                                    <xsl:otherwise><string key="@type">Title</string></xsl:otherwise>
                                </xsl:choose>
                                <xsl:if test="../@type = 'series'">
                                    <xsl:choose>
                                        <xsl:when test="mods:partNumber[. != '']">
                                            <string key="partNumber"><xsl:value-of select="mods:partNumber"/></string>
                                        </xsl:when>
                                        <xsl:when test="../mods:identifier[@type = 'issue number']">
                                            <string key="partNumber"><xsl:value-of select="../mods:identifier[@type = 'issue number']"/></string>
                                        </xsl:when>
                                    </xsl:choose>
                                </xsl:if>
                              <xsl:for-each select="*">
                                    <xsl:choose>
                                        <xsl:when test="local-name() = 'title'"><string key="mainTitle"><xsl:value-of select="."/></string></xsl:when>
                                        <xsl:when test="local-name() = 'subTitle'"><string key="subtitle"><xsl:value-of select="."/></string></xsl:when>
                                        <xsl:when test="local-name() = 'partNumber'"></xsl:when>
                                        <xsl:otherwise><string key="{@type}"><xsl:value-of select="."/></string></xsl:otherwise>
                                    </xsl:choose>
                                </xsl:for-each>
                    </dict>
                </xsl:for-each>
            </array>
        </xsl:if>
    </xsl:template>

    <xsl:template name="affiliations">
        <xsl:param name="orgs" />
            <xsl:variable name="languages">
                <xsl:for-each select="$orgs/mods:affiliation/@lang">
                    <lang><xsl:value-of select="."/></lang>
                </xsl:for-each>
                <lang></lang>
            </xsl:variable>
            <xsl:for-each select="set:distinct(exsl:node-set($languages)/lang)">
                <xsl:variable name="currentLang" select="."/>
                <xsl:choose>
                    <xsl:when test="$currentLang = ''">
                        <xsl:for-each select="$orgs/mods:affiliation[not(@lang) or @lang = $currentLang]">
                            <xsl:if test="not($orgs/mods:affiliation[@authority = current()/@valueURI])">
                                <xsl:call-template name="affiliation">
                                     <xsl:with-param name="lang" select="$currentLang" />
                                     <xsl:with-param name="orgs" select="$orgs" />
                                     <xsl:with-param name="org" select="." />
                                </xsl:call-template>
                            </xsl:if>
                        </xsl:for-each>
                    </xsl:when>
                    <xsl:otherwise>
                        <xsl:for-each select="$orgs/mods:affiliation[@lang = $currentLang]">
                            <xsl:if test="not($orgs/mods:affiliation[@authority = current()/@valueURI])">
                                <xsl:call-template name="affiliation">
                                     <xsl:with-param name="lang" select="$currentLang" />
                                     <xsl:with-param name="orgs" select="$orgs" />
                                     <xsl:with-param name="org" select="." />
                                </xsl:call-template>
                            </xsl:if>
                        </xsl:for-each>
                    </xsl:otherwise>
                </xsl:choose>
            </xsl:for-each>
    </xsl:template>

    <xsl:template name="affiliation">
        <xsl:param name="orgs" />
        <xsl:param name="org" />
        <xsl:param name="lang" />
        <dict>
            <xsl:choose>
                <xsl:when test="starts-with($org/@valueURI,'https://id.kb.se/country/')">
                    <string key="@id"><xsl:value-of select="$org/@valueURI"/></string>
                </xsl:when>
                <xsl:otherwise>
                    <xsl:choose>
                        <xsl:when test="$org/@type = 'code' or $org/@authority = 'kb.se/collaboration'">
                            <string key="@type">Collaboration</string>
                        </xsl:when>
                        <xsl:otherwise>
                            <string key="@type">Organization</string>
                        </xsl:otherwise>
                    </xsl:choose>
                    <xsl:choose>
                        <xsl:when test="$org/@lang">
                            <xsl:variable name="langtag" select="$langmap[@code=$org/@lang]/@tag"/>
                            <dict key="nameByLang">
                                <string key="{$langtag | $org/@lang[not($langtag)]}">
                                    <xsl:value-of select="$org"/>
                                </string>
                            </dict>
                        </xsl:when>
                        <xsl:otherwise>
                            <string key="name"><xsl:value-of select="$org"/></string>
                        </xsl:otherwise>
                    </xsl:choose>
                    <xsl:if test="$org/@valueURI and $org/@authority">
                        <array key="identifiedBy">
                            <xsl:choose>
                                <xsl:when test="$org/@authority = 'kb.se'">
                                    <xsl:call-template name="identifier">
                                        <xsl:with-param name="type">uri</xsl:with-param>
                                        <xsl:with-param name="value" select="$org/@valueURI"/>
                                        <xsl:with-param name="sourceCode">kb.se</xsl:with-param>
                                    </xsl:call-template>
                                </xsl:when>
                                <xsl:when test="$org/@authority = 'kb.se/collaboration'">
                                    <xsl:call-template name="identifier">
                                        <xsl:with-param name="type">uri</xsl:with-param>
                                        <xsl:with-param name="value" select="$org/@valueURI"/>
                                    </xsl:call-template>
                                </xsl:when>
                                <xsl:when test="$org/@authority = 'ROR'">
                                    <xsl:call-template name="identifier">
                                        <xsl:with-param name="type">ROR</xsl:with-param>
                                        <xsl:with-param name="value" select="$org/@valueURI"/>
                                    </xsl:call-template>
                                </xsl:when>
                                <xsl:otherwise>
                                    <xsl:call-template name="identifier">
                                        <xsl:with-param name="type" select="$org/@authority"/>
                                        <xsl:with-param name="value" select="$org/@valueURI"/>
                                    </xsl:call-template>
                                </xsl:otherwise>
                            </xsl:choose>
                        </array>
                        <xsl:choose>
                            <xsl:when test="$lang = ''">
                                <xsl:if test="$orgs/mods:affiliation[@valueURI = current()/@authority and (not(@lang) or @lang = $lang)]">
                                    <array key="isPartOf">
                                        <xsl:for-each select="$orgs/mods:affiliation[@valueURI = current()/@authority and (not(@lang) or @lang = $lang)]">
                                            <xsl:call-template name="affiliation">
                                                <xsl:with-param name="org" select="." />
                                                <xsl:with-param name="lang" select="$lang" />
                                                <xsl:with-param name="orgs" select="$orgs" />
                                            </xsl:call-template>
                                        </xsl:for-each>
                                    </array>
                                </xsl:if>
                            </xsl:when>
                            <xsl:otherwise>
                                <xsl:if test="$orgs/mods:affiliation[@valueURI = current()/@authority and @lang = $lang]">
                                    <array key="isPartOf">
                                        <xsl:for-each select="$orgs/mods:affiliation[@valueURI = current()/@authority and @lang = $lang]">
                                            <xsl:call-template name="affiliation">
                                                <xsl:with-param name="org" select="." />
                                                <xsl:with-param name="lang" select="$lang" />
                                                <xsl:with-param name="orgs" select="$orgs" />
                                            </xsl:call-template>
                                        </xsl:for-each>
                                    </array>
                                </xsl:if>
                            </xsl:otherwise>
                        </xsl:choose>
                    </xsl:if>
                </xsl:otherwise>
            </xsl:choose>
        </dict>
    </xsl:template>

    <xsl:template match="mods:titleInfo">
        <dict>
            <xsl:choose>
                <xsl:when test="@type = 'alternative'"><string key="@type">VariantTitle</string></xsl:when>
                <xsl:otherwise><string key="@type">Title</string></xsl:otherwise>
            </xsl:choose>
            <xsl:for-each select="*">
                <xsl:choose>
                    <xsl:when test="local-name() = 'title'"><string key="mainTitle"><xsl:value-of select="."/></string></xsl:when>
                    <xsl:when test="local-name() = 'subTitle'"><string key="subtitle"><xsl:value-of select="."/></string></xsl:when>
                    <xsl:otherwise><string key="{@type}"><xsl:value-of select="."/></string></xsl:otherwise>
                </xsl:choose>
            </xsl:for-each>
        </dict>
    </xsl:template>

    <xsl:template name="part">
        <xsl:param name="hosts"/>
        <!-- Only use position information from the first relatedItem host -->
        <xsl:variable name="host" select="$hosts[1]"/>
        <xsl:variable name="vol"   select="normalize-space($host/mods:part/mods:detail[@level='1' or @type='volume']/mods:number)"/>
        <xsl:variable name="issue" select="normalize-space($host/mods:part/mods:detail[@level='2' or @type='issue']/mods:number)"/>
        <xsl:variable name="start" select="normalize-space($host/mods:part/mods:extent[@unit='page' or not(@unit)]/mods:start)"/>
        <xsl:variable name="end"   select="normalize-space($host/mods:part/mods:extent[@unit='page' or not(@unit)]/mods:end)"/>
        <xsl:variable name="text"  select="normalize-space($host/mods:part/mods:text)"/>
        <xsl:variable name="hasPages" select="$start != '' and $start != '-'"/>
        <!-- Text, or volume and/or issue: "vol:(issue)", "vol" or "(issue)" -->
        <xsl:variable name="volIssue">
            <xsl:choose>
                <xsl:when test="$text != ''">
                    <xsl:value-of select="$text"/>
                </xsl:when>
                <xsl:otherwise>
                    <xsl:value-of select="$vol"/>
                    <xsl:if test="$issue != ''">
                        <xsl:if test="$vol != ''">:</xsl:if>
                        <xsl:value-of select="concat('(', $issue, ')')"/>
                    </xsl:if>
                </xsl:otherwise>
            </xsl:choose>
        </xsl:variable>
        <xsl:if test="string($volIssue) != '' or $hasPages">
            <array key="part">
                <string>
                    <xsl:value-of select="$volIssue"/>
                    <xsl:if test="$hasPages">
                        <xsl:if test="string($volIssue) != ''">, </xsl:if>
                        <xsl:value-of select="concat('sidorna ', $start)"/>
                        <xsl:if test="$end != '' and $end != '-'">
                            <xsl:value-of select="concat('-', $end)"/>
                        </xsl:if>
                    </xsl:if>
                </string>
            </array>
        </xsl:if>
    </xsl:template>

    <!-- Contributions from mods:name in context. Funders (role fnd) are mapped to swepub:funder instead, see template funders. -->
    <xsl:template name="names">
        <xsl:for-each select="mods:name[not(mods:role/mods:roleTerm) or mods:role/mods:roleTerm != 'fnd']">
            <dict>
                <string key="@type">Contribution</string>
                <dict key="agent">
                    <xsl:call-template name="agent"/>
                </dict>
                <array key="role">
                    <xsl:for-each select="mods:role/mods:roleTerm[. != 'fnd']">
                        <dict><string key="@id">http://id.loc.gov/vocabulary/relators/<xsl:value-of select="."/></string></dict>
                    </xsl:for-each>
                </array>
                <xsl:if test="./mods:affiliation">
                    <array key="hasAffiliation">
                        <xsl:call-template name="affiliations">
                             <xsl:with-param name="orgs" select="." />
                        </xsl:call-template>
                    </array>
                </xsl:if>
            </dict>
        </xsl:for-each>
    </xsl:template>

    <!-- swepub:funder from mods:name with role fnd -->
    <xsl:template name="funders">
        <xsl:param name="names" select="mods:name[mods:role/mods:roleTerm = 'fnd']"/>
        <xsl:if test="$names">
            <array key="swepub:funder">
                <xsl:for-each select="$names">
                    <dict>
                        <xsl:call-template name="agent"/>
                        <xsl:if test="./mods:affiliation">
                            <array key="hasAffiliation">
                                <xsl:call-template name="affiliations">
                                     <xsl:with-param name="orgs" select="." />
                                </xsl:call-template>
                            </array>
                        </xsl:if>
                    </dict>
                </xsl:for-each>
            </array>
        </xsl:if>
    </xsl:template>

    <!-- Agent properties. Context: mods:name -->
    <xsl:template name="agent">
            <xsl:if test="@type = 'conference'">
                <string key="@type">Meeting</string>
                <xsl:if test="mods:namePart != ''">
                    <xsl:if test="mods:namePart[@lang]">
                        <dict key="nameByLang">
                            <xsl:for-each select="mods:namePart[@lang]">
                                <xsl:variable name="langtag" select="$langmap[@code=current()/@lang]/@tag"/>
                                <string key="{$langtag | @lang[not($langtag)]}"><xsl:value-of select="."/></string>
                            </xsl:for-each>
                        </dict>
                    </xsl:if>
                    <xsl:if test="mods:namePart[not(@lang)]">
                        <xsl:choose>
                            <xsl:when test="count(mods:namePart[not(@lang)]) > 1">
                                <array key="name">
                                    <xsl:for-each select="mods:namePart[not(@lang)]">
                                        <string><xsl:value-of select="."/></string>
                                    </xsl:for-each>
                                </array>
                            </xsl:when>
                            <xsl:otherwise>
                                <string key="name">
                                    <xsl:for-each select="mods:namePart[not(@lang)]">
                                        <xsl:value-of select="."/>
                                        <xsl:if test=". != ../mods:namePart[not(@lang) and last()]">
                                            <string>, </string>
                                        </xsl:if>
                                    </xsl:for-each>
                                </string>
                            </xsl:otherwise>
                        </xsl:choose>
                    </xsl:if>
                </xsl:if>
            </xsl:if>
            <xsl:if test="@type = 'corporate'">
                <xsl:choose>
                    <xsl:when test="mods:description = 'Research group'">
                         <string key="@type">Collaboration</string>
                    </xsl:when>
                    <xsl:otherwise>
                         <string key="@type">Organization</string>
                    </xsl:otherwise>
                </xsl:choose>
                <xsl:if test="mods:namePart != ''">
                    <xsl:if test="mods:namePart[@lang]">
                        <dict key="nameByLang">
                            <xsl:for-each select="mods:namePart[@lang]">
                                <xsl:variable name="langtag" select="$langmap[@code=current()/@lang]/@tag"/>
                                <string key="{$langtag | @lang[not($langtag)]}"><xsl:value-of select="."/></string>
                            </xsl:for-each>
                        </dict>
                    </xsl:if>
                    <xsl:if test="mods:namePart[not(@lang)]">
                        <xsl:choose>
                            <xsl:when test="count(mods:namePart[not(@lang)]) > 1">
                                <array key="name">
                                    <xsl:for-each select="mods:namePart[not(@lang)]">
                                        <string><xsl:value-of select="."/></string>
                                    </xsl:for-each>
                                </array>
                            </xsl:when>
                            <xsl:otherwise>
                                <string key="name">
                                    <xsl:for-each select="mods:namePart[not(@lang)]">
                                        <xsl:value-of select="."/>
                                        <xsl:if test=". != ../mods:namePart[not(@lang) and last()]">
                                            <string>, </string>
                                        </xsl:if>
                                    </xsl:for-each>
                                </string>
                            </xsl:otherwise>
                        </xsl:choose>
                    </xsl:if>
                </xsl:if>
            </xsl:if>
            <xsl:if test="@type = 'personal'">
                <string key="@type">Person</string>
                <xsl:for-each select="mods:namePart">
                    <xsl:choose>
                        <xsl:when test="@type = 'date'"><string key="lifeSpan"><xsl:value-of select="."/></string></xsl:when>
                        <xsl:when test="@type = 'family'"><string key="familyName"><xsl:value-of select="."/></string></xsl:when>
                        <xsl:when test="@type = 'given'"><string key="givenName"><xsl:value-of select="."/></string></xsl:when>
                        <xsl:otherwise><string key="{@type}"><xsl:value-of select="."/></string></xsl:otherwise>
                    </xsl:choose>
                </xsl:for-each>
            </xsl:if>
            <xsl:if test="mods:nameIdentifier[not(@invalid) and . != ''] or mods:description[@type = 'orcid'] or (@authority != '' and @xlink:href != '')">
                <array key="identifiedBy">
                    <xsl:for-each select="mods:nameIdentifier[not(@invalid) and . != '']">
                        <xsl:call-template name="identifier">
                            <xsl:with-param name="type" select="@type"/>
                            <xsl:with-param name="value" select="."/>
                        </xsl:call-template>
                    </xsl:for-each>
                    <xsl:if test="mods:description[@type = 'orcid']">
                        <xsl:call-template name="identifier">
                            <xsl:with-param name="type">orcid</xsl:with-param>
                            <xsl:with-param name="value" select="mods:description[@type = 'orcid']"/>
                        </xsl:call-template>
                    </xsl:if>
                    <xsl:if test="@authority != '' and @xlink:href != ''">
                        <xsl:call-template name="identifier">
                            <xsl:with-param name="type" select="@authority"/>
                            <xsl:with-param name="value" select="@xlink:href"/>
                        </xsl:call-template>
                    </xsl:if>
                </array>
            </xsl:if>
            <xsl:if test="mods:nameIdentifier[@invalid = 'yes' and . != '']">
                <array key="incorrectlyIdentifiedBy">
                    <xsl:for-each select="mods:nameIdentifier[@invalid = 'yes' and . != '']">
                        <xsl:call-template name="identifier">
                            <xsl:with-param name="type" select="@type"/>
                            <xsl:with-param name="value" select="."/>
                        </xsl:call-template>
                    </xsl:for-each>
                </array>
            </xsl:if>
    </xsl:template>

    <xsl:template name="uka_subjects_as_classification">
        <xsl:for-each select="mods:subject[@authority = 'uka.se' and @xlink:href]">
            <dict>
                <string key="@id">
                    <xsl:value-of select="$ssif_scheme" />
                    <xsl:text>/</xsl:text>
                    <xsl:value-of select="@xlink:href"/>
                </string>
                <string key="@type">Classification</string>
                <string key="code"><xsl:value-of select="@xlink:href"/></string>
                <xsl:choose>
                    <xsl:when test="@lang">
                        <xsl:variable name="langtag" select="$langmap[@code=current()/@lang]/@tag"/>
                        <dict key="prefLabelByLang">
                            <string key="{$langtag | @lang[not($langtag)]}">
                                <xsl:value-of select="mods:topic[last()]"/>
                            </string>
                        </dict>
                    </xsl:when>
                    <xsl:otherwise>
                        <string key="prefLabel"><xsl:value-of select="mods:topic[last()]"/></string>
                    </xsl:otherwise>
                </xsl:choose>
                <dict key="inScheme">
                    <string key="@type">ConceptScheme</string>
                    <string key="@id"><xsl:value-of select="$ssif_scheme" /></string>
                </dict>
            </dict>
        </xsl:for-each>
    </xsl:template>

    <xsl:template name="subjects">
        <xsl:for-each select="mods:subject[(@authority != 'uka.se') or not(@authority)]">
            <dict>
                <string key="@type">Topic</string>
                <xsl:if test="@xlink:href">
                    <string key="code"><xsl:value-of select="@xlink:href"/></string>
                </xsl:if>
                <xsl:if test="@valueURI">
                    <string key="@id"><xsl:value-of select="@valueURI"/></string>
                </xsl:if>
                <xsl:if test="@authority">
                    <dict key="inScheme">
                        <xsl:choose>
                            <xsl:when test="@authority = 'sao'">
                                <string key="@id">https://id.kb.se/term/sao</string>
                            </xsl:when>
                            <xsl:when test="@authority = 'lcsh'">
                                <string key="@id">http://id.loc.gov/authorities/subjects</string>
                            </xsl:when>
                            <xsl:when test="@authority = 'sdg'">
                                <string key="@id">http://metadata.un.org/sdg</string>
                            </xsl:when>
                        </xsl:choose>
                        <string key="@type">ConceptScheme</string>
                        <string key="code"><xsl:value-of select="@authority"/></string>
                    </dict>
                </xsl:if>
                <xsl:choose>
                    <xsl:when test="@lang">
                        <xsl:variable name="langtag" select="$langmap[@code=current()/@lang]/@tag"/>
                        <dict key="prefLabelByLang">
                            <string key="{$langtag | @lang[not($langtag)]}">
                                <xsl:value-of select="mods:topic[last()]"/>
                            </string>
                        </dict>
                    </xsl:when>
                    <xsl:otherwise>
                        <string key="prefLabel"><xsl:value-of select="mods:topic[last()]"/></string>
                    </xsl:otherwise>
                </xsl:choose>
                <xsl:if test="count(mods:topic) > 1">
                    <dict key="broader">
                        <xsl:call-template name="broader">
                            <xsl:with-param name="topic" select="count(mods:topic) - 1"/>
                        </xsl:call-template>
                    </dict>
                </xsl:if>
            </dict>
        </xsl:for-each>
    </xsl:template>

    <xsl:template match="mods:classification">
        <dict>
            <xsl:choose>
                <xsl:when test="@authority = 'ssif'">
                    <string key="@id">
                        <xsl:value-of select="$ssif_scheme" />
                        <xsl:text>/</xsl:text>
                        <xsl:choose>
                            <xsl:when test="@xlink:href">
                                <xsl:value-of select="@xlink:href"/>
                            </xsl:when>
                            <xsl:otherwise>
                                <xsl:value-of select="text()"/>
                            </xsl:otherwise>
                        </xsl:choose>
                    </string>
                </xsl:when>
                <xsl:otherwise>
                    <string key="@type">Classification</string>
                    <xsl:choose>
                        <xsl:when test="@xlink:href">
                            <string key="@id"><xsl:value-of select="@xlink:href"/></string>
                        </xsl:when>
                        <xsl:otherwise>
                            <string key="code"><xsl:value-of select="text()"/></string>
                        </xsl:otherwise>
                    </xsl:choose>
                    <xsl:if test="@authority">
                        <dict key="inScheme">
                            <string key="@type">ConceptScheme</string>
                            <string key="code"><xsl:value-of select="@authority"/></string>
                        </dict>
                    </xsl:if>
                </xsl:otherwise>
            </xsl:choose>
            <xsl:if test="@generator">
                <dict key="@annotation">
                    <dict key="assigner">
                        <string key="@type">SoftwareAgent</string>
                        <string key="label"><xsl:value-of select="@generator"/></string>
                    </dict>
                </dict>
            </xsl:if>
        </dict>
    </xsl:template>

    <xsl:template match="mods:genre">
        <xsl:choose>
            <xsl:when test="@valueURI">
                <dict>
                    <string key="@id"><xsl:value-of select="@valueURI"/></string>
                </dict>
            </xsl:when>
            <xsl:when test="@authority = 'mserialpubtype'">
                <xsl:choose>
                    <xsl:when test="text() = 'journal'">
                        <dict>
                            <string key="@id">http://id.loc.gov/vocabulary/mserialpubtype/journal</string>
                        </dict>
                    </xsl:when>
                    <xsl:when test="text() = 'magazine'">
                        <dict>
                            <string key="@id">http://id.loc.gov/vocabulary/mserialpubtype/mag</string>
                        </dict>
                    </xsl:when>
                    <xsl:when test="text() = 'newspaper'">
                        <dict>
                            <string key="@id">http://id.loc.gov/vocabulary/mserialpubtype/newspaper</string>
                        </dict>
                    </xsl:when>
                    <xsl:when test="text() = 'repository'">
                        <dict>
                            <string key="@id">http://id.loc.gov/vocabulary/mserialpubtype/repo</string>
                        </dict>
                    </xsl:when>
                    <xsl:otherwise>
                        <dict>
                            <string key="label"><xsl:value-of select="text()" /></string>
                            <dict key="inScheme">
                                <string key="@type">ConceptScheme</string>
                                <string key="code"><xsl:value-of select="@authority"/></string>
                            </dict>
                        </dict>
                    </xsl:otherwise>
                </xsl:choose>
            </xsl:when>
            <xsl:when test="@authority = 'marcgt'">
                <xsl:choose>
                    <xsl:when test="text() = 'book'">
                        <dict>
                            <string key="@id">http://id.loc.gov/vocabulary/marcgt/boo</string>
                        </dict>
                    </xsl:when>
                    <xsl:when test="text() = 'conference publication'">
                        <dict>
                            <string key="@id">http://id.loc.gov/vocabulary/marcgt/cpb</string>
                        </dict>
                    </xsl:when>
                    <xsl:when test="text() = 'technical report'">
                        <dict>
                            <string key="@id">http://id.loc.gov/vocabulary/marcgt/ter</string>
                        </dict>
                    </xsl:when>
                    <xsl:when test="text() = 'thesis'">
                        <dict>
                            <string key="@id">http://id.loc.gov/vocabulary/marcgt/the</string>
                        </dict>
                    </xsl:when>
                    <xsl:when test="text() = 'web site'">
                        <dict>
                            <string key="@id">http://id.loc.gov/vocabulary/marcgt/web</string>
                        </dict>
                    </xsl:when>
                    <xsl:otherwise>
                        <dict>
                            <string key="label"><xsl:value-of select="text()" /></string>
                            <dict key="inScheme">
                                <string key="@type">ConceptScheme</string>
                                <string key="code"><xsl:value-of select="@authority"/></string>
                            </dict>
                        </dict>
                    </xsl:otherwise>
                </xsl:choose>
            </xsl:when>
            <xsl:when test="text() = 'project'">
                <dict>
                    <string key="@id">https://id.kb.se/term/swepub/project</string>
                </dict>
            </xsl:when>
            <xsl:when test="text() = 'programme'">
                <dict>
                    <string key="@id">https://id.kb.se/term/swepub/programme</string>
                </dict>
            </xsl:when>
            <xsl:when test="text() = 'grantAgreement'">
                <dict>
                    <string key="@id">https://id.kb.se/term/swepub/grantAgreement</string>
                </dict>
            </xsl:when>
            <xsl:when test="text() = 'initiative'">
                <dict>
                    <string key="@id">https://id.kb.se/term/swepub/initiative</string>
                </dict>
            </xsl:when>
            <xsl:when test="text() = 'event'">
                <dict>
                    <string key="@id">https://id.kb.se/term/swepub/event</string>
                </dict>
            </xsl:when>
            <xsl:when test="text() = 'dataset'">
                <dict>
                    <string key="@id">https://id.kb.se/term/rda/ComputerDataset</string>
                </dict>
            </xsl:when>
            <xsl:otherwise>
                <dict>
                    <string key="label"><xsl:value-of select="text()" /></string>
                </dict>
            </xsl:otherwise>
        </xsl:choose>
    </xsl:template>

    <xsl:template name="broader">
        <xsl:param name="topic" />
            <string key="prefLabel"><xsl:value-of select="mods:topic[$topic]"/></string>
            <xsl:if test="not($topic = 1)">
                <dict key="broader">
                    <xsl:call-template name="broader">
                        <xsl:with-param name="topic" select="$topic - 1"/>
                    </xsl:call-template>
                </dict>
            </xsl:if>
    </xsl:template>

    <xsl:template name="identifiers">
        <xsl:param name="elements" select="mods:identifier"/>
        <array key="identifiedBy">
            <xsl:for-each select="$elements[not(@invalid) and . != '']">
                <xsl:call-template name="identifier">
                    <xsl:with-param name="type" select="@type"/>
                    <xsl:with-param name="value" select="."/>
                </xsl:call-template>
            </xsl:for-each>
        </array>
        <xsl:if test="$elements[@invalid = 'yes' and . != '']">
            <array key="incorrectlyIdentifiedBy">
                <xsl:for-each select="$elements[@invalid = 'yes' and . != '']">
                    <xsl:call-template name="identifier">
                        <xsl:with-param name="type" select="@type"/>
                        <xsl:with-param name="value" select="."/>
                    </xsl:call-template>
                </xsl:for-each>
            </array>
        </xsl:if>
    </xsl:template>

    <xsl:template name="identifier">
        <xsl:param name="type"/>
        <xsl:param name="value"/>
        <xsl:param name="sourceCode" select="''"/>
        <dict>
            <xsl:variable name="typeXML">
                <xsl:call-template name="identifierType">
                    <xsl:with-param name="type" select="$type"/>
                </xsl:call-template>
            </xsl:variable>
            <xsl:copy-of select="$typeXML"/>
            <string key="value"><xsl:value-of select="$value"/></string>
            <xsl:if test="@displayLabel">
                <string key="qualifier"><xsl:value-of select="@displayLabel"/></string>
            </xsl:if>
            <xsl:choose>
                <xsl:when test="$sourceCode">
                    <dict key="source">
                        <xsl:call-template name="identifierType">
                            <xsl:with-param name="type">source</xsl:with-param>
                        </xsl:call-template>
                        <string key="code"><xsl:value-of select="$sourceCode"/></string>
                    </dict>
                </xsl:when>
                <xsl:when test="$typeXML = 'Local'">
                    <dict key="source">
                        <xsl:call-template name="identifierType">
                            <xsl:with-param name="type">source</xsl:with-param>
                        </xsl:call-template>
                        <string key="code"><xsl:value-of select="$type"/></string>
                    </dict>
                </xsl:when>
            </xsl:choose>
        </dict>
    </xsl:template>

    <xsl:template name="identifierType">
        <xsl:param name="type"/>
        <xsl:choose>
            <xsl:when test="$type = 'doi'">
                <string key="@type">DOI</string>
            </xsl:when>
            <xsl:when test="$type = 'hdl'">
                <string key="@type">Hdl</string>
            </xsl:when>
            <xsl:when test="$type = 'isbn'">
                <string key="@type">ISBN</string>
            </xsl:when>
            <xsl:when test="$type = 'ocolc'">
                <string key="@type">WorldCatNumber</string>
            </xsl:when>
            <!-- "worldcat" has been changed to "ocolc"; "worldcat" kept for backwards compatibility" -->
            <xsl:when test="$type = 'worldcat'">
                <string key="@type">WorldCatNumber</string>
            </xsl:when>
            <xsl:when test="$type = 'se-libr'">
                <string key="@type">LibrisNumber</string>
            </xsl:when>
             <!-- "libris" has been changed to "se-libr"; "libris" kept for backwards compatibility" -->
            <xsl:when test="$type = 'libris'">
                <string key="@type">LibrisNumber</string>
            </xsl:when>
            <xsl:when test="$type = 'patent_number'">
                <string key="@type">PatentNumber</string>
            </xsl:when>
            <xsl:when test="$type = 'pmid'">
                <string key="@type">PMID</string>
            </xsl:when>
            <xsl:when test="$type = 'scopus'">
                <string key="@type">ScopusID</string>
            </xsl:when>
            <xsl:when test="$type = 'isi'">
                <string key="@type">ISI</string>
            </xsl:when>
            <xsl:when test="$type = 'issue number'">
                <string key="@type">IssueNumber</string>
            </xsl:when>
            <xsl:when test="$type = 'issn'">
                <string key="@type">ISSN</string>
            </xsl:when>
            <xsl:when test="$type = 'eissn'">
                <string key="@type">ISSN</string>
            </xsl:when>
            <xsl:when test="$type = 'orcid'">
                <string key="@type">ORCID</string>
            </xsl:when>
            <xsl:when test="$type = 'uri'">
                <string key="@type">URI</string>
            </xsl:when>
            <xsl:when test="$type = 'urn' or $type = 'urn:nbn'">
                <string key="@type">URN</string>
            </xsl:when>
            <xsl:when test="$type = 'source'">
                <string key="@type">Source</string>
            </xsl:when>
            <xsl:when test="$type = 'isni'">
                <string key="@type">ISNI</string>
            </xsl:when>
            <xsl:when test="$type = 'swecris'">
                <string key="@type">SweCRIS</string>
            </xsl:when>
            <xsl:when test="$type = 'cordis'">
                <string key="@type">CORDIS</string>
            </xsl:when>
            <xsl:when test="$type = 'fundref'">
                <string key="@type">FundRef</string>
            </xsl:when>
            <xsl:when test="$type = 'ringgold'">
                <string key="@type">Ringgold</string>
            </xsl:when>
            <xsl:when test="$type = 'grid'">
                <string key="@type">GRID</string>
            </xsl:when>
            <xsl:when test="$type = 'ror' or $type = 'ROR'">
                <string key="@type">ROR</string>
            </xsl:when>
            <xsl:when test="$type = 'raid' or $type = 'RAiD' or $type = 'RAID'">
                <string key="@type">RAiD</string>
            </xsl:when>
            <xsl:otherwise>
                <string key="@type">Local</string>
            </xsl:otherwise>
        </xsl:choose>
    </xsl:template>
</xsl:stylesheet>
