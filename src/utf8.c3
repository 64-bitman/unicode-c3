<* Routines for UTF-8 *>
module unicode::utf8;

import unicode::encoding @public;
import std::io;

struct Utf8View (UnicodeView)
{
	UnicodeInvalidStrategy type;
	String str;
	sz offset;
	bitstruct ascii : char
	{
		bool calculated : 0;
		bool yes : 1;
	}
}

fn void Utf8View.init(&self, String str, UnicodeInvalidStrategy type = ERROR)
{
	self.type = type;
	self.str = str;
	self.offset = 0;
}

fn void Utf8View.reset(&self)
{
	self.offset = 0;
}

<*
 If view is of type "LOSSY", then only NO_MORE_ELEMENT can be raised.

 @return? conv::utf8_to_char32!, string::INVALID_UTF8, NO_MORE_ELEMENT
*>
fn Char32? Utf8View.next(&self, UnicodeDirection dir) @dynamic
{
	return dir == FORWARD ? next(self) : prev(self);
}

fn Char32? Utf8View.process(&self) @dynamic
{
	return self.next(FORWARD);
}

<*
 Same as Utf8View.next(), but does not advance.

 @return? Utf8View.next!
*>
fn Char32? Utf8View.peek(&self, UnicodeDirection dir) @dynamic
{
	sz prev_off = self.offset;
	Char32 cp   = self.next(dir)!;

	self.offset = prev_off;
	return cp;
}

<*
 @ensure return >= 0
 @return "Offset in bytes"
*>
fn sz Utf8View.current_offset(&self) @dynamic
{
	return self.offset;
}

<*
 If idx is in the middle of a character, seek to the start of that character.

 @param idx : "Offset in bytes"
 @require idx >= 0
 @return? NO_MORE_ELEMENT
*>
fn void? Utf8View.seek(&self, sz idx) @dynamic
{
	if (idx > self.str.len) return NO_MORE_ELEMENT~;

	if (idx < self.str.len)
	{
		sz start = find_valid_offset(self.str, idx) ?? idx;
		sz adv;
		(void)decode_lossy(self.str[start..], &adv);

		if (start + adv > idx) idx = start;
	}
	self.offset = idx;
}

fn bool Utf8View.is_ascii(&self) @dynamic
{
	if (self.ascii.calculated) return self.ascii.yes;

	char acc = 0;

	foreach (c : self.str)
	{
		acc |= c;
	}

	self.ascii.calculated = true;
	self.ascii.yes = (acc & 0x80) == 0;

	return self.ascii.yes;
}

<*
 @param [&inout] view
 @return? conv::utf8_to_char32!, NO_MORE_ELEMENT
*>
fn Char32? next(Utf8View* view) @local
{
	Char32 cp;
	sz adv;

	if (view.offset == view.str.len) return NO_MORE_ELEMENT~;

	if (view.type == ERROR)
	{
		adv = view.str.len - view.offset;
		cp = conv::utf8_to_char32(view.str[view.offset..], &adv)!;
	}
	else
	{
		cp = decode_lossy(view.str[view.offset..], &adv);
	}
	view.offset += adv;

	return cp;
}

<*
 @param [&inout] view
 @return? conv::utf8_to_char32!, string::INVALID_UTF8, NO_MORE_ELEMENT
*>
fn Char32? prev(Utf8View* view) @local
{
	if (view.offset == 0) return NO_MORE_ELEMENT~;

	sz? fstart = find_valid_offset(view.str, view.offset - 1);

	if (view.type == ERROR) if (catch err = fstart) return err~;

	sz start = fstart ?? (view.offset - 1);
	sz len   = view.offset - start;
	sz adv   = len;
	Char32 cp;

	if (view.type == ERROR)
	{
		cp = conv::utf8_to_char32(view.str[start:len], &adv)!;
		// The sequence must end at the current position
		if (adv != len) return string::INVALID_UTF8~;
	}
	else
	{
		cp = decode_lossy(view.str[start:len], &adv);
		if (adv != len)
		{
			// The last byte is a stray continuation byte
			cp = UnicodeCodepoint.REPLACEMENT_CHAR;
			adv = 1;
		}
	}

	view.offset -= adv;
	return cp;
}

