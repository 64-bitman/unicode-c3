# Unicode text processing library for C3

This library provides Unicode 18.0 text processing, currently it supports:
- A lossy UTF-8/UTF-16 implementation (alongside the existing c3 stdlib)
- Accessing several properties and general category of codepoints
- Grapheme and word segmentation
- Case conversion and detection (both simple and full)
- Normalization
- Case folding/caseless matching
- Getting display width (for terminal programs)

Planned features:
- Line break detection

Unused features of this library should be optimized out by the compiler, or you
can directly disable them using the `NO_UNICODE_*` features.

The scope of this library only handles general text processing, and does not
handle locale dependent cases.

C3 version 0.8.8 is required

# Getting started

Add the library to the `lib/` directory in your project. For example, as a git
submodule:
```
git submodule add https://github.com/64-bitman/unicode-c3.git lib/unicode.c3l
```

Then update your `project.json`:
```json
"dependency-search-paths": [ "lib" ],
"dependencies": [ "unicode" ]
```

# Running tests

Use the existing `c3c` testing infrastructure:
```
c3c test
```

# Overview

## UnicodeView

The `encoding`, `utf8`, and `utf16` modules provide a way to iterator over
source text.

The UTF-8 and UTF-16 views can be of two types of `UnicodeInvalidStrategy`.
`ERROR` will raise a fault upon encountering invalid UTF-8/16 text, while
`LOSSY` will use Unicode's `U+FFFD Substitution of Maximal Subparts` algorithm
to handle invalid sequences.

Note that the UTF-16 view takes in byte slices so it has to know what endianness
to use.

```c3:examples/main.c3:s:unicodeview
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
```

## Properties and General Categories

The `property` and `category` modules provide a way to access the various
properties/general category of codepoints. The main structures are
`UnicodeProperty` and `UnicodeGeneralCategory`.

You can disable these modules using the `NO_UNICODE_PROPERTIES` and
`NO_UNICODE_CATEGORIES` features.


```c3:examples/main.c3:s:propcat
	// If the codepoint is alphabetic
	io::printfn("%s", property::get_properties(0x16E70).alphabetic);

	// Get the general category of the codepoint
	io::printfn("%s", category::get_category(0x16E70));
```

## Text Segmentation

The `segment`, `grapheme`, and `word` modules provide iterators for graphemes
and word **boundaries**, as specified in `UAX#29`. The `segment` module provides
common definitions for the `word` and `grapheme` modules.

```c3:examples/main.c3:s:textseg
	view.init("a\u0300 johnathan's");

	UnicodeGraphemeIterator iter;

	iter.init(&view);

	// Should print 3 ('a' + accent)
	io::printfn("%d", iter.next(FORWARD)!!.length);

```
