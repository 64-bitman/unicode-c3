<* Routines for handling grapheme clusters/text segmentation *>
module unicode::grapheme @feat(UNICODE_TEXT_SEGMENTATION);

$featdef NO_UNICODE_TEXT_SEGMENTATION;
$featdef UNICODE_TEXT_SEGMENTATION = !NO_UNICODE_TEXT_SEGMENTATION
	& !NO_UNICODE_PROPERTIES;

import unicode::encoding;
import unicode::utf8;
import unicode::property;
import unicode::segment @public;

typedef Utf8GraphemeIterator = inline Utf8SegmentIterator{UnicodeGraphemeIterator, Utf8Iterator, String};
typedef UnicodeCodepointGraphemeIterator = inline Utf8SegmentIterator{UnicodeGraphemeIterator, UnicodeCodepointIterator, Char32[]};

alias UnicodeGraphemeCursor @local = UnicodeSegmentCursor{BreakState};
alias GraphemeRiType @local = RiType{BreakState};

struct UnicodeGraphemeIterator
{
	inline UnicodeGraphemeCursor cursor;
}

<*
 Return the extended grapheme cluster next to the current position, in the
 direction of the underlying iterator.

 @return? UnicodeIterator.peek!
*>
fn UnicodeTextSegment? UnicodeGraphemeIterator.next(&self) @nodiscard
{
	return segment::next_segment{BreakState}(&self.cursor);
}

struct CodepointClass @local
{
	UnicodeGraphemeBreak gbreak;
	UnicodeIndicConjunctBreak iconj;
	bool ext_pict;
}

fn CodepointClass classify(Char32 cp) @local
{
	CodepointClass c = { .gbreak = OTHER, .iconj = NONE };

	// Noncharacters can occur in text, but the lookups do not accept them.
	if (unicode::codepoint_is_valid(cp))
	{
		c.gbreak = segment::get_bound_class(cp).grapheme;

		UnicodeProperty prop = property::get_properties(cp);
		c.iconj = prop.indic_conjunct_break;
		c.ext_pict = prop.emoji_extended_pictographic;
	}
	else if (cp >= 0xD800 && cp <= 0xDFFF)
	{
		// UTF-16 surrogates are classified as CONTROL
		c.gbreak = CONTROL;
	}

	return c;
}

struct BreakState @local
{
	UnicodeGraphemeBreak prev;
	bool linked; // GB9c
	bool pictographic; // GB11
	bool emoji_zwj; // GB11
	bool odd_ri; // GB12 & GB13
}

<* GB1 *>
fn bool BreakState.accept(
	&self,
	UnicodeGraphemeCursor* cursor,
	Char32 cp,
	bool first
)
{
	CodepointClass cur = classify(cp);
	if (!first && !self.joins(cur)) return false;

	self.add(cur);
	return true;
}

fn GraphemeRiType BreakState.ri_class(&self, Char32 cp)
{
	return classify(cp).gbreak == REGIONAL_INDICATOR
		? RiType.INDICATOR
		: RiType.OTHER;
}

<*
 True if "cur" belongs to the same cluster as what came before it.
*>
fn bool BreakState.joins(&self, CodepointClass cur)
{
	UnicodeGraphemeBreak prev = self.prev;
	UnicodeGraphemeBreak next = cur.gbreak;

	switch
	{
		case prev == CR && next == LF: // GB3
			return true;
		case is_control_grapheme_break(prev): // GB4
		case is_control_grapheme_break(next): // GB5
			return false;
		case prev == L
			&& (next == L || next == V || next == LV || next == LVT): // GB6
			return true;
		case (prev == LV || prev == V) && (next == V || next == T): // GB7
			return true;
		case (prev == LVT || prev == T) && next == T: // GB8
			return true;
		case next == EXTEND || next == ZWJ: // GB9
			return true;
		case next == SPACINGMARK: // GB9a
			return true;
		case prev == PREPEND: // GB9b
			return true;
		case self.linked && cur.iconj == CONSONANT: // GB9c
			return true;
		case self.emoji_zwj && cur.ext_pict: // GB11
			return true;
		case self.odd_ri && next == REGIONAL_INDICATOR: // GB12 & GB13
			return true;
		default: // GB999
			return false;
	}
}

