<* Routines for handling cases of codepoints *>
module unicode::cases @feat(!NO_UNICODE_CASING);

$featdef NO_UNICODE_CASING;

import unicode::encoding;
import unicode::category;
import unicode::property;
import unicode::word;
import unicode::segment;
import unicode::data @public;

excuse { NO_SPECIAL_CASE }

enum UnicodeCase
{
	UPPER,
	LOWER,
	TITLE
}

const char MAX_MAP_LEN = 3;

struct UnicodeCaseMapping @private
{
	// These are all deltas to the actual codepoint
	int simple_upper;
	int simple_lower;
	int simple_title;

	bitstruct special : ushort
	{
		// Index to upper sequence. After the upper sequence is the lower and
		// title.
		ushort index : 0..9;

		// Length of sequences (max is 3 codepoints as of Unicode 18.0). If all
		// are zero, then there is no special mapping for the codepoint.
		ushort upper : 10..11;
		ushort lower : 12..13;
		ushort title : 14..15;
	}
}

<*
 Check if the codepoint is the given simple case

 @require unicode::codepoint_is_valid(codepoint)
*>
fn bool check_case(UnicodeCase case_t, Char32 codepoint) @nodiscard
{
	UnicodeGeneralCategory cat;

	switch (case_t)
	{
		case UPPER:
			cat = UPPERCASE_LETTER;
		case LOWER:
			cat = LOWERCASE_LETTER;
		case TITLE:
			cat = TITLECASE_LETTER;
			break;
	}

	return category::get_category(codepoint) == cat;
}

<*
 Find the simple case mapping of the codepoint. If the codepoint does not have
 a simple mapping, then the codepoint itself is returned.

 @require unicode::codepoint_is_valid(codepoint)
*>
fn Char32 to_case(UnicodeCase case_t, Char32 codepoint) @nodiscard
{
	UnicodeCaseMapping map = get_case_mapping(codepoint);

	int delta;

	switch (case_t)
	{
		case UPPER:
			delta = map.simple_upper;
		case LOWER:
			delta = map.simple_lower;
		case TITLE:
			delta = map.simple_title;
			break;
	}

	assert((long)codepoint + delta >= 0);
	return codepoint + (Char32)delta;
}

<*
 Check if the codepoint is cased. See Unicode Chapter 3, section 3.13.4

 @require unicode::codepoint_is_valid(codepoint)
*>
macro bool is_cased(Char32 codepoint) @nodiscard
{
	return property::get_properties(codepoint).cased;
}

<*
 Get the codepoint sequence containing the special case mapping of
 the codepoint (from SpecialCasing.txt).

 @return? NO_SPECIAL_CASE
*>
fn Char32[]? to_special_case(UnicodeCase case_t, Char32 codepoint) @nodiscard
{
	UnicodeCaseMapping map = get_case_mapping(codepoint);

	if (map.special.upper == 0 && map.special.lower == 0
		&& map.special.title == 0)
	{
		assert(map.special.index == 0);
		return NO_SPECIAL_CASE~;
	}

	sz index = map.special.index;
	sz len;
	sz off;

	if (case_t == UPPER)
	{
		len = map.special.upper;
		off = 0;
	}
	else if (case_t == LOWER)
	{
		len = map.special.lower;
		off = map.special.upper;
	}
	else
	{
		len = map.special.title;
		off = (sz)map.special.upper + map.special.lower;
	}

	assert(len <= 3);
	return data::CASE_TABLE[index + off:len];
}

<*
 Return the full case mapping of the codepoint. If there is no case mapping for
 the codepoint at all, an empty slice is returned.

 @require ptr.len >= MAX_MAP_LEN
 @return "Note that returned slice will not always be from 'ptr'"
*>
fn Char32[] to_full_case(
	UnicodeCase case_t,
	Char32 codepoint,
	Char32[] ptr
) @nodiscard
{
	if (try seq = to_special_case(case_t, codepoint)) return seq;

	Char32 cp = to_case(case_t, codepoint);

	if (cp == codepoint) return {};

	ptr[0] = cp;
	return ptr[:1];
}

<*
 Wrapper over UnicodeIterator.next(), that automatically maps the codepoint to
 the given case. This will handle context dependent behaviour such as final
 sigma. Same behaviour as to_full_case().

 @param [&inout] iter
 @require ptr.len >= MAX_MAP_LEN
 @return "Note that returned slice will not always be from 'ptr'"
 @return? UnicodeIterator.next!, UnicodeIterator.peek!
*>
fn Char32[]? case_next_codepoint(
	UnicodeCase case_t,
	UnicodeIterator iter,
	Char32[] ptr
) @nodiscard
{
	if (case_t != LOWER) return to_full_case(case_t, iter.next()!, ptr);

	Char32 cp                 = iter.next()!;
	UnicodeDirection orig_dir = iter.get_dir();

	if (cp == 0x03A3)
	{
		// Only convert to final sigma if:
		// There is a cased letter before it.
		// There is no cased letter after it.
		bool prev_cased   = true;
		bool next_uncased = true;

		if (iter.current_offset() > 0)
		{
			iter.set_dir(BACKWARD);
			prev_cased = is_cased(iter.peek()!);
			iter.set_dir(orig_dir);
		}

		Char32 next_cp;

		if (!@try_catch(next_cp, iter.peek(), NO_MORE_ELEMENT)!)
		{
			next_uncased = !is_cased(next_cp);
		}

		if (prev_cased && next_uncased)
		{
			ptr[0] = 0x03C2;
			return ptr[:1];
		}
	}

	return to_full_case(case_t, cp, ptr);
}

