<* Routines for accessing common properties of a codepoint *>
module unicode::property @feat(!NO_UNICODE_PROPERTIES);

$featdef NO_UNICODE_PROPERTIES;

import unicode::data @public;

constset UnicodeCoreProperty : uint
{
	NONE                         = 0,
	LOWERCASE                    = 1 << 0,
	UPPERCASE                    = 1 << 1,
	CASED                        = 1 << 2,
	CASE_IGNORABLE               = 1 << 3,
	CHANGES_WHEN_LOWERCASED      = 1 << 4,
	CHANGES_WHEN_UPPERCASED      = 1 << 5,
	CHANGES_WHEN_TITLECASED      = 1 << 6,
	CHANGES_WHEN_CASEFOLDED      = 1 << 7,
	CHANGES_WHEN_CASEMAPPED      = 1 << 8,
	ALPHABETIC                   = 1 << 9,
	DEFAULT_IGNORABLE_CODE_POINT = 1 << 10,
	GRAPHEME_BASE                = 1 << 11,
	GRAPHEME_EXTEND              = 1 << 12,
	GRAPHEME_LINK                = 1 << 13,
	MATH                         = 1 << 14,
	ID_START                     = 1 << 15,
	ID_CONTINUE                  = 1 << 16,
	XID_START                    = 1 << 17,
	XID_CONTINUE                 = 1 << 18
}

enum UnicodeIndicConjunctBreak : char
{
	NONE,
	LINKER,
	CONSONANT,
	EXTEND
}

constset UnicodeEmojiProperty : char
{
	NONE                  = 0,
	EMOJI                 = 1 << 0,
	PRESENTATION          = 1 << 1,
	MODIFIER              = 1 << 2,
	MODIFIER_BASE         = 1 << 3,
	COMPONENT             = 1 << 4,
	EXTENDED_PICTOGRAPHIC = 1 << 5
}

<*
 Return the properties of the codepoint.

 @require unicode::codepoint_is_valid(codepoint)
 @return? data::@get_value!
*>
fn UnicodeCoreProperty? get_properties(Char32 codepoint) @inline @nodiscard
{
	return data::@get_value("CORE_PROPS", codepoint);
}

<*
 Return the Indic_Conjunct_Break property of the codepoint. See UAX#44 Table 9.

 @require unicode::codepoint_is_valid(codepoint)
 @return? data::@get_value!
*>
fn UnicodeIndicConjunctBreak? get_indic_conjunct_break(
	Char32 codepoint
) @inline @nodiscard
{
	return data::@get_value("INDIC_CONJ_BRKS", codepoint);
}

<*
 Return the emoji properties of the codepoint.

 @require unicode::codepoint_is_valid(codepoint)
 @return? data::@get_value!
*>
fn UnicodeEmojiProperty? get_emoji_properties(
	Char32 codepoint
) @inline @nodiscard
{
	return data::@get_value("EMOJI_PROPS", codepoint);
}
