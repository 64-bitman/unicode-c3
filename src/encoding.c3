<* Common definitions for encodings of Unicode *>
// TODO: store previous offset in views, to improve speed
// TODO: add CI tests
module unicode::encoding;

<* Represents a view of source text *>
interface UnicodeView : UnicodeIterator
{
	fn Char32? next(UnicodeDirection dir);
	fn Char32? peek(UnicodeDirection dir);

	<*
	 In units of whatever the view is using (is not always bytes!)

	 @ensure return >= 0
	*>
	fn sz current_offset();

	<*
	 @param idx : "Position to seek to, in iterator defined units"
	*>
	fn void? seek(sz idx);

	<*
	 Return true if the entire view is ASCII. This is calculated once then
	 reused.
	*>
	fn bool is_ascii();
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

<* View over an array of Char32 codepoints *>
struct UnicodeCodepointView (UnicodeView)
{
	Char32[] arr;
	sz offset;
	bitstruct ascii : char
	{
		bool calculated : 0;
		bool yes : 1;
	}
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
 @return? NO_MORE_ELEMENT
*>
fn Char32? UnicodeCodepointView.next(&self, UnicodeDirection dir) @dynamic
{
	sz target = self.offset + dir;

	if (target < 0 || target > self.arr.len) return NO_MORE_ELEMENT~;

	self.offset = target;
	return self.arr[dir == FORWARD ? target - 1 : target];
}

fn Char32? UnicodeCodepointView.process(&self) @dynamic
{
	return self.next(FORWARD);
}

<*
 @return? NO_MORE_ELEMENT
*>
fn Char32? UnicodeCodepointView.peek(&self, UnicodeDirection dir) @dynamic
{
	sz prev_off = self.offset;
	Char32 cp   = self.next(dir)!;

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

<*
 @param idx : "Offset in codepoints"
 @return? NO_MORE_ELEMENT
*>
fn void? UnicodeCodepointView.seek(&self, sz idx) @dynamic
{
	if (idx < 0 || idx > self.arr.len) return NO_MORE_ELEMENT~;
	self.offset = idx;
}

fn bool UnicodeCodepointView.is_ascii(&self) @dynamic
{
	if (self.ascii.calculated) return self.ascii.yes;

	self.ascii.yes = true;
	foreach (cp : self.arr)
	{
		if (cp >= 0x80)
		{
			self.ascii.yes = false;
			break;
		}
	}
	self.ascii.calculated = true;
	return self.ascii.yes;
}
