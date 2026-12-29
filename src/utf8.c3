<* Routines for UTF-8 *>
module unicode::utf8;

import unicode::encoding @public;
import std::io;

struct Utf8View (UnicodeView)
{
	UnicodeInvalidStrategy type;
	String str;
	sz offset;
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
 If iterator is of type "LOSSY", then a fault will never be raised.

 @require n != 0
 @return? conv::utf8_to_char32!, string::INVALID_UTF8, NO_MORE_ELEMENT
*>
fn Char32? Utf8View.next(&self, sz n) @dynamic
{
	sz prev_off = self.offset;

	// Restore the offset, because this method is also called by peek(), which
	// may be used as a test.
	defer catch self.offset = prev_off;

	if (n < 0)
	{
		while ((n++) < -1) prev(self)!;
		return prev(self)!;
	}

	while ((n--) > 1) next(self)!;
	return next(self)!;
}

<*
 Same as Utf8View.next(), but does not advance.

 @return? Utf8View.next!
*>
fn Char32? Utf8View.peek(&self, sz n) @dynamic
{
	sz prev_off = self.offset;
	Char32 cp   = self.next(n)!;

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

	// If type is "LOSSY", a text may begin with stray continuation bytes, take
	// one.
	sz start = fstart ?? (view.offset - 1);
	sz len   = view.offset - start;
	sz adv   = len;
	Char32 cp;

	if (view.type == ERROR)
	{
		cp = conv::utf8_to_char32(view.str[start:len], &adv)!;
		// The sequence must end exactly at the current position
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

struct Utf8Iterator (UnicodeIterator)
{
	UnicodeInvalidStrategy type;
	UnicodeDirection dir;
	String str;
	sz offset;
}

fn void Utf8Iterator.init(
	&self,
	String str,
	UnicodeInvalidStrategy type = ERROR
)
{
	self.type = type;
	self.str = str;
	self.offset = 0;
	self.dir = FORWARD;
}

<*
 Note that this will always reset the offset to zero, regardless of direction.
*>
fn void Utf8Iterator.reset(&self)
{
	self.offset = 0;
}

fn void Utf8Iterator.set_dir(&self, UnicodeDirection dir) @dynamic
{
	self.dir = dir;
}

fn UnicodeDirection Utf8Iterator.get_dir(&self) @dynamic
{
	return self.dir;
}

<*
 Return the next codepoint and advance to the next. If iterator is of type
 "LOSSY", then an fault will never be raised.

 @return? conv::utf8_to_char32!, string::INVALID_UTF8, NO_MORE_ELEMENT
*>
fn Char32? Utf8Iterator.next(&self) @dynamic
{
	if (self.dir == BACKWARD) return self.prev();

	Char32 cp;
	sz adv;

	if (self.offset == self.str.len) return NO_MORE_ELEMENT~;

	if (self.type == ERROR)
	{
		adv = self.str.len - self.offset;
		cp = conv::utf8_to_char32(self.str[self.offset..], &adv)!;
	}
	else
	{
		cp = decode_lossy(self.str[self.offset..], &adv);
	}
	self.offset += adv;

	return cp;
}

<*
 Same as Utf8Iterator.next(), but iterate backwards.

 @return? conv::utf8_to_char32!, string::INVALID_UTF8, NO_MORE_ELEMENT
*>
fn Char32? Utf8Iterator.prev(&self)
{
	if (self.offset == 0) return NO_MORE_ELEMENT~;

	sz? fstart = find_valid_offset(self.str, self.offset - 1);

	if (self.type == ERROR) if (catch err = fstart) return err~;

	// If type is "LOSSY", a text may begin with stray continuation bytes, take
	// one.
	sz start = fstart ?? (self.offset - 1);
	sz len   = self.offset - start;
	sz adv   = len;
	Char32 cp;

	if (self.type == ERROR)
	{
		cp = conv::utf8_to_char32(self.str[start:len], &adv)!;
		// The sequence must end exactly at the current position
		if (adv != len) return string::INVALID_UTF8~;
	}
	else
	{
		cp = decode_lossy(self.str[start:len], &adv);
		if (adv != len)
		{
			// The last byte is a stray continuation byte
			cp = UnicodeCodepoint.REPLACEMENT_CHAR;
			adv = 1;
		}
	}

	self.offset -= adv;
	return cp;
}

<*
 Same as Utf8Iterator.next(), but does not advance.

 @return? Utf8Iterator.next!
*>
fn Char32? Utf8Iterator.peek(&self) @dynamic
{
	sz prev_off = self.offset;
	Char32 cp   = self.next()!;

	self.offset = prev_off;
	return cp;
}

<*
 @require pos <= self.str.len
 @return? find_valid_offset!
*>
fn sz? Utf8Iterator.seek(&self, sz pos) @dynamic
{
	sz off = pos;
	if (pos < self.str.len)
	{
		sz? lead = find_valid_offset(self.str, pos);
		if (self.type == ERROR)
		{
			off = lead!;
		}
		else if (try start = lead)
		{
			// Stray continuation bytes are read one at a time, so only go back
			// if the sequence at "start" really covers "pos".
			sz len;
			(void)decode_lossy(self.str[start..], &len);
			if (start + len > pos) off = start;
		}
	}

	self.offset = off;

	return off;
}

<*
 @return "Offset in bytes"
*>
fn sz Utf8Iterator.current_offset(&self) @dynamic
{
	return self.offset;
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

	if (is_ascii(lead))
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
	return is_ascii(c) || (c >= 0xC2 && c <= 0xF4);
}

<*
 @require conv::is_cont(c)
*>
macro char read_continuation_byte(char c) @nodiscard
{
	return c & 0b0011_1111;
}

macro bool is_ascii(char c) @nodiscard
{
	return c < 0x80;
}

module unicode::utf8 @feat(TESTING);

fn void test_decode_lossy() @test
{
	for (Char32 cp = 0; cp < unicode::N_CODEPOINTS; cp++)
	{
		// Surrogates are not valid in UTF-8
		if (cp >= 0xD800 && cp <= 0xDFFF) continue;

		char[4] buf;
		sz len = conv::char32_to_utf8(cp, buf[..])!!;
		sz adv;

		test::eq(decode_lossy(buf[:len], &adv), cp);
		test::eq(adv, len);
	}
}

fn void test_decode_lossy_invalid() @test
{
	// Example from the Unicode standard, section 3.9
	char[] input      = x"61 F1 80 80 E1 80 C2 62 80 63 80 BF 64";
	Char32[] expected = {
		0x61, 0xFFFD, 0xFFFD, 0xFFFD, 0x62, 0xFFFD, 0x63, 0xFFFD, 0xFFFD, 0x64
	};

	sz pos;
	foreach (cp : expected)
	{
		sz adv;
		test::eq(decode_lossy(input[pos..], &adv), cp);
		pos += adv;
	}
	test::eq(pos, input.len);
}

fn void test_find_valid_offset() @test
{
	String str = "\u1023 \u1033";

	test::eq(find_valid_offset(str, 6)!!, 4);
	test::eq(find_valid_offset(str, 2)!!, 0);
}

fn void test_iterator() @test
{
	Utf8Iterator iter;

	iter.init("\u1023 \u4032");

	test::eq(iter.next()!!, (Char32)0x1023);
	test::eq(iter.next()!!, ' ');
	test::eq(iter.next()!!, (Char32)0x4032);
	test::@error(iter.next(), NO_MORE_ELEMENT);

	test::eq(iter.prev()!!, (Char32)0x4032);
	test::eq(iter.prev()!!, ' ');
	test::eq(iter.prev()!!, (Char32)0x1023);
	test::@error(iter.prev(), NO_MORE_ELEMENT);

	iter.seek(0)!!;
	test::eq(iter.peek()!!, (Char32)0x1023);
}

fn void test_prev_invalid() @test
{
	Utf8Iterator iter;

	// A stray continuation byte after ASCII is an error backwards too
	iter.init("a\x80");
	iter.seek(2)!!;
	test::@error(iter.prev(), string::INVALID_UTF8);

	// Leading stray continuation bytes in LOSSY mode
	iter.init("\x80\x80", type: LOSSY);
	iter.seek(2)!!;
	test::eq(iter.prev()!!, (Char32)0xFFFD);
	test::eq(iter.prev()!!, (Char32)0xFFFD);
	test::@error(iter.prev(), NO_MORE_ELEMENT);
}

fn void test_seek_lossy() @test
{
	Utf8Iterator iter;

	// Stray continuation bytes, at the start and after ASCII
	iter.init("\x80a\x80", type: LOSSY);
	test::eq(iter.seek(0)!!, 0);
	test::eq(iter.seek(2)!!, 2);
	test::eq(iter.seek(3)!!, 3);
}
