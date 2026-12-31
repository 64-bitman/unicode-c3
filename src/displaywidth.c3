<* Routines for calculating cell display width of Unicode text *>
module unicode::displaywidth @feat(UNICODE_DISPLAY_WIDTH);

$featdef UNICODE_DISPLAY_WIDTH = UNICODE_PROPERTIES & UNICODE_TEXT_SEGMENTATION;

import unicode::encoding;
import unicode::segment;
import unicode::grapheme;
import unicode::property;

<*
 Return the display width of the codepoint. Use grapheme() for more accurate
 results.

 @require unicode::codepoint_is_valid(codepoint)
*>
fn UnicodeDisplayWidth calc_codepoint(Char32 codepoint)
{
	// This property is already tested in property.c3
	return property::get_properties(codepoint).charwidth;
}

<*
 Calculate the display width in cells of the grapheme segment. This does not
 advance the view.

 @param [&inout] view
 @return? UnicodeView.seek!, UnicodeView.next!
*>
fn UnicodeDisplayWidth? calc_grapheme(UnicodeView view, UnicodeTextSegment seg)
{
	sz pos = view.current_offset();

	defer (void)view.seek(pos);

	view.seek(seg.offset)!;

	// Algorithm used here is from the zg library:
	// https://codeberg.org/atman/zg/src/branch/master/src/DisplayWidth.zig
	while (view.current_offset() < seg.offset + seg.length)
	{
		UnicodeDisplayWidth w = calc_codepoint(view.next(FORWARD))!;

		// First non zero width codepoint is used
		if (w == ZERO) continue;

		Char32 next_cp = view.next(FORWARD)!;

		if (view.current_offset() <= seg.offset + seg.length)
		{
			if (next_cp == UnicodeCodepoint.VS15) w = SINGLE;
			if (next_cp == UnicodeCodepoint.VS16) w = DOUBLE;

			if (next_cp > 0x1F3F8 && next_cp <= 0x1F3FF) w = DOUBLE;
		}

		return w;
	}

	return ZERO;
}

<*
 Calculate the display width of the string forwards from the current offset.
 This does not advance the view.

 @param [&inout] view
 @return "-1 if contains control character"
 @return? calc_grapheme!
*>
fn sz calc_string(UnicodeView view)
{
	sz pos = view.current_offset();

	defer (void)view.seek(pos);

	sz total = 0;
	UnicodeDisplayWidth w;

	// ASCII fast path
	if (view.is_ascii())
	{
		while (try cp = view.next(FORWARD))
		{
			w = calc_codepoint(cp);
			if (w == CONTROL) return -1;

			total += w.width;
		}
		return total;
	}

	UnicodeGraphemeIterator giter;

	giter.init(view);

	while (try seg = giter.next(FORWARD))
	{
		w = calc_grapheme(view, seg)!!;

		if (w == CONTROL) return -1;

		total += w.width;
	}

	return total;
}
