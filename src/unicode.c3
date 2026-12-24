<* Common Unicode definitions *>
module unicode;

const Char32 N_CODEPOINTS  = 0x110000;
const Char32 MAX_CODEPOINT = 0x10ffff;

constset UnicodeCodepoint : inline uint
{
	REPLACEMENT_CHAR = 0xFFFD
}
