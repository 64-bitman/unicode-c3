<* Routines for handling grapheme clusters/text segmentation *>
module unicode::grapheme @feat(UNICODE_TEXT_SEGMENTATION);

$featdef NO_UNICODE_TEXT_SEGMENTATION;
$featdef UNICODE_TEXT_SEGMENTATION = !NO_UNICODE_TEXT_SEGMENTATION
	& !NO_UNICODE_PROPERTIES;

import unicode::utf8;
import unicode::encoding;
import unicode::property;
import unicode::data @public;

enum UnicodeGraphemeBreak : char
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

enum UnicodeWordBreak : char
{
	OTHER,
	CR,
	LF,
	NEWLINE,
	EXTEND,
	ZWJ,
	REGIONAL_INDICATOR,
	FORMAT,
	KATAKANA,
	HEBREW_LETTER,
	ALETTER,
	SINGLE_QUOTE,
	DOUBLE_QUOTE,
	MIDNUMLET,
	MIDLETTER,
	MIDNUM,
	NUMERIC,
	EXTENDNUMLET,
	WSEGSPACE
}

enum UnicodeSentenceBreak : char
{
	OTHER,
	CR,
	LF,
	EXTEND,
	SEP,
	FORMAT,
	SP,
	LOWER,
	UPPER,
	OLETTER,
	NUMERIC,
	ATERM,
	SCONTINUE,
	STERM,
	CLOSE
}

bitstruct UnicodeBoundClass : ushort
{
	UnicodeGraphemeBreak grapheme : 0..3;
	UnicodeWordBreak word : 4..8;
	UnicodeSentenceBreak sentence : 9..12;
}

struct UnicodeTextSegment
{
	sz length; // Length in units of the iterator defined units
	sz offset; // Same units as "length"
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
 Return the next extended grapheme cluster (UAX#29).

 @return? UnicodeIterator.peek!
*>
fn UnicodeTextSegment? UnicodeGraphemeIterator.next(&self) @nodiscard
{
	UnicodeTextSegment gr = { .offset = self.iter.current_offset() };

	UnicodeGraphemeBreak prev = OTHER;
	bool linked;       // GB9c
	bool pictographic; // GB11
	bool emoji_zwj;    // GB11
	bool odd_ri;       // GB12 & GB13

	while (true)
	{
		sz adv;
		Char32? next_cp = self.iter.peek(&adv);

		if (catch err = next_cp)
		{
			if (gr.length == 0) return err~;
			// GB2
			break;
		}
		Char32 cp = next_cp;

		// Noncharacters can occur in text, but the lookups do not accept them.
		UnicodeGraphemeBreak cur        = OTHER;
		UnicodeIndicConjunctBreak iconj = NONE;
		bool ext_pict                   = false;

		if (unicode::codepoint_is_valid(cp))
		{
			cur = get_bound_class(cp).grapheme;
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
				case is_control_grapheme_break(prev): // GB4
				case is_control_grapheme_break(cur): // GB5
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

		prev = cur;

		switch (iconj)
		{
			case LINKER:
				linked = true;
			case EXTEND:
				break;
			default:
				linked = false;
		}

		emoji_zwj = pictographic && cur == ZWJ;
		pictographic = ext_pict || (pictographic && cur == EXTEND);
		odd_ri = cur == REGIONAL_INDICATOR && !odd_ri;

		(void)self.iter.next(null); // Advance to next codepoint
		gr.length += adv;
	}

	return gr;
}

macro bool is_control_grapheme_break(UnicodeGraphemeBreak class)
{
	return class == CONTROL || class == CR || class == LF;
}

const UnicodeBoundClass DEFAULT_BOUND_CLASS @local = {
	.grapheme = OTHER, .word = OTHER, .sentence = OTHER
};

<*
 Return the bound class of the codepoint.

 @require unicode::codepoint_is_valid(codepoint)
 @return? data::@get_value!
*>
fn UnicodeBoundClass get_bound_class(Char32 codepoint) @nodiscard
{
	return data::@get_value("BOUND_CLASSES", codepoint) ?? DEFAULT_BOUND_CLASS;
}

struct Utf8GraphemeIterator
{
	inline UnicodeGraphemeIterator giter;
	Utf8Iterator iter;
}

fn void Utf8GraphemeIterator.init(
	&self,
	String str,
	UnicodeInvalidStrategy type = ERROR
)
{
	self.iter.init(str, type: type);
	self.giter.init(&self.iter);
}

struct UnicodeCodepointGraphemeIterator
{
	inline UnicodeGraphemeIterator giter;
	UnicodeCodepointIterator iter;
}

fn void UnicodeCodepointGraphemeIterator.init(&self, Char32[] codepoints)
{
	self.iter.init(codepoints);
	self.giter.init(&self.iter);
}

fn bool UnicodeTextSegment.equals(self, UnicodeTextSegment other) @operator(==)
{
	return self.length == other.length && self.offset == other.offset;
}

module unicode::grapheme @feat(TESTING);

import std::io;
import std::collections::list;

fn sz? UnicodeTextSegment.to_format(&self, Formatter* fmt) @dynamic
{
	return fmt.printf("(%d + %d)", self.offset, self.length);
}

fn void test_iterator() @test => @pool()
{
	File fp = file::open(
		$$PROJECT_PATH +++ "/data/ucd/auxiliary/GraphemeBreakTest.txt",
		"r"
	)!!;

	List{Char32} cps;
	List{UnicodeTextSegment} grs;

	cps.init(tmem);
	grs.init(tmem);

	while (try line = io::treadline(&fp))
	{
		if (line.len == 0 || line[0] == '#') continue;

		String[] split = line.tsplit("#", skip_empty: true);

		if (split.len == 0 || split[0].len == 0) continue;

		String[] fields = split[0].tsplit(" ", skip_empty: true);

		sz start = 0;

		foreach (f : fields)
		{
			f = f.trim();

			if (f == "÷")
			{
				if (cps.len() > start)
				{
					UnicodeTextSegment gr = {
						.offset = start, .length = cps.len() - start
					};
					grs.push(gr);
					start = cps.len();
				}
			}
			else if (f != "×")
			{
				cps.push(f.to_uint(base: 16)!!);
			}
		}

		UnicodeCodepointGraphemeIterator iter;

		iter.init(cps.array_view());

		foreach (gr : grs)
		{
			test::eq(iter.next()!!, gr);
		}

		test::@error(iter.next(), NO_MORE_ELEMENT);

		cps.clear();
		grs.clear();
	}
}
