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

struct Utf16View (UnicodeView)
{
	Utf16Endianness endian;
	UnicodeInvalidStrategy type;
	char[] str;
	sz offset;
	bitstruct ascii : char
	{
		bool calculated : 0;
		bool yes : 1;
	}
}

fn void Utf16View.init(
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
}

fn void Utf16View.reset(&self)
{
	self.offset = 0;
}

<*
 Decode one codepoint in the given direction and move past it. If view is of
 type "LOSSY", then only NO_MORE_ELEMENT can be raised.

 @return? string::INVALID_UTF16, NO_MORE_ELEMENT
*>
fn Char32? Utf16View.next(&self, UnicodeDirection dir) @dynamic
{
	return dir == FORWARD ? next(self) : prev(self);
}

fn Char32? Utf16View.process(&self) @dynamic
{
	return self.next(FORWARD);
}

<*
 Same as Utf16View.next(), but does not advance.

 @return? Utf16View.next!
*>
fn Char32? Utf16View.peek(&self, UnicodeDirection dir) @dynamic
{
	sz prev_off = self.offset;
	Char32 cp   = self.next(dir)!;

	self.offset = prev_off;
	return cp;
}

<*
 @return "Offset in bytes"
*>
fn sz Utf16View.current_offset(&self) @dynamic
{
	return self.offset;
}

<*
 If idx is in the middle of a character, seek to the start of that character.

 @param idx : "Offset in bytes"
 @return? NO_MORE_ELEMENT
*>
fn void? Utf16View.seek(&self, sz idx) @dynamic
{
	if (idx < 0 || idx > self.str.len) return NO_MORE_ELEMENT~;

	if (idx < self.str.len)
	{
		// Go to the start of the 2 byte code unit
		idx &= ~1;

		// A stray last byte has no full code unit to check
		if (idx + 2 <= self.str.len)
		{
			idx = find_valid_offset(self.str, idx, self.endian) ?? idx;
		}
	}
	self.offset = idx;
}

fn bool Utf16View.is_ascii(&self) @dynamic
{
	if (self.ascii.calculated) return self.ascii.yes;

	char[] s = self.str;

	bool yes = (s.len & 1) == 0; // Check for invalid UTF-16

	for (usz i = 0; yes && i < s.len; i += 2)
	{
		Char16 u = read_unit(s[i..], self.endian);
		if ((u & 0xFF80) != 0) yes = false;
	}

	self.ascii.yes = yes;
	self.ascii.calculated = true;
	return yes;
}

<*
 @param [&inout] view
*>
fn Char32? next(Utf16View* view) @local
{
	if (view.offset == view.str.len) return NO_MORE_ELEMENT~;

	char[] rest = view.str[view.offset..];
	sz adv;
	Char32 cp;

	if (view.type == ERROR)
	{
		cp = decode(rest, view.endian, &adv)!;
	}
	else
	{
		cp = decode_lossy(rest, view.endian, &adv);
	}
	view.offset += adv;

	return cp;
}

<*
 @param [&inout] view
