<* Routines for case folding text *>
module unicode::casefolding @feat(UNICODE_CASE_FOLDING);

$featdef NO_UNICODE_CASE_FOLDING;
$featdef UNICODE_CASE_FOLDING = !NO_UNICODE_CASE_FOLDING & UNICODE_CASING;

import unicode::encoding;
import unicode::cases;
import unicode::data @public;

bitstruct UnicodeCaseFoldProperty : char[3] @private
{
	UnicodeCaseFoldStatus status : 0..2;
	char index : 3..10;
	char len : 11..12; // If zero, then use lowercase mapping

	// Only used when "status" is FULL_SIMPLE. If so "index" is simple,
	// "index2" is full.
	char index2 : 13..20;
	char len2 : 21..22;
}

bitstruct UnicodeNFKCCaseFoldProperty : char[3] @private
{
	// There are two cases if "len" is zero:
	// - "index" is 0, no mapping
	// - "index" is 1, mapping is an empty string
	ushort index : 0..15;
	char len : 16..23;
}

enum UnicodeCaseFoldStatus : char
{
	NONE,        // Maps to itself
	COMMON,
	FULL,
	SIMPLE,
	FULL_SIMPLE, // Both full and simple
}

enum UnicodeCaseFoldType : char
{
	FULL,
	SIMPLE,
	NFKC, // Use NFKC_Casefold mappings, then normalize to NFC
}

<* Wraps an iterator and case folds each codepoint *>
struct UnicodeFoldIterator (UnicodeIterator)
{
	UnicodeIterator iter;
	UnicodeCaseFoldType type;
	Char32[MAX_FOLD_LEN] buf;
	char buflen;
	char bufoff;
}

const char MAX_FOLD_LEN = data::MAX_FOLD_LEN;

<*
 @param [&inout] iter
*>
fn void UnicodeFoldIterator.init(
	&self,
	UnicodeIterator iter,
	UnicodeCaseFoldType type = FULL
)
{
	self.iter = iter;
	self.type = type;
	self.buflen = self.bufoff = 0;
}

<*
 Note that this does not reset the backing iterator
*>
fn void UnicodeFoldIterator.reset(&self)
{
	self.buflen = self.bufoff = 0;
}

fn Char32? UnicodeFoldIterator.process(&self) @dynamic @nodiscard
{
	if (self.bufoff < self.buflen)
	{
		return self.buf[self.bufoff++];
	}

	// Must loop, because NFKC_Casefold can map to an empty string
	self.buflen = 0;
	while (self.buflen == 0)
	{
		Char32[] seq = fold_next_codepoint(self.type, self.iter, self.buf[..])!;

		if (seq.ptr != &self.buf)
		{
			foreach (idx, cp : seq) self.buf[idx] = cp;
		}

		self.bufoff = 0;
		self.buflen = (char)seq.len;
	}

	return self.buf[self.bufoff++];
}

<*
 Wrapper over UnicodeIterator.next(), that returns the given case fold of the
 next codepoint.

 @param [&inout] iter
 @require ptr.len >= MAX_FOLD_LEN
 @return "Note that returned slice will not always be from 'ptr'"
 @return? UnicodeView.next!
*>
fn Char32[]? fold_next_codepoint(
	UnicodeCaseFoldType type,
	UnicodeIterator iter,
	Char32[] ptr
) @nodiscard
{
	Char32 cp = iter.process()!;

	if (!unicode::codepoint_is_valid(cp))
	{
		ptr[0] = cp;
		return ptr[:1];
	}

	if (type == FULL)
	{
		return get_full_fold(cp, ptr);
	}
	else if (type == NFKC)
	{
		return get_nfkc_fold(cp, ptr);
	}

	ptr[0] = get_simple_fold(cp);
	return ptr[:1];
}

<*
 Return the full case fold mapping of the codepoint.

 @require ptr.len >= MAX_FOLD_LEN
 @require unicode::codepoint_is_valid(codepoint)
 @return "Note that returned slice will not always be from 'ptr'"
*>
fn Char32[] get_full_fold(Char32 codepoint, Char32[] ptr) @nodiscard
{
	UnicodeCaseFoldProperty prop = get_property(codepoint);

	if (prop.status == NONE)
	{
		ptr[0] = codepoint;
		return ptr[:1];
	}
	else if (prop.status == FULL)
	{
		assert(prop.len > 1);
		return data::FULL_FOLD_TABLE[prop.index:prop.len];
	}
	else if (prop.status == FULL_SIMPLE)
	{
		assert(prop.len2 > 1);
		return data::FULL_FOLD_TABLE[prop.index2:prop.len2];
	}

	ptr[0] = get_simple_fold(codepoint);
	return ptr[:1];
}

