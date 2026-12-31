<* Routines for handling cases of codepoints *>
module unicode::cases @feat(UNICODE_CASING);

$featdef NO_UNICODE_CASING;
$featdef UNICODE_CASING = !NO_UNICODE_CASING & UNICODE_PROPERTIES
	& UNICODE_CATEGORIES
	& UNICODE_TEXT_SEGMENTATION;

import unicode::encoding;
import unicode::category;
import unicode::property;
import unicode::word;
import unicode::segment;
import unicode::data @public;

excuse { NO_SPECIAL_CASE }

enum UnicodeCase : char
{
	UPPER,
	LOWER,
	TITLE
}

const char MAX_MAP_LEN = data::MAX_CASE_MAP_LEN;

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

<* An iterator for casing a string, handling titlecase properly *>
struct UnicodeCaseIterator (UnicodeIterator)
{
	UnicodeView view;
	UnicodeWordIterator witer;
	UnicodeCase case_t;
	UnicodeCase want_case;
	UnicodeTextSegment seg;
	Char32[MAX_MAP_LEN] buf;
	char bufoff;
	char buflen;
}

<*
 @param [&inout] view
*>
fn void UnicodeCaseIterator.init(&self, UnicodeView view, UnicodeCase case_t)
{
	self.view = view;
	if (case_t == TITLE) self.witer.init(view);
	self.case_t = self.want_case = case_t;
	self.seg = {};
	self.bufoff = self.buflen = 0;
}

<*
 Note that this does not reset the backing view
*>
fn void UnicodeCaseIterator.reset(&self)
{
	self.seg = {};
	self.bufoff = self.buflen = 0;
}

<*
 @return? case_next_codepoint!, UnicodeView.next!
*>
fn Char32? UnicodeCaseIterator.process(&self) @dynamic
{
	if (self.bufoff < self.buflen)
	{
		return self.buf[self.bufoff++];
	}

	self.bufoff = self.buflen = 0;

	Char32[] seq;

	if (self.case_t != TITLE)
	{
		seq = case_next_codepoint(self.case_t, self.view, self.buf[..])!;
	}
	else
	{
		if (self.view.current_offset() >= self.seg.offset + self.seg.length)
		{
			self.seg = self.witer.next(FORWARD)!;
			self.want_case = TITLE;
			self.view.seek(self.seg.offset)!;
		}

		Char32 last = self.view.peek(FORWARD)!;
		seq = case_next_codepoint(self.want_case, self.view, self.buf[..])!;

		if (unicode::codepoint_is_valid(
			last
		) && property::get_properties(last).cased)
		{
			self.want_case = LOWER;
		}
	}

	if (seq.ptr != &self.buf)
	{
		foreach (idx, cp : seq) self.buf[idx] = cp;
	}

	self.buflen = (char)seq.len;
	return self.buf[self.bufoff++];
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
 Get the special case mapping of the codepoint (from SpecialCasing.txt).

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

	assert(len <= MAX_MAP_LEN);

	return data::CASE_TABLE[index + off:len];
}

<*
 Return the full case mapping of the codepoint. If there is no case mapping for
 the codepoint at all, a slice containing the codepoint itself is returned.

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

	ptr[0] = cp;
	return ptr[:1];
}

<*
 Wrapper over UnicodeView.next(), that automatically maps the codepoint to the
 given case. This will handle context dependent behaviour such as final sigma.

 @param [&inout] view
 @require ptr.len >= MAX_MAP_LEN
 @return "Note that returned slice will not always be from 'ptr'"
 @return? UnicodeView.next!, UnicodeView.peek!
