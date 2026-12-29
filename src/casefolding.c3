module unicode::casefolding @feat(!NO_UNICODE_CASE_FOLDING);

$featdef NO_UNICODE_CASE_FOLDING;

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

enum UnicodeCaseFoldStatus : char
{
	NONE,        // Maps to itself
	COMMON,
	FULL,
	SIMPLE,
	FULL_SIMPLE, // Both full and simple
}

const char MAX_FOLD_LEN = data::MAX_FOLD_LEN;

<*
 Wrapper over UnicodeView.next(), that returns the given case fold of the next
 codepoint.

 @param [&inout] iter
 @require type == FULL || type == SIMPLE
 @require ptr.len >= MAX_FOLD_LEN
 @return "Note that returned slice will not always be from 'ptr'"
 @return? UnicodeView.next!
*>
fn Char32[]? fold_next_codepoint(
	UnicodeCaseFoldStatus type,
	UnicodeView iter,
	Char32[] ptr
) @nodiscard
{
	Char32 cp = iter.next()!;

	if (!unicode::codepoint_is_valid(cp))
	{
		ptr[0] = cp;
		return ptr[:1];
	}

	if (type == FULL)
	{
		return get_full_fold(cp, ptr);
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

	Char32 cp;

	if (prop.len == 0)
	{
		cp = cases::to_case(LOWER, codepoint);
	}
	else
	{
		assert(prop.len == 1);
		cp = data::SIMPLE_FOLD_TABLE[prop.index];
	}

	ptr[0] = cp;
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

module unicode::casefolding @feat(TESTING);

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
