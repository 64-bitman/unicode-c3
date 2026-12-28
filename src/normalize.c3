<* Common routines for normalizing Unicode text *>
module unicode::normalize @feat(!NO_UNICODE_NORMALIZATION);

$featdef NO_UNICODE_NORMALIZATION;

import unicode::encoding;
import unicode::decompose @public;
import unicode::compose @public;
import unicode::data @public;
import std::collections::list;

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

enum UnicodeNormalizeType : char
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

const char STREAM_SAFE_MAX = 30;

<*
 Check if the string is in the given form, using the Quick Check algorithm
 defined in UAX#15, section 9. If MAYBE is returned, everything before
 "last_starter" is guaranteed to be normalized.

 @param [&inout] iter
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
	UnicodeCCC prev_ccc        = compose::CCC_STARTER;

	sz last_starter_idx =  0;
	sz i                =  0;
	sz maybe_idx        = -1;
	Char32 cp;

	while (@try_catch(cp, iter.next(), NO_MORE_ELEMENT)!)
	{
		UnicodeCCC ccc = compose::get_ccc(cp);

		if (prev_ccc > ccc && ccc > compose::CCC_STARTER)
		{
			// Out of canonical order
			return NO;
		}

		UnicodeNormalizeQC qc = get_qc(cp, form);

		switch (qc)
		{
			case YES:
				if (ccc == compose::CCC_STARTER)
				{
					if (maybe_idx != -1)
					{
						maybe_idx = i;
					}
					else
					{
						last_starter_idx = i;
					}
				}
			case NO:
				if (maybe_idx != -1)
				{
					if (last_starter != null) *last_starter = last_starter_idx;
					return MAYBE;
				}
				return NO;
			case MAYBE:
				if (maybe_idx == -1)
				{
					overall = MAYBE;
				}
				maybe_idx = i;
		}
		prev_ccc = ccc;
		i++;
	}

	*last_starter = maybe_idx != -1 ? last_starter_idx : last_starter_idx;
	return overall;
}

<*
 Return true if the normalization form is NFKC or NFKD.
*>
macro form_is_compat(UnicodeNormalizationForm form)
{
	return form == NFKC || form == NFKD;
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
