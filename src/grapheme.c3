<* Routines for handling grapheme clusters *>
module unicode::grapheme;

import unicode::encoding;
import unicode::data @public;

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

struct UnicodeGrapheme
{
	sz length;
	sz offset;
}

struct UnicodeGraphemeIterator
{
	UnicodeIterator iter;
}

fn void UnicodeGraphemeIterator.init(&self, UnicodeIterator iter)
{
	self.iter = iter;
}

fn UnicodeGrapheme? UnicodeGraphemeIterator.next(&self)
{
	UnicodeGrapheme gr;

	data::@get_value("BOUND_CLASSES", 12)!;

	return gr;
}
