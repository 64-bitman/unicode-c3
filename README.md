# Unicode text processing library for C3

This library provides Unicode text processing, currently it supports:
- A lossy UTF-8 implementation (alongside the existing c3 stdlib)
- Accessing several properties and general category of codepoints
- Grapheme and word segmentation (possibly sentence also?)
- Case conversion and detection (both simple and full)

Planned features:
- UTF-16 support
- Normalization
- Case folding/caseless matching
- Getting display width (for terminal programs)

Custom defined features are used to allow you to only include the Unicode data
tables that are needed.

C3 version 0.8.7 is required, due to the use of `$featdef`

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