<*
 Append the string to the DString, using UTF-8 encoding.

 @param [&inout] iter
 @param [&inout] dstr
 @return? case_next_codepoint!
*>
fn void? to_full_case_strd(
	UnicodeCase case_t,
	UnicodeIterator iter,
	DString* dstr
) @maydiscard
{
	Char32[MAX_MAP_LEN] buf;
	Char32[] seq;

	while (!@try_catch(
		seq,
		case_next_codepoint(case_t, iter, buf[..]),
		NO_MORE_ELEMENT
	)!)
	{
		dstr.append_utf32(seq);
	}
}

<*
 Convert the string to the given case in a newly allocated string. This will
 implicitly use the temp allocator.

 @param [&inout] allocator
*>
fn String? to_full_case_str(
	Allocator allocator,
	UnicodeCase case_t,
	UnicodeIterator iter
) @nodiscard
{
	DString dstr = dstr.init(tmem);

	to_full_case_strd(case_t, iter, &dstr)!;
	return dstr.copy_str(allocator);
}

<*
 Check that every codepoint is unchanged by the case mapping. This is a simple
 check.

 @param [&inout] iter
 @return? check_text!
*>
fn bool? check_case_str(UnicodeCase case_t, UnicodeIterator iter) @nodiscard
{
	return check_text(case_t, iter, false);
}

<*
 Same as check_case_str(), but using the full case mappings.

 @param [&inout] iter
 @return? check_text!
*>
fn bool? check_case_str_full(
	UnicodeCase case_t,
	UnicodeIterator iter
) @nodiscard
{
	return check_text(case_t, iter, true);
}

<*
 @param [&inout] iter
 @return? check_run!, UnicodeWordIterator.next!
*>
macro bool? check_text(
	UnicodeCase case_t,
	UnicodeIterator iter,
	bool $full
) @local
{
	bool cased = false;

	if (case_t != TITLE)
	{
		return check_run(case_t, iter, sz::max, &cased, $full)! && cased;
	}

	UnicodeWordIterator witer;
	witer.cursor.init(iter);

	while (true)
	{
		UnicodeTextSegment? seg = witer.next();

		if (catch err = seg)
		{
			if (err != NO_MORE_ELEMENT) return err~;
			break;
		}

		iter.seek(seg.offset)!!;
		if (!check_run(TITLE, iter, seg.offset + seg.length, &cased, $full)!)
		{
			return false;
		}
	}

	return cased;
}

<*
 Check codepoints until the offset "end", or the end of the text.

 @param [&inout] iter
 @param [&inout] cased : "Set if a cased codepoint is found"
 @return? UnicodeIterator.next!
*>
macro bool? check_run(
	UnicodeCase case_t,
	UnicodeIterator iter,
	sz end,
	bool* cased,
	bool $full
) @local
{
	UnicodeCase want = case_t;

	while (iter.current_offset() < end)
	{
		Char32? cp = iter.next();

		if (catch err = cp)
		{
			if (err != NO_MORE_ELEMENT) return err~;
			break;
		}

		// Noncharacters have no case, and the lookups do not accept them
		if (!unicode::codepoint_is_valid(cp)) continue;

		$if $full:
			if (!is_unchanged_full(want, cp)) return false;
		$else
			if (!is_unchanged_simple(want, cp)) return false;
		$endif

		if (is_cased(cp))
		{
			*cased = true;
			if (case_t == TITLE) want = LOWER;
		}
	}

	return true;
}

macro bool is_unchanged_simple(UnicodeCase case_t, Char32 codepoint) @local
{
	return to_case(case_t, codepoint) == codepoint;
}

fn bool is_unchanged_full(UnicodeCase case_t, Char32 codepoint) @local
{
	if (try seq = to_special_case(case_t, codepoint))
	{
		return seq.len == 1 && seq[0] == codepoint;
	}
	return is_unchanged_simple(case_t, codepoint);
}


<*
 Return the case mapping info of the codepoint, as is from the Unicode data
 files.

 @require unicode::codepoint_is_valid(codepoint)
*>
fn UnicodeCaseMapping get_case_mapping(Char32 codepoint) @local @nodiscard
{
	return data::@get_value("CASE_MAPPINGS", codepoint) ?? {};
}

module unicode::cases @feat(TESTING);

import unicode::utf8;

fn void test_check_case_str() @test
{
	test::@check(check(TITLE, "Hello World"));
	test::@check(check(TITLE, "Don't (Stop)\tMe"));
	test::@check(!check(TITLE, "HELLO"));
	test::@check(!check(TITLE, "hello World"));
	test::@check(check(UPPER, "HELLO, WORLD 1"));
	test::@check(check(LOWER, "hello, world 1"));
	test::@check(!check(UPPER, "123"));
	test::@check(!check(TITLE, ""));

	test::@check(check(UPPER, "STRA\u00DFE"));
	test::@check(!check_full(UPPER, "STRA\u00DFE"));
}

fn bool check(UnicodeCase case_t, String str) @local
{
	Utf8Iterator iter;
	iter.init(str);
	return check_case_str(case_t, &iter)!!;
}

fn bool check_full(UnicodeCase case_t, String str) @local
{
	Utf8Iterator iter;
	iter.init(str);
	return check_case_str_full(case_t, &iter)!!;
}
