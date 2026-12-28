<* Routines for decomposing Unicode text *>
module unicode::decompose @feat(!NO_UNICODE_NORMALIZATION);

import unicode::encoding;
import unicode::utf16;
import unicode::normalize @public;
import unicode::data @public;
import std::collections::list;

bitstruct UnicodeDecomposeProperty : uint @private
{
	UnicodeDecomposeTag tag : 0..4;
	// Index and length into decomposition table
	ushort index : 5..20;
	ushort len : 21..31;
}

enum UnicodeDecomposeTag : char
{
	NONE, // Canonical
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

<* Hangul codepoints decomposes to a length of two *>
const char MAX_DECOMPOSE_LEN = @max(data::MAX_DECOMPOSE_LEN, 2);

<*
 Hangul syllables are decomposed using arithmetic (Unicode section 3.12)
*>
const Char32 S_BASE @private  = 0xAC00;
const Char32 L_BASE @private  = 0x1100;
const Char32 V_BASE @private  = 0x1161;
const Char32 T_BASE @private  = 0x11A7;
const Char32 L_COUNT @private = 19;
const Char32 V_COUNT @private = 21;
const Char32 T_COUNT @private = 28;
const Char32 S_COUNT @private = L_COUNT * V_COUNT * T_COUNT;

typedef UnicodeExactDecomposer = inline UnicodeDecomposer{EXACT};
typedef UnicodeSSDecomposer = inline UnicodeDecomposer{STREAM_SAFE};

module unicode::decompose <UnicodeNormalizeAlgorithm ALGORITHM> @feat(!NO_UNICODE_NORMALIZATION);

import unicode::encoding;
import unicode::compose @public;
import unicode::normalize @public;
import std::collections::list;

<*
 Iterator for decomposing text. This also makes sure combining marks are in the
 correct order.
*>
struct UnicodeDecomposer
{
	UnicodeIterator iter;
	UnicodeNormalizationForm form;

	List{Char32} buf;

	sz idx; // Index of next codepoint to flush
	sz ready_len; // Number of codepoints that are ready to be flushed

	sz non_starters @if(ALGORITHM == STREAM_SAFE);
}

fn void UnicodeDecomposer.init(
	&self,
	Allocator allocator,
	UnicodeIterator iter,
	UnicodeNormalizationForm form,
)
{
	self.iter = iter;
	self.form = form;

	self.buf.init(allocator, initial_capacity: 30);
}

fn void UnicodeDecomposer.release(&self)
{
	self.buf.free();
}

fn Char32? UnicodeDecomposer.next(&self) @nodiscard
{
	while (self.idx == self.ready_len)
	{
		for (sz i = 0; i < self.ready_len; i++) self.buf.remove_first();
		self.idx = self.ready_len = 0;

		Char32 cp;

		if (@try_catch(cp, self.iter.next(), NO_MORE_ELEMENT)!)
		{
			if (self.buf.len() == 0) return NO_MORE_ELEMENT~;

			self.ready_len = self.buf.len();
			continue;
		}
		push(self, cp);
	}
	return self.buf.get(self.idx++);
}

fn void push(UnicodeDecomposer* iter, Char32 cp) @local @inline
{
	Char32[MAX_DECOMPOSE_LEN] out;

	$if ALGORITHM == STREAM_SAFE:
		{
			// Compatibility mappings are used to count
			Char32[] seq = decompose_full(cp, NFKD, out[..]);

			sz lead = 0;

			// Get length of start and combining marks
			foreach (cp2 : seq)
			{
				if (compose::get_ccc(cp2) == compose::CCC_STARTER) break;
				lead++;
			}

			if (iter.non_starters + lead > normalize::STREAM_SAFE_MAX)
			{
				append(iter, UnicodeCodepoint.CGJ);
				iter.non_starters = 0;
			}

			foreach (cp2 : seq)
			{
				if (compose::get_ccc(cp2) == compose::CCC_STARTER)
				{
					iter.non_starters = 0;
					continue;
				}
				iter.non_starters++;
			}
		}
	$endif

	Char32[] seq = decompose_full(cp, iter.form, out[..]);

	foreach (cp2 : seq) append(iter, cp2);
}

fn void append(UnicodeDecomposer* iter, Char32 cp) @local
{
	UnicodeCCC ccc = compose::get_ccc(cp);

	if (ccc == compose::CCC_STARTER)
	{
		iter.ready_len = iter.buf.len();
		iter.buf.push(cp);
		return;
	}

	sz pos = 0;

	foreach_r (idx, cp2 : iter.buf)
	{
		if (compose::get_ccc(cp2) <= ccc)
		{
			pos = idx + 1;
			break;
		}
	}
	iter.buf.insert_at(pos, cp);
}

module unicode::decompose @feat(!NO_UNICODE_NORMALIZATION);

import unicode::utf16;
import unicode::normalize;
import unicode::data @public;

<*
 Return the raw UTF-16-LE decomposition sequence for the codepoint. If there is
 no decomposition mapping for the codepoint, an empty slice is returned.

