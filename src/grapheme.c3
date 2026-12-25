<* Routines for handling grapheme clusters *>
module unicode::grapheme @feat(!NO_UNICODE_GRAPHEMES & !NO_UNICODE_PROPERTIES);

$featdef NO_UNICODE_GRAPHEMES;

import unicode::encoding;
import unicode::property;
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

<*
*>
fn UnicodeGrapheme? UnicodeGraphemeIterator.next(&self) @nodiscard
{
	UnicodeGrapheme gr = { .offset = self.iter.current_offset() };

	// GB1 is already implied here, unless the user advanced the iterator
	// externally (which should not happen).
	UnicodeBoundClass prev = OTHER;

	while (Char32 cp = self.iter.next()!)
	{
		// GB2
		if (self.iter.current_offset() - self.iter.current_offset() == 0)
		{
			gr.length++;
			break;
		}

		UnicodeBoundClass cur = get_bound_class(cp)!;

		// GB3
		if (prev == CR && cur == LF)
		{
			gr.length++;
			continue;
		}


		// GB4 & GB5
		if (is_control(prev)) break;
		if (is_control(cur)) break;

		gr.length++;

		// GB6
		if (prev == L && is_hangul(cur)) continue;
		// GB7
		if ((prev == LV || prev == V) && (cur == V || cur == T)) continue;
		// GB8
		if ((prev == LVT || prev == T) && cur == T) continue;

		// GB9
		if (cur == EXTEND || cur == ZWJ) continue;

		// GB9a
		if (cur == SPACINGMARK) continue;
		// GB9b
		if (prev == PREPEND) continue;
	}

	return gr;
}

macro bool is_control(UnicodeBoundClass class)
{
	return class == CONTROL || class == CR || class == LF;
}

macro bool is_hangul(UnicodeBoundClass class)
{
	return class == L || class == V || class == T || class == LV
		|| class == LVT;
}

<*
 Return the bound class of the codepoint.

 @require unicode::codepoint_is_valid(codepoint)
 @return? data::@get_value!
*>
fn UnicodeBoundClass? get_bound_class(Char32 codepoint) @nodiscard
{
	return data::@get_value("BOUND_CLASSES", codepoint);
}

fn void test_grapheme_iter() @test
{
	int a = 0;
}
