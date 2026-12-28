<* Routines for UTF-16. *>
module unicode::utf16;

import unicode::encoding @public;
import std::bits;

enum Utf16Endianness : char
{
	NATIVE,
	LE,
	BE
}

struct Utf16Iterator (UnicodeIterator)
{
	Utf16Endianness endian;
	UnicodeInvalidStrategy type;
	UnicodeDirection dir;
	char[] str;
	sz offset;
}

fn void Utf16Iterator.init(
	&self,
	char[] str,
	Utf16Endianness endian,
	UnicodeInvalidStrategy type = ERROR
)
{
	self.endian = endian;
	self.type = type;
	self.str = str;
	self.offset = 0;
	self.dir = FORWARD;
}

<*
 Note that this will always reset the offset to zero, regardless of direction.
*>
fn void Utf16Iterator.reset(&self)
{
	self.offset = 0;
}

fn void Utf16Iterator.set_dir(&self, UnicodeDirection dir) @dynamic
{
	self.dir = dir;
}

fn UnicodeDirection Utf16Iterator.get_dir(&self) @dynamic
{
	return self.dir;
}

<*
 Return the next codepoint and advance to the next. If iterator is of type
 "LOSSY", then string::INVALID_UTF16 will never be raised.

 @return? string::INVALID_UTF16, NO_MORE_ELEMENT
*>
fn Char32? Utf16Iterator.next(&self) @dynamic
{
	if (self.dir == BACKWARD) return self.prev();

	if (self.offset == self.str.len) return NO_MORE_ELEMENT~;

	char[] rest = self.str[self.offset..];
	sz adv;
	Char32 cp;

	if (self.type == ERROR)
	{
		cp = decode(rest, self.endian, &adv)!;
	}
	else
	{
		cp = decode_lossy(rest, self.endian, &adv);
	}
	self.offset += adv;

	return cp;
}

<*
 Same as Utf16Iterator.next(), but iterate backwards.

 @return? string::INVALID_UTF16, NO_MORE_ELEMENT
*>
fn Char32? Utf16Iterator.prev(&self)
{
	if (self.offset == 0) return NO_MORE_ELEMENT~;

	sz start;
	if (self.offset % 2 != 0)
	{
		// A stray byte at the end of odd-length data
		start = self.offset - 1;
	}
	else
	{
		start = find_valid_offset(
			self.str,
			self.offset - 2,
			self.endian
		) ?? (self.offset - 2);
	}

	char[] last = self.str[start:self.offset - start];
	sz adv;
	Char32 cp;

	if (self.type == ERROR)
	{
		cp = decode(last, self.endian, &adv)!;
	}
	else
	{
		cp = decode_lossy(last, self.endian, &adv);
	}
	self.offset = start;

	return cp;
}

<*
 Same as Utf16Iterator.next(), but does not advance.

 @return? Utf16Iterator.next!
*>
fn Char32? Utf16Iterator.peek(&self) @dynamic
{
	sz prev_off = self.offset;
	Char32 cp   = self.next()!;

	self.offset = prev_off;
	return cp;
}

<*
 Seek to the byte offset "pos". If "pos" is inside a code unit or a surrogate
 pair, move back to the start of the codepoint.

 @require pos <= self.str.len
 @return? string::INVALID_UTF16
*>
fn sz? Utf16Iterator.seek(&self, sz pos) @dynamic
{
	sz off = pos;
	if (pos < self.str.len)
	{
		// Round down to the start of the code unit
		off = pos - pos % 2;

		sz? start;
		if (off + 2 <= self.str.len)
		{
			start = find_valid_offset(self.str, off, self.endian);
		}
		else
		{
			start = string::INVALID_UTF16~;
		}

		if (self.type == ERROR)
		{
			off = start!;
		}
		else
		{
			off = start ?? off;
		}
	}

	self.offset = off;

	return off;
}

<*
 @return "Offset in bytes"
*>
fn sz Utf16Iterator.current_offset(&self) @dynamic
{
	return self.offset;
}

<*
 Decode the first codepoint of the UTF-16 data.

 @param [&inout] adv : "Set to number of bytes consumed"
 @require p.len > 0
 @return "Decoded codepoint"
 @return? string::INVALID_UTF16 : "If p is truncated or starts with an "
                                  "unpaired surrogate"
*>
fn Char32? decode(char[] p, Utf16Endianness endian, sz* adv)
{
	if (p.len < 2) return string::INVALID_UTF16~;

	Char16 high = read_unit(p, endian);

	if (!is_surrogate(high))
	{
		*adv = 2;
		return high;
	}

	// A surrogate must be a high one followed by a low one
	if (!is_high_surrogate(high) || p.len < 4) return string::INVALID_UTF16~;

	Char16 low = read_unit(p[2..], endian);
	if (!is_low_surrogate(low)) return string::INVALID_UTF16~;

	*adv = 4;
	Char32 top    = high & conv::UTF16_SURROGATE_CODEPOINT_MASK;
	Char32 bottom = low & conv::UTF16_SURROGATE_CODEPOINT_MASK;
	return (top << conv::UTF16_SURROGATE_BITS | bottom)
		+ conv::UTF16_SURROGATE_OFFSET;
}

