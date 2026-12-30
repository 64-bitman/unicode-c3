# Unicode text processing library for C3

This library provides Unicode text processing, currently it supports:
- A lossy UTF-8/UTF-16 implementation (alongside the existing c3 stdlib)
- Accessing several properties and general category of codepoints
- Grapheme and word segmentation
- Case conversion and detection (both simple and full)
- Normalization
- Case folding/caseless matching

Planned features:
- Line break detection
- Getting display width (for terminal programs)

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

TODO