*>
fn Char32[]? case_next_codepoint(
	UnicodeCase case_t,
	UnicodeView view,
	Char32[] ptr
) @nodiscard
{
	if (case_t != LOWER) return to_full_case(case_t, view.next(FORWARD)!, ptr);

	Char32 cp = view.peek(FORWARD)!;

	bool final_sigma = false;

	if (cp == 0x03A3)
	{
		// Only convert to final sigma if:
		// There is a cased letter before it.
		// There is no cased letter after it.
		sz pos = view.current_offset();
		defer view.seek(pos)!!;

		bool prev_cased = find_cased(view, BACKWARD)!;

		view.seek(pos)!;
		view.next(FORWARD)!;
		bool next_cased = find_cased(view, FORWARD)!;

		final_sigma = prev_cased && !next_cased;
	}

	view.next(FORWARD)!;

	if (final_sigma)
	{
		ptr[0] = 0x03C2;
		return ptr[:1];
	}
	return to_full_case(case_t, cp, ptr);
}

<*
 True if the first codepoint in direction "dir" that is not case ignorable is
 cased. Moves the view.

 @param [&inout] view
*>
fn bool? find_cased(UnicodeView view, UnicodeDirection dir) @local
{
	while (true)
	{
		Char32 cp;
		if (@try_catch(cp, view.next(dir), NO_MORE_ELEMENT)!) return false;
		if (!unicode::codepoint_is_valid(cp)) return false;

		if (property::get_properties(cp).case_ignorable) continue;
		return property::get_properties(cp).cased;
	}
}

<*
 Append the string to the DString, using UTF-8 encoding.

 @param [&inout] view
 @param [&inout] dstr
 @return? case_next_codepoint!
*>
fn void? to_full_case_dstr(
	UnicodeCase case_t,
	UnicodeView view,
	DString* dstr
) @maydiscard
{
	Char32[MAX_MAP_LEN] buf;
	Char32 cp;

	UnicodeCaseIterator iter;

	iter.init(view, case_t);

	while (!@try_catch(cp, iter.process(), NO_MORE_ELEMENT)!)
	{
		dstr.append_char32(cp);
	}
}

<*
 Convert the string to the given case in a newly allocated string. This will
 implicitly use the temp allocator.

 @param [&inout] allocator
 @param [&inout] view
*>
fn String? to_full_case_str(
	Allocator allocator,
	UnicodeCase case_t,
	UnicodeView view
) @nodiscard
{
	DString dstr;

	to_full_case_dstr(case_t, view, &dstr)!;
	return dstr.copy_str(allocator);
}

<*
 Check that every codepoint is unchanged by the case mapping. This is a simple
 check.

 @param [&inout] view
 @return? check_text!
*>
fn bool? check_case_str(UnicodeCase case_t, UnicodeView view) @nodiscard
{
	return check_text(case_t, view, false);
}

<*
 Same as check_case_str(), but using the full case mappings.

 @param [&inout] view
 @return? check_text!
*>
fn bool? check_case_str_full(UnicodeCase case_t, UnicodeView view) @nodiscard
{
	return check_text(case_t, view, true);
}

<*
 @param [&inout] view
 @return? check_run!, UnicodeWordIterator.next!
*>
macro bool? check_text(UnicodeCase case_t, UnicodeView view, bool $full) @local
{
	bool cased = false;

	if (case_t != TITLE)
	{
		return check_run(case_t, view, sz::max, &cased, $full)! && cased;
	}

	UnicodeWordIterator witer;
	witer.cursor.init(view);

	while (true)
	{
		UnicodeTextSegment? seg = witer.next(FORWARD);

		if (catch err = seg)
		{
			if (err != NO_MORE_ELEMENT) return err~;
			break;
		}

		view.seek(seg.offset)!;
		if (!check_run(TITLE, view, seg.offset + seg.length, &cased, $full)!)
		{
			return false;
		}
	}

	return cased;
}

<*
 Check codepoints until the offset "end", or the end of the text.

 @param [&inout] view
 @param [&inout] cased : "Set if a cased codepoint is found"
 @return? UnicodeView.next!
