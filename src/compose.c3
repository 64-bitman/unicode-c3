<* Routines for composing Unicode text *>
module unicode::compose @feat(UNICODE_NORMALIZATION);

excuse { DOES_NOT_COMPOSE }

<* Canonical combining class *>
typedef UnicodeCCC = char;

bitstruct UnicodeComposeProperty : uint @private
{
	UnicodeCCC ccc : 0..7;

	ushort index : 8..20;
	ushort len : 21..25;
	bool is_second : 26;
	bool exclusion : 27;
}

const UnicodeCCC CCC_STARTER = (UnicodeCCC)0;

module unicode::compose <UnicodeNormalizeType TYPE> @feat(UNICODE_NORMALIZATION);

import unicode::encoding;
import unicode::decompose @public;
import unicode::normalize @public;
import std::collections::list;

<* Transforms decomposed text into composed text (NFC and NFKC) *>
struct UnicodeComposer (UnicodeIterator)
{
	UnicodeIterator iter;

	Char32 starter; // Current starter character
	sz idx; // Index of codepoint in "out" to flush
	List{Char32} blocked_marks;
	List{Char32} out;
}

<*
 @param [&inout] allocator
 @param [&inout] iter
*>
fn void UnicodeComposer.init(&self, Allocator allocator, UnicodeIterator iter)
{
	self.iter = iter;
	self.starter = Char32::max;
	self.idx = 0;

	self.blocked_marks.init(allocator);
	self.out.init(allocator);
}

fn void UnicodeComposer.release(&self)
{
	self.blocked_marks.free();
	self.out.free();
}

<*
 Return the next codepoint

 @return? UnicodeDecomposer{TYPE}.process!
*>
fn Char32? UnicodeComposer.process(&self) @dynamic @nodiscard
{
	while (self.idx == self.out.len())
	{
		Char32 cp;

		self.out.clear();
		self.idx = 0;

		if (@try_catch(cp, self.iter.process(), NO_MORE_ELEMENT)!)
		{
			if (self.starter != Char32::max)
			{
				self.out.push(self.starter);
				self.out.push_all(self.blocked_marks.array_view());
				self.blocked_marks.clear();
				self.starter = Char32::max;
			}
			break;
		}

		UnicodeCCC ccc = get_ccc(cp);

		if (self.starter == Char32::max)
		{
			if (ccc == CCC_STARTER)
			{
				self.starter = cp;
			}
			else
			{
				// String starts with a combining mark
				self.out.push(cp);
			}
			continue;
		}

		UnicodeCCC last_ccc;

		// Check if "cp" is unblocked
		if (
			self.blocked_marks.len() == 0 || (
				CCC_STARTER < (
					last_ccc = get_ccc(
						self.blocked_marks.last()!! // Should never be empty
					)
				) && last_ccc < ccc
			)
		)
		{
			Char32 comb;

			if (@try_catch(
				comb,
				get_combined(self.starter, cp),
				DOES_NOT_COMPOSE
			)!)
			{
				if (ccc > CCC_STARTER)
				{
					self.blocked_marks.push(cp);
				}
				else
				{
					flush(self, cp);
				}
			}
			else
			{
				self.starter = comb;
			}
		}
		else if (ccc == CCC_STARTER)
		{
			flush(self, cp);
		}
		else
		{
			self.blocked_marks.push(cp);
		}
	}

	if (self.idx == self.out.len()) return NO_MORE_ELEMENT~;

	return self.out.get(self.idx++);
}

macro void flush(UnicodeComposer* iter, Char32 cp) @local
{
	iter.out.push(iter.starter);
	iter.out.push_all(iter.blocked_marks.array_view());
	iter.blocked_marks.clear();
	iter.starter = cp;
}

module unicode::compose @feat(UNICODE_NORMALIZATION);

import unicode::encoding;
import unicode::utf16;
import unicode::decompose @public;
import unicode::data @public;

<*
 Get canonical combining class for a codepoint. Zero is returned by default
 (starter), including for noncharacters and surrogates.
*>
fn UnicodeCCC get_ccc(Char32 codepoint) @nodiscard
{
	// ASCII fast path
	if (codepoint < 0x80) return CCC_STARTER;
	if (!unicode::codepoint_is_valid(codepoint)) return CCC_STARTER;
	return get_compose_property(codepoint).ccc;
}