<*
 Return the simple case fold mapping of the codepoint. If there is no simple
 mapping, then the codepoint itself is returned.

 @require unicode::codepoint_is_valid(codepoint)
*>
fn Char32 get_simple_fold(Char32 codepoint) @nodiscard
{
	UnicodeCaseFoldProperty prop = get_property(codepoint);

	if (prop.status == NONE) return codepoint;
	if (prop.status != SIMPLE && prop.status != COMMON
		&& prop.status != FULL_SIMPLE)
	{
		return codepoint;
	}

	if (prop.len == 0)
	{
		return cases::to_case(LOWER, codepoint);
	}

	assert(prop.len == 1);
	return data::SIMPLE_FOLD_TABLE[prop.index];
}

<*
 Return the NFKC_Casefold mapping for the codepoint, or an empty slice if the
 mapping maps to an empty string. A codepoint with no mapping is returned.

 @require ptr.len >= MAX_FOLD_LEN
 @require unicode::codepoint_is_valid(codepoint)
 @return "Note that returned slice will not always be from 'ptr'"
*>
fn Char32[] get_nfkc_fold(Char32 codepoint, Char32[] ptr) @nodiscard
{
	UnicodeNFKCCaseFoldProperty prop = data::@get_value(
		"NFKC_FOLD_PROPS",
		codepoint
	) ?? {};

	if (prop.len == 0)
	{
		if (prop.index == 1)
		{
			return {};
		}

		assert(prop.index == 0);
		ptr[0] = codepoint;
		return ptr[:1];
	}

	return data::NFKC_CASEFOLD_TABLE[prop.index:prop.len];
}

<*
 Return the case fold status of the codepoint.

 @require unicode::codepoint_is_valid(codepoint)
*>
fn UnicodeCaseFoldStatus get_status(Char32 codepoint) @nodiscard
{
	return get_property(codepoint).status;
}

<*
 Return the case fold property of the codepoint.

 @require unicode::codepoint_is_valid(codepoint)
*>
fn UnicodeCaseFoldProperty get_property(Char32 codepoint) @local @nodiscard
{
	return data::@get_value("FOLD_PROPS", codepoint) ?? {};
}

module unicode::casefolding @feat(TESTING & UNICODE_CASE_FOLDING);

import unicode::encoding;
import unicode::utf8;

fn void test_status() @test
{
	test::eq(get_status(0x0130), UnicodeCaseFoldStatus.FULL);
	test::eq(get_status(0x16EA6), UnicodeCaseFoldStatus.COMMON);
	test::eq(get_status(0x1DF95), UnicodeCaseFoldStatus.FULL_SIMPLE);
}

fn void test_simple() @test
{
	test::eq(get_simple_fold(0x1CA2), (Char32)0x10E2);
	test::eq(get_simple_fold(0xFB05), (Char32)0xFB06);
	test::eq(get_simple_fold(0xFB00), (Char32)0xFB00); // Full mapping
	test::eq(get_simple_fold(0x0121), (Char32)0x0121); // Does not have one
}

fn void test_full() @test
{
	Char32[MAX_FOLD_LEN] buf;
	test::eq(get_full_fold(0x0130, buf[..]), (Char32[]){ 0x0069, 0x0307 });
	test::eq(
		get_full_fold(0x1F56, buf[..]),
		(Char32[]){ 0x03C5, 0x0313, 0x0342 }
	);

	// Has both full and simple
	test::eq(get_full_fold(0x1DF95, buf[..]), (Char32[]){ 0x0073, 0x0073 });
	test::eq(get_simple_fold(0x1DF95), (Char32)0x00DF);
}

fn void test_status_common_and_none() @test
{
	test::eq(get_status('A'), UnicodeCaseFoldStatus.COMMON);
	test::eq(get_status('a'), UnicodeCaseFoldStatus.NONE);
	test::eq(get_status('5'), UnicodeCaseFoldStatus.NONE);
	test::eq(get_status(0x00DF), UnicodeCaseFoldStatus.FULL);
	test::eq(get_status(0x1E9E), UnicodeCaseFoldStatus.FULL_SIMPLE);
}

