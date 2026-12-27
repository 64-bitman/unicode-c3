<* Common definitions for encodings of Unicode *>
module unicode::encoding;

interface UnicodeIterator
{
	<* "adv" may be null, (in units of the iterater defined units) *>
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

enum UnicodeDirection : char
{
	FORWARD,
	BACKWARD
}

enum UnicodeInvalidStrategy : char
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
