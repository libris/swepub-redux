<?xml version="1.0" encoding="UTF-8" ?>

<!--
    Document   : swepub.xsl
    Created on : August 27, 2007, 4:37 PM
    Updated on : Juni 05, 2009 (identifier: 035 modified)
    Updated on : September 29, 2009 (spec. version 1.0)
    Updated on : October 9, 2009 (identifier 035 out, identifier 001-009 in)
    Updated on : October 13, 2009 (hopefully faster svep treatment)
    Updated on : October 23, 2009 Small fixes
    Updated on : December 04, 2009 Content type for patents
    Updated on : April 14, 2010 773g, 773q
    Author     : pelle
    Description:
        Purpose of transformation follows.

-->
<xsl:stylesheet xmlns:xsl="http://www.w3.org/1999/XSL/Transform" version="1.0"
                xmlns:mods="http://www.loc.gov/mods/v3"
                xmlns:java="http://xml.apache.org/xslt/java"
                xmlns:xlink="http://www.w3.org/1999/xlink"
                xmlns:oai="http://www.openarchives.org/OAI/2.0/"
                xmlns:owl="http://www.w3.org/2002/07/owl#"
                xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#"
                xmlns:rdfs="http://www.w3.org/2000/01/rdf-schema#"
                xmlns:xsd="http://www.w3.org/2001/XMLSchema#"
                exclude-result-prefixes="mods java xlink oai owl rdf rdfs xsd">
    <xsl:output method="xml" omit-xml-declaration="no" indent="yes" encoding="utf-8"/>
    <!--<xsl:param name="catDocPath">/Users/pelle/work/swepubsnurran/cats/cat</xsl:param>-->
    <!--<xsl:param name="catDocPath">/Users/pelle/NetBeansProjects/transformertest/web/swepub/cats/cat</xsl:param>-->
    <!--<xsl:param name="catDocPath">/Users/pelle/NetBeansProjects/swepub/web/cats/cat</xsl:param>-->
    <!--<xsl:param name="catDocPath">/Users/pelle/NetBeansProjects/swepub/web/hsv/cat</xsl:param>-->
    <xsl:param name="catDocPath">/appl/swepubload/etc/cats/cat</xsl:param>
    <xsl:template match="/oai:OAI-PMH">
        <xsl:apply-templates select="oai:ListRecords"/>
    </xsl:template>

    <xsl:template match="oai:ListRecords">
        <collection xmlns="http://www.loc.gov/MARC21/slim">
            <xsl:apply-templates select="oai:record/oai:metadata"/>
        </collection>
    </xsl:template>

    <xsl:template match="oai:metadata">
        <xsl:apply-templates select="mods:mods"/>
    </xsl:template>

    <!-- RECORD TEMPLATE -->
    <xsl:template match="mods:mods">

        <!-- Publikationstyp -->
        <xsl:variable name="publicationType">
            <xsl:choose>
                <xsl:when test="count(mods:genre[@authority = 'svep' and @type = 'publicationType' and normalize-space(translate(., 'ABCDEFGHIJKLMNOPQRSTUVWXYZÅÄÖ', 'abcdefghijklmnopqrstuvwxyzåäö')) = 'kfu']) > 0">kfu</xsl:when>
                <xsl:when test="count(mods:genre[@authority = 'kb.se' and @type = 'outputType' and contains(normalize-space(translate(., 'ABCDEFGHIJKLMNOPQRSTUVWXYZÅÄÖ', 'abcdefghijklmnopqrstuvwxyzåäö')), 'artistic-work')]) > 0">kfu</xsl:when> <!-- KP 20200212 -->
                <xsl:otherwise>
			<!-- KP 20200212 -->
			<xsl:variable name="publ"><xsl:call-template name="outputtype2publicationtype"><xsl:with-param name="outputtype" select="mods:genre[@authority = 'kb.se' and @type = 'outputType'][1]"/></xsl:call-template></xsl:variable>
			<xsl:choose>
				<xsl:when test="$publ != ''"><xsl:value-of select="$publ"/></xsl:when>
				<xsl:otherwise>
					<xsl:value-of select="normalize-space(translate(mods:genre[@authority = 'svep' and @type = 'publicationType'][1], 'ABCDEFGHIJKLMNOPQRSTUVWXYZÅÄÖ', 'abcdefghijklmnopqrstuvwxyzåäö'))"/>
				</xsl:otherwise>
			</xsl:choose>
		</xsl:otherwise>
            </xsl:choose>
        </xsl:variable>

        <!-- Resurstyp -->
        <xsl:variable name="typeOfResource" select="normalize-space(translate(mods:typeOfResource[1], 'ABCDEFGHIJKLMNOPQRSTUVWXYZÅÄÖ', 'abcdefghijklmnopqrstuvwxyzåäö'))"/>

        <!-- Form -->
        <xsl:variable name="marcform" select="mods:physicalDescription[mods:form[@authority='marcform']][1]/mods:form[@authority='marcform']"/>

        <!-- Fri e-resurs -->
        <!--<xsl:variable name="freeUrl" select="normalize-space(mods:location[mods:url[@note='free']][1]/mods:url[@note='free'])"/> KP -->
        <xsl:variable name="freeUrl" select="normalize-space(mods:location[mods:url[@note='free' and contains(translate(@displayLabel, 'ABCDEFGHIJKLMNOPQRSTUVWXYZÅÄÖ', 'abcdefghijklmnopqrstuvwxyzåäö'), 'fulltext')]]/mods:url[1])"/>

        <!-- Publikationstyp för kontrollfält 008 m.m. -->
	<!-- KP 20200212 -->
	<xsl:variable name="outputpublication"><xsl:call-template name="outputtype2publicationtype"><xsl:with-param name="outputtype" select="mods:genre[@authority = 'kb.se' and @type = 'outputType'][1]"/></xsl:call-template></xsl:variable>
         <xsl:variable name="publicationtype"><xsl:value-of select="normalize-space(translate(mods:genre[@authority = 'svep' and @type = 'publicationType'][normalize-space(translate(., 'ABCDEFGHIJKLMNOPQRSTUVWXYZÅÄÖ', 'abcdefghijklmnopqrstuvwxyzåäö')) != 'kfu'][1], 'ABCDEFGHIJKLMNOPQRSTUVWXYZÅÄÖ', 'abcdefghijklmnopqrstuvwxyzåäö'))"/></xsl:variable>
        <xsl:variable name="pt008">
		<xsl:choose>
			<xsl:when test="$outputpublication != ''"><xsl:value-of select="$outputpublication"/></xsl:when>
			<xsl:otherwise><xsl:value-of select="$publicationtype"/></xsl:otherwise>
		</xsl:choose>
        </xsl:variable>

        <!-- Kollar om posten är en artikel  ÄNDRA: OM relatedItem host finns är det en artikel -->
        <xsl:variable name="isArticle">
            <xsl:choose>
                <xsl:when test="mods:relatedItem[@type = 'host']">true</xsl:when>
                <xsl:otherwise>false</xsl:otherwise>
            </xsl:choose>
            <!--<xsl:choose>
                <xsl:when test="$pt008 = 'art' or $pt008 = 'for' or $pt008 = 'kap' or $pt008 = 'kon' or $pt008 = 'rec'">true</xsl:when>
                <xsl:otherwise>false</xsl:otherwise>
            </xsl:choose>-->
        </xsl:variable>

        <!-- Hämtar svep-kategorierna från filerna i $catDocSwe och $catDocEng -->
        <!--<xsl:variable name="svepCategories" select="document($catDocPath)"/>-->

        <record type="Bibliographic">
            <!-- Leader  -->
            <leader>
                <xsl:variable name="leader06">
                    <xsl:call-template name="getLeader06"><xsl:with-param name="typeOfResource" select="$typeOfResource"/></xsl:call-template>
                </xsl:variable>
                <xsl:variable name="leader07">
                    <xsl:call-template name="getLeader07"><xsl:with-param name="publicationType" select="$publicationType"/></xsl:call-template>
                </xsl:variable>
                <xsl:text>#####n</xsl:text><xsl:value-of select="$leader06"/><xsl:value-of select="$leader07"/><xsl:text> a22#####3a 4500</xsl:text>
            </leader>

            <!-- Kontrollfält 001 (Identifier) -->
            <xsl:apply-templates select="../../oai:header/oai:identifier[1]"/>

            <!-- Kontrollfält 003 -->
            <controlfield tag="003">SwePub</controlfield>

            <!-- Kontrollfält 005 (BDAT) -->
            <xsl:apply-templates select="../../oai:header/oai:datestamp"/>

            <!-- Kontrollfält 007 (E-resurser) -->
            <xsl:if test="$marcform = 'electronic' or $freeUrl != ''">
                <controlfield tag="007">cr||||||||||||</controlfield>
            </xsl:if>

            <!-- Kontrollfält 008 -->
            <xsl:variable name="pos07-10"><xsl:apply-templates select="mods:originInfo/mods:dateIssued[1]"/></xsl:variable>
            <xsl:variable name="pos11-17">
                <xsl:choose>
                    <xsl:when test="$publicationType = 'doc' or $publicationType = 'lic' or $publicationType = 'rap'"><xsl:text>    sw </xsl:text></xsl:when>
                    <xsl:otherwise><xsl:text>    xx </xsl:text></xsl:otherwise>
                </xsl:choose>
            </xsl:variable>
            <xsl:variable name="pos18-34">
                <xsl:if test="$typeOfResource = 'text' or $typeOfResource = ''">
                    <xsl:choose>
                        <xsl:when test="$marcform = 'electronic' or $freeUrl != ''">
                            <xsl:choose>
                                <xsl:when test="$pt008 = 'kon' or $pt008 = 'pro'"><xsl:text>|||| s    |1|| 0|</xsl:text></xsl:when>
                                <xsl:when test="$pt008 = 'dok' or $pt008 = 'lic'"><xsl:text>|||| sm   |0|| 0|</xsl:text></xsl:when>
                                <xsl:when test="$pt008 = 'pat'"><xsl:text>|||| sj   |0|| 0|</xsl:text></xsl:when>
                                <xsl:when test="$pt008 = 'rec'"><xsl:text>|||| so   |0|| 0|</xsl:text></xsl:when>
                                <xsl:otherwise><xsl:text>|||| s    |0|| 0|</xsl:text></xsl:otherwise>
                            </xsl:choose>
                        </xsl:when>
                        <xsl:otherwise>
                            <xsl:choose>
                                <xsl:when test="$pt008 = 'kon' or $pt008 = 'pro'"><xsl:text>||||      |1|| 0|</xsl:text></xsl:when>
                                <xsl:when test="$pt008 = 'dok' or $pt008 = 'lic'"><xsl:text>||||  m   |0|| 0|</xsl:text></xsl:when>
                                <xsl:when test="$pt008 = 'pat'"><xsl:text>||||  j   |0|| 0|</xsl:text></xsl:when>
                                <xsl:when test="$pt008 = 'rec'"><xsl:text>||||  o   |0|| 0|</xsl:text></xsl:when>
                                <xsl:otherwise><xsl:text>||||      |0|| 0|</xsl:text></xsl:otherwise>
                            </xsl:choose>
                        </xsl:otherwise>
                    </xsl:choose>
                </xsl:if>
                <xsl:if test="$typeOfResource = 'notated music' or $typeOfResource = 'sound recording' or $typeOfResource = 'sound recording-nonmusical' or $typeOfResource = 'sound recording-musical'">
                    <xsl:choose>
                        <xsl:when test="$marcform = 'electronic' or $freeUrl != ''"><xsl:text>|||| s|||||||| | </xsl:text></xsl:when>
                        <xsl:otherwise><xsl:text>||||  |||||||| | </xsl:text></xsl:otherwise>
                    </xsl:choose>
                </xsl:if>
                <xsl:if test="$typeOfResource = 'cartographic'">
                    <xsl:choose>
                        <xsl:when test="$marcform = 'electronic' or $freeUrl != ''"><xsl:text>|||||| |  |s | ||</xsl:text></xsl:when>
                        <xsl:otherwise><xsl:text>|||||| |  |  | ||</xsl:text></xsl:otherwise>
                    </xsl:choose>
                </xsl:if>
                <xsl:if test="$typeOfResource = 'moving image' or $typeOfResource = 'still image' or $typeOfResource = 'three dimensional object'">
                    <xsl:choose>
                        <xsl:when test="$marcform = 'electronic' or $freeUrl != ''"><xsl:text>||||      |s   ||</xsl:text></xsl:when>
                        <xsl:otherwise><xsl:text>||||      |    ||</xsl:text></xsl:otherwise>
                    </xsl:choose>
                </xsl:if>
                <xsl:if test="$typeOfResource = 'software' or $typeOfResource = 'multimedia'"><xsl:text>         | |     </xsl:text></xsl:if>
                <xsl:if test="$typeOfResource = 'mixed material'">
                    <xsl:choose>
                        <xsl:when test="$marcform = 'electronic' or $freeUrl != ''"><xsl:text>     s           </xsl:text></xsl:when>
                        <xsl:otherwise><xsl:text>                 </xsl:text></xsl:otherwise>
                    </xsl:choose>
                </xsl:if>
            </xsl:variable>

            <xsl:variable name="pos35-37">
                <xsl:value-of select="mods:language/mods:languageTerm[@type = 'code' and contains(normalize-space(translate(@authority, 'ABCDEFGHIJKLMNOPQRSTUVWXYZÅÄÖ', 'abcdefghijklmnopqrstuvwxyzåäö')), 'iso639')][1]"/> <!-- KP 160310 -->
                <!--<xsl:value-of select="mods:language[mods:languageTerm[@type = 'code' and normalize-space(translate(@authority, 'ABCDEFGHIJKLMNOPQRSTUVWXYZÅÄÖ', 'abcdefghijklmnopqrstuvwxyzåäö')) = 'iso639-2b']][1]/mods:languageTerm[@type = 'code' and normalize-space(translate(@authority, 'ABCDEFGHIJKLMNOPQRSTUVWXYZÅÄÖ', 'abcdefghijklmnopqrstuvwxyzåäö')) = 'iso639-2b']"/> -->
            </xsl:variable>
            <controlfield tag="008"><xsl:text>080901s</xsl:text><xsl:value-of select="$pos07-10"/><xsl:value-of select="$pos11-17"/><xsl:value-of select="$pos18-34"/><xsl:choose><xsl:when test="$pos35-37 != ''"><xsl:value-of select="$pos35-37"/></xsl:when><xsl:otherwise><xsl:text>und</xsl:text></xsl:otherwise></xsl:choose><xsl:text> d</xsl:text></controlfield>

            <!-- Kontrollfält 009 (Identifier, duplicates) -->
            <xsl:variable name="recinf" select="mods:recordInfo[mods:recordContentSource][1]"/>
            <xsl:for-each select="../../oai:header/oai:identifier2">
                <controlfield tag="009"><xsl:value-of select="."/></controlfield>

            <!--<xsl:for-each select="../../oai:header/oai:identifier[position() > 1]">
                <xsl:variable name="pos" select="position() + 1"/>
                <xsl:apply-templates select=".">
                    <xsl:with-param name="rco" select="$recinf/mods:recordContentSource[position() = $pos]"/>
                    <xsl:with-param name="tagno" select="'009'"/>
                </xsl:apply-templates>-->
            </xsl:for-each>

            <!-- Identifierare (010, 020, 022, 024, 027, 028) -->
            <xsl:apply-templates select="mods:identifier[@type != 'uri' and . != '']" mode="identifier">
                <xsl:with-param name="marcform" select="$marcform"/>
                <xsl:with-param name="freeUrl" select="$freeUrl"/>
                <xsl:with-param name="isArticle" select="$isArticle"/>
            </xsl:apply-templates>
            <xsl:apply-templates select="mods:identifier[@type = 'uri' and contains(., 'urn:nbn')]" mode="id024"/>

            <!-- Identifierare (027), mappningsalternativ -->
            <xsl:apply-templates select="mods:relatedItem[@type = 'host' and mods:identifier[@type = 'isrn']]" mode="df027"/>

            <!-- Auktoritetskod (040) -->
            <xsl:apply-templates select="mods:recordInfo[mods:recordContentSource][1]"/>

            <!-- Språk (041) -->
            <xsl:apply-templates select="mods:language"/>

            <!-- Swepub (042) -->
            <datafield ind1=" " ind2=" " tag="042">
                <subfield code="9">SwePub</subfield>
            </datafield>

            <!-- Publikationstyp (072) -->
            <xsl:apply-templates select="mods:genre[@authority = 'svep' and @type='publicationType']"/>

            <!-- Innehållstyp (072) -->
            <xsl:apply-templates select="mods:genre[@authority = 'svep' and @type='contentType']"><xsl:with-param name="pt" select="$publicationType"/></xsl:apply-templates>

            <!-- Outputtyp (072) KP 20200212 -->
            <xsl:apply-templates select="mods:genre[@authority = 'kb.se' and @type='outputType']"/>

            <!-- Författare (100) -->
            <!--
            <xsl:if test="count(mods:namePart[(@type = 'family' or @type = 'given' or not(@type)) and normalize-space(translate(., '?-:;.,()[]!#€&#46;/=+$@&quot;', '                    ') )]) > 0">
            -->
            <xsl:apply-templates select="mods:name[@type='personal' and mods:role/mods:roleTerm[@type = 'code'][1] = 'aut' and mods:namePart[(@type = 'family' or @type = 'given' or not(@type)) and normalize-space(translate(., '?-:;.,()[]!#€&#46;/=+$@&quot;', '                    ') )]][1]" mode="personal">
                <xsl:with-param name="tag">100</xsl:with-param>
            </xsl:apply-templates>

            <!-- Titel (245) -->
            <xsl:apply-templates select="mods:titleInfo[@type!='alternative' or not(@type)]">
                <xsl:with-param name="marcform" select="$marcform"/>
                <xsl:with-param name="freeUrl" select="$freeUrl"/>
            </xsl:apply-templates>

            <!-- Utgåveinformation (250, 260) -->
            <xsl:if test="$isArticle != 'true'">
                <xsl:apply-templates select="mods:originInfo"/>
            </xsl:if>

            <!-- Omfattning (300) -->
            <xsl:apply-templates select="mods:physicalDescription[mods:extent]">
                <xsl:with-param name="typeOfResource" select="$typeOfResource"/>
            </xsl:apply-templates>

            <!-- Serie (490) -->
            <!--<xsl:apply-templates select="mods:relatedItem[@type='series' and normalize-space(.) != '']"/>-->
            <xsl:apply-templates select="mods:relatedItem[@type='series' and normalize-space(translate(mods:titleInfo/mods:title, '?-:;.,()[]!#€&#46;/=+$@&quot;', '                    ')) != '']"/>

            <!-- Anteckning (500) -->
            <xsl:apply-templates select="mods:note"/>

            <!-- Innehållsförteckning (505) -->
            <xsl:apply-templates select="mods:tableOfContents[not(@xlink:href)]"/>
            <xsl:apply-templates select="mods:tableOfContents[@xlink:href]"/>

            <!-- Sammanfattning (520) -->
            <xsl:apply-templates select="mods:abstract[not(@xlink:href) and string-length(.) > 5]"/>
            <xsl:apply-templates select="mods:abstract[@xlink:href and string-length(.) > 5]"/>

            <!-- Författarflagga (599) -->
            <xsl:variable name="authorcount" select="count(mods:name[@type='personal'])"/>
            <xsl:if test="number($authorcount) > 350">
                <datafield ind1=" " ind2=" " tag="599">
                    <subfield code="a">AuthorOverflow(<xsl:value-of select="$authorcount"/>)</subfield>
                </datafield>
            </xsl:if>

            <!-- Ämne (650, 653) -->
            <!--<xsl:apply-templates select="mods:subject[@authority='svep' and string-length(@xlink:href) > 1 and mods:topic != '']">
                <xsl:with-param name="catDocPath" select="$catDocPath"/>
            </xsl:apply-templates>-->
            <xsl:apply-templates select="mods:subject[(@authority='hsv' or @authority='uka.se') and string-length(@xlink:href) > 0 and mods:topic != '']">
                <xsl:with-param name="catDocPath" select="$catDocPath"/>
            </xsl:apply-templates>
            <xsl:apply-templates select="mods:subject[(not(@authority) or (normalize-space(translate(@authority, 'HSV', 'hsv')) != 'hsv' and @authority != 'uka.se' )) and mods:topic != '']" mode="misc"/>            
            <!--<xsl:apply-templates select="mods:subject[(not(@authority) or (normalize-space(translate(@authority, 'SVEP', 'svep')) != 'svep' and normalize-space(translate(@authority, 'HSV', 'hsv')) != 'hsv')) and mods:topic != '']" mode="misc"/>-->
            <!--<xsl:apply-templates select="mods:subject[count(mods:topic[. != '']) > 0]">
                <xsl:with-param name="svepCategories" select="$svepCategories"/>
            </xsl:apply-templates>

            <xsl:apply-templates select="mods:subject[count(mods:topic[. != '']) > 0]">
                <xsl:with-param name="svepCategories" select="$svepCategories"/>
            </xsl:apply-templates>-->

            <!-- Medförfattare (700) -->
            <xsl:apply-templates select="mods:name[@type='personal' and mods:role/mods:roleTerm[@type = 'code' and normalize-space(.) = 'aut']][position() > 1 and position() &lt; 351]" mode="personal">
                <xsl:with-param name="tag">700</xsl:with-param>
            </xsl:apply-templates>
            <xsl:apply-templates select="mods:name[@type='personal' and (not(mods:role/mods:roleTerm) or mods:role/mods:roleTerm[@type = 'code' and normalize-space(.) != 'aut'])][position() &lt; 351]" mode="personal">
                <xsl:with-param name="tag">700</xsl:with-param>
            </xsl:apply-templates>
            <!--
            <xsl:apply-templates select="mods:name[@type='personal' and mods:role/mods:roleTerm[@type = 'code'][1] = 'aut' and mods:namePart[(@type = 'family' or @type = 'given' or not(@type)) and normalize-space(translate(., '?-:;.,()[]!#€&#46;/=+$@&quot;', '                    ') )]][position() > 1 and position() &lt; 100]" mode="personal">
                <xsl:with-param name="tag">700</xsl:with-param>
            </xsl:apply-templates>
            <xsl:apply-templates select="mods:name[@type='personal' and (mods:role/mods:roleTerm[@type = 'code'][1] != 'aut' or not(mods:role/mods:roleTerm[@type = 'code']))][position() &lt; 100]" mode="personal">
                <xsl:with-param name="tag">700</xsl:with-param>
            </xsl:apply-templates>-->

            <!-- Institution (710) -->
            <xsl:apply-templates select="mods:name[@type='corporate']" mode="corporate"/>

            <!-- Titel (740) -->
            <xsl:apply-templates select="mods:titleInfo[@type='alternative' and normalize-space(translate(mods:title, '?-:;.,()[]!#€&#46;/=+$@&quot;', '                    ')) != '']"/>

            <!-- Sammanhörande material (770) -->
            <xsl:apply-templates select="mods:relatedItem[@type = 'constituent']"/>

            <!-- Sammanhörande material (773) -->
            <xsl:apply-templates select="mods:relatedItem[@type='host' and normalize-space(translate(mods:titleInfo/mods:title, '?-:;.,()[]!#€&#46;/=+$@&quot;', '                    ')) != '']">
                <xsl:with-param name="typeOfResource" select="$typeOfResource"/>
            </xsl:apply-templates>

            <!-- Sammanhörande material (775) -->
            <xsl:apply-templates select="mods:relatedItem[@type = 'otherVersion']"/>

            <!-- Sammanhörande material (776) -->
            <xsl:apply-templates select="mods:relatedItem[@type = 'otherFormat']"/>

            <!-- Sammanhörande material (786) -->
            <xsl:apply-templates select="mods:relatedItem[@type = 'original']"/>

            <!-- Sammanhörande material (787) -->
            <xsl:apply-templates select="mods:relatedItem[@type = 'isReferencedBy']"/>

            <!-- Plats (856) -->
            <xsl:apply-templates select="mods:location[count(mods:url[. != '']) > 0]"/>
            <!--<xsl:choose>
                <xsl:when test="$marcform = 'electronic' or $freeUrl != ''">
                    <xsl:apply-templates select="mods:location" mode="electronic"/>
                </xsl:when>
                <xsl:otherwise>
                    <xsl:apply-templates select="mods:location"/>
                </xsl:otherwise>
            </xsl:choose>-->

            <!-- Identifierare (856) -->
            <xsl:apply-templates select="mods:identifier[@type = 'uri' and . != '']" mode="inst"><xsl:with-param name="marcform" select="$marcform"/><xsl:with-param name="freeUrl" select="$freeUrl"/></xsl:apply-templates>
            <xsl:apply-templates select="mods:identifier[@type = 'doi' and . != '']" mode="doi"/>
        </record>
    </xsl:template>

    <!-- DATAFIELD TEMPLATES -->
    <!-- Datum (Kontrollfält 008) -->
    <xsl:template match="mods:originInfo/mods:dateIssued">
        <xsl:variable name="valid" select="string(number(substring(., 1, 4)))"/>
        <xsl:choose>
            <xsl:when test="$valid = 'NaN' or $valid = ''">nnnn</xsl:when>
            <xsl:otherwise><xsl:value-of select="$valid"/></xsl:otherwise>
        </xsl:choose>
    </xsl:template>

    <!-- Identifier (Kontrollfält 001, 009) -->
    <xsl:template match="oai:header/oai:identifier">
        <controlfield tag="001"><xsl:value-of select="."/></controlfield>
    </xsl:template>

    <!-- BDAT (Kontrollfält 005) -->
    <xsl:template match="oai:header/oai:datestamp">
        <xsl:variable name="tmpdate" select="normalize-space(substring-before(., 'T'))"/>
        <xsl:if test="string-length($tmpdate) > 1">
            <controlfield tag="005"><xsl:value-of select="translate($tmpdate, '-', '')"/></controlfield>
        </xsl:if>
    </xsl:template>

    <!-- Identifierare (010, 020, 022, 024, 027, 028) -->
    <xsl:template match="mods:identifier" mode="identifier">
        <xsl:param name="marcform"/>
        <xsl:param name="freeUrl"/>
        <xsl:param name="isArticle"/>
        <xsl:variable name="tag">
            <xsl:choose>
                <xsl:when test="@type = 'lccn'">010</xsl:when>
                <xsl:when test="@type = 'isbn'">020</xsl:when>
                <xsl:when test="@type = 'issn'">022</xsl:when>
                <xsl:when test="@type = 'isrc' or @type = 'upc' or @type = 'ismn' or @type = 'sici' or @type = 'doi' or @type = 'hdl' or @type = 'handle' or @type = 'isi' or @type = 'issue number' or @type = 'istc' or @type = 'local' or @type = 'pmid' or @type = 'scopus' or @type = 'stock number'">024</xsl:when>
                <xsl:when test="@type = 'isrn'">027</xsl:when>
                <xsl:when test="@type = 'matrix number' or @type = 'music plate' or @type = 'music publisher' or @type = 'videorecording identifier'">028</xsl:when>
                <xsl:otherwise>024</xsl:otherwise>
            </xsl:choose>
        </xsl:variable>
        <xsl:variable name="ind1">
            <xsl:choose>
                <xsl:when test="@type = 'isrn' or @type = 'isbn' or @type = 'issn' or @type = 'lccn'"><xsl:text> </xsl:text></xsl:when>
                <xsl:when test="@type = 'isrc' or @type = 'music publisher'">0</xsl:when>
                <xsl:when test="@type = 'upc' or @type = 'matrix number'">1</xsl:when>
                <xsl:when test="@type = 'ismn' or @type = 'music plate'">2</xsl:when>
                <xsl:when test="@type = 'sici' or @type = 'videorecording identifier'">4</xsl:when>
                <xsl:when test="@type = 'doi' or @type = 'hdl' or @type = 'handle' or @type = 'isi' or @type = 'issue number' or @type = 'istc' or @type = 'local' or @type = 'pmid' or @type = 'scopus' or @type = 'stock number'">7</xsl:when>
                <xsl:otherwise>7</xsl:otherwise>
            </xsl:choose>
        </xsl:variable>
        <xsl:variable name="ind2">
            <xsl:choose>
                <xsl:when test="@type = 'matrix number' or @type = 'music plate' or @type = 'music publisher' or @type = 'videorecording identifier'">1</xsl:when>
                <xsl:otherwise><xsl:text> </xsl:text></xsl:otherwise>
            </xsl:choose>
        </xsl:variable>
        <xsl:variable name="isSeries" select="count(../mods:relatedItem[@type = 'series'])"/>
        <xsl:if test="($tag = '010' or $tag = '024' or $tag = '027' or $tag = '028') or ($isArticle = 'false' and ($tag = '020' or ($tag = '022' and $isSeries = 0)))">
            <datafield ind1="{$ind1}" ind2="{$ind2}" tag="{$tag}">
                <xsl:choose>
                    <xsl:when test="@type = 'music publisher'">
                        <subfield code="b"><xsl:value-of select="normalize-space(.)"/></subfield>
                    </xsl:when>
                    <xsl:when test="@type = 'isbn' or @type = 'issn'">
                        <subfield code="a"><xsl:value-of select="normalize-space(translate(., 'ISBNISSNisbnissn', '                '))"/></subfield>
                    </xsl:when>
                    <xsl:otherwise>
                        <subfield code="a"><xsl:value-of select="normalize-space(.)"/></subfield>
                    </xsl:otherwise>
                </xsl:choose>
                <xsl:if test="@type = 'doi' or @type = 'hdl' or @type = 'isi' or @type = 'issue number' or @type = 'istc' or @type = 'pmid' or @type = 'scopus'">
                    <subfield code="2"><xsl:value-of select="@type"/></subfield>
                </xsl:if>
                <xsl:if test="@type = 'handle'">
                    <subfield code="2">hdl</subfield>
                </xsl:if>
                <xsl:if test="@type = 'local' or @type = 'stock number'">
                    <subfield code="2">local</subfield>
                </xsl:if>
            </datafield>
        </xsl:if>
   </xsl:template>

   <xsl:template match="mods:identifier[@type = 'uri']" mode="id024">
       <datafield ind1="7" ind2="" tag="024">
           <subfield code="a"><xsl:value-of select="substring-after(normalize-space(.), '=')"/></subfield>
           <subfield code="2">urn</subfield>
       </datafield>
   </xsl:template>

    <!-- Identifierare (027), mappningsalternativ -->
    <xsl:template match="mods:relatedItem[@type = 'host' and mods:identifier[@type = 'isrn']]" mode="df027">
        <datafield ind1="" ind2="" tag="027">
            <subfield code="a"><xsl:value-of select="mods:identifier[@type = 'isrn']"/></subfield>
        </datafield>

    </xsl:template>

    <!-- Auktoritetskod (040) -->
    <xsl:template match="mods:recordInfo[mods:recordContentSource]">
        <datafield ind1=" " ind2=" " tag="040">
            <xsl:for-each select="mods:recordContentSource">
                <xsl:choose>
                    <xsl:when test="position() = 1">
                        <subfield code="a">(SwePub)<xsl:value-of select="."/></subfield>
                    </xsl:when>
                    <xsl:otherwise>
                        <subfield code="d">(SwePub)<xsl:value-of select="."/></subfield>
                    </xsl:otherwise>
                </xsl:choose>
            </xsl:for-each>
        </datafield>
    </xsl:template>

    <!-- Språk (041) -->
    <xsl:template match="mods:language">
        <xsl:variable name="code">
            <xsl:choose>
                <xsl:when test="@objectPart = 'summary'">b</xsl:when>
                <xsl:otherwise>a</xsl:otherwise>
            </xsl:choose>
        </xsl:variable>
        <xsl:if test="count(mods:languageTerm[@type = 'code' and contains(normalize-space(translate(@authority, 'ABCDEFGHIJKLMNOPQRSTUVWXYZÅÄÖ', 'abcdefghijklmnopqrstuvwxyzåäö')), 'iso639')]) > 1"> <!-- KP 160310 -->
        <!-- <xsl:if test="count(mods:languageTerm[@type = 'code' and normalize-space(translate(@authority, 'ABCDEFGHIJKLMNOPQRSTUVWXYZÅÄÖ', 'abcdefghijklmnopqrstuvwxyzåäö')) = 'iso639-2b']) > 1"> -->
            <datafield ind1="0" ind2=" " tag="041">
                <xsl:for-each select="mods:languageTerm[@type = 'code' and contains(normalize-space(translate(@authority, 'ABCDEFGHIJKLMNOPQRSTUVWXYZÅÄÖ', 'abcdefghijklmnopqrstuvwxyzåäö')), 'iso639')][position() > 1]"> <!-- KP 160310 -->
                <!-- <xsl:for-each select="mods:languageTerm[@type = 'code' and normalize-space(translate(@authority, 'ABCDEFGHIJKLMNOPQRSTUVWXYZÅÄÖ', 'abcdefghijklmnopqrstuvwxyzåäö')) = 'iso639-2b'][position() > 1]"> -->
                    <subfield code="{$code}">
                        <xsl:value-of select="."/>
                    </subfield>
                </xsl:for-each>
            </datafield>
        </xsl:if>
    </xsl:template>

    <!-- Publikationstyp (072)-->
    <xsl:template match="mods:genre[@authority = 'svep' and @type='publicationType']">
        <datafield ind1=" " ind2="7" tag="072">
            <subfield code="a">
                <xsl:value-of select="."/>
            </subfield>
            <subfield code="2">swepub-publicationtype</subfield>
        </datafield>
    </xsl:template>

    <!-- Innehållstyp (072) -->
    <xsl:template match="mods:genre[@authority = 'svep' and @type='contentType']">
        <xsl:param name="pt"/>
        <xsl:if test="$pt != 'pat'">
            <datafield ind1=" " ind2="7" tag="072">
                <subfield code="a">
                    <xsl:value-of select="."/>
                </subfield>
                <subfield code="2">swepub-contenttype</subfield>
            </datafield>
        </xsl:if>
    </xsl:template>

    <!-- Outputtyp (072) KP 20200212 -->
    <xsl:template match="mods:genre[@authority = 'kb.se' and @type='outputType']">
	<xsl:variable name="publ"><xsl:call-template name="outputtype2publicationtype"><xsl:with-param name="outputtype" select="."/></xsl:call-template></xsl:variable>
	<xsl:variable name="cont"><xsl:call-template name="outputtype2contenttype"><xsl:with-param name="outputtype" select="."/></xsl:call-template></xsl:variable>
        <datafield ind1=" " ind2="7" tag="072">
            <subfield code="a">
                <xsl:value-of select="$publ"/>
            </subfield>
            <subfield code="2">swepub-publicationtype</subfield>
        </datafield>
        <datafield ind1=" " ind2="7" tag="072">
            <subfield code="a">
                <xsl:value-of select="$cont"/>
            </subfield>
            <subfield code="2">swepub-contenttype</subfield>
        </datafield>
    </xsl:template>

    <!-- Författare (100, 700) Kriminellt krångligt!!!!!! -->
    <xsl:template match="mods:name[@type='personal']" mode="personal">
        <xsl:param name="tag"/>
            <xsl:variable name="ind1">
                <xsl:choose>
                    <xsl:when test="mods:namePart[@type = 'family'] and mods:namePart[@type = 'given'] or mods:namePart[not(@type) and contains(., ', ')]">1</xsl:when>
                    <xsl:otherwise>0</xsl:otherwise>
                </xsl:choose>
            </xsl:variable>
            <datafield ind1="{$ind1}" ind2=" " tag="{$tag}">
                <xsl:choose>
                    <xsl:when test="mods:namePart[@type = 'family' and normalize-space(translate(., '?-:;.,()[]!#€&#46;/=+$@&quot;', '                    ')) != ''] and mods:namePart[@type = 'given' and normalize-space(translate(., '?-:;.,()[]!#€&#46;/=+$@&quot;', '                    ')) != '']">
                        <xsl:variable name="data">
                            <xsl:value-of select="mods:namePart[@type='family']"/><xsl:text>, </xsl:text><xsl:value-of select="mods:namePart[@type='given']"/>
                            <xsl:if test="mods:namePart[@type='date'] or mods:affiliation">,</xsl:if>
                        </xsl:variable>
                        <subfield code="a"><xsl:value-of select="normalize-space($data)"/></subfield>
                    </xsl:when>
                    <xsl:when test="mods:namePart[(@type = 'family' or @type = 'given') and normalize-space(translate(., '?-:;.,()[]!#€&#46;/=+$@&quot;', '                    ')) != '']">
                        <subfield code="a"><xsl:value-of select="mods:namePart[(@type = 'family' or @type = 'given') and normalize-space(translate(., '?-:;.,()[]!#€&#46;/=+$@&quot;', '                    ')) != ''][1]"/>
                        <xsl:if test="mods:namePart[@type='date'] or mods:affiliation">,</xsl:if>
                            <!--<xsl:if test="mods:namePart[(@type = 'family' or @type = 'given') and normalize-space(translate(., '?-:;.,()[]!#€&#46;/=+$@&quot;', '                    ')) != ''][1]/following-sibling::mods:namePart or mods:namePart[(@type = 'family' or @type = 'given') and normalize-space(translate(., '?-:;.,()[]!#€&#46;/=+$@&quot;', '                    ')) != ''][1]/following-sibling::mods:affiliation">,</xsl:if>-->
                        </subfield>
                    </xsl:when>
                    <xsl:otherwise>
                        <subfield code="a"><xsl:value-of select="mods:namePart[not(@type) and normalize-space(translate(., '?-:;.,()[]!#€&#46;/=+$@&quot;', '                    ')) != ''][1]"/>
                            <xsl:if test="mods:namePart[@type='date'] or mods:affiliation">,</xsl:if>
                        </subfield>
                    </xsl:otherwise>
                </xsl:choose>
                <xsl:for-each select="mods:namePart[@type='termsOfAddress']">
                    <subfield code="c"><xsl:value-of select="normalize-space(.)"/><xsl:if test="following-sibling::mods:namePart or following-sibling::mods:affiliation">,</xsl:if></subfield>
                </xsl:for-each>
                <xsl:for-each select="mods:namePart[@type='date'][. != '']">
                    <subfield code="d">
                        <xsl:call-template name="getDate"><xsl:with-param name="date" select="normalize-space(.)"/></xsl:call-template>
                        <xsl:if test="following-sibling::mods:namePart or following-sibling::mods:affiliation">,</xsl:if>
                    </subfield>
                </xsl:for-each>
                <xsl:if test="mods:affiliation">
                    <subfield code="u">
                        <xsl:for-each select="mods:affiliation">
                            <xsl:value-of select="normalize-space(.)"/><xsl:if test="position() != last()"><xsl:text>, </xsl:text></xsl:if>
                        </xsl:for-each>
                    </subfield>
                </xsl:if>
                <xsl:for-each select="mods:role/mods:roleTerm[@type = 'code']">
                    <subfield code="4"><xsl:value-of select="normalize-space(.)"/></subfield>
                </xsl:for-each>
                <xsl:if test="$tag = '700'">
                    <xsl:for-each select="mods:role/mods:roleTerm[@type = 'text']">
                        <subfield code="e"><xsl:value-of select="normalize-space(.)"/></subfield>
                    </xsl:for-each>
                </xsl:if>
                <xsl:choose>
                    <xsl:when test="@authority">
                        <subfield code="0"><xsl:if test="@authority">(SwePub:<xsl:value-of select="normalize-space(@authority)"/>)</xsl:if><xsl:if test="@xlink:href"><xsl:value-of select="normalize-space(@xlink:href)"/></xsl:if></subfield>
                    </xsl:when>
                    <xsl:otherwise>
                        <subfield code="0">(SwePub:)</subfield>
                    </xsl:otherwise>
                </xsl:choose>
            </datafield>
    </xsl:template>

    <!-- Titel (245)-->
    <xsl:template match="mods:titleInfo[@type != 'alternative' or not(@type)]">
        <xsl:param name="marcform"/>
        <xsl:param name="freeUrl"/>
        <xsl:variable name="ind2">
            <xsl:choose>
                <xsl:when test="mods:nonSort"><xsl:value-of select="string-length(mods:nonSort) + 1"/></xsl:when>
                <xsl:otherwise>0</xsl:otherwise>
            </xsl:choose>
        </xsl:variable>
        <datafield ind1="1" ind2="{$ind2}" tag="245">
            <subfield code="a">
                <xsl:choose>
                    <xsl:when test="$ind2 = '0'">
                        <xsl:variable name="title">
                            <xsl:value-of select="mods:title"/><xsl:if test="substring(mods:title, 1 + string-length(mods:title) - 2) = ' :' and ($marcform='electronic' or $freeUrl != '')"><xsl:value-of select="substring(mods:title, 1 + string-length(mods:title) - 2)"/></xsl:if>
                        </xsl:variable>
                        <xsl:value-of select="$title"/><xsl:if test="$marcform != 'electronic' and $freeUrl = '' and mods:title/following-sibling::mods:subTitle"><xsl:text> :</xsl:text></xsl:if>
                    </xsl:when>
                    <xsl:otherwise>
                        <xsl:value-of select="mods:nonSort"/><xsl:text> </xsl:text><xsl:value-of select="mods:title"/><xsl:if test="mods:title/following-sibling::mods:subTitle"><xsl:text>: </xsl:text></xsl:if>
                    </xsl:otherwise>
                </xsl:choose>
            </subfield>
            <!-- <xsl:if test="$marcform = 'electronic' or $freeUrl != ''">
                <subfield code="h">[Elektronisk resurs]<xsl:if test="mods:title/following-sibling::mods:subTitle"><xsl:text> :</xsl:text></xsl:if></subfield>
            </xsl:if> KP 160413 -->
            <xsl:for-each select="mods:subTitle">
                <subfield code="b"><xsl:value-of select="normalize-space(.)"/></subfield>
            </xsl:for-each>
            <xsl:for-each select="mods:partNumber">
                <subfield code="n"><xsl:value-of select="normalize-space(.)"/></subfield>
            </xsl:for-each>
            <xsl:for-each select="mods:partName">
                <subfield code="p"><xsl:value-of select="normalize-space(.)"/></subfield>
            </xsl:for-each>
        </datafield>
    </xsl:template>

    <!-- Utgåveinfo (250, 260) -->
    <xsl:template match="mods:originInfo">
        <xsl:if test="mods:edition">
            <datafield ind1=" " ind2=" " tag="250">
                <xsl:for-each select="mods:edition">
                    <subfield code="a"><xsl:value-of select="normalize-space(.)"/></subfield>
                </xsl:for-each>
            </datafield>
        </xsl:if>
        <datafield ind1=" " ind2=" " tag="260">
            <xsl:if test="mods:place or mods:publisher or mods:dateIssued">
                <xsl:for-each select="mods:place[mods:placeTerm != '']">
                    <subfield code="a"><xsl:value-of select="normalize-space(mods:placeTerm)"/><xsl:if test="count(../mods:publisher[. != '']) > 0"><xsl:text> :</xsl:text></xsl:if></subfield>
                </xsl:for-each>

                <xsl:for-each select="mods:publisher[normalize-space(translate(., '?-:;.,()[]!#€&#46;/=+$@&quot;', '                    ')) != '']">
                    <subfield code="b"><xsl:value-of select="normalize-space(.)"/><xsl:if test="count(../mods:dateIssued) > 0"><xsl:text>,</xsl:text></xsl:if></subfield>
                </xsl:for-each>

                <xsl:for-each select="mods:dateIssued[. != '']">
                    <subfield code="c"><xsl:value-of select="normalize-space(.)"/></subfield>
                </xsl:for-each>
            </xsl:if>
        </datafield>
    </xsl:template>

    <!-- Omfattning (300) -->
    <xsl:template match="mods:physicalDescription[mods:extent]">
        <xsl:param name="typeOfResource"/>
        <datafield ind1=" " ind2=" " tag="300">
            <xsl:choose>
                <xsl:when test="$typeOfResource != '' and $typeOfResource != 'text'">
                    <subfield code="a"><xsl:value-of select="mods:extent"/></subfield>
                </xsl:when>
                <xsl:otherwise>
                    <xsl:variable name="extent">
                        <xsl:value-of select="mods:extent"/><xsl:if test="substring(mods:extent, 1 + string-length(mods:extent) - 2) != 's.'"><xsl:text> s.</xsl:text></xsl:if>
                    </xsl:variable>
                    <subfield code="a"><xsl:value-of select="normalize-space($extent)"/></subfield>
                </xsl:otherwise>
            </xsl:choose>
        </datafield>
    </xsl:template>

    <!-- Serie (490) -->
    <xsl:template match="mods:relatedItem[@type='series']">
        <datafield ind1="0" ind2=" " tag="490">
            <xsl:for-each select="mods:titleInfo/mods:title">
                <subfield code="a"><xsl:value-of select="normalize-space(.)"/><xsl:if test="../following-sibling::mods:identifier[1][@type = 'issn']"><xsl:text>,</xsl:text></xsl:if><xsl:if test="../following-sibling::mods:identifier[1][@type = 'issue number']"><xsl:text> ;</xsl:text></xsl:if></subfield>
            </xsl:for-each>
            <xsl:for-each select="mods:identifier[@type='issn']">
                <subfield code="x"><xsl:value-of select="normalize-space(.)"/><xsl:if test="following-sibling::mods:identifier[1][@type = 'issn']"><xsl:text>,</xsl:text></xsl:if><xsl:if test="following-sibling::mods:identifier[1][@type = 'issue number']"><xsl:text> ;</xsl:text></xsl:if></subfield>
            </xsl:for-each>
            <xsl:for-each select="mods:identifier[@type='issue number']">
                <subfield code="v"><xsl:value-of select="normalize-space(.)"/></subfield>
            </xsl:for-each>
        </datafield>
    </xsl:template>

    <!-- Anteckning (500) -->
    <xsl:template match="mods:note">
        <datafield ind1=" " ind2=" " tag="500">
            <xsl:if test="@lang">
                <subfield code="8"><xsl:value-of select="@lang"/></subfield>
            </xsl:if>
            <subfield code="a"><xsl:value-of select="normalize-space(.)"/></subfield>
        </datafield>
    </xsl:template>

    <!-- Innehållsförteckning (505) -->
    <xsl:template match="mods:tableOfContents[not(@xlink:href)]">
        <datafield ind1="0" ind2=" " tag="505">
            <subfield code="a"><xsl:value-of select="normalize-space(.)"/></subfield>
        </datafield>
    </xsl:template>

    <xsl:template match="mods:tableOfContents[@xlink:href]">
        <datafield ind1="0" ind2=" " tag="505">
            <subfield code="u"><xsl:value-of select="normalize-space(.)"/></subfield>
        </datafield>
    </xsl:template>

    <!-- Sammanfattning (520) -->
    <xsl:template match="mods:abstract[not(@xlink:href)]">
        <datafield ind1="3" ind2=" " tag="520">
            <xsl:if test="@lang">
                <subfield code="8"><xsl:value-of select="@lang"/></subfield>
            </xsl:if>
            <subfield code="a"><xsl:value-of select="normalize-space(.)"/></subfield>
        </datafield>
    </xsl:template>

    <xsl:template match="mods:abstract[@xlink:href]">
        <xsl:if test="@lang">
            <subfield code="8"><xsl:value-of select="@lang"/></subfield>
        </xsl:if>
        <datafield ind1="3" ind2=" " tag="520">
            <subfield code="u"><xsl:value-of select="normalize-space(.)"/></subfield>
        </datafield>
    </xsl:template>

    <!-- Ämne (650, 653) -->
    <!--<xsl:template match="mods:subject[normalize-space(translate(@authority, 'SVEP', 'svep')) = 'svep']">
        <xsl:param name="catDocPath"/>
        <xsl:variable name="xlinkHref" select="normalize-space(@xlink:href)"/>
        <xsl:variable name="baseCode" select="substring($xlinkHref, 1, 2)"/>
        <xsl:variable name="docUrl">
            <xsl:if test="$baseCode = '11' or $baseCode = '12' or $baseCode = '13' or $baseCode = '14' or $baseCode = '15' or $baseCode = '16' or $baseCode = '17' or $baseCode = '18' or $baseCode = '19' or $baseCode = '21' or $baseCode = '22' or $baseCode = '23' or $baseCode = '24'"><xsl:value-of select="concat($catDocPath, $baseCode, '.xml')"/></xsl:if>
        </xsl:variable>
        <xsl:choose>
            <xsl:when test="$docUrl != ''">
                <xsl:variable name="svepCategories" select="document($docUrl)"/>
                <xsl:if test="not(preceding-sibling::mods:subject[@xlink:href = $xlinkHref])">
                    <xsl:copy-of select="$svepCategories/categories/sv/datafield[normalize-space(substring-after(subfield[@code = '0'], '(SwePub)')) = $xlinkHref]"/>
                    <xsl:copy-of select="$svepCategories/categories/en/datafield[normalize-space(substring-after(subfield[@code = '0'], '(SwePub)')) = $xlinkHref]"/>
                 </xsl:if>
             </xsl:when>
             <xsl:otherwise>
                 <datafield ind1=" " ind2=" " tag="653">
                <xsl:for-each select="mods:topic">
                    <subfield code="a"><xsl:value-of select="normalize-space(.)"/></subfield>
                 </xsl:for-each>
            </datafield>
             </xsl:otherwise>
         </xsl:choose>
    </xsl:template>-->

    <xsl:template match="mods:subject[normalize-space(translate(@authority, 'HSV', 'hsv')) = 'hsv' or @authority = 'uka.se']">
        <xsl:param name="catDocPath"/>
        <xsl:variable name="xlinkHref" select="normalize-space(@xlink:href)"/>
        <xsl:variable name="baseCode" select="substring($xlinkHref, 1, 1)"/>
        <xsl:variable name="docUrl">
            <xsl:if test="$baseCode = '1' or $baseCode = '2' or $baseCode = '3' or $baseCode = '4' or $baseCode = '5' or $baseCode = '6'"><xsl:value-of select="concat($catDocPath, $baseCode, '.xml')"/></xsl:if>
        </xsl:variable>
        <xsl:choose>
            <xsl:when test="$docUrl != ''">
                <xsl:variable name="hsvCategories" select="document($docUrl)"/>
                <xsl:if test="not(preceding-sibling::mods:subject[@xlink:href = $xlinkHref])">
                    <xsl:copy-of select="$hsvCategories/categories/sv/datafield[normalize-space(substring-after(subfield[@code = '0'], '(SwePub)')) = $xlinkHref]"/>
                    <xsl:copy-of select="$hsvCategories/categories/en/datafield[normalize-space(substring-after(subfield[@code = '0'], '(SwePub)')) = $xlinkHref]"/>
                </xsl:if>
            </xsl:when>
            <xsl:otherwise>
                <datafield ind1=" " ind2=" " tag="653">
                    <xsl:for-each select="mods:topic">
                       <subfield code="a"><xsl:value-of select="normalize-space(.)"/></subfield>
                    </xsl:for-each>
                </datafield>
            </xsl:otherwise>
        </xsl:choose>
    </xsl:template>
    
    <xsl:template match="mods:subject" mode="misc">
        <datafield ind1=" " ind2=" " tag="653">
            <xsl:for-each select="mods:topic">
                <subfield code="a"><xsl:value-of select="normalize-space(.)"/></subfield>
             </xsl:for-each>
        </datafield>
    </xsl:template>
    <!-- Institution (710)  -->
    <xsl:template match="mods:name[@type='corporate']" mode="corporate">
        <datafield ind1="2" ind2=" " tag="710">
            <xsl:if test="@lang"><subfield code="8"><xsl:value-of select="@lang"/></subfield></xsl:if>
            <xsl:for-each select="mods:namePart">
                <xsl:choose>
                    <xsl:when test="position() = '1'">
                        <subfield code="a"><xsl:value-of select="normalize-space(.)"/>.</subfield>
                    </xsl:when>
                    <xsl:otherwise>
                        <subfield code="b"><xsl:value-of select="normalize-space(.)"/>.</subfield>
                    </xsl:otherwise>
                </xsl:choose>
            </xsl:for-each>
            <xsl:for-each select="mods:role/mods:roleTerm[@type = 'code'][. != 'aut' and . != 'pbl']">
                <subfield code="4"><xsl:value-of select="normalize-space(.)"/></subfield>
            </xsl:for-each>
            <xsl:for-each select="mods:role/mods:roleTerm[@type = 'text']">
                <subfield code="e"><xsl:value-of select="normalize-space(.)"/></subfield>
            </xsl:for-each>
            <xsl:choose>
                <xsl:when test="@authority">
                    <subfield code="0"><xsl:if test="@authority">(SwePub:<xsl:value-of select="normalize-space(@authority)"/>)</xsl:if><xsl:if test="@xlink:href"><xsl:value-of select="normalize-space(@xlink:href)"/></xsl:if></subfield>
                </xsl:when>
                <xsl:otherwise>
                    <subfield code="0">(SwePub:)</subfield>
                </xsl:otherwise>
            </xsl:choose>
        </datafield>
    </xsl:template>

    <!-- Titel (740) -->
    <xsl:template match="mods:titleInfo[@type = 'alternative']">
        <xsl:variable name="ind1">
            <xsl:choose>
                <xsl:when test="mods:nonSort"><xsl:value-of select="string-length(mods:nonSort) + 1"/></xsl:when>
                <xsl:otherwise>0</xsl:otherwise>
            </xsl:choose>
        </xsl:variable>
        <datafield ind1="{$ind1}" ind2=" " tag="740">
            <subfield code="a">
                <xsl:choose>
                    <xsl:when test="$ind1 = '0'"><xsl:value-of select="mods:title"/><xsl:if test="mods:subTitle"><xsl:text> : </xsl:text><xsl:value-of select="mods:subTitle"/></xsl:if></xsl:when>
                    <xsl:otherwise><xsl:value-of select="mods:nonSort"/><xsl:text> </xsl:text><xsl:value-of select="mods:title"/><xsl:if test="mods:subTitle"><xsl:text> </xsl:text><xsl:value-of select="mods:subTitle"/></xsl:if></xsl:otherwise>
                </xsl:choose>
            </subfield>
            <xsl:for-each select="mods:subTitle">
                <subfield code="b"><xsl:value-of select="normalize-space(.)"/></subfield>
            </xsl:for-each>
            <xsl:for-each select="mods:partNumber">
                <subfield code="n"><xsl:value-of select="normalize-space(.)"/></subfield>
            </xsl:for-each>
            <xsl:for-each select="mods:partName">
                <subfield code="d"><xsl:value-of select="normalize-space(.)"/></subfield>
            </xsl:for-each>
        </datafield>
    </xsl:template>

    <!-- Sammanhörande material (770) -->
    <xsl:template match="mods:relatedItem[@type = 'constituent']">
        <datafield ind1="0" ind2=" " tag="770">
            <xsl:for-each select="mods:titleInfo/mods:title">
                <subfield code="a"><xsl:value-of select="normalize-space(.)"/></subfield>
            </xsl:for-each>
            <xsl:for-each select="mods:originInfo/mods:edition">
                <subfield code="b"><xsl:value-of select="normalize-space(.)"/></subfield>
            </xsl:for-each>
            <xsl:for-each select="mods:originInfo/mods:dateIssued">
                <subfield code="d"><xsl:value-of select="normalize-space(.)"/></subfield>
            </xsl:for-each>
            <xsl:for-each select="mods:identifier[@type='issn']">
                <subfield code="x"><xsl:value-of select="normalize-space(.)"/></subfield>
            </xsl:for-each>
            <xsl:for-each select="mods:identifier[@type='isbn']">
                <subfield code="z"><xsl:value-of select="normalize-space(.)"/></subfield>
            </xsl:for-each>
        </datafield>
    </xsl:template>

    <!-- Sammanhörande material (773) -->
    <xsl:template match="mods:relatedItem[@type = 'host']">
        <xsl:param name="typeOfResource"/>
        <datafield ind1="0" ind2=" " tag="773">
            <xsl:if test="mods:titleInfo/mods:title or mods:titleInfo/mods:subTitle">
                <subfield code="t"><xsl:if test="mods:titleInfo/mods:title"><xsl:value-of select="normalize-space(mods:titleInfo/mods:title)"/></xsl:if><xsl:if test="mods:titleInfo/mods:subTitle"><xsl:text> : </xsl:text><xsl:value-of select="normalize-space(mods:titleInfo/mods:subTitle)"/></xsl:if></subfield>
            </xsl:if>
            <xsl:for-each select="mods:originInfo/mods:edition">
                <subfield code="b"><xsl:value-of select="normalize-space(.)"/></subfield>
            </xsl:for-each>
            <xsl:if test="not(mods:originInfo/mods:edition) and ../mods:originInfo/mods:edition">
                <subfield code="b"><xsl:value-of select="normalize-space(../mods:originInfo/mods:edition)"/></subfield>
            </xsl:if>
            <!-- originInfo krångellogik -->
            <xsl:if test="mods:originInfo/mods:place or mods:originInfo/mods:publisher or mods:originInfo/mods:dateIssued or ../mods:originInfo/mods:place or ../mods:originInfo/mods:publisher or ../mods:originInfo/mods:dateIssued">
                <xsl:variable name="place">
                    <xsl:if test="mods:originInfo/mods:place"><xsl:value-of select="normalize-space(mods:originInfo/mods:place)"/></xsl:if>
                    <xsl:if test="not(mods:originInfo/mods:place) and ../mods:originInfo/mods:place"><xsl:value-of select="normalize-space(../mods:originInfo/mods:place)"/></xsl:if>
                </xsl:variable>
                <xsl:variable name="publisher">
                    <xsl:if test="mods:originInfo/mods:publisher"><xsl:value-of select="normalize-space(mods:originInfo/mods:publisher)"/></xsl:if>
                    <xsl:if test="not(mods:originInfo/mods:publisher) and ../mods:originInfo/mods:publisher"><xsl:value-of select="normalize-space(../mods:originInfo/mods:publisher)"/></xsl:if>
                </xsl:variable>
                <!--<xsl:variable name="dateIssued">
                    <xsl:if test="mods:originInfo/mods:dateIssued"><xsl:value-of select="normalize-space(mods:originInfo/mods:dateIssued)"/></xsl:if>
                    <xsl:if test="not(mods:originInfo/mods:dateIssued) and ../mods:originInfo/mods:dateIssued"><xsl:value-of select="normalize-space(../mods:originInfo/mods:dateIssued)"/></xsl:if>
                </xsl:variable>-->
                <xsl:choose>
                    <!--<xsl:when test="$place != '' and $publisher != '' and $dateIssued != ''"><subfield code="d"><xsl:value-of select="$place"/> : <xsl:value-of select="$publisher"/>, <xsl:value-of select="$dateIssued"/></subfield></xsl:when>-->
                    <xsl:when test="$place != '' and $publisher != ''"><subfield code="d"><xsl:value-of select="$place"/> : <xsl:value-of select="$publisher"/></subfield></xsl:when>
                    <!--<xsl:when test="$place != '' and $dateIssued != ''"><subfield code="d"><xsl:value-of select="$place"/>, <xsl:value-of select="$dateIssued"/></subfield></xsl:when>-->
                    <xsl:when test="$place != ''"><subfield code="d"><xsl:value-of select="$place"/></subfield></xsl:when>
                    <!--<xsl:when test="$publisher != '' and $dateIssued != ''"><subfield code="d"><xsl:value-of select="$publisher"/>, <xsl:value-of select="$dateIssued"/></subfield></xsl:when>-->
                    <xsl:when test="$publisher != ''"><subfield code="d"><xsl:value-of select="$publisher"/></subfield></xsl:when>
                    <!--<xsl:when test="$dateIssued != ''"><subfield code="d"><xsl:value-of select="$dateIssued"/></subfield></xsl:when>-->
                </xsl:choose>
            </xsl:if>
            <xsl:for-each select="mods:identifier[@type = 'issn']">
                <subfield code="x"><xsl:value-of select="normalize-space(.)"/></subfield>
            </xsl:for-each>
            <xsl:if test="not(mods:identifier[@type = 'issn']) and ../mods:identifier[@type = 'issn']">
                <xsl:for-each select="../mods:identifier[@type = 'issn']">
                    <subfield code="x"><xsl:value-of select="normalize-space(.)"/></subfield>
                </xsl:for-each>
            </xsl:if>
            <xsl:for-each select="mods:identifier[@type = 'isbn']">
                <subfield code="z"><xsl:value-of select="normalize-space(.)"/></subfield>
            </xsl:for-each>
            <xsl:if test="not(mods:identifier[@type = 'isbn']) and ../mods:identifier[@type = 'isbn']">
                <xsl:for-each select="../mods:identifier[@type = 'isbn']">
                    <subfield code="z"><xsl:value-of select="normalize-space(.)"/></subfield>
                </xsl:for-each>
            </xsl:if>
            <xsl:variable name="issn_param">
                <xsl:choose>
                    <xsl:when test="mods:identifier[@type = 'issn']"><xsl:value-of select="normalize-space(mods:identifier[@type = 'issn'][1])"/></xsl:when>
                    <xsl:when test="../mods:identifier[@type = 'issn']"><xsl:value-of select="normalize-space(../mods:identifier[@type = 'issn'][1])"/></xsl:when>
                </xsl:choose>
            </xsl:variable>
            <xsl:apply-templates select="mods:part"><xsl:with-param name="typeOfResource" select="$typeOfResource"/><xsl:with-param name="issn" select="$issn_param"/></xsl:apply-templates>
        </datafield>
    </xsl:template>

    <xsl:template match="mods:part">
        <xsl:param name="typeOfResource"/>
        <xsl:param name="issn"/>
        <xsl:variable name="volume" select="normalize-space(mods:detail[@type='volume']/mods:number)"/>
            <xsl:variable name="issue" select="normalize-space(mods:detail[@type='issue']/mods:number)"/>
            <xsl:variable name="start" select="normalize-space(mods:extent/mods:start)"/>
            <xsl:variable name="end" select="normalize-space(mods:extent/mods:end)"/>
            <xsl:variable name="citation" select="normalize-space(mods:detail[@type='citation']/mods:caption)"/>
            <xsl:choose>
                <xsl:when test="$volume != '' or $issue != '' or $start != '' or $end != ''">
                    <subfield code="g">
                        <xsl:if test="$volume != ''"><xsl:value-of select="$volume"/></xsl:if>
                        <xsl:if test="$issue != ''">:<xsl:value-of select="$issue"/></xsl:if>
                        <xsl:choose>
                            <xsl:when test="$typeOfResource = 'text' or $typeOfResource = ''">
                                <xsl:if test="$volume = '' and $issue = '' and ($start != '' or $end != '')"><xsl:text>s. </xsl:text></xsl:if>
                                <xsl:if test="($volume != '' or $issue != '') and ($start != '' or $end != '')"><xsl:text>, s. </xsl:text></xsl:if>
                            </xsl:when>
                            <xsl:otherwise>
                                <xsl:if test="($volume != '' or $issue != '') and ($start != '' or $end != '')"><xsl:text>, </xsl:text></xsl:if>
                            </xsl:otherwise>
                        </xsl:choose>
                        <xsl:if test="$start != ''"><xsl:value-of select="$start"/></xsl:if><xsl:if test="$end != ''">-<xsl:value-of select="$end"/></xsl:if>
                   </subfield>
                </xsl:when>
                <xsl:when test="$citation != ''">
                    <subfield code="g"><xsl:value-of select="$citation"/></subfield>
                </xsl:when>
            </xsl:choose>
            <xsl:if test="$issn != '' and ($volume != '' or $issue != '' or $start != '')">
                <subfield code="q">
                    <xsl:if test="$volume != ''"><xsl:value-of select="$volume"/></xsl:if>
                    <xsl:if test="$issue != ''">:<xsl:value-of select="$issue"/></xsl:if>
                    <xsl:if test="$start != '' or $end != ''"><xsl:text>&lt;</xsl:text></xsl:if>
                    <xsl:if test="$start != ''"><xsl:value-of select="$start"/></xsl:if><xsl:if test="$end != ''">-<xsl:value-of select="$end"/></xsl:if>
                </subfield>
            </xsl:if>
    </xsl:template>

    <!-- Sammanhörande material (775) -->
    <xsl:template match="mods:relatedItem[@type = 'otherVersion']">
        <datafield ind1="0" ind2=" " tag="775">
            <xsl:for-each select="mods:titleInfo/mods:title">
                <subfield code="t"><xsl:value-of select="normalize-space(.)"/></subfield>
            </xsl:for-each>
            <xsl:for-each select="mods:originInfo/mods:edition">
                <subfield code="b"><xsl:value-of select="normalize-space(.)"/></subfield>
            </xsl:for-each>
            <xsl:for-each select="mods:originInfo/mods:dateIssued">
                <subfield code="d"><xsl:value-of select="normalize-space(.)"/></subfield>
            </xsl:for-each>
            <xsl:for-each select="mods:identifier[@type='issn']">
                <subfield code="x"><xsl:value-of select="normalize-space(.)"/></subfield>
            </xsl:for-each>
            <xsl:for-each select="mods:identifier[@type='isbn']">
                <subfield code="z"><xsl:value-of select="normalize-space(.)"/></subfield>
            </xsl:for-each>
        </datafield>
    </xsl:template>

    <!-- Sammanhörande material (776) -->
    <xsl:template match="mods:relatedItem[@type = 'otherFormat']">
        <datafield ind1="0" ind2=" " tag="776">
            <xsl:for-each select="mods:titleInfo/mods:title">
                <subfield code="t"><xsl:value-of select="normalize-space(.)"/></subfield>
            </xsl:for-each>
            <xsl:for-each select="mods:originInfo/mods:edition">
                <subfield code="b"><xsl:value-of select="normalize-space(.)"/></subfield>
            </xsl:for-each>
            <xsl:for-each select="mods:originInfo/mods:dateIssued">
                <subfield code="d"><xsl:value-of select="normalize-space(.)"/></subfield>
            </xsl:for-each>
            <xsl:for-each select="mods:identifier[@type='issn']">
                <subfield code="x"><xsl:value-of select="normalize-space(.)"/></subfield>
            </xsl:for-each>
            <xsl:for-each select="mods:identifier[@type='isbn']">
                <subfield code="z"><xsl:value-of select="normalize-space(.)"/></subfield>
            </xsl:for-each>
        </datafield>
    </xsl:template>

    <!-- Sammanhörande material (786) -->
    <xsl:template match="mods:relatedItem[@type = 'original']">
        <datafield ind1="0" ind2=" " tag="786">
            <xsl:for-each select="mods:titleInfo/mods:title">
                <subfield code="t"><xsl:value-of select="normalize-space(.)"/></subfield>
            </xsl:for-each>
            <xsl:for-each select="mods:originInfo/mods:edition">
                <subfield code="b"><xsl:value-of select="normalize-space(.)"/></subfield>
            </xsl:for-each>
            <xsl:for-each select="mods:originInfo/mods:dateIssued">
                <subfield code="d"><xsl:value-of select="normalize-space(.)"/></subfield>
            </xsl:for-each>
            <xsl:for-each select="mods:identifier[@type='issn']">
                <subfield code="x"><xsl:value-of select="normalize-space(.)"/></subfield>
            </xsl:for-each>
            <xsl:for-each select="mods:identifier[@type='isbn']">
                <subfield code="z"><xsl:value-of select="normalize-space(.)"/></subfield>
            </xsl:for-each>
        </datafield>
    </xsl:template>

    <!-- Sammanhörande material (787) -->
    <xsl:template match="mods:relatedItem[@type = 'isReferencedBy']">
        <datafield ind1="0" ind2="8" tag="787">
            <subfield code="i">Citerad/refererad i: </subfield>
            <xsl:for-each select="mods:titleInfo/mods:title">
                <subfield code="t"><xsl:value-of select="normalize-space(.)"/></subfield>
            </xsl:for-each>
            <xsl:for-each select="mods:originInfo/mods:edition">
                <subfield code="b"><xsl:value-of select="normalize-space(.)"/></subfield>
            </xsl:for-each>
            <xsl:for-each select="mods:originInfo/mods:dateIssued">
                <subfield code="d"><xsl:value-of select="normalize-space(.)"/></subfield>
            </xsl:for-each>
            <xsl:for-each select="mods:identifier[@type='issn']">
                <subfield code="x"><xsl:value-of select="normalize-space(.)"/></subfield>
            </xsl:for-each>
            <xsl:for-each select="mods:identifier[@type='isbn']">
                <subfield code="z"><xsl:value-of select="normalize-space(.)"/></subfield>
            </xsl:for-each>
        </datafield>
    </xsl:template>
    <!--<xsl:template match="mods:identifier[@type = 'isbn']">
        <datafield ind1="0" ind2="8" tag="787">
            <subfield code="i">Publikationen i LIBRIS: </subfield>
            <xsl:for-each select="../mods:titleInfo[not(@type)]/mods:title">
                <subfield code="t"><xsl:value-of select="normalize-space(.)"/></subfield>
            </xsl:for-each>
            <xsl:for-each select="../mods:originInfo/mods:dateIssued">
                <subfield code="d"><xsl:value-of select="normalize-space(.)"/></subfield>
            </xsl:for-each>
            <xsl:for-each select="../mods:identifier[@type='isbn']">
                <subfield code="z"><xsl:value-of select="normalize-space(.)"/></subfield>
            </xsl:for-each>
        </datafield>
    </xsl:template>-->

    <!-- Plats (856) -->
    <xsl:template match="mods:location">
        <xsl:variable name="ind2"><xsl:choose><xsl:when test="mods:url[@note='free']">0</xsl:when><xsl:otherwise>8</xsl:otherwise></xsl:choose></xsl:variable>
        <datafield ind1="4" ind2="{$ind2}" tag="856">
            <!-- <xsl:for-each select="mods:url[. != '']"> -->
                <xsl:choose>
                    <xsl:when test="contains(translate(./mods:url/@displayLabel, 'ABCDEFGHIJKLMNOPQRSTUVWXYZÅÄÖ', 'abcdefghijklmnopqrstuvwxyzåäö'), 'fulltext')"> <!-- KP 171113 -->
                        <subfield code="u"><xsl:value-of select="normalize-space(./mods:url)"/></subfield>
                        <!--<subfield code="z"><xsl:value-of select="normalize-space(@displayLabel)"/></subfield> KP 171113 -->
                        <subfield code="z"><xsl:value-of select="'fulltext'"/></subfield>
                    </xsl:when>
                    <xsl:when test="./mods:url/@access = 'preview'">
                        <subfield code="3">Utdrag/Preview</subfield>
                        <subfield code="u"><xsl:value-of select="normalize-space(./mods:url)"/></subfield>
                    </xsl:when>
                    <xsl:otherwise>
                        <subfield code="u"><xsl:value-of select="normalize-space(./mods:url)"/></subfield>
                        <!--<subfield code="z">Prenumenation kan erfordras för tillgång till fulltexten</subfield>-->
                    </xsl:otherwise>
                </xsl:choose>
            <!-- </xsl:for-each> -->
            <xsl:if test="mods:url[@note='free']"><subfield code="x">free</subfield></xsl:if>
        </datafield>
    </xsl:template>

    <!-- Identifierare (856) -->
    <xsl:template match="mods:identifier[@type = 'uri']" mode="inst">
        <xsl:param name="marcform"/>
        <xsl:param name="freeUrl"/>
        <!--<xsl:param name="rco"/>-->
        <!-- Record content source måste vara samma som för den identifiern som vi är inne på -->
        <xsl:variable name="rco">
            <xsl:choose>
                <xsl:when test="@note"><xsl:value-of select="@note"/></xsl:when>
                <xsl:otherwise><xsl:value-of select="../mods:recordInfo[1]/mods:recordContentSource[1]"/></xsl:otherwise>
            </xsl:choose>
        </xsl:variable>
        <xsl:choose>
            <xsl:when test="$freeUrl = '' and $marcform = 'electronic'">
                <datafield ind1="4" ind2="0" tag="856">
                    <subfield code="u"><xsl:value-of select="normalize-space(.)"/></subfield>
                    <subfield code="y">Till lärosätets <xsl:if test="$rco != ''">(<xsl:value-of select="$rco"/>) </xsl:if>databas</subfield>
                    <subfield code="x">free</subfield>
                    <subfield code="x">lärosäteslänk</subfield>
                </datafield>
            </xsl:when>
            <xsl:when test="$freeUrl != '' and $marcform = 'electronic'">
                <datafield ind1="4" ind2="8" tag="856">
                    <subfield code="u"><xsl:value-of select="normalize-space(.)"/></subfield>
                    <subfield code="y">Till lärosätets <xsl:if test="$rco != ''">(<xsl:value-of select="$rco"/>) </xsl:if>databas</subfield>
                    <subfield code="x">free</subfield>
                    <subfield code="x">lärosäteslänk</subfield>
                </datafield>
            </xsl:when>
            <xsl:otherwise>
                <datafield ind1="4" ind2="8" tag="856">
                    <subfield code="u"><xsl:value-of select="normalize-space(.)"/></subfield>
                    <subfield code="y">Till lärosätets <xsl:if test="$rco != ''">(<xsl:value-of select="$rco"/>) </xsl:if>databas</subfield>
                    <subfield code="x">lärosäteslänk</subfield>
                </datafield>
            </xsl:otherwise>
         </xsl:choose>
    </xsl:template>

    <!-- Identifierare (856) -->
    <xsl:template match="mods:identifier[@type = 'doi']" mode="doi">
        <xsl:variable name="doilink" select="normalize-space(.)"/>
        <xsl:if test="count(../mods:location[contains(mods:url, $doilink)]) = 0">
            <datafield ind1="4" ind2="8" tag="856">
                <xsl:choose>
                    <xsl:when test="contains(., 'http://dx.doi.org/')">
                        <subfield code="u"><xsl:value-of select="normalize-space(.)"/></subfield>
                    </xsl:when>
                    <xsl:otherwise>
                        <subfield code="u">http://dx.doi.org/<xsl:value-of select="normalize-space(.)"/></subfield>
                    </xsl:otherwise>
                </xsl:choose>
            </datafield>
        </xsl:if>
    </xsl:template>

    <!-- OTHER TEMPLATES -->
    <!-- Leader position 6 -->
    <xsl:template name="getLeader06">
        <xsl:param name="typeOfResource"/>
        <xsl:choose>
            <xsl:when test="$typeOfResource = 'text'">a</xsl:when>
            <xsl:when test="$typeOfResource = 'notated music'">c</xsl:when>
            <xsl:when test="$typeOfResource = 'cartographic'">e</xsl:when>
            <xsl:when test="$typeOfResource = 'moving image'">g</xsl:when>
            <xsl:when test="$typeOfResource = 'sound recording'">i</xsl:when>
            <xsl:when test="$typeOfResource = 'sound recording-nonmusical'">i</xsl:when>
            <xsl:when test="$typeOfResource = 'sound recording-musical'">j</xsl:when>
            <xsl:when test="$typeOfResource = 'still image'">k</xsl:when>
            <xsl:when test="$typeOfResource = 'software, multimedia'">m</xsl:when>
            <xsl:when test="$typeOfResource = 'mixed material'">p</xsl:when>
            <xsl:when test="$typeOfResource = 'three dimensional object'">r</xsl:when>
            <xsl:otherwise>a</xsl:otherwise>
        </xsl:choose>
    </xsl:template>

    <!-- Leader position 7 -->
    <xsl:template name="getLeader07">
        <xsl:param name="publicationType"/>
        <xsl:choose>
            <xsl:when test="$publicationType = 'art'">a</xsl:when>
            <xsl:when test="$publicationType = 'for'">a</xsl:when>
            <xsl:when test="$publicationType = 'kap'">a</xsl:when>
            <xsl:when test="$publicationType = 'kon' and mods:relatedItem[@type = 'host']">a</xsl:when>
            <xsl:when test="$publicationType = 'kon' and not(mods:relatedItem[@type = 'host'])">m</xsl:when>
            <xsl:when test="$publicationType = 'rec'">a</xsl:when>
            <xsl:when test="$publicationType = 'bok'">m</xsl:when>
            <xsl:when test="$publicationType = 'dok'">m</xsl:when>
            <xsl:when test="$publicationType = 'lic'">m</xsl:when>
            <xsl:when test="$publicationType = 'kfu' and mods:relatedItem[@type = 'host']">a</xsl:when>
            <xsl:when test="$publicationType = 'kfu' and not(mods:relatedItem[@type = 'host'])">m</xsl:when>
            <xsl:when test="$publicationType = 'ovr' and mods:relatedItem[@type = 'host']">a</xsl:when>
            <xsl:when test="$publicationType = 'ovr' and not(mods:relatedItem[@type = 'host'])">m</xsl:when>
            <xsl:when test="$publicationType = 'pat'">m</xsl:when>
            <xsl:when test="$publicationType = 'pro'">m</xsl:when>
            <xsl:when test="$publicationType = 'rap'">m</xsl:when>
            <xsl:when test="$publicationType = 'sam' and mods:relatedItem[@type = 'host']">a</xsl:when>
            <xsl:when test="$publicationType = 'sam' and not(mods:relatedItem[@type = 'host'])">m</xsl:when>
            <xsl:otherwise>m</xsl:otherwise>
        </xsl:choose>
    </xsl:template>