fn void BreakState.add(&self, CodepointClass cur)
{
	switch (cur.iconj)
	{
		case LINKER:
			self.linked = true;
		case EXTEND:
			break;
		default:
			self.linked = false;
	}

	self.prev = cur.gbreak;
	self.emoji_zwj = self.pictographic && cur.gbreak == ZWJ;
	self.pictographic
		= cur.ext_pict || (self.pictographic && cur.gbreak == EXTEND);
	self.odd_ri = cur.gbreak == REGIONAL_INDICATOR && !self.odd_ri;
}

<*
 True if there is no boundary between "left" and "right", where the position is
 between the two. This looks back only as far as the rules require.

 @param [&inout] cursor
*>
fn bool BreakState.joined(
	&self,
	UnicodeGraphemeCursor* cursor,
	Char32 left,
	Char32 right
)
{
	CodepointClass l = classify(left);
	CodepointClass r = classify(right);
	*self = { .prev = l.gbreak };

	if (r.iconj == CONSONANT) self.linked = has_linker_before(cursor);

	if (l.gbreak == ZWJ && r.ext_pict)
	{
		self.emoji_zwj = has_pictograph_before_zwj(cursor);
	}

	if (l.gbreak == REGIONAL_INDICATOR && r.gbreak == REGIONAL_INDICATOR)
	{
		// An odd number of them means that "right" completes a pair
		sz count = segment::count_ri_before{BreakState}(cursor);
		self.odd_ri = (count & 1) == 1;
	}

	return self.joins(r);
}

<*
 GB9c: a linker, possibly followed by extending characters

 @param [&inout] cursor
*>
fn bool has_linker_before(UnicodeGraphemeCursor* cursor) @local
{
	sz pos = cursor.iter.current_offset();
	defer cursor.iter.seek(pos)!!;

	while (try cp = cursor.iter.next(null))
	{
		UnicodeIndicConjunctBreak iconj = classify(cp).iconj;
		if (iconj == LINKER) return true;
		if (iconj != EXTEND) break;
	}
	return false;
}

<*
 GB11: a pictograph, then extending characters, then the ZWJ before us

 @param [&inout] cursor
*>
fn bool has_pictograph_before_zwj(UnicodeGraphemeCursor* cursor) @local
{
	sz pos = cursor.iter.current_offset();
	defer cursor.iter.seek(pos)!!;

	(void)cursor.iter.next(null)!!; // The ZWJ

	while (try cp = cursor.iter.next(null))
	{
		CodepointClass c = classify(cp);
		if (c.ext_pict) return true;
		if (c.gbreak != EXTEND) break;
	}
	return false;
}

macro bool is_control_grapheme_break(UnicodeGraphemeBreak class)
{
	return class == CONTROL || class == CR || class == LF;
}

module unicode::grapheme @feat(TESTING);

import unicode::encoding;
import unicode::segment;
import std::io;
import std::collections::list;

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

		iter.iter.set_dir(BACKWARD);
		foreach_r (gr : grs)
		{
			test::eq(iter.next()!!, gr);
		}

		test::@error(iter.next(), NO_MORE_ELEMENT);

		// Seeking anywhere, including inside a cluster, gives the whole cluster
		foreach (gr : grs)
		{
			for (sz pos = gr.offset; pos < gr.offset + gr.length; pos++)
			{
				iter.iter.set_dir(FORWARD);
				iter.iter.seek(pos)!!;
				test::eq(iter.next()!!, gr);
				test::eq(iter.iter.current_offset(), gr.offset + gr.length);

				iter.iter.set_dir(BACKWARD);
				iter.iter.seek(pos + 1)!!;
				test::eq(iter.next()!!, gr);
				test::eq(iter.iter.current_offset(), gr.offset);
			}
		}

		cps.clear();
		grs.clear();
	}
}
