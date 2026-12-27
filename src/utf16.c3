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
	Char16[] str;
	sz offset;
}

fn void Utf16Iterator.init(
	&self,
	Char16[] str,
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

	Char16[] rest = self.str[self.offset..];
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

	sz start = find_valid_offset(
		self.str,
		self.offset - 1,
		self.endian
	) ?? (self.offset - 1);

	Char16[] last = self.str[start:self.offset - start];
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
 Seek to "pos". If "pos" is in the middle of a surrogate pair, move back to
 the start of the pair.

 @require pos <= self.str.len
 @return? string::INVALID_UTF16
*>
fn sz? Utf16Iterator.seek(&self, sz pos) @dynamic
{
	sz off = pos;
	if (pos < self.str.len)
	{
		sz? start = find_valid_offset(self.str, pos, self.endian);
		if (self.type == ERROR)
		{
			off = start!;
		}
		else
		{
			off = start ?? pos;
		}
	}

	self.offset = off;

	return off;
}

<*
 @return "Offset in UTF-16 code units (not bytes)"
*>
fn sz Utf16Iterator.current_offset(&self) @dynamic
{
	return self.offset;
}

<*
 Decode the first codepoint of the UTF-16 data.

 @param [&inout] adv : "Set to number of code units consumed"
 @require p.len > 0
 @return "Decoded codepoint"
 @return? string::INVALID_UTF16 : "If p starts with an unpaired surrogate"
*>
fn Char32? decode(Char16[] p, Utf16Endianness endian, sz* adv)
{
	Char16 high = read_unit(p[0], endian);

	if (!is_surrogate(high))
	{
		*adv = 1;
		return high;
	}

	// A surrogate must be a high one followed by a low one
	if (!is_high_surrogate(high) || p.len < 2) return string::INVALID_UTF16~;

	Char16 low = read_unit(p[1], endian);
	if (!is_low_surrogate(low)) return string::INVALID_UTF16~;

	*adv = 2;
	Char32 top    = high & conv::UTF16_SURROGATE_CODEPOINT_MASK;
	Char32 bottom = low & conv::UTF16_SURROGATE_CODEPOINT_MASK;
	return (top << conv::UTF16_SURROGATE_BITS | bottom)
		+ conv::UTF16_SURROGATE_OFFSET;
}

<*
 Decode the entire UTF-16 slice (not lossy). This does not validate if "ptr" is
 big enough.

 @param ptr : "Must be big enough to store entire codepoint sequence"
 @require s.len >= 0
 @require ptr.len > 0
 @return? decode!, string::INVALID_UTF16
*>
fn Char32[]? decode_slice(Char16[] s, Utf16Endianness endian, Char32[] ptr)
{
	if (s.len == 0) return {};

	sz adv = 0;
	sz i   = 0;

	while (adv < s.len)
	{
		sz adv2;
		Char32 cp = utf16::decode(s[adv..], endian, &adv2)!;
		assert(i < ptr.len);
		ptr[i++] = cp;
		adv += adv2;
	}

	return ptr[:i];
}

<*
 Same as decode(), but an unpaired surrogate gives U+FFFD and consumes
 one code unit.

 @param [&inout] adv : "Set to number of code units consumed"
 @require p.len > 0
 @return "Decoded codepoint"
*>
fn Char32 decode_lossy(Char16[] p, Utf16Endianness endian, sz* adv) @nodiscard
{
	Char32? cp = decode(p, endian, adv);
	if (catch cp)
	{
		*adv = 1;
		return UnicodeCodepoint.REPLACEMENT_CHAR;
	}
	return cp;
}

<*
 Encode one codepoint as UTF-16.

 @require p.len >= 2 || (p.len == 1 && cp < conv::UTF16_SURROGATE_OFFSET)
 @return "Number of code units written (1 or 2)"
 @return? string::INVALID_UTF16 : "If cp is a surrogate or above U+10FFFF"
*>
fn Char16[]? encode(Char32 cp, Utf16Endianness endian, Char16[] p)
{
	// Surrogate values are reserved, and pairs can't reach past U+10FFFF
	if (cp >= unicode::N_CODEPOINTS || (cp >= 0xD800 && cp <= 0xDFFF))
	{
		return string::INVALID_UTF16~;
	}

	Char16[2] units;
	Char16* end = &units;
	conv::char32_to_utf16_unsafe(cp, &end);
	sz len = cp < conv::UTF16_SURROGATE_OFFSET ? 1 : 2;

	for (sz i = 0; i < len; i++) p[i] = read_unit(units[i], endian);

	return p[:len];
}

<*
 Given an offset into the UTF-16 data, return the offset where the codepoint
 covering it starts. This is the offset itself, or the one before it if the
 offset is at the second half of a surrogate pair.

 @require offset >= 0 && offset < p.len
 @return? string::INVALID_UTF16 : "If the unit is an unpaired low surrogate"
*>
fn sz? find_valid_offset(
	Char16[] p,
	sz offset,
	Utf16Endianness endian
) @nodiscard
{
	// Anything but a low surrogate is the start of a codepoint
	if (!is_low_surrogate(read_unit(p[offset], endian))) return offset;

	// A low surrogate must have a high surrogate before it
	if (offset > 0 && is_high_surrogate(
		read_unit(p[offset - 1], endian)
	)) return offset - 1;

	return string::INVALID_UTF16~;
}

<*
 Turn a unit as stored in memory into its numeric value
*>
macro Char16 read_unit(Char16 c, Utf16Endianness endian) @nodiscard
{
	bool swap = endian != NATIVE && (endian == BE) != env::BIG_ENDIAN;
	return swap ? bswap(c) : c;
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

<*
 Build code units whose bytes in memory have the given order
*>
fn void set_unit(Char16* unit, Char16 value, Utf16Endianness endian) @local
{
	if (endian == NATIVE)
	{
		*unit = value;
		return;
	}
	char* bytes = (char*)unit;
	bytes[endian == LE ? 0 : 1] = (char)(value & 0xFF);
	bytes[endian == LE ? 1 : 0] = (char)(value >> 8);
}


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

			Char16[2] buf;
			for (sz i = 0; i < len; i++) set_unit(&buf[i], native[i], endian);

			sz adv;
			test::eq(decode(buf[:len], endian, &adv)!!, cp);
			test::eq(adv, len);
		}
	}
}