<*
 Decode the UTF-8 data into a codepoint. If invalid UTF-8 is found, then
 U+FFFD is returned, using the "maximal subpart" algorithm.

 @param p : "Slice to read from, must not be empty"
 @param [&inout] adv : "Set to number of bytes consumed"
 @require p.len > 0
 @return "Decoded codepoint"
*>
fn Char32 decode_lossy(char[] p, sz* adv) @nodiscard
{
	char lead = p[0];

	if ((lead & 0x80) == 0)
	{
		// ASCII fast path
		*adv = 1;
		return lead;
	}

	sz n;           // Total length of the sequence
	Char32 cp;      // Bits collected so far
	char lo = 0x80; // Allowed range for the next byte
	char hi = 0xBF;

	switch (lead)
	{
		case 0b1100_0010..0b1101_1111:
			n = 2;
			cp = lead & 0b0001_1111;
		case 0b1110_0000..0b1110_1111:
			n = 3;
			cp = lead & 0b0000_1111;
			if (lead == 0xE0) lo = 0xA0; // Reject overlong forms
			if (lead == 0xED) hi = 0x9F; // Reject surrogates
		case 0b1111_0000..0b1111_0100:
			n = 4;
			cp = lead & 0b0000_0111;
			if (lead == 0xF0) lo = 0x90;
			if (lead == 0xF4) hi = 0x8F; // Reject values above U+10FFFF
		default:
			// Continuation byte, or a byte that never appears in UTF-8
			*adv = 1;
			return UnicodeCodepoint.REPLACEMENT_CHAR;
	}

	for (sz i = 1; i < n; i++)
	{
		if (i >= p.len || p[i] < lo || p[i] > hi)
		{
			// Consume only the valid bytes, not the bad one
			*adv = i;
			return UnicodeCodepoint.REPLACEMENT_CHAR;
		}
		cp = cp << 6 | (read_continuation_byte(p[i]));

		// Only the second byte has a special range
		lo = 0x80;
		hi = 0xBF;
	}

	*adv = n;
	return cp;
}

<*
 Given an offset into the char slice, walk back until a valid UTF-8 leading
 byte is reached, and return the offset to it.

 @require offset >= 0 && offset < p.len
 @return? string::INVALID_UTF8
*>
fn sz? find_valid_offset(char[] p, sz offset) @nodiscard
{
	for (sz i = offset; i >= 0 && i > offset - 4; i--)
	{
		if (is_lead(p[i])) return i;
	}
	return string::INVALID_UTF8~;
}

macro bool is_lead(char c) @nodiscard
{
	// ASCII, or the first byte of a 2 to 4 byte sequence
	return (c & 0x80) == 0 || (c >= 0xC2 && c <= 0xF4);
}

<*
 @require conv::is_cont(c)
*>
macro char read_continuation_byte(char c) @nodiscard
{
	return c & 0b0011_1111;
}

module unicode::utf8 @feat(TESTING);

import unicode::encoding;

// A = 1 byte, é = 2 bytes, € = 3 bytes, 😀 = 4 bytes
const String SAMPLE @local = "A\u00E9\u20AC\U0001F600";

fn void test_next_forward() @test
{
	Utf8View iter;
	iter.init(SAMPLE);

	test::eq(iter.next(FORWARD)!!, (Char32)'A');
	test::eq(iter.current_offset(), 1);
	test::eq(iter.next(FORWARD)!!, (Char32)0x00E9);
	test::eq(iter.current_offset(), 3);
	test::eq(iter.next(FORWARD)!!, (Char32)0x20AC);
	test::eq(iter.current_offset(), 6);
	test::eq(iter.next(FORWARD)!!, (Char32)0x1F600);
	test::eq(iter.current_offset(), 10);
	test::@error(iter.next(FORWARD), NO_MORE_ELEMENT);

	iter.reset();
	test::eq(iter.current_offset(), 0);
}

fn void test_next_backward() @test
{
	Utf8View iter;
	iter.init(SAMPLE);
	iter.seek(SAMPLE.len)!!;

	test::eq(iter.next(BACKWARD)!!, (Char32)0x1F600);
	test::eq(iter.next(BACKWARD)!!, (Char32)0x20AC);
	test::eq(iter.next(BACKWARD)!!, (Char32)0x00E9);
	test::eq(iter.next(BACKWARD)!!, (Char32)'A');
	test::eq(iter.current_offset(), 0);
	test::@error(iter.next(BACKWARD), NO_MORE_ELEMENT);
}

