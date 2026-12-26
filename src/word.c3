<* Routines for handling word boundaries *>
module unicode::word @feat(UNICODE_TEXT_SEGMENTATION);

import unicode::encoding;
import unicode::utf8;
import unicode::property;
import unicode::segment @public;

typedef Utf8WordIterator = inline Utf8SegmentIterator{UnicodeWordIterator, Utf8Iterator, String};
typedef UnicodeCodepointWordIterator = inline Utf8SegmentIterator{UnicodeWordIterator, UnicodeCodepointIterator, Char32[]};

alias UnicodeWordCursor @local = UnicodeSegmentCursor{BreakState};
alias WordRiType @local = RiType{BreakState};

struct UnicodeWordIterator
{
	inline UnicodeWordCursor cursor;
}

<*
 Return the segment between two word boundaries next to the current position,
 in the direction of the underlying iterator. Every codepoint belongs to a
 segment.

 @return? UnicodeIterator.peek!
*>
fn UnicodeTextSegment? UnicodeWordIterator.next(&self) @nodiscard
{
	return segment::next_segment{BreakState}(&self.cursor);
}

struct CodepointClass @local
{
	UnicodeWordBreak wbreak;
	bool ext_pict;
}

fn CodepointClass classify(Char32 cp) @local
{
	CodepointClass c = { .wbreak = OTHER };

	// Surrogates and noncharacters can occur in text, but the lookups do not
	// accept them. All of them have the default properties.
	if (unicode::codepoint_is_valid(cp))
	{
		c.wbreak = segment::get_bound_class(cp).word;
		c.ext_pict = property::get_properties(cp).emoji_extended_pictographic;
	}

	return c;
}

<*
 What is known about the text before a position. WB4 makes the later rules skip
 Extend, Format and ZWJ, so "last" and "before_last" never hold those.
*>
struct BreakState @local
{
	UnicodeWordBreak prev; // Directly before the position, for WB3 - WB3d
	UnicodeWordBreak last;
	UnicodeWordBreak before_last;
	bool odd_ri; // WB15 & WB16
}

<* WB1 *>
fn bool BreakState.accept(
	&self,
	UnicodeWordCursor* cursor,
	Char32 cp,
	bool first
)
{
	CodepointClass cur = classify(cp);
	if (!first)
	{
		// Only WB6, WB7b and WB12 look past the current codepoint
		UnicodeWordBreak after = OTHER;
		if (is_mid(cur.wbreak)) after = significant_after(cursor);

		if (!self.joins(cur, after)) return false;
	}

	self.add(cur);
	return true;
}

fn WordRiType BreakState.ri_class(&self, Char32 cp)
{
	UnicodeWordBreak wbreak = classify(cp).wbreak;
	if (wbreak == REGIONAL_INDICATOR) return INDICATOR;
	return is_ignorable(wbreak) ? RiType.SKIPPED : RiType.OTHER;
}

<*
 True if "cur" belongs to the same segment as what came before it.

 @param after : "Class of the next codepoint after cur, skipping as WB4 does"
*>
fn bool BreakState.joins(&self, CodepointClass cur, UnicodeWordBreak after)
{
	UnicodeWordBreak prev   = self.prev;
	UnicodeWordBreak last   = self.last;
	UnicodeWordBreak before = self.before_last;
	UnicodeWordBreak next   = cur.wbreak;

	switch
	{
		case prev == CR && next == LF: // WB3
			return true;
		case is_newline(prev): // WB3a
		case is_newline(next): // WB3b
			return false;
		case prev == ZWJ && cur.ext_pict: // WB3c
			return true;
		case prev == WSEGSPACE && next == WSEGSPACE: // WB3d
			return true;
		case is_ignorable(next): // WB4
			return true;
		case is_ah_letter(last) && is_ah_letter(next): // WB5
			return true;
		case is_ah_letter(
			last
		) && is_mid_letter(next) && is_ah_letter(after): // WB6
			return true;
		case is_ah_letter(
			before
		) && is_mid_letter(last) && is_ah_letter(next): // WB7
			return true;
		case last == HEBREW_LETTER && next == SINGLE_QUOTE: // WB7a
			return true;
		case last == HEBREW_LETTER && next == DOUBLE_QUOTE
			&& after == HEBREW_LETTER: // WB7b
			return true;
		case before == HEBREW_LETTER && last == DOUBLE_QUOTE
			&& next == HEBREW_LETTER: // WB7c
			return true;
		case last == NUMERIC && next == NUMERIC: // WB8
			return true;
		case is_ah_letter(last) && next == NUMERIC: // WB9
			return true;
		case last == NUMERIC && is_ah_letter(next): // WB10
			return true;
		case before == NUMERIC && is_mid_num(last) && next == NUMERIC: // WB11
			return true;
		case last == NUMERIC && is_mid_num(next) && after == NUMERIC: // WB12
			return true;
		case last == KATAKANA && next == KATAKANA: // WB13
			return true;
		case next == EXTENDNUMLET && (is_ah_letter(
			last
		) || last == NUMERIC || last == KATAKANA
			|| last == EXTENDNUMLET): // WB13a
			return true;
		case last == EXTENDNUMLET && (is_ah_letter(
			next
		) || next == NUMERIC || next == KATAKANA): // WB13b
			return true;
		case self.odd_ri && next == REGIONAL_INDICATOR: // WB15 & WB16
			return true;
		default: // WB999
			return false;
	}
}

fn void BreakState.add(&self, CodepointClass cur)
{
	self.prev = cur.wbreak;

	// WB4
	if (is_ignorable(cur.wbreak)) return;

	self.before_last = self.last;
	self.last = cur.wbreak;
	self.odd_ri = cur.wbreak == REGIONAL_INDICATOR && !self.odd_ri;
}