*>
fn Char32? prev(Utf16View* view) @local
{
	if (view.offset == 0) return NO_MORE_ELEMENT~;

	sz start;
	if (view.offset & 1 != 0)
	{
		// A stray byte at the end of odd-length data
		start = view.offset - 1;
	}
	else
	{
		start = find_valid_offset(
			view.str,
			view.offset - 2,
			view.endian
		) ?? (view.offset - 2);
	}

	char[] last = view.str[start:view.offset - start];
	sz adv;
	Char32 cp;

	if (view.type == ERROR)
	{
		cp = decode(last, view.endian, &adv)!;
	}
	else
	{
		cp = decode_lossy(last, view.endian, &adv);
	}
	view.offset = start;

	return cp;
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
 covering it starts.

 @require offset >= 0 && offset & 1 == 0 && offset + 2 <= p.len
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

macro bool is_big_endian(Utf16Endianness endian) @local @nodiscard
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

macro bool is_surrogate(Char16 c) @local @nodiscard
{
	return c & conv::UTF16_SURROGATE_GENERIC_MASK
		== conv::UTF16_SURROGATE_GENERIC_VALUE;
}

macro bool is_high_surrogate(Char16 c) @local @nodiscard
{
	return c & conv::UTF16_SURROGATE_MASK == conv::UTF16_SURROGATE_HIGH_VALUE;
}

macro bool is_low_surrogate(Char16 c) @local @nodiscard
{
	return c & conv::UTF16_SURROGATE_MASK == conv::UTF16_SURROGATE_LOW_VALUE;
}

module unicode::utf16 @feat(TESTING);

import unicode::encoding;

fn void test_next_forward_and_backward() @test
{
	// "A€😀" in little endian
	char[*] data = x"4100 AC20 3DD8 00DE";
	Utf16View iter;
	iter.init(data[..], LE);

	test::eq(iter.next(FORWARD)!!, (Char32)'A');
	test::eq(iter.current_offset(), 2);
	test::eq(iter.next(FORWARD)!!, (Char32)0x20AC);
	test::eq(iter.current_offset(), 4);
	test::eq(iter.next(FORWARD)!!, (Char32)0x1F600);
	test::eq(iter.current_offset(), 8);
	test::@error(iter.next(FORWARD), NO_MORE_ELEMENT);

	test::eq(iter.next(BACKWARD)!!, (Char32)0x1F600);
	test::eq(iter.current_offset(), 4);
	test::eq(iter.next(BACKWARD)!!, (Char32)0x20AC);
	test::eq(iter.next(BACKWARD)!!, (Char32)'A');
	test::@error(iter.next(BACKWARD), NO_MORE_ELEMENT);
}

fn void test_big_endian() @test
{
	char[*] data = x"0041 20AC D83D DE00";
	Utf16View iter;
	iter.init(data[..], BE);

	test::eq(iter.next(FORWARD)!!, (Char32)'A');
	test::eq(iter.next(FORWARD)!!, (Char32)0x20AC);
	test::eq(iter.next(FORWARD)!!, (Char32)0x1F600);
}

fn void test_backward_from_end() @test
{
	char[*] data = x"4100 4200";
	Utf16View iter;
	iter.init(data[..], LE);
	iter.seek(data.len)!!;

	test::eq(iter.next(BACKWARD)!!, (Char32)'B');
	test::eq(iter.next(BACKWARD)!!, (Char32)'A');
	test::@error(iter.next(BACKWARD), NO_MORE_ELEMENT);

	iter.seek(data.len)!!;
	iter.reset();
	test::eq(iter.current_offset(), 0);
}

fn void test_peek_and_restore() @test
{
	char[*] data = x"4100 3DD8 00DE";
	Utf16View iter;
	iter.init(data[..], LE);
	(void)iter.next(FORWARD)!!;

	test::eq(iter.peek(FORWARD)!!, (Char32)0x1F600);
	test::eq(iter.peek(BACKWARD)!!, (Char32)'A');
	test::eq(iter.current_offset(), 2);

	(void)iter.next(FORWARD)!!;
	test::@error(iter.peek(FORWARD), NO_MORE_ELEMENT);
	test::eq(iter.current_offset(), 6);
}

fn void test_seek() @test
{
	char[*] data = x"4100 3DD8 00DE";
	Utf16View iter;
	iter.init(data[..], LE);

	iter.seek(2)!!;
	test::eq(iter.next(FORWARD)!!, (Char32)0x1F600);
	iter.seek(6)!!;
	test::eq(iter.next(BACKWARD)!!, (Char32)0x1F600);

	iter.seek(4)!!;
	test::eq(iter.next(FORWARD)!!, (Char32)0x1F600);

	test::@error(iter.seek(8), NO_MORE_ELEMENT);
	test::eq(iter.current_offset(), 6);
}

fn void test_invalid_error_mode() @test
{
	// Unpaired high surrogate, unpaired low surrogate, odd length
	char[*] high = x"00D8 4100";
	char[*] low  = x"00DC 4100";
	char[*] odd  = x"41";

	test::@check(is_rejected(high[..]));
	test::@check(is_rejected(low[..]));
	test::@check(is_rejected(odd[..]));
}

fn void test_invalid_lossy_mode() @test
{
	// 'A', unpaired high surrogate, 'B', stray byte
	char[*] data = x"4100 00D8 4200 43";
	Utf16View iter;
	iter.init(data[..], LE, LOSSY);

	test::eq(iter.next(FORWARD)!!, (Char32)'A');
	test::eq(iter.next(FORWARD)!!, (Char32)0xFFFD);
	test::eq(iter.next(FORWARD)!!, (Char32)'B');
	test::eq(iter.next(FORWARD)!!, (Char32)0xFFFD);
	test::eq(iter.current_offset(), 7);

	test::eq(iter.next(BACKWARD)!!, (Char32)0xFFFD);
	test::eq(iter.next(BACKWARD)!!, (Char32)'B');
	test::eq(iter.next(BACKWARD)!!, (Char32)0xFFFD);
	test::eq(iter.next(BACKWARD)!!, (Char32)'A');
}

fn void test_encode() @test
{
	char[4] buf;

	test::eq(encode('A', LE, buf[..])!!, (char[]){ 0x41, 0x00 });
	test::eq(encode('A', BE, buf[..])!!, (char[]){ 0x00, 0x41 });
	test::eq(
		encode(0x1F600, LE, buf[..])!!,
		(char[]){ 0x3D, 0xD8, 0x00, 0xDE }
	);

	test::@error(encode(0xD800, LE, buf[..]), string::INVALID_UTF16);
	test::@error(encode(0xDFFF, LE, buf[..]), string::INVALID_UTF16);
	test::@error(encode(0x110000, LE, buf[..]), string::INVALID_UTF16);
}

fn void test_round_trip() @test
{
	// Values on both sides of each boundary
	test::@check(round_trips(0x0000, NATIVE));
	test::@check(round_trips(0xD7FF, NATIVE));
	test::@check(round_trips(0xE000, LE));
	test::@check(round_trips(0xFFFF, BE));
	test::@check(round_trips(0x10000, LE));
	test::@check(round_trips(0x10FFFF, BE));
}

fn void test_find_valid_offset() @test
{
	char[*] data = x"4100 3DD8 00DE";
	test::eq(find_valid_offset(data[..], 0, LE)!!, 0);
	test::eq(find_valid_offset(data[..], 2, LE)!!, 2);
	test::eq(find_valid_offset(data[..], 4, LE)!!, 2);

	char[*] stray = x"4100 00DC";
	test::@error(find_valid_offset(stray[..], 2, LE), string::INVALID_UTF16);
}

macro bool is_rejected(char[] data) @local
{
	Utf16View iter;
	iter.init(data, LE);
	Char32? cp = iter.next(FORWARD);
	if (catch err = cp)
	{
		return err == string::INVALID_UTF16 && iter.current_offset() == 0;
	}
	return false;
}

macro bool round_trips(Char32 cp, Utf16Endianness endian) @local
{
	char[4] buf;
	char[] units  = encode(cp, endian, buf[..])!!;
	sz adv;
	Char32 result = decode(units, endian, &adv)!!;
	return result == cp && adv == units.len;
}
