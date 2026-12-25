<* Routines for handling cases of codepoints *>
module unicode::cases @feat(!NO_UNICODE_CASING);

$featdef NO_UNICODE_CASING;
import unicode::data @public;

struct UnicodeCaseMapping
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
 Get the special case codepoint sequence of the case mapping, or an empty slice
 if there isn't one.
*>
macro Char32[] get_special_case($name, UnicodeCaseMapping* map) @local
{
	if (map.special.upper == 0 && map.special.lower == 0
		&& map.special.title == 0)
	{
		assert(map.special.index == 0);
		return {};
	}

	sz index = map.special.index;
	sz len;
	sz off;

	$if $name == "upper":
		len = map.special.upper;
		off = 0;
	$endif
	$if $name == "lower":
		len = map.special.lower;
		off = map.special.upper;
	$endif
	$if $name == "title":
		len = map.special.title;
		off = map.special.upper + map.special.lower;
	$endif

	return data::CASE_TABLE[index + off:len];
}

<*
 Return the case mapping info of the codepoint, as is from the Unicode data
 files.

 @require unicode::codepoint_is_valid(codepoint)
*>
fn UnicodeCaseMapping get_case_mapping(Char32 codepoint) @nodiscard
{
	return data::@get_value("CASE_MAPPINGS", codepoint) ?? {};
}

module unicode::cases @feat(TESTING);