<*
 The primary combined codepoint of two codepoints. Note that Composition
 Exclusions codepoints are handled (their decomposed form does not combine).

 @return? DOES_NOT_COMPOSE
*>
fn Char32? get_combined(Char32 first, Char32 second) @private
{
	// Noncharacters and surrogates never compose
	if (!unicode::codepoint_is_valid(first)) return DOES_NOT_COMPOSE~;
	if (!unicode::codepoint_is_valid(second)) return DOES_NOT_COMPOSE~;

	// Handle hangul codepoints (they are done arithmetically). Uses unsigned
	// integer overflow wrapping
	uint l = (uint)first - decompose::L_BASE;
	uint v = (uint)second - decompose::V_BASE;

	if (l < decompose::L_COUNT && v < decompose::V_COUNT)
	{
		return (Char32)(decompose::S_BASE
			+ (l * decompose::V_COUNT + v) * decompose::T_COUNT);
	}

	uint s = (uint)first - decompose::S_BASE;
	uint t = (uint)second - decompose::T_BASE;

	if (s < decompose::S_COUNT && s % decompose::T_COUNT == 0 && t > 0
		&& t < decompose::T_COUNT)
	{
		return (Char32)((uint)first + t);
	}

	if (!get_compose_property(second).is_second) return DOES_NOT_COMPOSE~;

	UnicodeComposeProperty prop = get_compose_property(first);
	uint start                  = prop.index;
	uint end                    = start + prop.len;

	// Each row is sorted by the second codepoint
	for (uint i = start; i < end; i++)
	{
		if (data::COMB_SECOND[i] == second) return data::COMB_COMBINED[i];
		if (data::COMB_SECOND[i] > second) break;
	}
	return DOES_NOT_COMPOSE~;
}

<*
 @require unicode::codepoint_is_valid(codepoint)
*>
fn UnicodeComposeProperty get_compose_property(
	Char32 codepoint
) @local @nodiscard
{
	return data::@get_value("COMPOSE_PROPS", codepoint) ?? {};
}

module unicode::compose @feat(TESTING & UNICODE_NORMALIZATION);

import unicode::encoding;
import unicode::decompose;
import unicode::normalize;

fn void test_get_ccc() @test
{
	// ASCII fast path
	test::eq(get_ccc(0x0000), CCC_STARTER);
	test::eq(get_ccc(0x0041), CCC_STARTER);
	test::eq(get_ccc(0x007F), CCC_STARTER);

	// Common combining marks (Unicode 18.0)
	test::eq(get_ccc(0x0327), (UnicodeCCC)202); // cedilla
	test::eq(get_ccc(0x0323), (UnicodeCCC)220); // dot below
	test::eq(get_ccc(0x0300), (UnicodeCCC)230); // grave
	test::eq(get_ccc(0x0301), (UnicodeCCC)230); // acute
	test::eq(get_ccc(0x030A), (UnicodeCCC)230); // ring above

	// Starters / Hangul
	test::eq(get_ccc(0x00C5), CCC_STARTER);
	test::eq(get_ccc(0xAC00), CCC_STARTER);
	test::eq(get_ccc(0x1100), CCC_STARTER);
}

fn void test_get_combined_mapped() @test
{
	test::eq(get_combined(0x0041, 0x030A)!!, (Char32)0x00C5);
	test::eq(get_combined(0x0065, 0x0301)!!, (Char32)0x00E9);
	test::eq(get_combined(0x0063, 0x0327)!!, (Char32)0x00E7);
	test::eq(get_combined(0x006F, 0x0308)!!, (Char32)0x00F6);
}

fn void test_get_combined_hangul() @test
{
	// L + V -> LV
	test::eq(get_combined(0x1100, 0x1161)!!, (Char32)0xAC00);
	test::eq(get_combined(0x1112, 0x1175)!!, (Char32)0xD788);

	// LV + T -> LVT
	test::eq(get_combined(0xAC00, 0x11A8)!!, (Char32)0xAC01);
	test::eq(get_combined(0xD788, 0x11C2)!!, (Char32)0xD7A3);

	// Invalid Hangul combinations
	test::@error(get_combined(0xAC01, 0x11A8), DOES_NOT_COMPOSE);
	test::@error(get_combined(0x1100, 0x11A8), DOES_NOT_COMPOSE);
	test::@error(get_combined(0xAC00, 0x11A7), DOES_NOT_COMPOSE);
}

