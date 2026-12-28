<* Routines for composing Unicode text *>
module unicode::compose @feat(!NO_UNICODE_NORMALIZATION);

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

module unicode::compose <UnicodeNormalizeAlgorithm ALGORITHM> @feat(!NO_UNICODE_NORMALIZATION);

import unicode::decompose @public;
import unicode::normalize @public;

struct UnicodeComposer
{
	UnicodeDecomposer iter;
}

module unicode::compose @feat(!NO_UNICODE_NORMALIZATION);

import unicode::encoding;
import unicode::utf16;
import unicode::decompose @public;
import unicode::data @public;

<*
 Get canonical combining class for a codepoint. Zero is returned by default
 (starter).

 @require unicode::codepoint_is_valid(codepoint)
*>
fn UnicodeCCC get_ccc(Char32 codepoint) @nodiscard
{
	// ASCII fast path
	if (codepoint < 0x80) return CCC_STARTER;
	return get_compose_property(codepoint).ccc;
}

<*
 The primary combined codepoint of two codepoints.

 @require unicode::codepoint_is_valid(first)
 @require unicode::codepoint_is_valid(second)
 @return? DOES_NOT_COMPOSE
*>
fn Char32? get_combined(Char32 first, Char32 second) @private
{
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