*>
macro bool? check_run(
	UnicodeCase case_t,
	UnicodeView view,
	sz end,
	bool* cased,
	bool $full
) @local
{
	UnicodeCase want = case_t;

	while (view.current_offset() < end)
	{
		Char32? cp = view.next(FORWARD);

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

		if (property::get_properties(cp).cased)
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
	Char32[3] buf;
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

module unicode::cases @feat(TESTING & UNICODE_CASING);

import unicode::utf8;
import unicode::encoding;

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

fn void test_check_case() @test
{
	test::@check(check_case(UPPER, 'A'));
	test::@check(!check_case(LOWER, 'A'));
	test::@check(!check_case(TITLE, 'A'));

	test::@check(check_case(LOWER, 'z'));
	test::@check(!check_case(UPPER, 'z'));
	test::@check(!check_case(TITLE, 'z'));

	// Titlecase Dz with caron (U+01C5)
	test::@check(check_case(TITLE, 0x01C5));
	test::@check(!check_case(UPPER, 0x01C5));
	test::@check(!check_case(LOWER, 0x01C5));

	// Non-letter / caseless codepoints
	test::@check(!check_case(UPPER, '0'));
	test::@check(!check_case(LOWER, '0'));
	test::@check(!check_case(TITLE, '0'));
	test::@check(!check_case(UPPER, ' '));
	test::@check(!check_case(LOWER, ' '));
	test::@check(!check_case(TITLE, ' '));
}

fn void test_to_case() @test
{
	test::eq(to_case(UPPER, 'a'), (Char32)'A');
	test::eq(to_case(LOWER, 'A'), (Char32)'a');
	test::eq(to_case(TITLE, 'a'), (Char32)'A');

	// Titlecase ligature Ǆ (U+01C4) -> ǅ (U+01C5), ǆ (U+01C6) -> ǅ (U+01C5)
	test::eq(to_case(TITLE, 0x01C4), (Char32)0x01C5);
	test::eq(to_case(TITLE, 0x01C6), (Char32)0x01C5);
	test::eq(to_case(UPPER, 0x01C6), (Char32)0x01C4);
	test::eq(to_case(LOWER, 0x01C4), (Char32)0x01C6);

	// Unchanged codepoints return themselves
	test::eq(to_case(UPPER, '5'), (Char32)'5');
	test::eq(to_case(LOWER, '5'), (Char32)'5');
	test::eq(to_case(TITLE, '5'), (Char32)'5');
	test::eq(to_case(UPPER, 0x4E00), (Char32)0x4E00);
}

fn void test_to_full_case() @test
{
	Char32[MAX_MAP_LEN] buf;

	// German sharp s (U+00DF) is "SS"
	Char32[] full_eszett = to_full_case(UPPER, 0x00DF, buf[..]);
	test::eq(full_eszett, (Char32[]){ 'S', 'S' });
}

fn void test_case_next_codepoint_final_sigma() @test => @pool()
{
	Char32[MAX_MAP_LEN] buf;

	Utf8View iter_end;
	iter_end.init("A\u03A3");
	Char32[] cp0 = case_next_codepoint(LOWER, &iter_end, buf[..])!!;
	test::eq(cp0, (Char32[]){ 'a' });
	Char32[] cp1 = case_next_codepoint(LOWER, &iter_end, buf[..])!!;
	test::eq(cp1, (Char32[]){ 0x03C2 });
	test::@error(
		case_next_codepoint(LOWER, &iter_end, buf[..]),
		NO_MORE_ELEMENT
	);

	Utf8View iter_punct;
	iter_punct.init("A\u03A3.");
	(void)case_next_codepoint(LOWER, &iter_punct, buf[..])!!;
	test::eq(
		case_next_codepoint(LOWER, &iter_punct, buf[..])!!,
		(Char32[]){ 0x03C2 }
	);
	test::eq(
		case_next_codepoint(LOWER, &iter_punct, buf[..])!!,
		(Char32[]){ '.' }
	);

	Utf8View iter_mid;
	iter_mid.init("A\u03A3B");
	(void)case_next_codepoint(LOWER, &iter_mid, buf[..])!!;
	test::eq(
		case_next_codepoint(LOWER, &iter_mid, buf[..])!!,
		(Char32[]){ 0x03C3 }
	);
	test::eq(
		case_next_codepoint(LOWER, &iter_mid, buf[..])!!,
		(Char32[]){ 'b' }
	);

	// No cased letter before it, so not a final sigma
	Utf8View iter_alone;
	iter_alone.init("\u03A3");
	test::eq(
		case_next_codepoint(LOWER, &iter_alone, buf[..])!!,
		(Char32[]){ 0x03C3 }
	);

	Utf8View iter_space;
	iter_space.init("A \u03A3");
	(void)case_next_codepoint(LOWER, &iter_space, buf[..])!!;
	(void)case_next_codepoint(LOWER, &iter_space, buf[..])!!;
	test::eq(
		case_next_codepoint(LOWER, &iter_space, buf[..])!!,
		(Char32[]){ 0x03C3 }
	);

	// Case-ignorable codepoints are skipped, both before and after
	Utf8View iter_dot_before;
	iter_dot_before.init("A.\u03A3");
	test::eq(to_full_case_str(tmem, LOWER, &iter_dot_before)!!, "a.\u03C2");

	Utf8View iter_dot_after;
	iter_dot_after.init("A\u03A3.B");
	test::eq(to_full_case_str(tmem, LOWER, &iter_dot_after)!!, "a\u03C3.b");
}

fn void test_to_title_case_str() @test => @pool()
{
	Utf8View iter;
	iter.init("hELLO wORLD, don't");
	test::eq(to_full_case_str(tmem, TITLE, &iter)!!, "Hello World, Don't");

	// The end of each word gets a final sigma
	Utf8View iter_sigma;
	iter_sigma.init("ΟΔΟΣ ΟΔΟΣ");
	test::eq(
		to_full_case_str(tmem, TITLE, &iter_sigma)!!,
		"Οδο\u03C2 Οδο\u03C2"
	);
}

fn void test_to_full_case_str_and_strd() @test => @pool()
{
	Utf8View iter;
	iter.init("Straße");
	String upper = to_full_case_str(tmem, UPPER, &iter)!!;
	test::eq(upper, "STRASSE");

	Utf8View iter_sigma;
	iter_sigma.init("ΛΟΓΟΣ");
	DString dstr;
	dstr.init(tmem);
	to_full_case_dstr(LOWER, &iter_sigma, &dstr)!!;
	test::eq(dstr.str_view(), "λογο\u03C2");

	Utf8View iter_final;
	iter_final.init("ΛΟΓΟ\u03A3");
	String lower_final = to_full_case_str(tmem, LOWER, &iter_final)!!;
	test::eq(lower_final, "λογο\u03C2");
}

fn void test_title_special_case() @test => @pool()
{
	// The fi ligature (U+FB01) titlecases to two codepoints
	Utf8View iter;
	iter.init("\uFB01sh");
	test::eq(to_full_case_str(tmem, TITLE, &iter)!!, "Fish");
}

fn void test_process_at_end() @test
{
	Utf8View view;
	view.init("a");
	UnicodeCaseIterator iter;
	iter.init(&view, UPPER);

	test::eq(iter.process()!!, (Char32)'A');
	test::@error(iter.process(), NO_MORE_ELEMENT);
	test::@error(iter.process(), NO_MORE_ELEMENT);
}

macro bool check(UnicodeCase case_t, String str) @local
{
	Utf8View iter;
	iter.init(str);
	return check_case_str(case_t, &iter)!!;
}

macro bool check_full(UnicodeCase case_t, String str) @local
{
	Utf8View iter;
	iter.init(str);
	return check_case_str_full(case_t, &iter)!!;
}
