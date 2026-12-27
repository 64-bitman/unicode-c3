<* Routines for decomposing Unicode text *>
module unicode::decompose @feat(!NO_UNICODE_NORMALIZATION);

import unicode::utf16;
import unicode::normalize @public;
import unicode::data @public;

bitstruct UnicodeDecomposeProperty : uint @private
{
	UnicodeDecomposeTag tag : 0..4;
	// Index and length into decomposition table
	ushort index : 5..20;
	ushort len : 21..31;
}


enum UnicodeDecomposeTag : char
{
	NONE,
	FONT,
	NOBREAK,
	INITIAL,
	MEDIAL,
	FINAL,
	ISOLATED,
	CIRCLE,
	SUPER,
	SUB,
	VERTICAL,
	WIDE,
	NARROW,
	SMALL,
	SQUARE,
	FRACTION,
	COMPAT
}

const char MAX_DECOMPOSE_LEN = data::MAX_DECOMPOSE_LEN;

<*
 Return the raw UTF-16-LE decomposition sequence for the codepoint. If there is
 no decomposition mapping for the codepoint, an empty slice is returned.

 @require unicode::codepoint_is_valid(codepoint)
*>
fn Char16[] decompose_raw(Char32 codepoint)
{
	if (try decomp = data::@get_value("DECOMPOSE_PROPS", codepoint))
	{
		if (decomp.len == 0)
		{
			assert(decomp.index == 0);
			return {};
		}
		assert((sz)decomp.index + decomp.len <= data::DECOMPOSE_TABLE.len);
		return data::DECOMPOSE_TABLE[decomp.index:decomp.len];
	}
	return {};
}

<*
 Return the decomposition sequence for the codepoint. If there is no
 decomposition mapping for the codepoint, an empty slice is returned.

 @require ptr.len >= MAX_DECOMPOSE_LEN
 @require unicode::codepoint_is_valid(codepoint)
*>
fn Char32[] decompose(Char32 codepoint, Char32[] ptr)
{
	// Should always be valid UTF-16
	return utf16::decode_slice(decompose_raw(codepoint), LE, ptr)!!;
}

<*
 Return the compatbility tag of the codepoint. "NONE" is returned if its
 canonical.

 @require unicode::codepoint_is_valid(codepoint)
*>
fn UnicodeDecomposeTag get_tag(Char32 codepoint) @nodiscard
{
	return data::@get_value("DECOMPOSE_PROPS", codepoint).tag ?? NONE;
}

module unicode::decompose @feat(TESTING);

struct DecomposeCase @local
{
	Char32 cp;
	Char32[] want;
	UnicodeDecomposeTag tag;
}

const DecomposeCase[] CASES @local = {
	{ 0x00C5, { 0x0041, 0x030A }, NONE },
	{ 0x00E9, { 0x0065, 0x0301 }, NONE },
	{ 0x2126, { 0x03A9 }, NONE },
	{ 0x1D15E, { 0x1D157, 0x1D165 }, NONE },
	{ 0x1D400, { 0x0041 }, FONT },
	{ 0x00A0, { 0x0020 }, NOBREAK },
	{ 0xFB54, { 0x067B }, INITIAL },
	{ 0xFB55, { 0x067B }, MEDIAL },
	{ 0xFB57, { 0x067E }, FINAL },
	{ 0xFB56, { 0x067E }, ISOLATED },
	{ 0x2460, { 0x0031 }, CIRCLE },
	{ 0x00B2, { 0x0032 }, SUPER },
	{ 0x2082, { 0x0032 }, SUB },
	{ 0xFE35, { 0x0028 }, VERTICAL },
	{ 0xFF21, { 0x0041 }, WIDE },
	{ 0xFF71, { 0x30A2 }, NARROW },
	{ 0xFE50, { 0x002C }, SMALL },
	{ 0x3371, { 0x0068, 0x0050, 0x0061 }, SQUARE },
	{ 0x00BD, { 0x0031, 0x2044, 0x0032 }, FRACTION },
	{ 0xFB01, { 0x0066, 0x0069 }, COMPAT },
};

<* Code points with no mapping *>
const Char32[] UNMAPPED @local = { 0x0000, 0x0041, 0x007F, 0xD7FF, 0xE000 };

<* U+FDFA has the longest mapping in Unicode *>
const Char32[] LONGEST @local = {
	0x0635, 0x0644, 0x0649, 0x0020, 0x0627, 0x0644, 0x0644, 0x0647, 0x0020,
	0x0639, 0x0644, 0x064A, 0x0647, 0x0020, 0x0648, 0x0633, 0x0644, 0x0645
};

fn void test_decompose_mapped() @test
{
	Char32[MAX_DECOMPOSE_LEN] buf;

	foreach (c : CASES)
	{
		test::eq(decompose(c.cp, buf[..]), c.want);
	}

	test::eq(decompose(0xFDFA, buf[..]), LONGEST);
	test::eq(decompose_raw(0x00C5), (Char16[]){ 0x0041, 0x030A });

	// U+1D15E -> U+1D157 U+1D165, so two code points take four code units
	test::eq(
		decompose_raw(0x1D15E),
		(Char16[]){ 0xD834, 0xDD57, 0xD834, 0xDD65 }
	);
}

fn void test_decompose_unmapped() @test
{
	Char32[MAX_DECOMPOSE_LEN] buf;

	foreach (&b : buf) *b = Char32::max;
	foreach (cp : UNMAPPED)
	{
		test::eq(decompose(cp, buf[..]), (Char32[]){});
	}
	foreach (b : buf) test::eq(b, Char32::max);

	foreach (cp : UNMAPPED)
	{
		test::eq(decompose_raw(cp), (Char16[]){});
	}
}

fn void test_get_tag_mapped() @test
{
	foreach (c : CASES[:20])
	{
		test::eq(get_tag(c.cp), c.tag);
	}
}

fn void test_get_tag_unmapped() @test
{
	foreach (cp : UNMAPPED)
	{
		test::eq(get_tag(cp), UnicodeDecomposeTag.NONE);
	}
}