fn void test_simple_common() @test
{
	test::eq(get_simple_fold('A'), (Char32)'a');
	test::eq(get_simple_fold('a'), (Char32)'a');
	test::eq(get_simple_fold(0x10400), (Char32)0x10428); // Above U+FFFF

	// Different forms of a letter fold to one
	test::eq(get_simple_fold(0x03A3), (Char32)0x03C3); // Capital sigma
	test::eq(get_simple_fold(0x03C2), (Char32)0x03C3); // Final sigma
	test::eq(get_simple_fold(0x212A), (Char32)'k'); // Kelvin sign
	test::eq(get_simple_fold(0x017F), (Char32)'s'); // Long s

	// Cherokee folds to UPPERCASE
	test::eq(get_simple_fold(0xAB70), (Char32)0x13A0);
	test::eq(get_simple_fold(0x13A0), (Char32)0x13A0);
}

fn void test_full_lengths() @test
{
	Char32[MAX_FOLD_LEN] buf;

	// 1, 2 and 3 codepoints
	test::eq(get_full_fold('A', buf[..]), (Char32[]){ 'a' });
	test::eq(get_full_fold(0x00DF, buf[..]), (Char32[]){ 's', 's' });
	test::eq(
		get_full_fold(0x0390, buf[..]),
		(Char32[]){ 0x03B9, 0x0308, 0x0301 }
	);

	test::eq(get_full_fold(0x1F88, buf[..]), (Char32[]){ 0x1F00, 0x03B9 });
	test::eq(get_simple_fold(0x1F88), (Char32)0x1F80);
}

fn void test_iterator() @test
{
	test::@check(folds_to("", (Char32[]){}, FULL));
	test::@check(folds_to("Aß1", (Char32[]){ 'a', 's', 's', '1' }, FULL));
	test::@check(folds_to("\uFB01N", (Char32[]){ 'f', 'i', 'n' }, FULL));

	test::@check(folds_to("Aß1", (Char32[]){ 'a', 0x00DF, '1' }, SIMPLE));
	test::@check(folds_to("\u1E9E", (Char32[]){ 0x00DF }, SIMPLE));
}

fn void test_nfkc() @test
{
	Char32[MAX_FOLD_LEN] buf;

	test::eq(get_nfkc_fold('A', buf[..]), (Char32[]){ 'a' });
	test::eq(get_nfkc_fold(0x00DF, buf[..]), (Char32[]){ 's', 's' });
	test::eq(get_nfkc_fold(0x0130, buf[..]), (Char32[]){ 0x0069, 0x0307 });

	test::eq(get_nfkc_fold(0x2460, buf[..]), (Char32[]){ '1' });
	test::eq(get_nfkc_fold(0xFF21, buf[..]), (Char32[]){ 'a' });
	test::eq(get_nfkc_fold(0xFB01, buf[..]), (Char32[]){ 'f', 'i' });
	test::eq(
		get_nfkc_fold(0x2163, buf[..]),
		(Char32[]){ 'i', 'v' }
	); // Roman numeral four
	test::eq(get_nfkc_fold(0x00BD, buf[..]), (Char32[]){ '1', 0x2044, '2' });
	test::eq(get_nfkc_fold(0x212B, buf[..]), (Char32[]){ 0x00E5 });

	// No mapping returns the codepoint itself
	test::eq(get_nfkc_fold('a', buf[..]), (Char32[]){ 'a' });
	test::eq(get_nfkc_fold('5', buf[..]), (Char32[]){ '5' });
}

fn void test_iterator_nfkc() @test
{
	test::@check(folds_to("", (Char32[]){}, NFKC));

	// Unmapped codepoints pass through unchanged
	test::@check(folds_to("a5", (Char32[]){ 'a', '5' }, NFKC));

	test::@check(folds_to("Aß1", (Char32[]){ 'a', 's', 's', '1' }, NFKC));
	test::@check(folds_to("\u2460\uFF21x", (Char32[]){ '1', 'a', 'x' }, NFKC));
	test::@check(folds_to("\u00BD", (Char32[]){ '1', 0x2044, '2' }, NFKC));
	test::@check(folds_to("a\u00ADb", (Char32[]){ 'a', 'b' }, NFKC));

	test::@check(
		folds_to(
			"\uFDFAa",
			(Char32[]){
				0x0635, 0x0644, 0x0649, 0x0020, 0x0627, 0x0644, 0x0644, 0x0647,
				0x0020, 0x0639, 0x0644, 0x064A, 0x0647, 0x0020, 0x0648, 0x0633,
				0x0644, 0x0645, 'a'
			},
			NFKC
		)
	);
}

macro bool folds_to(String str, Char32[] want, UnicodeCaseFoldType type) @local
{
	Utf8View view;
	view.init(str);
	UnicodeFoldIterator fold;
	fold.init(&view, type);

	foreach (cp : want)
	{
		if (fold.process()!! != cp) return false;
	}

	// Nothing should be left over
	Char32? extra = fold.process();
	if (catch err = extra) return err == NO_MORE_ELEMENT;
	return false;
}
