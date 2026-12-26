<* Common definitions for encodings of Unicode *>
module unicode::encoding;

interface UnicodeIterator
{
	<* "adv" may be null, (in units of the iterater defined units) *>
	fn Char32? next(sz* adv);
	fn Char32? peek(sz* adv);

	<* This does not check if the position/index is valid *>
	fn Char32? peek_at(sz pos);

	<*
	 Seek to the given position in the slice. Return the actual position seeked
	 to. This should not validate if the position is within the slice.

	 @require pos >= 0
	*>
	fn sz? seek(sz pos);

	<* In units of whatever the iterator is using (is not always bytes!) *>
	fn sz current_offset();

	fn void set_dir(UnicodeDirection dir);
	fn UnicodeDirection get_dir();
}

enum UnicodeDirection
{
	FORWARD,
	BACKWARD
}

enum UnicodeInvalidStrategy
{
	ERROR, // Raise a fault
	LOSSY  // Return 0xFFFD (Replacement Character)
}

<* Iterates over an array of Char32 codepoints *>
struct UnicodeCodepointIterator (UnicodeIterator)
{
	UnicodeDirection dir;
	Char32[] arr;
	sz offset;
}

fn void UnicodeCodepointIterator.init(&self, Char32[] codepoints)
{
	self.arr = codepoints;
	self.offset = 0;
	self.dir = FORWARD;
}

fn void UnicodeCodepointIterator.reset(&self)
{
	self.offset = 0;
}

fn void UnicodeCodepointIterator.set_dir(&self, UnicodeDirection dir) @dynamic
{
	self.dir = dir;
}

fn UnicodeDirection UnicodeCodepointIterator.get_dir(&self) @dynamic
{
	return self.dir;
}

<*
 @param [out] adv : "Number of codepoints (Char32) advanced"
 @return? NO_MORE_ELEMENT
*>
fn Char32? UnicodeCodepointIterator.next(&self, sz* adv) @dynamic
{
	bool back = self.dir == BACKWARD;

	if (self.offset == (back ? 0 : self.arr.len)) return NO_MORE_ELEMENT~;
	if (adv != null) *adv = 1;

	return back ? self.arr[--self.offset] : self.arr[self.offset++];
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
 @param [&inout] iter
*>
macro Char32? peek_at_impl(UnicodeIterator iter, pos) @private
{
	sz prev = iter.current_offset();
	iter.seek(pos)!;
	Char32 cp = iter.peek(null)!;
	iter.seek(prev)!;
	return cp;
}

fn Char32? UnicodeCodepointIterator.peek_at(&self, sz pos) @dynamic
{
	return peek_at_impl(self, pos);
}

<*
 @require pos <= self.arr.len
*>
fn sz? UnicodeCodepointIterator.seek(&self, sz pos) @dynamic
{
	self.offset = pos;
	return pos;
}

<*
 @return "Offset in codepoints"
*>
fn sz UnicodeCodepointIterator.current_offset(&self) @dynamic
{
	return self.offset;
}
