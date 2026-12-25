<* Routines for accessing common properties of a codepoint *>
module unicode::property @feat(!NO_UNICODE_PROPERTIES);

$featdef NO_UNICODE_PROPERTIES;

import unicode::data @public;

bitstruct UnicodeProperty : uint
{
	bool lowercase : 0;
	bool uppercase : 1;
	bool cased : 2;
	bool case_ignorable : 3;
	bool changes_when_lowercased : 4;
	bool changes_when_uppercased : 5;
	bool changes_when_titlecased : 6;
	bool changes_when_casefolded : 7;
	bool changes_when_casemapped : 8;
	bool alphabetic : 9;
	bool default_ignorable_code_point : 10;
	bool grapheme_base : 11;
	bool grapheme_extend : 12;
	bool grapheme_link : 13;
	bool math : 14;
	bool id_start : 15;
	bool id_continue : 16;
	bool xid_start : 17;
	bool xid_continue : 18;
}

enum UnicodeIndicConjunctBreak : char
{
	NONE,
	LINKER,
	CONSONANT,
	EXTEND
}

bitstruct UnicodeEmojiProperty : char
{
	bool emoji : 0;
	bool presentation : 1;
	bool modifier : 2;
	bool modifier_base : 3;
	bool component : 4;
	bool extended_pictographic : 5;
}

<*
 Return the properties of the codepoint.

 @require unicode::codepoint_is_valid(codepoint)
 @return? data::@get_value!
*>
fn UnicodeProperty get_properties(Char32 codepoint) @nodiscard
{
	return data::@get_value("CORE_PROPS", codepoint) ?? {};
}

<*
 Return the Indic_Conjunct_Break property of the codepoint. See UAX#44 Table 9.

 @require unicode::codepoint_is_valid(codepoint)
 @return? data::@get_value!
*>
fn UnicodeIndicConjunctBreak get_indic_conjunct_break(
	Char32 codepoint
) @nodiscard
{
	return data::@get_value("INDIC_CONJ_BRKS", codepoint) ?? NONE;
}

<*
 Return the emoji properties of the codepoint.

 @require unicode::codepoint_is_valid(codepoint)
 @return? data::@get_value!
*>
fn UnicodeEmojiProperty get_emoji_properties(Char32 codepoint) @nodiscard
{
	return data::@get_value("EMOJI_PROPS", codepoint) ?? {};
}
