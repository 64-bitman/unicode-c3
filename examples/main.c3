module unicodeview;

import std::io;
import unicode::encoding;
import unicode::utf8;
import unicode::property;
import unicode::category;
import unicode::segment;
import unicode::grapheme;
import unicode::word;

fn void main()
{
	io::printfn("Hello world!");

	// code_embedder:unicodeview start
	Utf8View view;

	view.init("Hello 😭 world!", type: LOSSY);

	// Get next codepoint
	io::printfn("U+%04x", view.next(FORWARD)!!);

	// Seek to the byte offset (this will handle cases where its in the middle
	// of a character).
	view.seek(6)!!;

	// peek() does not advance the iterator
	io::printfn("U+%04x", view.peek(FORWARD)!!);

	// This should print space (U+0020)
	io::printfn("U+%04x", view.peek(BACKWARD)!!);

	// Return the current byte offset the iterator is at
	io::printfn("%d", view.current_offset());

	// Returns true if entire string is ASCII (false in this case). This should
	// cache the result.
	io::printfn("%s", view.is_ascii());
	// code_embedder:unicodeview end

	// code_embedder:propcat start
	// If the codepoint is alphabetic
	io::printfn("%s", property::get_properties(0x16E70).alphabetic);

	// Get the general category of the codepoint
	io::printfn("%s", category::get_category(0x16E70));
	// code_embedder:propcat end

	// code_embedder:textseg start
	view.init("a\u0300 johnathan's");

	UnicodeGraphemeIterator iter;

	iter.init(&view);

	// Should print 3 ('a' + accent)
	io::printfn("%d", iter.next(FORWARD)!!.length);

	// code_embedder:textseg end
}
