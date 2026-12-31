<* Common routines for text segmentation *>
module unicode::segment @feat(UNICODE_TEXT_SEGMENTATION);

$featdef NO_UNICODE_TEXT_SEGMENTATION;
$featdef UNICODE_TEXT_SEGMENTATION = !NO_UNICODE_TEXT_SEGMENTATION
	& UNICODE_PROPERTIES;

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
	sz length; // Length in units of the view defined units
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
	UnicodeView view;

	sz boundary;
	sz ri_offset;
	sz ri_count;
}

<*
 @param [&inout] view
*>
fn void UnicodeSegmentCursor.init(&self, UnicodeView view)
{
	self.view = view;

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
 Return the next segment in the given direction, relative to the current
 position.

 @return? UnicodeView.peek!
*>
fn UnicodeTextSegment? UnicodeSegmentCursor.next_segment(
	&self,
	UnicodeDirection dir
) @nodiscard
{
	UnicodeView view = self.view;
	UnicodeTextSegment seg;

	if (dir == FORWARD && view.current_offset() == self.boundary)
	{
		seg = read_segment(self)!;
		self.boundary = view.current_offset();
		return seg;
	}

	view.peek(dir)!;

	if (dir == BACKWARD) step_back(self)!;

	Char32 right = view.peek(FORWARD)!;
	State rules;

	while (true)
	{
		Char32 left;

		if (@try_catch(left, view.peek(BACKWARD), NO_MORE_ELEMENT)!)
		{
			// Hit start of text
			break;
		}
		if (!rules.joined(self, left, right)!)
		{
			break;
		}

		step_back(self)!;
		right = left;
	}

	seg = read_segment(self)!;

	// Going backwards ends at the start of the segment
	if (dir == BACKWARD) view.seek(seg.offset)!;

	self.boundary = view.current_offset();
	return seg;
}

<*
 Read from a boundary to the next one forwards.

 @param [&inout] cursor
*>
fn UnicodeTextSegment? read_segment(UnicodeSegmentCursor* cursor) @local
{
	UnicodeTextSegment seg = { .offset = cursor.view.current_offset() };
	State state;

	while (true)
	{
		Char32 cp;

		if (@try_catch(cp, cursor.view.peek(FORWARD), NO_MORE_ELEMENT)!)
		{
			if (seg.length == 0) return NO_MORE_ELEMENT~;

			// End of the text
			break;
		}

		if (!state.accept(cursor, cp, seg.length == 0)!) break;

		cursor.view.next(FORWARD)!;
		seg.length = cursor.view.current_offset() - seg.offset;
	}

	return seg;
}

<*
 The number of regional indicators before the position (backwards)

 @param [&inout] self
*>
fn sz? UnicodeSegmentCursor.count_ri_before(&self)
{
	sz pos = self.view.current_offset();

	if (pos == self.ri_offset) return self.ri_count;

	State rules;
	sz count = 0;

	defer self.view.seek(pos)!!;

	while (true)
	{
		Char32 cp;

		if (@try_catch(cp, self.view.next(BACKWARD), NO_MORE_ELEMENT)!) break;

		RiType class = rules.ri_class(cp);

		if (class == OTHER) break;
		if (class == INDICATOR) count++;

		if (self.view.current_offset() == self.ri_offset)
		{
			// The rest of the run has been counted already
			count += self.ri_count;
			break;
		}
	}

	self.ri_offset = pos;
	self.ri_count = count;
	return count;
}

<*
 Move backwards one codepoint

 @param [&inout] cursor
*>
fn void? step_back(UnicodeSegmentCursor* cursor) @local
{
	sz old    = cursor.view.current_offset();
	Char32 cp = cursor.view.next(BACKWARD)!;

	if (old != cursor.ri_offset) return;

	State rules;
	RiType class = rules.ri_class(cp);

	if (class == OTHER) return;

	cursor.ri_offset = cursor.view.current_offset();
	if (class == INDICATOR) cursor.ri_count--;
}

module unicode::segment @feat(TESTING & UNICODE_TEXT_SEGMENTATION);

import std::io;

fn sz? UnicodeTextSegment.to_format(&self, Formatter* fmt) @dynamic
{
	return fmt.printf("(%d + %d)", self.offset, self.length);
}
