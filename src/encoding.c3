<* Common definitions for encodings of Unicode *>
module unicode::encoding;

interface UnicodeIterator
{
	<* "adv" may be null *>
	fn Char32? next(sz* adv);
	fn Char32? peek(sz* adv);

	<* In units of whatever the iterator is using (is not always bytes!) *>
	fn sz current_offset();
}

enum UnicodeInvalidStrategy
{
	ERROR, // Raise a fault
	LOSSY  // Return 0xFFFD (Replacement Character)
}

<* Iterates over an array of Char32 codepoints *>
struct UnicodeCodepointIterator (UnicodeIterator)
{
	Char32[] arr;
	sz offset;
}

fn void UnicodeCodepointIterator.init(&self, Char32[] codepoints)
{
	self.arr = codepoints;
	self.offset = 0;
}

fn void UnicodeCodepointIterator.reset(&self)
{
	self.offset = 0;
}

<*
 @param [out] adv : "Number of codepoints (Char32) advanced"
 @return? NO_MORE_ELEMENT
*>
fn Char32? UnicodeCodepointIterator.next(&self, sz* adv) @dynamic
{
	if (self.arr.len == self.offset) return NO_MORE_ELEMENT~;

	if (adv != null) *adv = 1;
	return self.arr[self.offset++];
}

<*
 @param [out] adv : "Number of codepoints (Char32) advanced"
 @return? NO_MORE_ELEMENT
*>
fn Char32? UnicodeCodepointIterator.peek(&self, sz* adv) @dynamic
{
	sz prev_off = self.offset;
	Char32 cp   = self.next(adv)!;

	self.offset = prev_off;
	return cp;
}

<*
 @return "Offset in codepoints"
*>
fn sz UnicodeCodepointIterator.current_offset(&self) @dynamic
{
	return self.offset;
}
