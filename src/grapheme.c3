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
 Return the next extended grapheme cluster (UAX #29). The length is counted in
 codepoints. Returns the iterator's fault once there is no more input.
*>
fn UnicodeGrapheme? UnicodeGraphemeIterator.next(&self) @nodiscard
{
	UnicodeGrapheme gr = { .offset = self.iter.current_offset() };

	UnicodeBoundClass prev = OTHER;
	bool conjunct;     // GB9c
	bool linked;       // GB9c
	bool pictographic; // GB11
	bool emoji_zwj;    // GB11
	bool odd_ri;       // GB12 & GB13

	while (true)
	{
		Char32? next_cp = self.iter.peek();

		if (catch err = next_cp)
		{
			if (gr.length == 0) return err~;
			// GB2
			break;
		}
		Char32 cp = next_cp;

		// Noncharacters can occur in text, but the lookups do not accept them.
		UnicodeBoundClass cur           = OTHER;
		UnicodeIndicConjunctBreak iconj = NONE;
		bool ext_pict                   = false;

		if (unicode::codepoint_is_valid(cp))
		{
			cur = get_bound_class(cp);
			iconj = property::get_indic_conjunct_break(cp);
			ext_pict = property::get_emoji_properties(cp).extended_pictographic;
		}
		else if (cp >= 0xD800 && cp <= 0xDFFF)
		{
			// UTF-16 surrogates are classified as CONTROL
			cur = CONTROL;
		}

		// GB1
		if (gr.length > 0)
		{
			bool join;

			switch
			{
				case prev == CR && cur == LF: // GB3
					join = true;
				case is_control(prev) || is_control(cur): // GB4 & GB5
					join = false;
				case prev == L
					&& (cur == L || cur == V || cur == LV || cur == LVT): // GB6
					join = true;
				case (prev == LV || prev == V) && (cur == V || cur == T): // GB7
					join = true;
				case (prev == LVT || prev == T) && cur == T: // GB8
					join = true;
				case cur == EXTEND || cur == ZWJ: // GB9
					join = true;
				case cur == SPACINGMARK: // GB9a
					join = true;
				case prev == PREPEND: // GB9b
					join = true;
				case linked && iconj == CONSONANT: // GB9c
					join = true;
				case emoji_zwj && ext_pict: // GB11
					join = true;
				case odd_ri && cur == REGIONAL_INDICATOR: // GB12 & GB13
					join = true;
					// GB999
				default:
					join = false;
			}

			if (!join) break;
		}

		gr.length++;
		prev = cur;

		switch (iconj)
		{
			case CONSONANT:
				conjunct = true;
				linked = false;
			case LINKER:
				linked = conjunct;
			case EXTEND:
				break;
			case NONE:
				conjunct = false;
				linked = false;
		}
		emoji_zwj = pictographic && cur == ZWJ;
		pictographic = ext_pict || (pictographic && cur == EXTEND);
		odd_ri = cur == REGIONAL_INDICATOR && !odd_ri;

		(void)self.iter.next(); // Advance to next codepoint
	}

	return gr;
}

macro bool is_control(UnicodeBoundClass class)
{
	return class == CONTROL || class == CR || class == LF;
}

<*
 Return the bound class of the codepoint.

 @require unicode::codepoint_is_valid(codepoint)
 @return? data::@get_value!
*>
fn UnicodeBoundClass get_bound_class(Char32 codepoint) @nodiscard
{
	return data::@get_value("BOUND_CLASSES", codepoint) ?? OTHER;
}

fn void test_grapheme_iter() @test
{
	int a = 0;
}
