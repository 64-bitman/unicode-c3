<* Common definitions for encodings of Unicode *>
module unicode::encoding;

<* Represents a view of source text *>
interface UnicodeView : UnicodeIterator
{
	<*
	 @require n != 0
	 @param n : "Number of codepoints to advance, may be negative to go "
	            "backwards"
	*>
	fn Char32? next(sz n = 1);
	<*
	 @require n != 0
	 @param n : "Number of codepoints to advance, may be negative to go "
	            "backwards"
	 @param [inout] off : "Resulting offset in view units"
	*>
	fn Char32? peek(sz n = 1, sz* off = null);

	<*
	 In units of whatever the view is using (is not always bytes!)

	 @ensure return >= 0
	*>
	fn sz current_offset();
}

<* Represents an iterator that processes a view *>
interface UnicodeIterator
{
	fn Char32? process();
}

constset UnicodeDirection : inline ichar
{
	FORWARD  =  1,
	BACKWARD = -1
}

enum UnicodeInvalidStrategy : char
{
	ERROR, // Raise a fault
	LOSSY  // Use maximal subparts algorithm
}

<*
 @require n != 0
*>
macro UnicodeDirection get_dir(sz n)
{
	if (n < 0) return BACKWARD;
	return FORWARD;
}

<* View over an array of Char32 codepoints *>
struct UnicodeCodepointView (UnicodeView)
{
	Char32[] arr;
	sz offset;
}

fn void UnicodeCodepointView.init(&self, Char32[] codepoints)
{
	self.arr = codepoints;
	self.offset = 0;
}

fn void UnicodeCodepointView.reset(&self)
{
	self.offset = 0;
}

<*
 @require n != 0
 @return? NO_MORE_ELEMENT
*>
fn Char32? UnicodeCodepointView.next(&self, sz n = 1) @dynamic
{
	sz target = self.offset + n;

	if (target < 0 || target > self.arr.len) return NO_MORE_ELEMENT~;

	self.offset = target;
	return self.arr[n > 0 ? target - 1 : target];
}

fn Char32? UnicodeCodepointView.process(&self) @dynamic
{
	return self.next();
}

<*
 @require n != 0
 @param [inout] off
 @return? NO_MORE_ELEMENT
*>
fn Char32? UnicodeCodepointView.peek(&self, sz n = 1, sz* off) @dynamic
{
	sz prev_off = self.offset;
	Char32 cp   = self.next(n)!;

	if (off != null) *off = self.offset;
	self.offset = prev_off;
	return cp;
}

<*
 @ensure return >= 0
 @return "Offset in codepoints"
*>
fn sz UnicodeCodepointView.current_offset(&self) @dynamic
{
	return self.offset;
}
