<* Common definitions for encodings of Unicode *>
module unicode::encoding;

interface UnicodeIterator
{
	fn Char32? next();
	fn Char32? peek();

	<*
	 Seek to the given position in the slice. Return the actual position seeked
	 to. This does not validate if the position is valid.

	 @require pos >= 0
	*>
	fn sz? seek(sz pos);

	<* In units of whatever the iterator is using (is not always bytes!) *>
	fn sz current_offset();

	fn void set_dir(UnicodeDirection dir);
	fn UnicodeDirection get_dir();
}

interface UnicodeView
{
	<*
	 @require n != 0
	 @param n : "Number of codepoints to advance, may be negative to go "
	            "backwards"
	*>
	fn Char32? next(sz n = 1);
	fn Char32? peek(sz n = 1);

	<*
	 In units of whatever the iterator is using (is not always bytes!)

	 @ensure return >= 0
	*>
	fn sz current_offset();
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
fn Char32? UnicodeCodepointView.next(&self, sz n) @dynamic
{
	sz target = self.offset + n;

	if (target < 0 || target > self.arr.len) return NO_MORE_ELEMENT~;

	self.offset = target;

	// Return the last codepoint which was stepped over
	return self.arr[n > 0 ? target - 1 : target];
}

<*
 @require n != 0
 @return? NO_MORE_ELEMENT
*>
fn Char32? UnicodeCodepointView.peek(&self, sz n) @dynamic
{
	sz prev_off = self.offset;
	Char32 cp   = self.next(n)!;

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
 @return? NO_MORE_ELEMENT
*>
fn Char32? UnicodeCodepointIterator.next(&self) @dynamic
{
	bool back = self.dir == BACKWARD;

	if (self.offset == (back ? 0 : self.arr.len)) return NO_MORE_ELEMENT~;

	return back ? self.arr[--self.offset] : self.arr[self.offset++];
}

<*
 @return? NO_MORE_ELEMENT
*>
fn Char32? UnicodeCodepointIterator.peek(&self) @dynamic
{
	sz prev_off = self.offset;
	Char32 cp   = self.next()!;

	self.offset = prev_off;
	return cp;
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
