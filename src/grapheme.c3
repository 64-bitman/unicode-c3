<* Routines for handling grapheme clusters *>
module unicode::grapheme @feat(UNICODE_GRAPHEMES);

$featdef UNICODE_GRAPHEMES;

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

	UnicodeBoundClass bcl = data::@get_value("BOUND_CLASSES", 12)!;

	return gr;
}

<*
 Return the bound class of the codepoint.

 @return? data::@get_value!
*>
fn UnicodeBoundClass? get_bound_class(Char32 codepoint) @inline @nodiscard
{
	return data::@get_value("BOUND_CLASSES", codepoint)!;
}

fn void test_grapheme_iter() @test
{
	int a = 0;
}
