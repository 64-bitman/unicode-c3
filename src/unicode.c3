<* Common Unicode definitions *>
module unicode;

excuse { UNAVAILABLE_PROPERTY }

const Char32 N_CODEPOINTS  = 0x110000;
const Char32 MAX_CODEPOINT = 0x10FFFF;

constset UnicodeCodepoint : inline Char32
{
	REPLACEMENT_CHAR = 0xFFFD
}
