module unicode::casefolding @feat(!NO_UNICODE_CASE_FOLDING);

$featdef NO_UNICODE_CASE_FOLDING;

import unicode::encoding;
import unicode::cases;
import unicode::data @public;

bitstruct UnicodeCaseFoldProperty : uint @private
{
	UnicodeCaseFoldStatus status : 0..1;
	ushort index : 2..12;
	char len : 13..15; // If zero, then use lowercase mapping
}

enum UnicodeCaseFoldStatus : char
{
	NONE, // Maps to itself
	COMMON,
	FULL,
	SIMPLE,
}

const char MAX_FOLD_LEN = data::MAX_FOLD_LEN;

<*
 Wrapper over UnicodeIterator.next(), that returns the given case fold of the
 next codepoint.

 @param [&inout] iter
 @require type != NONE && type != COMMON
 @require ptr.len >= MAX_FOLD_LEN
 @return "Note that returned slice will not always be from 'ptr'"
*>
fn Char32[]? fold_next_codepoint(
	UnicodeCaseFoldStatus type,
	UnicodeIterator iter,
	Char32[] ptr
) @nodiscard
{
	if (type == FULL)
	{
		return get_full_fold(iter.next()!, ptr);
	}

	ptr[0] = get_simple_fold(iter.next()!);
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
	if (prop.status != SIMPLE && prop.status != COMMON) return codepoint;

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
