<* Common routines for normalizing Unicode text *>
module unicode::normalize @feat(!NO_UNICODE_NORMALIZATION);

$featdef NO_UNICODE_NORMALIZATION;

import unicode::encoding;
import unicode::utf8;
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

typedef UnicodeExactNormalizer = UnicodeNormalizer{EXACT};
typedef UnicodeSSNormalizer = UnicodeNormalizer{STREAM_SAFE};

struct UnicodeNormalizer <UnicodeNormalizeType TYPE>
{
	UnicodeNormalizationForm form;
	UnicodeDecomposer{TYPE} decomp;
	UnicodeComposer{TYPE} comp;
	sz normalized_len;
}

const char STREAM_SAFE_MAX = 30;

<*
 If true is returned, the iterator will not be initialized fully.

 @return "Returns true if string is already fully normalized"
         "(only if 'quick_check' is true)"
 @return? check_form!, UnicodeIterator.seek!
*>
fn bool? UnicodeNormalizer.init(
	&self,
	Allocator allocator,
	UnicodeIterator iter,
	UnicodeNormalizationForm form,
	bool quick_check = true
)
{
	sz last_starter;
	UnicodeNormalizeQC qc = NO;

	if (quick_check)
	{
		qc = check_form(iter, form, &last_starter)!;
		if (qc == YES) return true;
	}

	if (qc == MAYBE) self.normalized_len = last_starter;
	self.decomp.init(allocator, iter, form);
	self.form = form;
	if (form_is_compose(form))
	{
		self.comp.init(allocator, &self.decomp);
	}
	return false;
}

fn void UnicodeNormalizer.release(&self)
{
	self.decomp.release();
	if (form_is_compose(self.form)) self.comp.release();
}

<*
 Return the next codepoint

 @return? UnicodeDecomposer{TYPE}.next!, UnicodeComposer{TYPE}.next!
 @ensure unicode::codepoint_is_valid(return)
*>
fn Char32? UnicodeNormalizer.next(&self)
{
	Char32 cp;

	if (self.decomp.iter.current_offset() < self.normalized_len)
	{
		return self.decomp.iter.next()!;
	}

	if (form_is_compose(self.form))
	{
		cp = self.comp.next()!;
	}
	else
	{
		cp = self.decomp.next()!;
	}
	return cp;
}

struct Utf8Normalizer <.UnicodeNormalizer>
{
	inline UnicodeNormalizer niter;
	Utf8Iterator iter;
}

fn bool? Utf8Normalizer.init(
	&self,
	Allocator allocator,
	String str,
	UnicodeNormalizationForm form,
	bool quick_check = true,
	UnicodeInvalidStrategy type = ERROR
)
{
	self.iter.init(str, type);
	return self.niter.init(allocator, &self.iter, form, quick_check);
}

struct UnicodeCodepointNormalizer <.UnicodeNormalizer>
{
	inline UnicodeNormalizer niter;
	UnicodeCodepointIterator iter;
}

fn bool? UnicodeCodepointNormalizer.init(
	&self,
	Allocator allocator,
	Char32[] codepoints,
	UnicodeNormalizationForm form,
	bool quick_check = true,
)
{
	self.iter.init(codepoints);
	return self.niter.init(allocator, &self.iter, form, quick_check);
}

<*
 Check if the string is in the given form, using the Quick Check algorithm
 defined in UAX#15, section 9. If MAYBE is returned, everything before
 "last_starter" is guaranteed to be normalized.

 This will reset the iterator back to its original position when finished.

 @param [&inout] iter
 @param [&inout] last_starter : "The index (in iterator units) of the last "
                                "starter seen before the first MAYBE "
                                "character, only valid if MAYBE is returned"
 @return? UnicodeIterator.next!, UnicodeIterator.seek!
*>
fn UnicodeNormalizeQC? check_form(
	UnicodeIterator iter,
	UnicodeNormalizationForm form,
	sz* last_starter
)
{
	sz prev_pos         = iter.current_offset();
	sz last_starter_idx = prev_pos;
	UnicodeCCC prev_ccc = compose::CCC_STARTER;
	bool maybe_seen     = false;
	Char32 cp;

	while (true)
	{
		// Record the iterator position before consuming this codepoint.
		sz cp_pos = iter.current_offset();

		if (@try_catch(cp, iter.next(), NO_MORE_ELEMENT)!) break;

		UnicodeCCC ccc        = compose::get_ccc(cp);
		UnicodeNormalizeQC qc = get_qc(cp, form);
		bool out_of_order     = prev_ccc > ccc && ccc > compose::CCC_STARTER;

		if (out_of_order || qc == NO)
		{
			iter.seek(prev_pos)!;
			if (maybe_seen)
			{
				if (last_starter != null) *last_starter = last_starter_idx;
				return MAYBE;
			}
			return NO;
		}

		if (qc == MAYBE)
		{
			maybe_seen = true;
		}
		else if (!maybe_seen && ccc == compose::CCC_STARTER)
		{
			last_starter_idx = cp_pos;
		}

		prev_ccc = ccc;
	}

	iter.seek(prev_pos)!;
	if (maybe_seen)
	{
		if (last_starter != null) *last_starter = last_starter_idx;
		return MAYBE;
	}
	return YES;
}

<*
 Return true if the normalization form is NFKC or NFKD.
*>
macro form_is_compat(UnicodeNormalizationForm form)
{
	return form == NFKC || form == NFKD;
}

<*
 Return true if the normalization form is NFC or NFKC.
*>
macro form_is_compose(UnicodeNormalizationForm form)
{
	return form == NFC || form == NFKC;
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