<*
 True if there is no boundary between "left" and "right", where the position is
 between the two. This looks around only as far as the rules require.

 @param [&inout] cursor
*>
fn bool BreakState.joined(
	&self,
	UnicodeWordCursor* cursor,
	Char32 left_cp,
	Char32 right_cp
)
{
	CodepointClass left  = classify(left_cp);
	CodepointClass right = classify(right_cp);
	*self = { .prev = left.wbreak };

	// WB3 - WB4 only need the two neighbours. Not looking further in that case
	// also means that a long run of ignored codepoints is only scanned once.
	if (is_ignorable(right.wbreak) || is_newline(right.wbreak))
	{
		return self.joins(right, OTHER);
	}

	sz pos = cursor.iter.current_offset();
	self.last = significant_before(cursor);
	if (is_mid(self.last)) self.before_last = significant_before(cursor);
	cursor.iter.seek(pos)!!;

	if (self.last == REGIONAL_INDICATOR && right.wbreak == REGIONAL_INDICATOR)
	{
		// An odd number of them means that "right" completes a pair
		sz count = segment::count_ri_before{BreakState}(cursor);
		self.odd_ri = (count & 1) == 1;
	}

	UnicodeWordBreak after = OTHER;
	if (is_mid(right.wbreak)) after = significant_after(cursor);

	return self.joins(right, after);
}

<*
 Read backwards to the previous codepoint that WB4 does not skip. The underlying
 iterator must be set to "BACKWARD", and is left moved.

 @param [&inout] cursor
*>
fn UnicodeWordBreak significant_before(UnicodeWordCursor* cursor) @local
{
	while (try cp = cursor.iter.next(null))
	{
		UnicodeWordBreak wbreak = classify(cp).wbreak;
		if (!is_ignorable(wbreak)) return wbreak;
	}
	return OTHER;
}

<*
 The class of the first codepoint that WB4 does not skip, after the one which
 follows the position. The position and direction are not changed.

 @param [&inout] cursor
*>
fn UnicodeWordBreak significant_after(UnicodeWordCursor* cursor) @local
{
	UnicodeDirection dir = cursor.iter.get_dir();
	sz pos               = cursor.iter.current_offset();
	defer
	{
		cursor.iter.seek(pos)!!;
		cursor.iter.set_dir(dir);
	}

	cursor.iter.set_dir(FORWARD);
	(void)cursor.iter.next(null)!!; // The codepoint being decided on

	while (try cp = cursor.iter.next(null))
	{
		UnicodeWordBreak wbreak = classify(cp).wbreak;
		if (!is_ignorable(wbreak)) return wbreak;
	}
	return OTHER;
}

macro bool is_newline(UnicodeWordBreak class) @local
{
	return class == CR || class == LF || class == NEWLINE;
}

<* Skipped by WB4 *>
macro bool is_ignorable(UnicodeWordBreak class) @local
{
	return class == EXTEND || class == FORMAT || class == ZWJ;
}

macro bool is_ah_letter(UnicodeWordBreak class) @local
{
	return class == ALETTER || class == HEBREW_LETTER;
}

<* MidLetter | MidNumLetQ *>
macro bool is_mid_letter(UnicodeWordBreak class) @local
{
	return class == MIDLETTER || class == MIDNUMLET || class == SINGLE_QUOTE;
}

<* MidNum | MidNumLetQ *>
macro bool is_mid_num(UnicodeWordBreak class) @local
{
	return class == MIDNUM || class == MIDNUMLET || class == SINGLE_QUOTE;
}

<* Any class which can be in the middle of WB6 - WB7c, WB11 or WB12 *>
macro bool is_mid(UnicodeWordBreak class) @local
{
	return is_mid_letter(class) || is_mid_num(class) || class == DOUBLE_QUOTE;
}

module unicode::word @feat(TESTING);

import unicode::encoding;
import unicode::segment;
import std::io;
import std::collections::list;

fn void test_iterator() @test => @pool()
{
	File fp = file::open(
		$$PROJECT_PATH +++ "/data/ucd/auxiliary/WordBreakTest.txt",
		"r"
	)!!;

	List{Char32} cps;
	List{UnicodeTextSegment} words;

	cps.init(tmem);
	words.init(tmem);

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
					UnicodeTextSegment word = {
						.offset = start, .length = cps.len() - start
					};
					words.push(word);
					start = cps.len();
				}
			}
			else if (f != "×")
			{
				cps.push(f.to_uint(base: 16)!!);
			}
		}

		UnicodeCodepointWordIterator iter;

		iter.init(cps.array_view());

		foreach (word : words)
		{
			test::eq(iter.next()!!, word);
		}

		test::@error(iter.next(), NO_MORE_ELEMENT);

		iter.iter.set_dir(BACKWARD);
		foreach_r (word : words)
		{
			test::eq(iter.next()!!, word);
		}

		test::@error(iter.next(), NO_MORE_ELEMENT);

		// Seeking anywhere, including inside a segment, gives the whole segment.
		// A fresh iterator has no cached count to rely on.
		foreach (word : words)
		{
			for (sz pos = word.offset; pos < word.offset + word.length; pos++)
			{
				iter.init(cps.array_view());
				iter.iter.seek(pos)!!;
				test::eq(iter.next()!!, word);
				test::eq(iter.iter.current_offset(), word.offset + word.length);

				iter.iter.set_dir(BACKWARD);
				iter.iter.seek(pos + 1)!!;
				test::eq(iter.next()!!, word);
				test::eq(iter.iter.current_offset(), word.offset);
			}
		}

		cps.clear();
		words.clear();
	}
}
