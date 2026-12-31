<* Routines for accessing common properties of a codepoint *>
module unicode::property @feat(UNICODE_PROPERTIES);

$featdef NO_UNICODE_PROPERTIES;
$featdef UNICODE_PROPERTIES = !NO_UNICODE_PROPERTIES;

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

	UnicodeIndicConjunctBreak indic_conjunct_break : 19..20;

	bool emoji : 21;
	bool emoji_presentation : 22;
	bool emoji_modifier : 23;
	bool emoji_modifier_base : 24;
	bool emoji_component : 25;
	bool emoji_extended_pictographic : 26;

	// Width in cells (for displaywidth module).
	UnicodeDisplayWidth charwidth : 27..29;
}

enum UnicodeIndicConjunctBreak : char
{
	NONE,
	LINKER,
	CONSONANT,
	EXTEND
}

enum UnicodeDisplayWidth : char (char width)
{
	CONTROL   { 0 }, // Should be handled by user
	ZERO      { 0 },
	SINGLE    { 1 },
	DOUBLE    { 2 },
	AMBIGUOUS { 1 }  // Usually one and two in CJK contexts.
}

<*
 Return the properties of the codepoint.

 @require unicode::codepoint_is_valid(codepoint)
*>
fn UnicodeProperty get_properties(Char32 codepoint) @nodiscard
{
	return data::@get_value("PROPS", codepoint) ?? {};
}

module unicode::property @feat(TESTING & UNICODE_PROPERTIES);

struct PropertyCase
{
	Char32 codepoint;
	UnicodeProperty expected;
}

const PropertyCase[*] CASES = {
	// 'a'
	{
		0x0061,
		{
			.lowercase, .cased, .changes_when_uppercased,
			.changes_when_titlecased, .changes_when_casemapped, .alphabetic,
			.grapheme_base, .id_start, .id_continue, .xid_start, .xid_continue,
			.charwidth = SINGLE
		}
	},
	// 'A'
	{
		0x0041,
		{
			.uppercase, .cased, .changes_when_lowercased,
			.changes_when_casefolded, .changes_when_casemapped, .alphabetic,
			.grapheme_base, .id_start, .id_continue, .xid_start, .xid_continue,
			.charwidth = SINGLE
		}
	},
	// '1'
	{
		0x0031,
		{
			.grapheme_base, .id_continue, .xid_continue, .emoji,
			.emoji_component, .charwidth = SINGLE
		}
	},
	// space
	{ 0x0020, { .grapheme_base, .charwidth = SINGLE } },
	// Apostrophe
	{ 0x0027, { .case_ignorable, .grapheme_base, .charwidth = SINGLE } },
	// Underscore
	{
		0x005F,
		{ .grapheme_base, .id_continue, .xid_continue, .charwidth = SINGLE }
	},
	// Plus
	{ 0x002B, { .grapheme_base, .math, .charwidth = SINGLE } },
	// Feminine ordinal
	{
		0x00AA,
		{
			.lowercase, .cased, .alphabetic, .grapheme_base, .id_start,
			.id_continue, .xid_start, .xid_continue, .charwidth = AMBIGUOUS
		}
	},
	// Soft hyphen
	{
		0x00AD,
		{ .case_ignorable, .default_ignorable_code_point, .charwidth = SINGLE }
	},
	// Sharp s
	{
		0x00DF,
		{
			.lowercase, .cased, .changes_when_uppercased,
			.changes_when_titlecased, .changes_when_casefolded,
			.changes_when_casemapped, .alphabetic, .grapheme_base, .id_start,
			.id_continue, .xid_start, .xid_continue, .charwidth = AMBIGUOUS
		}
	},
	// Titlecase Dz with caron
	{
		0x01C5,
		{
			.cased, .changes_when_lowercased, .changes_when_uppercased,
			.changes_when_casefolded, .changes_when_casemapped, .alphabetic,
			.grapheme_base, .id_start, .id_continue, .xid_start, .xid_continue,
			.charwidth = SINGLE
		}
	},
	// Combining grave
	{
		0x0300,
		{
			.case_ignorable, .grapheme_extend, .id_continue, .xid_continue,
			.indic_conjunct_break = EXTEND, .charwidth = ZERO
		}
	},
	// Greek ypogegrammi: ID_Start, not XID_Start
	{
		0x037A,
		{
			.lowercase, .cased, .case_ignorable, .alphabetic, .grapheme_base,
			.id_start, .id_continue, .charwidth = SINGLE
		}
	},
	// Devanagari KA
	{
		0x0915,
		{
			.alphabetic, .grapheme_base, .id_start, .id_continue, .xid_start,
			.xid_continue, .indic_conjunct_break = CONSONANT,
			.charwidth = SINGLE
		}
	},
	// Devanagari virama
	{
		0x094D,
		{
			.case_ignorable, .grapheme_extend, .grapheme_link, .id_continue,
			.xid_continue, .indic_conjunct_break = LINKER, .charwidth = ZERO
		}
	},
	// Zero width joiner
	{
		0x200D,
		{
			.case_ignorable, .default_ignorable_code_point, .id_continue,
			.xid_continue, .emoji_component, .indic_conjunct_break = EXTEND,
			.charwidth = ZERO
		}
	},
	// Roman numeral one
	{
		0x2160,
		{
			.uppercase, .cased, .changes_when_lowercased,
			.changes_when_casefolded, .changes_when_casemapped, .alphabetic,
			.grapheme_base, .id_start, .id_continue, .xid_start, .xid_continue,
			.charwidth = AMBIGUOUS
		}
	},
	// CJK ideograph
	{
		0x4E00,
		{
			.alphabetic, .grapheme_base, .id_start, .id_continue, .xid_start,
			.xid_continue, .charwidth = DOUBLE
		}
	},
	// Waving hand
	{
		0x1F44B,
		{
			.grapheme_base, .emoji, .emoji_presentation, .emoji_modifier_base,
			.emoji_extended_pictographic, .charwidth = DOUBLE
		}
	},
	// Skin tone modifier
	{
		0x1F3FD,
		{
			.case_ignorable, .grapheme_base, .emoji, .emoji_presentation,
			.emoji_modifier, .emoji_component, .indic_conjunct_break = EXTEND,
			.charwidth = DOUBLE
		}
	},
	// Grinning face
	{
		0x1F600,
		{
			.grapheme_base, .emoji, .emoji_presentation,
			.emoji_extended_pictographic, .charwidth = DOUBLE
		}
	},
	// Unassigned
	{ 0x0378, {} },
};

fn void test_known_codepoints() @test
{
	foreach (c : CASES)
	{
		UnicodeProperty got = property::get_properties(c.codepoint);
		test::eq(got, c.expected);
	}
}
