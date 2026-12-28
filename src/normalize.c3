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

module unicode::normalize @feat(TESTING);

import std::io;
import unicode::utf8;
import unicode::encoding;

fn void test_iterator() @test => @pool()
{
	File fp = file::open(
		$$PROJECT_PATH +++ "/data/ucd/NormalizationTest.txt",
		"r"
	)!!;

	// Codepoints listed in part 1
	bool[] listed = mem::temp_array(bool, unicode::N_CODEPOINTS);
	bool part1;
	sz lines;

	while (try line = io::treadline(&fp))
	{
		if (line.len == 0 || line[0] == '#') continue;
		if (line[0] == '@')
		{
			part1 = line.starts_with("@Part1");
			continue;
		}

		String[] columns = line.tsplit(";");
		Char32[][5] c;

		for (sz i = 0; i < 5; i++)
		{
			String[] hex = columns[i].tsplit(" ", skip_empty: true);
			c[i] = mem::temp_array(Char32, hex.len);
			foreach (j, h : hex) c[i][j] = h.to_uint(base: 16)!!;
		}

		if (part1) listed[c[0][0]] = true;
		lines++;

		$foreach $idx, $mode : UnicodeNormalizeType::values:
			for (sz i = 0; i < 3; i++)
			{
				expect{$mode}(NFC, c[i], c[1]);
				expect{$mode}(NFD, c[i], c[2]);
			}
			for (sz i = 3; i < 5; i++)
			{
				expect{$mode}(NFC, c[i], c[3]);
				expect{$mode}(NFD, c[i], c[4]);
			}
			for (sz i = 0; i < 5; i++)
			{
				expect{$mode}(NFKC, c[i], c[3]);
				expect{$mode}(NFKD, c[i], c[4]);
			}
		$endforeach
	}

	test::@check(lines > 19000);

	// Every codepoint not listed in part 1 is unchanged by all forms
	for (Char32 cp = 0; cp < unicode::N_CODEPOINTS; cp++)
	{
		if (listed[cp] || !unicode::codepoint_is_valid(cp)) continue;

		Char32[1] one = { cp };
		foreach (form : UnicodeNormalizationForm::values)
		{
			if (get_qc(cp, form) == YES) continue;
			expect{EXACT}(form, one[..], one[..]);
		}
	}
}

macro expect(
	UnicodeNormalizationForm form,
	Char32[] input,
	Char32[] want
) <UnicodeNormalizeType TYPE> @local => @pool()
{
	UnicodeCodepointNormalizer{TYPE} iter;

	bool res = iter.init(tmem, input, form, quick_check: true)!!;

	if (res)
	{
		test::eq(input, want);
		return;
	}

	foreach (i, cp : want)
	{
		test::eq(iter.next()!!, cp);
	}
	test::@error(iter.next(), NO_MORE_ELEMENT);
}

fn void test_get_qc() @test
{
	test::eq(get_qc(0x00C5, NFC), UnicodeNormalizeQC.YES);
	test::eq(get_qc(0x00C5, NFD), UnicodeNormalizeQC.NO);
	test::eq(get_qc(0x0301, NFC), UnicodeNormalizeQC.MAYBE);
	test::eq(get_qc(0x0301, NFD), UnicodeNormalizeQC.YES);
	test::eq(get_qc(0x00B2, NFC), UnicodeNormalizeQC.YES);
	test::eq(get_qc(0x00B2, NFKC), UnicodeNormalizeQC.NO);
}

fn void test_check_form() @test
{
	UnicodeCodepointIterator iter;
	sz last_starter;

	Char32[] plain = { 'a', 'b' };
	iter.init(plain);
	test::eq(check_form(&iter, NFC, &last_starter)!!, UnicodeNormalizeQC.YES);

	Char32[] composed = { 0x00E9 };
	iter.init(composed);
	test::eq(check_form(&iter, NFD, &last_starter)!!, UnicodeNormalizeQC.NO);

	Char32[] unordered = { 'a', 0x0301, 0x0323 };
	iter.init(unordered);
	test::eq(check_form(&iter, NFD, &last_starter)!!, UnicodeNormalizeQC.NO);

	Char32[] maybe = { 'x', 'e', 0x0301 };
	iter.init(maybe);
	test::eq(check_form(&iter, NFC, &last_starter)!!, UnicodeNormalizeQC.MAYBE);
	test::eq(last_starter, 1);
	// The iterator should not be advanced in the end
	test::eq(iter.current_offset(), 0);
}

fn void test_all_forms() @test
{
	Char32[] input = { 0x00C5, 0x00B2 };

	check_normalize(input, NFC, { 0x00C5, 0x00B2 });
	check_normalize(input, NFD, { 0x0041, 0x030A, 0x00B2 });
	check_normalize(input, NFKC, { 0x00C5, '2' });
	check_normalize(input, NFKD, { 0x0041, 0x030A, '2' });
}

fn void test_stream_safe_normalizer() @test
{
	// 'a' followed by 31 acute accents
	Char32[2 + STREAM_SAFE_MAX] input;

	input[0] = 'a';
	foreach (&c : input[1..]) *c = 0x0301;

	UnicodeCodepointNormalizer{STREAM_SAFE} n;

	n.init(mem, input[..], NFD, quick_check: false)!!;
	defer n.release();

	foreach (cp : input[:31]) test::eq(n.next()!!, cp);
	test::eq(n.next()!!, (Char32)UnicodeCodepoint.CGJ);
	test::eq(n.next()!!, (Char32)0x0301);
	test::@error(n.next(), NO_MORE_ELEMENT);

	// Exactly 30 accents is stream safe
	UnicodeCodepointNormalizer{STREAM_SAFE} ok;
	test::eq(ok.init(mem, input[:31], NFD)!!, true);
}

macro check_normalize(
	Char32[] input,
	UnicodeNormalizationForm form,
	Char32[] want
) @local => @pool()
{
	foreach (quick : (bool[]){ false, true })
	{
		UnicodeCodepointNormalizer{EXACT} n;
		bool unchanged = n.init(mem, input, form, quick_check: quick)!!;

		if (unchanged)
		{
			test::eq(input, want);
			continue;
		}
		defer n.release();

		foreach (cp : want) test::eq(n.next()!!, cp);
		test::@error(n.next(), NO_MORE_ELEMENT);
	}
}
