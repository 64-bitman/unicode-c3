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
	sz boundary;

	sz ri_offset;
	sz ri_count;
}

fn void UnicodeGraphemeIterator.init(&self, UnicodeIterator iter)
{
	self.iter = iter;
	self.boundary = 0;
	self.ri_offset = 0;
	self.ri_count = 0;
}

<*
 Return the extended grapheme cluster (UAX#29) next to the current position, in
 the direction of the underlying iterator.

 FORWARD returns the cluster containing the codepoint after the position and
 moves to its end. BACKWARD returns the cluster containing the codepoint before
 the position and moves to its start. The whole cluster is returned even if the
 position is inside it, for example after a seek.

 The offset of the returned segment is always its start.

 @return? UnicodeIterator.peek!
*>
fn UnicodeTextSegment? UnicodeGraphemeIterator.next(&self) @nodiscard
{
	UnicodeDirection dir = self.iter.get_dir();
	defer self.iter.set_dir(dir);

	// Going forwards from a known boundary, there is no need to walk back.
	if (dir == FORWARD && self.iter.current_offset() == self.boundary)
	{
		UnicodeTextSegment next_gr = read_cluster(self)!;
		self.boundary = self.iter.current_offset();
		return next_gr;
	}

	// Fail without moving if there is nothing to read.
	Char32 cp = self.iter.peek(null)!;

	// Put the position just before the codepoint that the result must contain.
	if (dir == BACKWARD) step_back(self);

	// Walk back to the start of the cluster which contains that codepoint.
	self.iter.set_dir(FORWARD);
	CodepointClass right = classify(self.iter.peek(null)!!);

	self.iter.set_dir(BACKWARD);
	while (true)
	{
		Char32? prev_cp = self.iter.peek(null);
		// Start of the text, or invalid data, both are boundaries.
		if (catch prev_cp) break;

		CodepointClass left = classify(prev_cp);
		if (!joined(self, left, right)) break;

		step_back(self);
		right = left;
	}

	// Read that cluster forwards to find where it ends.
	self.iter.set_dir(FORWARD);
	UnicodeTextSegment gr = read_cluster(self)!!;

	// Going backwards, leave the position at the start of the cluster.
	if (dir == BACKWARD)
	{
		self.iter.set_dir(BACKWARD);
		while (self.iter.current_offset() > gr.offset)(void)self.iter.next(
			null
		)!!;
	}

	self.boundary = self.iter.current_offset();
	return gr;
}

<*
 Read from a cluster boundary to the next one. The underlying iterator must be
 set to "FORWARD".
*>
fn UnicodeTextSegment? read_cluster(UnicodeGraphemeIterator* iter) @local
{
	UnicodeTextSegment gr = { .offset = iter.iter.current_offset() };
	BreakState state;

	while (true)
	{
		Char32? next_cp = iter.iter.peek(null);

		if (catch err = next_cp)
		{
			if (gr.length == 0) return err~;
			// GB2
			break;
		}
		CodepointClass cur = classify(next_cp);

		// GB1
		if (gr.length > 0 && !state.joins(cur)) break;

		state.add(cur);
		(void)iter.iter.next(null); // Advance to next codepoint
		gr.length = iter.iter.current_offset() - gr.offset;
	}

	return gr;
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
		c.gbreak = get_bound_class(cp).grapheme;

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

// True if "cur" belongs to the same cluster as what came before it.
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

 @param [&inout] iter
*>
fn bool joined(
	UnicodeGraphemeIterator* iter,
	CodepointClass left,
	CodepointClass right
) @local
{
	BreakState state = { .prev = left.gbreak };

	if (right.iconj == CONSONANT) state.linked = has_linker_before(iter);

	if (left.gbreak == ZWJ && right.ext_pict)
	{
		state.emoji_zwj = has_pictograph_before_zwj(iter);
	}

	if (left.gbreak == REGIONAL_INDICATOR && right.gbreak == REGIONAL_INDICATOR)
	{
		// An odd number of them means that "right" completes a pair
		state.odd_ri = (count_ri_before(iter) & 1) == 1;
	}

	return state.joins(right);
}

<*
 GB9c: a linker, possibly followed by extending characters

 @param [&inout] iter
*>
fn bool has_linker_before(UnicodeGraphemeIterator* iter) @local
{
	sz pos = iter.iter.current_offset();
	defer return_to(iter, pos);

	while (try cp = iter.iter.next(null))
	{
		UnicodeIndicConjunctBreak iconj = classify(cp).iconj;
		if (iconj == LINKER) return true;
		if (iconj != EXTEND) break;
	}
	return false;
}

<*
 GB11: a pictograph, then extending characters, then the ZWJ before us

 @param [&inout] iter
*>
fn bool has_pictograph_before_zwj(UnicodeGraphemeIterator* iter) @local
{
	sz pos = iter.iter.current_offset();
	defer return_to(iter, pos);

	(void)iter.iter.next(null)!!; // The ZWJ

	while (try cp = iter.iter.next(null))
	{
		CodepointClass c = classify(cp);
		if (c.ext_pict) return true;
		if (c.gbreak != EXTEND) break;
	}
	return false;
}

<*
 GB12 & GB13: the number of regional indicators directly before the position
 .
 @param [&inout] iter
*>
fn sz count_ri_before(UnicodeGraphemeIterator* iter) @local
{
	sz pos = iter.iter.current_offset();
	if (pos == iter.ri_offset) return iter.ri_count;

	sz count = 0;
	while (try cp = iter.iter.next(null))
	{
		if (classify(cp).gbreak != REGIONAL_INDICATOR) break;
		count++;

		// The rest of the run has been counted already
		if (iter.iter.current_offset() == iter.ri_offset)
		{
			count += iter.ri_count;
			break;
		}
	}
	return_to(iter, pos);

	iter.ri_offset = pos;
	iter.ri_count = count;
	return count;
}

<*
 Move back one codepoint, keeping the regional indicator count up to date.
 .
 @param [&inout] iter
*>
fn void step_back(UnicodeGraphemeIterator* iter) @local
{
	sz old    = iter.iter.current_offset();
	Char32 cp = iter.iter.next(null)!!;

	if (old == iter.ri_offset && classify(cp).gbreak == REGIONAL_INDICATOR)
	{
		iter.ri_offset = iter.iter.current_offset();
		iter.ri_count--;
	}
}

<*
 Move forwards again after looking back.
 .
 @param [&inout] iter
*>
fn void return_to(UnicodeGraphemeIterator* iter, sz pos) @local
{
	iter.iter.set_dir(FORWARD);
	while (iter.iter.current_offset() < pos) iter.iter.next(null)!!;
	iter.iter.set_dir(BACKWARD);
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