fn void test_get_combined_unmapped() @test
{
	test::@error(get_combined('a', 'b'), DOES_NOT_COMPOSE);
	test::@error(get_combined(0x00E9, 0x0301), DOES_NOT_COMPOSE);
	test::@error(get_combined(0x0041, 0x0042), DOES_NOT_COMPOSE);
	test::@error(get_combined(0x1D157, 0x1D165), DOES_NOT_COMPOSE);
}

macro check_composer(
	$Composer,
	Char32[] cps,
	UnicodeNormalizationForm form,
	Char32[] cmp
) @local
{
	UnicodeCodepointView src;
	UnicodeDecomposer{EXACT} decomp;
	$Composer comp;

	src.init(cps);
	decomp.init(mem, &src, form);
	defer decomp.release();

	comp.init(mem, &decomp);
	defer comp.release();

	foreach (cp : cmp) test::eq(comp.process()!!, cp);

	// Must be finished, and stay finished
	for (int i = 0; i < 2; i++)
	{
		test::@error(comp.process(), NO_MORE_ELEMENT);
	}
}

fn void test_iterator_basic() @test
{
	check_composer(UnicodeComposer{EXACT}, {}, NFC, {});
	check_composer(UnicodeComposer{EXACT}, { 'a', 'b' }, NFC, { 'a', 'b' });
	check_composer(
		UnicodeComposer{EXACT},
		{ 0x0041, 0x030A, 'x' },
		NFC,
		{ 0x00C5, 'x' }
	);
	check_composer(UnicodeComposer{EXACT}, { 0x00C5 }, NFC, { 0x00C5 });
	check_composer(
		UnicodeComposer{EXACT},
		{ 0x1100, 0x1161, 0x11A8 },
		NFC,
		{ 0xAC01 }
	);
	check_composer(UnicodeComposer{EXACT}, { 0x00B2 }, NFKC, { '2' });
}

fn void test_iterator_blocking_and_reordering() @test
{
	// Dot below (CCC 220) blocks acute (CCC 230) from combining with 'e'
	check_composer(
		UnicodeComposer{EXACT},
		{ 'e', 0x0323, 0x0301 },
		NFC,
		{ 0x1EB9, 0x0301 }
	);

	// Unsorted marks still compose after canonical ordering in decomposer
	check_composer(
		UnicodeComposer{EXACT},
		{ 0x0063, 0x0301, 0x0327 },
		NFC,
		{ 0x1E09 }
	);

	// Equal CCC marks block each other
	check_composer(
		UnicodeComposer{EXACT},
		{ 'a', 0x0301, 0x0300 },
		NFC,
		{ 0x00E1, 0x0300 }
	);

	// Starter arriving after blocked marks flushes cleanly
	check_composer(
		UnicodeComposer{EXACT},
		{ 'a', 0x0301, 0x0300, 'b' },
		NFC,
		{ 0x00E1, 0x0300, 'b' }
	);

	// Leading combining marks are flushed without combining
	check_composer(
		UnicodeComposer{EXACT},
		{ 0x0301, 0x0323, 'a' },
		NFC,
		{ 0x0323, 0x0301, 'a' }
	);
}

fn void test_iterator_invalid_codepoints() @test
{
	check_composer(
		UnicodeComposer{EXACT},
		{ 'e', 0xFFFF, 0x0301 },
		NFC,
		{ 'e', 0xFFFF, 0x0301 }
	);
}

fn void test_iterator_stream_safe() @test
{
	Char32[32] input;
	input[0] = 'a';
	foreach (&c : input[1..]) *c = 0x0301;

	UnicodeCodepointView src;
	UnicodeDecomposer{STREAM_SAFE} decomp;
	UnicodeComposer{STREAM_SAFE} comp;

	src.init(input[..]);
	decomp.init(mem, &src, NFC);
	defer decomp.release();

	comp.init(mem, &decomp);
	defer comp.release();

	Char32[32] want;
	want[0] = 0x00E1;
	foreach (&c : want[1..29]) *c = 0x0301;
	want[30] = UnicodeCodepoint.CGJ;
	want[31] = 0x0301;

	foreach (cp : want) test::eq(comp.process()!!, cp);
	test::@error(comp.process(), NO_MORE_ELEMENT);
}
