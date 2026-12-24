<* Routines for handling grapheme clusters *>
module unicode::grapheme;

import unicode::encoding;

enum UnicodeBoundClass : char
{
	OTHER,
	CR,
	LF,
	CONTROL,
	EXTEND,
	ZWJ,
	REGIONAL_INDICATOR,
	PREPEND,
	SPACINGMARK,
	L,
	V,
	T,
	LV,
	LVT
}

struct UnicodeGraphemeIterator
{
	UnicodeIterator iter;
}