fn void test_failed_next_keeps_offset() @test
{
	Utf8View iter;
	iter.init("ab");

	test::@error(iter.next(BACKWARD), NO_MORE_ELEMENT);
	test::eq(iter.current_offset(), 0);

	iter.seek(2)!!;
	test::@error(iter.next(FORWARD), NO_MORE_ELEMENT);
	test::eq(iter.current_offset(), 2);
}

fn void test_peek() @test
{
	Utf8View iter;
	iter.init(SAMPLE);

	test::eq(iter.peek(FORWARD)!!, (Char32)'A');
	test::eq(iter.current_offset(), 0);

	(void)iter.next(FORWARD)!!;
	test::eq(iter.peek(FORWARD)!!, (Char32)0x00E9);
	test::eq(iter.peek(BACKWARD)!!, (Char32)'A');
	test::eq(iter.current_offset(), 1);

	iter.seek(SAMPLE.len)!!;
	test::@error(iter.peek(FORWARD), NO_MORE_ELEMENT);
	test::eq(iter.current_offset(), SAMPLE.len);
}

fn void test_seek() @test
{
	Utf8View iter;
	iter.init(SAMPLE);

	iter.seek(3)!!;
	test::eq(iter.next(FORWARD)!!, (Char32)0x20AC);
	iter.seek(3)!!;
	test::eq(iter.next(BACKWARD)!!, (Char32)0x00E9);

	iter.seek(2)!!;
	test::eq(iter.next(FORWARD)!!, (Char32)0x00E9);

	test::@error(iter.seek(SAMPLE.len + 1), NO_MORE_ELEMENT);
	test::eq(iter.current_offset(), 3);
}

fn void test_invalid_error_mode() @test
{
	// Lone continuation byte
	Utf8View iter;
	iter.init("A\x80");
	(void)iter.next(FORWARD)!!;
	test::@error(iter.next(FORWARD), string::INVALID_UTF8);
	test::eq(iter.current_offset(), 1);

	// Truncated 3 byte sequence
	Utf8View iter_short;
	iter_short.init("\xE2\x82");
	test::@error(iter_short.next(FORWARD), string::INVALID_UTF8);
	test::eq(iter_short.current_offset(), 0);
}

fn void test_invalid_lossy_mode() @test
{
	Utf8View iter;
	iter.init("A\x80B", LOSSY);

	test::eq(iter.next(FORWARD)!!, (Char32)'A');
	test::eq(iter.next(FORWARD)!!, (Char32)0xFFFD);
	test::eq(iter.next(FORWARD)!!, (Char32)'B');

	test::eq(iter.next(BACKWARD)!!, (Char32)'B');
	test::eq(iter.next(BACKWARD)!!, (Char32)0xFFFD);
	test::eq(iter.next(BACKWARD)!!, (Char32)'A');
}

fn void test_decode_lossy() @test
{
	test::@check(check_lossy("A", 'A', 1));
	test::@check(check_lossy("\u20AC", 0x20AC, 3));
	test::@check(check_lossy("\U0010FFFF", 0x10FFFF, 4));

	// Truncated: consume only the valid bytes
	test::@check(check_lossy("\xE2\x82", 0xFFFD, 2));
	test::@check(check_lossy("\xE2\x82A", 0xFFFD, 2));

	// Overlong, surrogate, too large, never valid
	test::@check(check_lossy("\xC0\xAF", 0xFFFD, 1));
	test::@check(check_lossy("\xE0\x80\x80", 0xFFFD, 1));
	test::@check(check_lossy("\xED\xA0\x80", 0xFFFD, 1));
	test::@check(check_lossy("\xF4\x90\x80\x80", 0xFFFD, 1));
	test::@check(check_lossy("\xFF", 0xFFFD, 1));
}

fn void test_find_valid_offset() @test
{
	char[] p = (char[])"A\u20AC";
	test::eq(find_valid_offset(p, 0)!!, 0);
	test::eq(find_valid_offset(p, 1)!!, 1);
	test::eq(find_valid_offset(p, 3)!!, 1);

	char[] stray = (char[])"\x80\x80";
	test::@error(find_valid_offset(stray, 1), string::INVALID_UTF8);
}

macro bool check_lossy(String str, Char32 want, sz want_adv) @local
{
	sz adv;
	Char32 cp = decode_lossy((char[])str, &adv);
	return cp == want && adv == want_adv;
}
