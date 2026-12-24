<* Routines for UTF-8 *>
module unicode::utf8;

import unicode::encoding;
import std::io;

struct Utf8Iterator (UnicodeIterator)
{
	UnicodeInvalidStrategy type;
	String str;
	sz offset;
}

fn void Utf8Iterator.init(
	&self,
	String str,
	UnicodeInvalidStrategy type = FAULT
)
{
	self.type = type;
	self.str = str;
	self.offset = 0;
}

fn void Utf8Iterator.reset(&self)
{
	self.offset = 0;
}

fn Char32 Utf8Iterator.next(&self) @dynamic
{
	return 0;
}

fn Char32 Utf8Iterator.peek(&self) @dynamic
{
	return 0;
}

fn sz Utf8Iterator.total_len(&self) @dynamic
{
	return 0;
}

fn sz Utf8Iterator.current_offset(&self) @dynamic
{
	return 0;
}

macro bool is_continuation_byte(char c)
{
	return (c >> 6) == 0b10;
}

<*
 @require is_continuation_byte(c)
*>
macro char read_continuation_byte(char c)
{
	return c & 0b0011_1111;
}

<*
 Decode the UTF-8 data into a codepoint. If invalid UTF-8 is found, then the
 Maximal subpart algorithim is used with U+FFFD

 @param p : "Slice to read from, must not be empty"
 @param [&inout] adv : "Set to number of bytes consumed"
 @require p.len > 0
 @return "Decoded codepoint"
*>
fn Char32 decode_lossy(char[] p, sz* adv)
{
	Char32 cp;

	if (p[0] < 0x80)
	{
		// ASCII fast path
		*adv = 1;
		return p[0];
	}

	switch (p[0] >> 3)
	{
		case 0b11000..0b11011:
			if (p.len < 2) break;
			cp = (p[0] & 0b0001_1111) << 6;

			if (!is_continuation_byte(p[1])) break;
			cp |= read_continuation_byte(p[1]);

			*adv = 2;
		case 0b11100..0b11101:
			if (p.len < 3) break;
			cp = (p[0] & 0b0000_1111) << 12;

			if (!is_continuation_byte(p[1])) break;
			cp |= read_continuation_byte(p[1]) << 6;

			if (!is_continuation_byte(p[2])) break;
			cp |= read_continuation_byte(p[2]);

			*adv = 3;
		case 0b11110:
			if (p.len < 4) break;
			cp = (p[0] & 0b0000_0111) << 18;

			if (!is_continuation_byte(p[1])) break;
			cp |= read_continuation_byte(p[1]) << 12;

			if (!is_continuation_byte(p[2])) break;
			cp |= read_continuation_byte(p[2]) << 6;

			if (!is_continuation_byte(p[3])) break;
			cp |= read_continuation_byte(p[3]);

			*adv = 4;
		default:
	}

	return cp;
}

fn void test_decode_lossy() @test
{
	for (Char32 cp = 0; cp < unicode::N_CODEPOINTS; cp++)
	{
		char[6] buf;
		sz len = conv::char32_to_utf8(cp, buf[..])!!;
		sz adv;

		test::eq(decode_lossy(buf[:len], &adv), cp);
		test::eq(adv, len);
	}
}
