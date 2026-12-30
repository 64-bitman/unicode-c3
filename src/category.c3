<* Routines for accessing the general category of a codepoint *>
module unicode::category @feat(UNICODE_CATEGORIES);

$featdef NO_UNICODE_CATEGORIES;
$featdef UNICODE_CATEGORIES = !NO_UNICODE_CATEGORIES;

import unicode::data @public;

enum UnicodeGeneralCategory : char (String abbr)
{
	UPPERCASE_LETTER      { "Lu" },
	LOWERCASE_LETTER      { "Ll" },
	TITLECASE_LETTER      { "Lt" },
	CASED_LETTER          { "LC" },
	MODIFIER_LETTER       { "Lm" },
	OTHER_LETTER          { "Lo" },
	LETTER                { "L" },
	NONSPACING_MARK       { "Mn" },
	SPACING_MARK          { "Mc" },
	ENCLOSING_MARK        { "Me" },
	MARK                  { "M" },
	DECIMAL_NUMBER        { "Nd" },
	LETTER_NUMBER         { "Nl" },
	OTHER_NUMBER          { "No" },
	NUMBER                { "N" },
	CONNECTOR_PUNCTUATION { "Pc" },
	DASH_PUNCTUATION      { "Pd" },
	OPEN_PUNCTUATION      { "Ps" },
	CLOSE_PUNCTUATION     { "Pe" },
	INITIAL_PUNCTUATION   { "Pi" },
	FINAL_PUNCTUATION     { "Pf" },
	OTHER_PUNCTUATION     { "Po" },
	PUNCTUATION           { "P" },
	MATH_SYMBOL           { "Sm" },
	CURRENCY_SYMBOL       { "Sc" },
	MODIFIER_SYMBOL       { "Sk" },
	OTHER_SYMBOL          { "So" },
	SYMBOL                { "S" },
	SPACE_SEPARATOR       { "Zs" },
	LINE_SEPARATOR        { "Zl" },
	PARAGRAPH_SEPARATOR   { "Zp" },
	SEPARATOR             { "Z" },
	CONTROL               { "Cc" },
	FORMAT                { "Cf" },
	SURROGATE             { "Cs" },
	PRIVATE_USE           { "Co" },
	UNASSIGNED            { "Cn" },
	OTHER                 { "C" },
}

<*
 Return the general category of the codepoint.

 @require unicode::codepoint_is_valid(codepoint)
*>
fn UnicodeGeneralCategory get_category(Char32 codepoint) @nodiscard
{
	return data::@get_value("CATEGORIES", codepoint) ?? UNASSIGNED;
}

module unicode::category @feat(TESTING);

struct CategoryCase
{
	Char32 codepoint;
	UnicodeGeneralCategory expected;
}

<*
 At least one codepoint for every category that a single codepoint can have
*>
const CategoryCase[*] CASES = {
	{ 0x0041, UPPERCASE_LETTER },
	{ 0x0061, LOWERCASE_LETTER },
	{ 0x01C5, TITLECASE_LETTER },
	{ 0x02B0, MODIFIER_LETTER },
	{ 0x4E00, OTHER_LETTER },
	{ 0x0300, NONSPACING_MARK },
	{ 0x0903, SPACING_MARK },
	{ 0x20DD, ENCLOSING_MARK },
	{ 0x0030, DECIMAL_NUMBER },
	{ 0x0660, DECIMAL_NUMBER },
	{ 0x2160, LETTER_NUMBER },
	{ 0x00BD, OTHER_NUMBER },
	{ 0x005F, CONNECTOR_PUNCTUATION },
	{ 0x002D, DASH_PUNCTUATION },
	{ 0x0028, OPEN_PUNCTUATION },
	{ 0x0029, CLOSE_PUNCTUATION },
	{ 0x00AB, INITIAL_PUNCTUATION },
	{ 0x00BB, FINAL_PUNCTUATION },
	{ 0x0021, OTHER_PUNCTUATION },
	{ 0x002B, MATH_SYMBOL },
	{ 0x0024, CURRENCY_SYMBOL },
	{ 0x005E, MODIFIER_SYMBOL },
	{ 0x00A9, OTHER_SYMBOL },
	{ 0x1F600, OTHER_SYMBOL },
	{ 0x0020, SPACE_SEPARATOR },
	{ 0x2028, LINE_SEPARATOR },
	{ 0x2029, PARAGRAPH_SEPARATOR },
	{ 0x0000, CONTROL },
	{ 0x009F, CONTROL },
	{ 0x00AD, FORMAT },
	{ 0xE000, PRIVATE_USE },
	{ 0x10FFFD, PRIVATE_USE },
	{ 0x0378, UNASSIGNED },
	{ 0xFDCF, OTHER_SYMBOL },
};

fn void test_known_codepoints() @test
{
	foreach (c : CASES)
	{
		UnicodeGeneralCategory got = category::get_category(c.codepoint);
		test::eq(got, c.expected);
	}
}
