<* Routines for handling East Asian charactera (UAX#11) *>
module unicode::eastasian @feat(UNICODE_DISPLAY_WIDTH);

import unicode::data @public;

enum UnicodeEastAsianWidth : char
{
	NEUTRAL,
	AMBIGUOUS,
	FULLWIDTH,
	HALFWIDTH,
	WIDE,
	NARROW
}

<*
 Return the properties of the codepoint.

 @require unicode::codepoint_is_valid(codepoint)
*>
fn UnicodeEastAsianWidth get_width(Char32 codepoint) @nodiscard
{
	UnicodeEastAsianWidth def = NEUTRAL;

	// Overrides for unassigned codepoints
	switch (codepoint)
	{
		case 0x3400..0x9FFF:
		case 0xF900..0xFAFF:
		case 0x20000..0x2FFFD:
		case 0x30000..0x3FFFD:
			def = WIDE;
	}

	return data::@get_value("EA_WIDTHS", codepoint) ?? def;
}

module unicode::eastasian @feat(TESTING);

struct WidthCase
{
	Char32 codepoint;
	UnicodeEastAsianWidth expected;
}

const WidthCase[*] CASES = {
	{ 0x000A, NEUTRAL },
	{ 0x0020, NARROW },
	{ 0x0031, NARROW },
	{ 0x0041, NARROW },
	{ 0x00A0, NEUTRAL },
	{ 0x00A1, AMBIGUOUS },
	{ 0x00AD, AMBIGUOUS },
	{ 0x0300, AMBIGUOUS },
	{ 0x03B1, AMBIGUOUS },
	{ 0x0915, NEUTRAL },
	{ 0x1100, WIDE },
	{ 0x20A9, HALFWIDTH },
	{ 0x3000, FULLWIDTH },
	{ 0x3042, WIDE },
	{ 0x303F, NEUTRAL },
	{ 0x4E00, WIDE },
	{ 0xAC00, WIDE },
	{ 0xE000, AMBIGUOUS },
	{ 0xFF01, FULLWIDTH },
	{ 0xFF21, FULLWIDTH },
	{ 0xFF71, HALFWIDTH },
	{ 0x1F600, WIDE },
	{ 0x0378, NEUTRAL },
	{ 0x40000, NEUTRAL },
	{ 0xFA6E, WIDE },
	{ 0x2A6E0, WIDE },
	{ 0x2FFFD, WIDE },
	{ 0x3FFFD, WIDE },
};

fn void test_known_codepoints() @test
{
	foreach (c : CASES)
	{
		UnicodeEastAsianWidth got = eastasian::get_width(c.codepoint);
		test::eq(got, c.expected);
	}
}
