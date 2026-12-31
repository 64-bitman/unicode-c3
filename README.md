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

A `UnicodeView` is the common interface shared between `Utf8View`, `Utf16View`,
and `UnicodeCodepointView`. It allows objects implementing the `UnicodeIterator`
interface to access codepoints from the source text, independent of the
encoding.

The UTF-8 and UTF-16 views can either use two strategies
(`UnicodeInvalidStrategy`). `ERROR` will raise a fault upon encountering invalid
UTF-8/16 text, while `LOSSY` will use Unicode's `U+FFFD Substitution of Maximal
Subparts` algorithm to handle invalid sequences.

Note that the UTF-16 view takes in byte slices so it has to know what endianness
to use.

```c3

```