 This only looks up the table, so it is also empty for Hangul syllables. Use
 decompose() for those.

 @require unicode::codepoint_is_valid(codepoint)
*>
fn Char16[] decompose_raw(Char32 codepoint) @nodiscard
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
fn Char32[] decompose(Char32 codepoint, Char32[] ptr) @nodiscard
{
	if (codepoint >= S_BASE && codepoint < S_BASE + S_COUNT)
	{
		Char32 i        = codepoint - S_BASE;
		Char32 trailing = i % T_COUNT;

		if (trailing != 0)
		{
			// LVT -> LV + T
			ptr[0] = codepoint - trailing;
			ptr[1] = T_BASE + trailing;
		}
		else
		{
			// LV -> L + V
			ptr[0] = L_BASE + i / (V_COUNT * T_COUNT);
			ptr[1] = V_BASE + i % (V_COUNT * T_COUNT) / T_COUNT;
		}
		return ptr[:2];
	}

	// Should always be valid UTF-16
	return utf16::decode_slice(decompose_raw(codepoint), LE, ptr)!!;
}

<*
 Apply decompose() repeatedly until it is fully decomposed.

 @param form : "If NFKC or NFKD, then the decomposition will be lossy"
 @require unicode::codepoint_is_valid(codepoint)
 @require out.len >= MAX_DECOMPOSE_LEN
 @ensure return.len > 0
*>
fn Char32[] decompose_full(
	Char32 codepoint,
	UnicodeNormalizationForm form,
	Char32[] out
) @nodiscard
{
	Char32[MAX_DECOMPOSE_LEN] tmp;
	Char32[MAX_DECOMPOSE_LEN] stack;

	stack[0] = codepoint;
	sz top = 1;
	sz n   = 0;

	while (top > 0)
	{
		Char32 c     = stack[--top];
		Char32[] seq = {};

		if (normalize::form_is_compat(form) || get_tag(c) == NONE)
		{
			seq = decompose(c, tmp[..]);
		}

		if (seq.len == 0)
		{
			out[n++] = c;
			continue;
		}

		foreach_r (c2 : seq) stack[top++] = c2;
	}
	return out[:n];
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

import unicode::encoding;
import unicode::normalize;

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

fn void test_decompose_hangul() @test
{
	Char32[MAX_DECOMPOSE_LEN] buf;

	// First and last syllable, with and without a trailing consonant
	test::eq(decompose(0xAC00, buf[..]), (Char32[]){ 0x1100, 0x1161 });
	test::eq(decompose(0xAC01, buf[..]), (Char32[]){ 0xAC00, 0x11A8 });
	test::eq(decompose(0xD7A3, buf[..]), (Char32[]){ 0xD788, 0x11C2 });

	// Just outside the syllable block
	test::eq(decompose(0xABFF, buf[..]), (Char32[]){});
	test::eq(decompose(0xD7A4, buf[..]), (Char32[]){});

	test::eq(get_tag(0xAC00), UnicodeDecomposeTag.NONE);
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

fn void test_decompose_full() @test
{
	Char32[MAX_DECOMPOSE_LEN] buf;

	test::eq(
		decompose_full(0x1E09, NFD, buf[..]),
		(Char32[]){ 0x0063, 0x0327, 0x0301 }
	);
	test::eq(
		decompose_full(0xAC01, NFD, buf[..]),
		(Char32[]){ 0x1100, 0x1161, 0x11A8 }
	);
	test::eq(decompose_full(0x0041, NFD, buf[..]), (Char32[]){ 0x0041 });
	test::eq(decompose_full(0x00BD, NFD, buf[..]), (Char32[]){ 0x00BD });
	test::eq(
		decompose_full(0x00BD, NFKD, buf[..]),
		(Char32[]){ 0x0031, 0x2044, 0x0032 }
	);
	test::eq(decompose_full(0xFDFA, NFKD, buf[..]), LONGEST);
}

macro check_iterator(
	$Decomposer,
	Char32[] cps,
	UnicodeNormalizationForm form,
	Char32[] cmp
) @local
{
	$Decomposer d;
	UnicodeCodepointIterator iter;

	iter.init(cps);
	d.init(mem, &iter, form);
	defer d.release();

	foreach (cp : cmp) test::eq(d.next()!!, cp);

	// Must be finished, and stay finished
	for (int i = 0; i < 2; i++)
	{
		Char32? end = d.next();
		test::@error(d.next(), NO_MORE_ELEMENT);
	}
}

fn void test_iterator_basic() @test
{
	check_iterator(
		UnicodeDecomposer{UnicodeNormalizeAlgorithm.EXACT},
		{},
		NFD,
		{}
	);
	check_iterator(
		UnicodeDecomposer{UnicodeNormalizeAlgorithm.EXACT},
		{ 'a', 'b' },
		NFD,
		{ 'a', 'b' }
	);
	check_iterator(
		UnicodeDecomposer{UnicodeNormalizeAlgorithm.EXACT},
		{ 0x00C5, 'x' },
		NFD,
		{ 0x0041, 0x030A, 'x' }
	);
	check_iterator(
		UnicodeDecomposer{UnicodeNormalizeAlgorithm.EXACT},
		{ 0x00B2 },
		NFD,
		{ 0x00B2 }
	);
	check_iterator(
		UnicodeDecomposer{UnicodeNormalizeAlgorithm.EXACT},
		{ 0x00B2 },
		NFKD,
		{ '2' }
	);
}

fn void test_iterator_ordering() @test
{
	// Acute (CCC 230) must move after dot below (CCC 220)
	check_iterator(
		UnicodeDecomposer{UnicodeNormalizeAlgorithm.EXACT},
		{ 'e', 0x0301, 0x0323 },
		NFD,
		{ 'e', 0x0323, 0x0301 }
	);
	// ...Also when the acute comes from a decomposition
	check_iterator(
		UnicodeDecomposer{UnicodeNormalizeAlgorithm.EXACT},
		{ 0x00E9, 0x0323 },
		NFD,
		{ 'e', 0x0323, 0x0301 }
	);
	// Equal CCC keeps the input order
	check_iterator(
		UnicodeDecomposer{UnicodeNormalizeAlgorithm.EXACT},
		{ 'a', 0x0301, 0x0300 },
		NFD,
		{ 'a', 0x0301, 0x0300 }
	);
	// Input that starts with marks
	check_iterator(
		UnicodeDecomposer{UnicodeNormalizeAlgorithm.EXACT},
		{ 0x0301, 0x0323 },
		NFD,
		{ 0x0323, 0x0301 }
	);
	// Marks never cross a starter
	check_iterator(
		UnicodeDecomposer{UnicodeNormalizeAlgorithm.EXACT},
		{ 'a', 0x0301, 'b', 0x0323 },
		NFD,
		{ 'a', 0x0301, 'b', 0x0323 }
	);
}

fn void test_iterator_stream_safe() @test
{
	// 'a' followed by 31 acute accents
	Char32[32] input;
	input[0] = 'a';
	foreach (&c : input[1..]) *c = 0x0301;

	// 30 non-starters are allowed
	check_iterator(
		UnicodeDecomposer{UnicodeNormalizeAlgorithm.STREAM_SAFE},
		input[:31],
		NFD,
		input[:31]
	);

	// The 31st needs a CGJ in front of it
	Char32[33] want;
	want[:31] = input[:31];
	want[31] = UnicodeCodepoint.CGJ;
	want[32] = 0x0301;
	check_iterator(
		UnicodeDecomposer{UnicodeNormalizeAlgorithm.STREAM_SAFE},
		input[..],
		NFD,
		want[..]
	);

	check_iterator(
		UnicodeDecomposer{UnicodeNormalizeAlgorithm.EXACT},
		input[..],
		NFD,
		input[..]
	);

	Char32[62] two_runs;
	two_runs[:31] = input[:31];
	two_runs[31..] = input[:31];
	check_iterator(
		UnicodeDecomposer{UnicodeNormalizeAlgorithm.STREAM_SAFE},
		two_runs[..],
		NFD,
		two_runs[..]
	);
}

fn void test_iterator_stream_safe_counts_nfkd() @test
{
	// U+FF9E is a starter, but its NFKD form (U+3099) is not. UAX #15 counts
	// the NFKD form, so a CGJ is needed even when the output form is NFD.
	Char32[32] input;
	input[0] = 'a';
	foreach (&c : input[1..30]) *c = 0x0301;
	input[31] = 0xFF9E;

	Char32[33] want;
	want[:31] = input[:31];
	want[31] = UnicodeCodepoint.CGJ;
	want[32] = 0xFF9E;
	check_iterator(
		UnicodeDecomposer{UnicodeNormalizeAlgorithm.STREAM_SAFE},
		input[..],
		NFD,
		want[..]
	);
}
