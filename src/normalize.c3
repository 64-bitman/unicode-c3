module unicode::normalize @feat(!NO_UNICODE_NORMALIZATION);

$featdef NO_UNICODE_NORMALIZATION;

import unicode::encoding;
import unicode::decompose @public;
import unicode::data @public;
import std::collections::list;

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

bitstruct UnicodeNormalizeQCProperty : char
{
	UnicodeNormalizeQC nfc : 0..1;
	UnicodeNormalizeQC nfd : 2..3;
	UnicodeNormalizeQC nfkc : 4..5;
	UnicodeNormalizeQC nfkd : 6..7;
}

enum UnicodeNormalizationForm : char
{
	NFC,
	NFD,
	NFKC,
	NFKD
}

enum UnicodeNormalizeAlgorithm : char
{
	EXACT,
	STREAM_SAFE
}

enum UnicodeNormalizeQC : char
{
	YES,
	NO,
	MAYBE
}

const UnicodeCCC CCC_STARTER = (UnicodeCCC)0;
const char STREAM_SAFE_MAX   = 30;

<*
 Check if the string is in the given form, using the Quick Check algorithm
 defined in UAX#15, section 9. If MAYBE is returned, everything before
 "last_starter" is guaranteed to be normalized.

 @param [&inout] last_starter : "The index (in iterator units) of the last "
                                "starter seen before the first MAYBE "
                                "character, only valid if MAYBE is returned"
 @return? UnicodeIterator.next!
*>
fn UnicodeNormalizeQC? check_form(
	UnicodeIterator iter,
	UnicodeNormalizationForm form,
	sz* last_starter
)
{
	UnicodeNormalizeQC overall = YES;
	UnicodeCCC prev_ccc        = CCC_STARTER;

	sz last_starter_idx = 0;
	sz i                = 0;
	Char32 cp;

	while (@try_catch(cp, iter.next(), NO_MORE_ELEMENT)!)
	{
		UnicodeCCC ccc = get_ccc(cp);

		if (prev_ccc > ccc && ccc > CCC_STARTER)
		{
			// Out of canonical order
			return NO;
		}

		UnicodeNormalizeQC qc = get_qc(cp, form);

		switch (qc)
		{
			case YES:
				if (overall == YES && ccc == CCC_STARTER)
				{
					last_starter_idx = i;
				}
				break;
			case NO:
				return NO;
			case MAYBE:
				overall = MAYBE;
		}
		prev_ccc = ccc;
		i++;
	}

	*last_starter = last_starter_idx;
	return overall;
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
 Return true if the normalization form is NFKC or NFKD.
*>
macro form_is_compat(UnicodeNormalizationForm form)
{
	return form == NFKC || form == NFKD;
}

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

const UnicodeNormalizeQCProperty DEFAULT_QC @local = {
	.nfc = YES, .nfd = YES, .nfkc = YES, .nfkd = YES
};

<*
 Get the quick check property for the codepoint.

 @require unicode::codepoint_is_valid(codepoint)
*>
fn UnicodeNormalizeQCProperty get_qc_prop(Char32 codepoint) @nodiscard
{
	// ASCII fast path
	if (codepoint < 0x80) return DEFAULT_QC;
	return data::@get_value("QC_PROPS", codepoint) ?? DEFAULT_QC;
}

<*
 Return the quick check value of the given normalization form.

 @require unicode::codepoint_is_valid(codepoint)
*>
fn UnicodeNormalizeQC get_qc(
	Char32 codepoint,
	UnicodeNormalizationForm form
) @nodiscard
{
	UnicodeNormalizeQCProperty prop = get_qc_prop(codepoint);

	switch (form)
	{
		case NFC:
			return prop.nfc;
		case NFD:
			return prop.nfd;
		case NFKC:
			return prop.nfkc;
		case NFKD:
			return prop.nfkd;
	}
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
