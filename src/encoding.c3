<* Common definitions for encodings of Unicode *>
module unicode::encoding;

interface UnicodeIterator
{
	fn Char32 next();
	fn Char32 peek();
	fn sz total_len();
	fn sz current_offset();
}

enum UnicodeInvalidStrategy
{
	FAULT,           // Raise a fault
	REPLACEMENT_CHAR // Return 0xFFFD (Replacement Character)
}
