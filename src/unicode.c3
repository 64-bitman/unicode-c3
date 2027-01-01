<* Common Unicode definitions *>
module unicode;

excuse { UNAVAILABLE_PROPERTY }

const Char32 N_CODEPOINTS  = 0x110000;
const Char32 MAX_CODEPOINT = 0x10FFFF;

constset UnicodeCodepoint : inline Char32
{

	CR               = 0xD,    // Carriage return
	LF               = 0xA,    // Line feed
	ZWJ              = 0x200D, // Zero width joiner
	ZWNJ             = 0x200C, // Zero width non joiner
	CGJ              = 0x34F,  // Combining grapheme joiner
	REPLACEMENT_CHAR = 0xFFFD, // Replacement character
	VS15             = 0xFE0E, // Variation selector 15
	VS16             = 0xFE0F  // Variation selector 16
}

<*
 Return true if the codepoint is within the Unicode codespace, not a UTF-16
 surrogate, and is not a "noncharacter".
*>
macro bool codepoint_is_valid(Char32 codepoint) @nodiscard
{
	switch (codepoint)
	{
		case 0xD800..0xDFFF:
		case 0xFDD0..0xFDEF:
		case N_CODEPOINTS..Char32::max:
			return false;
	}
	// The last two codepoints of every plane (U+nFFFE, U+nFFFF) are
	// noncharacters.
	return (codepoint & 0xFFFE) != 0xFFFE;
}

module unicode @feat(TESTING);

<*
 0x110000 total - 2048 surrogates - 66 noncharacters
*>
fn void test_valid_count() @test
{
	uint count;
	for (uint cp = 0; cp < 0x110000; cp++)
	{
		if (unicode::codepoint_is_valid((Char32)cp)) count++;
	}
	test::eq(count, 1111998u);
}

module unicode @feat(TESTING);

import std::io;

macro @get_data_file(String $path)
{
	sz[] $slashes = {};

	$foreach $idx, $c :$$FILEPATH:
		$if $c == path::PREFERRED_SEPARATOR:
			$slashes = $slashes +++ $idx;
		$endif
	$endforeach


	String $base = $$FILEPATH[:$slashes[$slashes.len - 2]];

	return $base +++ "/data/ucd/" +++ $path;
}
