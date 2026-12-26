module unicode::segment @feat(UNICODE_TEXT_SEGMENTATION);

$featdef NO_UNICODE_TEXT_SEGMENTATION;
$featdef UNICODE_TEXT_SEGMENTATION = !NO_UNICODE_TEXT_SEGMENTATION
	& !NO_UNICODE_PROPERTIES;

import unicode::encoding;
import unicode::utf8;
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

const UnicodeBoundClass DEFAULT_BOUND_CLASS @local = {
	.grapheme = OTHER, .word = OTHER, .sentence = OTHER
};

<*
 Return the bound class of the codepoint.

 @require unicode::codepoint_is_valid(codepoint)
*>
fn UnicodeBoundClass get_bound_class(Char32 codepoint) @nodiscard
{
	return data::@get_value("BOUND_CLASSES", codepoint) ?? DEFAULT_BOUND_CLASS;
}

fn bool UnicodeTextSegment.equals(self, UnicodeTextSegment other) @operator(==)
{
	return self.length == other.length && self.offset == other.offset;
}

struct Utf8SegmentIterator <Type, IterType, ElementType>
{
	inline Type giter;
	IterType iter;
}

fn void Utf8SegmentIterator.init(
	&self,
	ElementType elements,
	UnicodeInvalidStrategy type = ERROR
)
{
	$if ElementType == Char32[]:
		self.iter.init(elements);
	$else
		self.iter.init(elements, type: type);
	$endif
	self.giter.init(&self.iter);
}

struct UnicodeCodepointSegmentIterator <Type, IterType>
{
	inline Type giter;
	IterType iter;
}

fn void UnicodeCodepointSegmentIterator.init(&self, Char32[] codepoints)
{
	self.iter.init(codepoints);
	self.giter.init(&self.iter);
}

module unicode::segment <State> @private @feat(UNICODE_TEXT_SEGMENTATION);

import unicode::encoding;

enum RiType : char
{
	OTHER,     // Ends a run of regional indicators
	INDICATOR, // Is one
	SKIPPED    // Ignored by the rules, the run goes on
}

struct UnicodeSegmentCursor
{
	UnicodeIterator iter;
	sz boundary;

	sz ri_offset;
	sz ri_count;
}

fn void UnicodeSegmentCursor.init(&self, UnicodeIterator iter)
{
	self.iter = iter;
	self.boundary = 0;
	self.ri_offset = 0;
	self.ri_count = 0;
}

fn void UnicodeSegmentCursor.reset(&self)
{
	self.boundary = 0;
	self.ri_offset = 0;
	self.ri_count = 0;
}

<*
 Return the segment next to the current position, in the direction of the
 underlying iterator. FORWARD returns the segment containing the codepoint after
 the position and moves to its end. BACKWARD returns the segment containing the
 codepoint before the position and moves to its start. The whole segment is
 returned even if the position is inside it.

 @param [&inout] cursor
 @return? UnicodeIterator.peek!
*>
fn UnicodeTextSegment? next_segment(UnicodeSegmentCursor* cursor) @nodiscard
{
	UnicodeIterator iter = cursor.iter;
	UnicodeDirection dir = iter.get_dir();
	defer iter.set_dir(dir);

	// Going forwards from a known boundary, there is no need to walk back.
	if (dir == FORWARD && iter.current_offset() == cursor.boundary)
	{
		UnicodeTextSegment next_seg = read_segment(cursor)!;
		cursor.boundary = iter.current_offset();
		return next_seg;
	}

	// Fail without moving if there is nothing to read.
	Char32 cp = iter.peek(null)!;

	// Put the position just before the codepoint that the result must contain.
	if (dir == BACKWARD) step_back(cursor);

	// Walk back to the start of the segment which contains that codepoint.
	iter.set_dir(FORWARD);
	Char32 right = iter.peek(null)!!;

	State rules;
	iter.set_dir(BACKWARD);
	while (true)
	{
		Char32? left = iter.peek(null);
		// Start of the text, or invalid data, both are boundaries.
		if (catch left) break;
		if (!rules.joined(cursor, left, right)) break;

		step_back(cursor);
		right = left;
	}

	// Read that segment forwards to find where it ends.
	iter.set_dir(FORWARD);
	UnicodeTextSegment seg = read_segment(cursor)!!;

	// Going backwards, leave the position at the start of the segment.
	if (dir == BACKWARD) iter.seek(seg.offset)!!;

	cursor.boundary = iter.current_offset();
	return seg;
}

<*
 Read from a boundary to the next one. The underlying iterator must be set to
 "FORWARD".

 @param [&inout] cursor
*>
fn UnicodeTextSegment? read_segment(UnicodeSegmentCursor* cursor) @local
{
	UnicodeTextSegment seg = { .offset = cursor.iter.current_offset() };
	State state;

	while (true)
	{
		Char32? cp = cursor.iter.peek(null);

		if (catch err = cp)
		{
			if (seg.length == 0) return err~;
			// End of the text
			break;
		}

		if (!state.accept(cursor, cp, seg.length == 0)) break;

		(void)cursor.iter.next(null); // Advance to next codepoint
		seg.length = cursor.iter.current_offset() - seg.offset;
	}

	return seg;
}

<*
 The number of regional indicators before the position. The underlying iterator
 must be set to "BACKWARD". The position is not changed.

 @param [&inout] cursor
*>
fn sz count_ri_before(UnicodeSegmentCursor* cursor)
{
	sz pos = cursor.iter.current_offset();
	if (pos == cursor.ri_offset) return cursor.ri_count;

	State rules;
	sz count = 0;
	while (try cp = cursor.iter.next(null))
	{
		RiType class = rules.ri_class(cp);
		if (class == OTHER) break;
		if (class == INDICATOR) count++;

		// The rest of the run has been counted already
		if (cursor.iter.current_offset() == cursor.ri_offset)
		{
			count += cursor.ri_count;
			break;
		}
	}
	cursor.iter.seek(pos)!!;

	cursor.ri_offset = pos;
	cursor.ri_count = count;
	return count;
}

<*
 Move back one codepoint, keeping the regional indicator count up to date.

 @param [&inout] cursor
*>
fn void step_back(UnicodeSegmentCursor* cursor) @local
{
	sz old    = cursor.iter.current_offset();
	Char32 cp = cursor.iter.next(null)!!;

	if (old != cursor.ri_offset) return;

	State rules;
	RiType class = rules.ri_class(cp);
	if (class == OTHER) return;

	cursor.ri_offset = cursor.iter.current_offset();
	if (class == INDICATOR) cursor.ri_count--;
}

module unicode::segment @feat(TESTING);

import std::io;

fn sz? UnicodeTextSegment.to_format(&self, Formatter* fmt) @dynamic
{
	return fmt.printf("(%d + %d)", self.offset, self.length);
}