<*
 Same as decode(), but invalid data gives U+FFFD and consumes one code unit
 (2 bytes), or the single remaining byte.

 @param [&inout] adv : "Set to number of bytes consumed"
 @require p.len > 0
 @return "Decoded codepoint"
*>
fn Char32 decode_lossy(char[] p, Utf16Endianness endian, sz* adv) @nodiscard
{
	Char32? cp = decode(p, endian, adv);
	if (catch cp)
	{
		*adv = p.len < 2 ? p.len : 2;
		return UnicodeCodepoint.REPLACEMENT_CHAR;
	}
	return cp;
}

<*
 Encode one codepoint as UTF-16.

 @require p.len >= 4 || (p.len >= 2 && cp < conv::UTF16_SURROGATE_OFFSET)
 @return? string::INVALID_UTF16 : "If cp is a surrogate or above U+10FFFF"
*>
fn char[]? encode(Char32 cp, Utf16Endianness endian, char[] p)
{
	if (cp >= unicode::N_CODEPOINTS || (cp >= 0xD800 && cp <= 0xDFFF))
	{
		return string::INVALID_UTF16~;
	}

	Char16[2] units;
	Char16* end = &units;
	conv::char32_to_utf16_unsafe(cp, &end);
	sz len = cp < conv::UTF16_SURROGATE_OFFSET ? 1 : 2;

	for (sz i = 0; i < len; i++) write_unit(p[i * 2..], units[i], endian);

	return p[:len * 2];
}

<*
 Given a byte offset of a code unit, return the offset where the codepoint
 covering it starts. This is the offset itself, or 2 bytes before it if the
 offset is at the second half of a surrogate pair.

 @require offset >= 0 && offset % 2 == 0 && offset + 2 <= p.len
 @return? string::INVALID_UTF16 : "If the unit is an unpaired low surrogate"
*>
fn sz? find_valid_offset(char[] p, sz offset, Utf16Endianness endian) @nodiscard
{
	// Anything but a low surrogate is the start of a codepoint
	if (!is_low_surrogate(read_unit(p[offset..], endian))) return offset;

	// A low surrogate must have a high surrogate before it
	if (offset >= 2 && is_high_surrogate(
		read_unit(p[offset - 2..], endian)
	)) return offset - 2;

	return string::INVALID_UTF16~;
}

macro bool is_big_endian(Utf16Endianness endian) @nodiscard
{
	return endian == BE || (endian == NATIVE && env::BIG_ENDIAN);
}

<*
 Read the code unit stored in the first 2 bytes

 @require p.len >= 2
*>
macro Char16 read_unit(char[] p, Utf16Endianness endian) @nodiscard
{
	bool big  = is_big_endian(endian);
	uint high = p[big ? 0 : 1];
	uint low  = p[big ? 1 : 0];
	return (Char16)(high << 8 | low);
}

<*
 Store a code unit in the first 2 bytes

 @require p.len >= 2
*>
macro void write_unit(char[] p, Char16 unit, Utf16Endianness endian)
{
	bool big = is_big_endian(endian);
	p[big ? 0 : 1] = (char)(unit >> 8);
	p[big ? 1 : 0] = (char)(unit & 0xFF);
}

macro bool is_surrogate(Char16 c) @nodiscard
{
	return c & conv::UTF16_SURROGATE_GENERIC_MASK
		== conv::UTF16_SURROGATE_GENERIC_VALUE;
}

macro bool is_high_surrogate(Char16 c) @nodiscard
{
	return c & conv::UTF16_SURROGATE_MASK == conv::UTF16_SURROGATE_HIGH_VALUE;
}

macro bool is_low_surrogate(Char16 c) @nodiscard
{
	return c & conv::UTF16_SURROGATE_MASK == conv::UTF16_SURROGATE_LOW_VALUE;
}

module unicode::utf16 @feat(TESTING);

fn void test_decode() @test
{
	foreach (endian : Utf16Endianness::values)
	{
		for (Char32 cp = 0; cp < unicode::N_CODEPOINTS; cp++)
		{
			// Skip surrogates
			if (cp >= 0xD800 && cp <= 0xDFFF) continue;

			Char16[2] native;
			Char16* end = &native;
			conv::char32_to_utf16_unsafe(cp, &end);
			sz len = cp < conv::UTF16_SURROGATE_OFFSET ? 1 : 2;

			char[4] buf;
			for (sz i = 0; i < len; i++) write_unit(
				buf[i * 2..],
				native[i],
				endian
			);

			sz adv;
			test::eq(decode(buf[:len * 2], endian, &adv)!!, cp);
			test::eq(adv, len * 2);
		}
	}
}