<!-- KP 20200212 -->
    <xsl:template name="outputtype2publicationcontent">
        <xsl:param name="outputtype"/>
        <xsl:choose>
            <xsl:when test="$outputtype = 'publication'">ovr/vet</xsl:when>
            <xsl:when test="$outputtype = 'publication/book'">bok/vet</xsl:when>
            <xsl:when test="$outputtype = 'publication/edited-book'">sam/vet</xsl:when>
            <xsl:when test="$outputtype = 'publication/book-chapter'">kap/vet</xsl:when>
            <xsl:when test="$outputtype = 'publication/foreword-chapter'">kap/vet</xsl:when>
            <xsl:when test="$outputtype = 'publication/report-chapter'">kap/vet</xsl:when>
            <xsl:when test="$outputtype = 'publication/report'">rap/vet</xsl:when>
            <xsl:when test="$outputtype = 'publication/journal-article'">art/ref</xsl:when>
            <xsl:when test="$outputtype = 'publication/review-article'">for/ref</xsl:when>
            <xsl:when test="$outputtype = 'publication/doctoral-thesis'">dok/vet</xsl:when>
            <xsl:when test="$outputtype = 'publication/licentiate-thesis'">lic/vet</xsl:when>
            <xsl:when test="$outputtype = 'publication/critical-edition'">ovr/vet</xsl:when>
            <xsl:when test="$outputtype = 'publication/working-paper'">ovr/vet</xsl:when>
            <xsl:when test="$outputtype = 'publication/editorial-letter'">art/vet</xsl:when>
            <xsl:when test="$outputtype = 'publication/book-review'">rec/vet</xsl:when>
            <xsl:when test="$outputtype = 'publication/magazine-article'">art/vet</xsl:when>
            <xsl:when test="$outputtype = 'publication/newspaper-article'">art/pop</xsl:when>
            <xsl:when test="$outputtype = 'publication/encyclopedia-entry'">kap/vet</xsl:when>
            <xsl:when test="$outputtype = 'publication/journal-issue'">ovr/vet</xsl:when>
            <xsl:when test="$outputtype = 'publication/preprint'">ovr/vet</xsl:when>
            <xsl:when test="$outputtype = 'publication/other'">ovr/vet</xsl:when>
            <xsl:when test="$outputtype = 'conference'">kon/vet</xsl:when>
            <xsl:when test="$outputtype = 'conference/poster'">kon/vet</xsl:when>
            <xsl:when test="$outputtype = 'conference/paper'">kon/ref</xsl:when>
            <xsl:when test="$outputtype = 'conference/proceeding'">pro/vet</xsl:when>
            <xsl:when test="$outputtype = 'conference/other'">kon/vet</xsl:when>
            <xsl:when test="$outputtype = 'intellectual-property'">pat/vet</xsl:when>
            <xsl:when test="$outputtype = 'intellectual-property/patent'">pat/vet</xsl:when>
            <xsl:when test="$outputtype = 'intellectual-property/other'">pat/vet</xsl:when>
            <xsl:when test="$outputtype = 'artistic-work'">kfu/vet</xsl:when>
            <xsl:when test="$outputtype = 'artistic-work/original-creative-work'">kfu/vet</xsl:when>
            <xsl:when test="$outputtype = 'artistic-work/artistic-thesis'">kfu/vet</xsl:when>
            <xsl:when test="$outputtype = 'other'">ovr/vet</xsl:when>
            <xsl:when test="$outputtype = 'other/data-set'">ovr/vet</xsl:when>
            <xsl:when test="$outputtype = 'other/software'">ovr/vet</xsl:when>
            <xsl:otherwise>ovr/vet</xsl:otherwise>
        </xsl:choose>
    </xsl:template>

<!-- KP 20200212 -->
    <xsl:template name="outputtype2publicationtype">
        <xsl:param name="outputtype"/>
	<xsl:variable name="pubcon"><xsl:call-template name="outputtype2publicationcontent"><xsl:with-param name="outputtype" select="$outputtype"/></xsl:call-template></xsl:variable>
	<xsl:value-of select="substring-before($pubcon, '/')" />
    </xsl:template>

<!-- KP 20200212 -->
    <xsl:template name="outputtype2contenttype">
        <xsl:param name="outputtype"/>
	<xsl:variable name="pubcon"><xsl:call-template name="outputtype2publicationcontent"><xsl:with-param name="outputtype" select="$outputtype"/></xsl:call-template></xsl:variable>
	<xsl:value-of select="substring-after($pubcon, '/')" />
    </xsl:template>

    <!-- Format date for 100/700 field -->
    <xsl:template name="getDate">
        <xsl:param name="date"/>
        <xsl:choose>
            <xsl:when test="string-length($date) = 4 and number($date)"><xsl:value-of select="concat($date, '-')"/></xsl:when>
            <xsl:otherwise><xsl:value-of select="$date"/></xsl:otherwise>
        </xsl:choose>
    </xsl:template>

</xsl:stylesheet>