fn void test_iterator() @test
{
	// 'a', surrogate, 'b'
	Char16[] values = { 'a', 0xD83D, 0xDE00, 'b' };

	foreach (endian : Utf16Endianness::values)
	{
		Char16[4] str;
		foreach (i, v : values) set_unit(&str[i], v, endian);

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

		test::eq(iter.seek(2)!!, 1);
	}
}

fn void test_invalid() @test
{
	// Lone low surrogate, 'a', lone high surrogate
	Char16[] values = { 0xDC00, 'a', 0xD800 };

	foreach (endian : Utf16Endianness::values)
	{
		Char16[3] str;
		foreach (i, v : values) set_unit(&str[i], v, endian);

		Utf16Iterator iter;
		iter.init(str[..], endian);
		test::@error(iter.next(), string::INVALID_UTF16);
		test::@error(iter.seek(0), string::INVALID_UTF16);
		iter.seek(3)!!;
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

fn void test_find_valid_offset() @test
{
	// 'a', surrogate pair, lone low surrogate
	Char16[] str = { 'a', 0xD83D, 0xDE00, 0xDC00 };

	test::eq(find_valid_offset(str, 0, NATIVE)!!, 0);
	test::eq(find_valid_offset(str, 1, NATIVE)!!, 1);
	test::eq(find_valid_offset(str, 2, NATIVE)!!, 1);
	test::@error(find_valid_offset(str, 3, NATIVE), string::INVALID_UTF16);
}

fn void test_encode() @test
{
	foreach (endian : Utf16Endianness::values)
	{
		for (Char32 cp = 0; cp < unicode::N_CODEPOINTS; cp++)
		{
			// Skip surrogates
			if (cp >= 0xD800 && cp <= 0xDFFF) continue;

			Char16[2] buf;
			Char16[] res = encode(cp, endian, buf[..])!!;
			test::eq(res.len, cp < conv::UTF16_SURROGATE_OFFSET ? 1 : 2);

			sz adv;
			test::eq(decode(buf[:res.len], endian, &adv)!!, cp);
			test::eq(adv, res.len);
		}

		Char16[2] buf;
		test::@error(encode(0xD800, endian, buf[..]), string::INVALID_UTF16);
		test::@error(encode(0xDFFF, endian, buf[..]), string::INVALID_UTF16);
		test::@error(encode(0x110000, endian, buf[..]), string::INVALID_UTF16);

		// Check the byte order itself, not just the round trip
		if (endian != NATIVE)
		{
			encode(0x1F600, endian, buf[..])!!;
			char* b = (char*)&buf;
			test::eq(b[0], endian == BE ? 0xD8 : 0x3D);
			test::eq(b[1], endian == BE ? 0x3D : 0xD8);
		}
	}
}