fn void test_iterator() @test
{
	// 'a', surrogate, 'b'
	Char16[] values = { 'a', 0xD83D, 0xDE00, 'b' };

	foreach (endian : Utf16Endianness::values)
	{
		char[8] str;
		foreach (i, v : values) write_unit(str[i * 2..], v, endian);

		Utf16Iterator iter;
		iter.init(str[..], endian);

		test::eq(iter.next()!!, 'a');
		test::eq(iter.peek()!!, (Char32)0x1F600);
		test::eq(iter.next()!!, (Char32)0x1F600);
		test::eq(iter.next()!!, 'b');
		test::@error(iter.next(), NO_MORE_ELEMENT);

		iter.set_dir(BACKWARD);
		test::eq(iter.next()!!, 'b');
		test::eq(iter.next()!!, (Char32)0x1F600);
		test::eq(iter.next()!!, 'a');
		test::@error(iter.next(), NO_MORE_ELEMENT);

		test::eq(iter.seek(4)!!, 2);
		test::eq(iter.seek(5)!!, 2);
	}
}

fn void test_invalid() @test
{
	// Lone low surrogate, 'a', lone high surrogate
	Char16[] values = { 0xDC00, 'a', 0xD800 };

	foreach (endian : Utf16Endianness::values)
	{
		char[6] str;
		foreach (i, v : values) write_unit(str[i * 2..], v, endian);

		Utf16Iterator iter;
		iter.init(str[..], endian);
		test::@error(iter.next(), string::INVALID_UTF16);
		test::@error(iter.seek(0), string::INVALID_UTF16);
		iter.seek(6)!!;
		test::@error(iter.prev(), string::INVALID_UTF16);

		iter.init(str[..], endian, type: LOSSY);
		test::eq(iter.next()!!, (Char32)0xFFFD);
		test::eq(iter.next()!!, 'a');
		test::eq(iter.next()!!, (Char32)0xFFFD);
		test::eq(iter.prev()!!, (Char32)0xFFFD);
		test::eq(iter.prev()!!, 'a');
		test::eq(iter.prev()!!, (Char32)0xFFFD);
	}
}

fn void test_odd_length() @test
{
	// 'a' in LE, then one stray byte
	char[] str = { 'a', 0, 'b' };

	Utf16Iterator iter;
	iter.init(str, LE);
	test::eq(iter.next()!!, 'a');
	test::@error(iter.next(), string::INVALID_UTF16);
	test::@error(iter.seek(2), string::INVALID_UTF16);

	iter.init(str, LE, type: LOSSY);
	test::eq(iter.next()!!, 'a');
	test::eq(iter.next()!!, (Char32)0xFFFD);
	test::@error(iter.next(), NO_MORE_ELEMENT);
	test::eq(iter.prev()!!, (Char32)0xFFFD);
	test::eq(iter.prev()!!, 'a');
}

fn void test_find_valid_offset() @test
{
	// 'a', surrogate pair, lone low surrogate (big-endian)
	char[] str = { 0, 'a', 0xD8, 0x3D, 0xDE, 0x00, 0xDC, 0x00 };

	test::eq(find_valid_offset(str, 0, BE)!!, 0);
	test::eq(find_valid_offset(str, 2, BE)!!, 2);
	test::eq(find_valid_offset(str, 4, BE)!!, 2);
	test::@error(find_valid_offset(str, 6, BE), string::INVALID_UTF16);
}

fn void test_encode() @test
{
	foreach (endian : Utf16Endianness::values)
	{
		for (Char32 cp = 0; cp < unicode::N_CODEPOINTS; cp++)
		{
			// Skip surrogates
			if (cp >= 0xD800 && cp <= 0xDFFF) continue;

			char[4] buf;
			char[] res = encode(cp, endian, buf[..])!!;
			test::eq(res.len, cp < conv::UTF16_SURROGATE_OFFSET ? 2 : 4);

			sz adv;
			test::eq(decode(res, endian, &adv)!!, cp);
			test::eq(adv, res.len);
		}

		char[4] buf;
		test::@error(encode(0xD800, endian, buf[..]), string::INVALID_UTF16);
		test::@error(encode(0xDFFF, endian, buf[..]), string::INVALID_UTF16);
		test::@error(encode(0x110000, endian, buf[..]), string::INVALID_UTF16);

		// Check the byte order itself, not just the round trip
		if (endian != NATIVE)
		{
			encode(0x1F600, endian, buf[..])!!;
			test::eq(buf[0], endian == BE ? 0xD8 : 0x3D);
			test::eq(buf[1], endian == BE ? 0x3D : 0xD8);
		}
	}
}
