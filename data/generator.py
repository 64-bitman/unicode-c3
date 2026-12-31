import json
import re
from collections.abc import Callable, Iterator
from itertools import chain
from pathlib import Path
from types import NoneType
from typing import Any

UINT_MAX = 0xFFFFFFFF
USHORT_MAX = 0xFFFF
N_CODEPOINTS = 0x110000

BLOCK_SIZE = 1 << 7

# General_Category C3 enum name map
CATEGORY_NAMES = {
    "Lu": "UPPERCASE_LETTER",
    "Ll": "LOWERCASE_LETTER",
    "Lt": "TITLECASE_LETTER",
    "LC": "CASED_LETTER",
    "Lm": "MODIFIER_LETTER",
    "Lo": "OTHER_LETTER",
    "L": "LETTER",
    "Mn": "NONSPACING_MARK",
    "Mc": "SPACING_MARK",
    "Me": "ENCLOSING_MARK",
    "M": "MARK",
    "Nd": "DECIMAL_NUMBER",
    "Nl": "LETTER_NUMBER",
    "No": "OTHER_NUMBER",
    "N": "NUMBER",
    "Pc": "CONNECTOR_PUNCTUATION",
    "Pd": "DASH_PUNCTUATION",
    "Ps": "OPEN_PUNCTUATION",
    "Pe": "CLOSE_PUNCTUATION",
    "Pi": "INITIAL_PUNCTUATION",
    "Pf": "FINAL_PUNCTUATION",
    "Po": "OTHER_PUNCTUATION",
    "P": "PUNCTUATION",
    "Sm": "MATH_SYMBOL",
    "Sc": "CURRENCY_SYMBOL",
    "Sk": "MODIFIER_SYMBOL",
    "So": "OTHER_SYMBOL",
    "S": "SYMBOL",
    "Zs": "SPACE_SEPARATOR",
    "Zl": "LINE_SEPARATOR",
    "Zp": "PARAGRAPH_SEPARATOR",
    "Z": "SEPARATOR",
    "Cc": "CONTROL",
    "Cf": "FORMAT",
    "Cs": "SURROGATE",
    "Co": "PRIVATE_USE",
    "Cn": "UNASSIGNED",
    "C": "OTHER",
}


class DataFile:
    """Represents a file in the UCD database"""

    filepath: Path
    template: dict[
        str, tuple[int, type | Callable]
    ]  # Does not include first codepoint field (field 0)
    compat_range: bool

    def __init__(
        self,
        path: Path,
        template: dict[str, tuple[int, type | Callable]],
        compat_range=False,
    ):
        self.filepath = path
        self.template = template
        self.compat_range = compat_range

    def read(self) -> Iterator[tuple[int, dict[str, Any]]]:
        """
        Read records from the data file, and parse them according to `template`
        """
        with open(self.filepath, "r", encoding="utf-8") as fp:
            first_cp = None

            for line in fp:
                split = line.strip().split("#")

                if len(split) == 0 or len(split[0]) == 0 or split[0][0] == "#":
                    continue

                fields = split[0].split(";")

                assert len(fields) >= 2

                cp_field = fields[0]

                # Handle First> and Last> ranges (seen in UnicodeData.txt)
                if self.compat_range:
                    name_field = fields[1]

                    if ", First>" in name_field:
                        assert first_cp is None

                        first_cp = int(cp_field, base=16)
                        continue  # We will add the first codepoint in the loop
                    elif ", Last>" in name_field:
                        assert first_cp is not None

                        lower_cp = first_cp
                        upper_cp = int(cp_field, base=16)

                # Handle conventional ranges XX..XX
                if ".." in cp_field:
                    cp_range = cp_field.split("..")

                    assert len(cp_range) == 2
                    lower_cp = int(cp_range[0], base=16)
                    upper_cp = int(cp_range[1], base=16)
                elif first_cp is None:
                    lower_cp = upper_cp = int(cp_field, base=16)
                else:
                    assert ", Last>" in name_field
                    first_cp = None

                for cp in range(lower_cp, upper_cp + 1):
                    res: dict[str, Any] = {}

                    for name, t in self.template.items():
                        if t[1] == NoneType:
                            continue

                        # In DerivedCoreProperties.txt, "InCB" has three fields
                        # instead of two
                        if t[0] >= len(fields):
                            field = None
                        else:
                            field = fields[t[0]].strip()

                        if isinstance(t[1], type):
                            if field is None or field == "":
                                res[name] = None
                            else:
                                res[name] = t[1](field)
                        else:
                            res[name] = t[1](res, cp, field)

                    yield (cp, res)


def build_stages(
    records: list[dict[str, Any] | None],
) -> tuple[list[dict[str, Any]], list[int], list[list[int]]]:
    """
    Deduplicate `records` (indexed by codepoint) and build the two stage
    lookup tables for them. Returns (unique records, stage1, stage2)
    """
    assert len(records) == N_CODEPOINTS

    uniq_records: list[dict[str, Any]] = []
    # Maps record (as JSON) to index in "uniq_records"
    record_index: dict[str, int] = {}
    # Index into "uniq_records" for every codepoint
    rmap: list[int] = [USHORT_MAX] * N_CODEPOINTS

    for cp, r in enumerate(records):
        if r is None:
            continue

        # Convert to JSON so its hashable
        key = json.dumps(r, sort_keys=True)
        idx = record_index.get(key)

        if idx is None:
            idx = len(uniq_records)
            record_index[key] = idx
            uniq_records.append(r)

        rmap[cp] = idx

    assert len(uniq_records) < USHORT_MAX

    stage1: list[int] = []
    stage2: list[list[int]] = []

    assert N_CODEPOINTS % BLOCK_SIZE == 0

    for start in range(0, N_CODEPOINTS, BLOCK_SIZE):
        block = rmap[start : start + BLOCK_SIZE]

        # Check if block has not been seen before
        if block not in stage2:
            idx = len(stage2)
            assert idx < UINT_MAX
            stage2.append(block)
        else:
            idx = stage2.index(block)

        stage1.append(idx)

    return uniq_records, stage1, stage2


def print_stages(
    prefix: str, stage1: list[int], stage2: list[list[int]], attr: str = ""
):
    print(f"const ushort[*] {prefix}STAGE1{attr} = {{")
    for b_idx in stage1:
        # Pre-multiply so we don't have to do it at runtime
        assert b_idx * BLOCK_SIZE <= USHORT_MAX
        print(f"\t{b_idx * BLOCK_SIZE},")
    print("};")
    print()

    print(f"const ushort[*] {prefix}STAGE2{attr} = {{")
    for b in stage2:
        for i in b:
            if i == USHORT_MAX:
                print("\tNONE_PROP,")
            else:
                print(f"\t{i},")
    print("};")
    print()


def char_width(cp: int, r: dict[str, Any]) -> str:
    # Use utf8proc's utf8proc_charwidth() function as the reference. We
    # could instead follow what the wcwidth project does (much more
    # complex): https://wcwidth.readthedocs.io/en/latest/specs.html.
    # However keep it simple for now
    category = r.get("UnicodeData.txt", {}).get("General_Category")
    ea = r.get("EastAsianWidth.txt", {}).get("East_Asian_Width")

    if cp == 0x00AD:  # Soft hyphen
        return "SINGLE"
    if category == "Mn":
        return "ZERO"
    if (
        0x3400 <= cp <= 0x4DBF
        or 0x4E00 <= cp <= 0x9FFF
        or 0xF900 <= cp <= 0xFAFF
        or 0x20000 <= cp <= 0x2FFFD
        or 0x30000 <= cp <= 0x3FFFD
    ):
        return "DOUBLE"

    if ea in ("W", "F"):
        return "DOUBLE"
    if ea in ("Na", "H"):
        return "SINGLE"
    if ea == "A":
        return "AMBIGUOUS"

    if category in ("Mc", "Me", "Zl", "Zp", "Cf", "Cs"):
        return "ZERO"
    if category == "Cc":
        return "CONTROL"
    return "SINGLE"


if __name__ == "__main__":

    def get_delta(_, cp, f):
        return int(f, base=16) - cp if f != "" else 0

    unicode_data = DataFile(
        Path("data/ucd/UnicodeData.txt"),
        {
            "General_Category": (2, str),
            "Canonical_Combining_Class": (3, int),
            "Bidi_Class": (4, str),
            "Decomposition_Type/Mapping": (
                5,
                lambda _d, _cp, f: (
                    m[1] if (m := re.match(r"<(.*)>", f)) else None,
                    [int(x, 16) for x in f.split() if not x.startswith("<")],
                ),
            ),
            "Bidi_Mirrored": (9, lambda _d, _cp, f: f == "Y"),
            # Calculate delta from codepoint instead
            "Simple_Uppercase_Mapping": (12, get_delta),
            "Simple_Lowercase_Mapping": (13, get_delta),
            # An empty field means "same as uppercase", a delta of 0 does not
            "Simple_Titlecase_Mapping": (
                14,
                lambda d, cp, f: (
                    get_delta(d, cp, f)
                    if f != ""
                    else d["Simple_Uppercase_Mapping"]
                ),
            ),
        },
        compat_range=True,
    )

    grapheme_break_property = DataFile(
        Path("data/ucd/auxiliary/GraphemeBreakProperty.txt"),
        {"Grapheme_Cluster_Break": (1, str)},
    )

    word_break_property = DataFile(
        Path("data/ucd/auxiliary/WordBreakProperty.txt"),
        {"Word_Break": (1, str)},
    )

    sentence_break_property = DataFile(
        Path("data/ucd/auxiliary/SentenceBreakProperty.txt"),
        {"Sentence_Break": (1, str)},
    )

    derived_core_properties = DataFile(
        Path("data/ucd/DerivedCoreProperties.txt"),
        {
            "Property": (1, (lambda _d, _cp, f: None if f == "InCB" else f)),
            "Indic_Conjunct_Break": (
                2,
                (lambda _d, _cp, f: None if f is None else str(f)),
            ),
        },
    )

    emoji_data = DataFile(
        Path("data/ucd/emoji/emoji-data.txt"), {"Property": (1, str)}
    )

    special_casing_table: list[int] = []
    max_case_map_len = 0  # In codepoints

    def handle_codepoint_list(_, _cp, f) -> list[int]:
        if f == "":
            return []
        return [int(h, base=16) for h in f.split(" ")]

    special_casing = DataFile(
        Path("data/ucd/SpecialCasing.txt"),
        {
            "Lower": (1, handle_codepoint_list),
            "Title": (2, handle_codepoint_list),
            "Upper": (3, handle_codepoint_list),
            "Condition": (4, str),
        },
    )

    derived_normalization_props = DataFile(
        Path("data/ucd/DerivedNormalizationProps.txt"),
        {"Property": (1, str), "Value": (2, str)},
    )

    case_folding = DataFile(
        Path("data/ucd/CaseFolding.txt"),
        {
            "Status": (1, str),
            "Mapping": (
                2,
                (lambda _d, _cp, f: [int(x, 16) for x in f.split()]),
            ),
        },
    )

    east_asian_width = DataFile(
        Path("data/ucd/EastAsianWidth.txt"), {"East_Asian_Width": (1, str)}
    )

    # All properties of each codepoint, indexed by the codepoint itself
    records: list[dict[str, Any]] = [{} for _ in range(N_CODEPOINTS)]

    # Technically we should also apply any unassigned codepoint range overrides
    # here (e.g. EastAsianWidth.txt, LineBreak.txt). However I will keep this
    # library up to date with new Unicode standards as soon as possible, so it
    # shouldnt matter too much. Additionally it can just be hardcoded into the
    # code anyways (which is done in this library).

    decompose_table: list[int] = []
    # "mapping" must be here so this still deduplicates with real records
    no_normalization = {
        "type": None,
        "mapping": [],
        "index": 0,
        "len": 0,
        "ccc": 0,
    }

    max_decompose_len = 0  # In codepoints

    for cp, fields in unicode_data.read():
        records[cp]["CASING"] = {
            "simple_upper": fields.pop("Simple_Uppercase_Mapping"),
            "simple_lower": fields.pop("Simple_Lowercase_Mapping"),
            "simple_title": fields.pop("Simple_Titlecase_Mapping"),
        }

        decomp_type, mapping = fields.pop("Decomposition_Type/Mapping")

        records[cp]["NORM"] = {
            "type": decomp_type,
            "mapping": mapping,
            # Only meaningful if there is a sequence. Using 0 otherwise lets
            # identical records be deduplicated
            "index": len(decompose_table) if mapping else 0,
            "len": len(mapping),
            "ccc": fields.pop("Canonical_Combining_Class"),
        }
        decompose_table.extend(mapping)

        records[cp]["UnicodeData.txt"] = fields

    # Determines the max number of codepoints a codepoint can decompose to fully
    def full_len(cp: int) -> int:
        mapping = records[cp].get("NORM", {}).get("mapping")
        if not mapping:  # can't be decomposed, so it counts as 1
            return 1
        return sum(full_len(c) for c in mapping)

    max_decompose_len = max(map(full_len, range(N_CODEPOINTS)))

    ident_case_table: list[int] = []
    # Maps each NFKC_CF sequence to where it is in "ident_case_table"
    ident_case_index: dict[tuple[int, ...], int] = {}
    # In codepoints, over both CaseFolding.txt and NFKC_CF
    max_case_fold_len = 0

    for cp, fields in derived_normalization_props.read():
        prop: str | None = fields["Property"]
        val: str | None = fields["Value"]

        if prop is None:
            continue

        info = records[cp].setdefault("NORM", {})

        if prop == "Full_Composition_Exclusion":
            info["exclusion"] = True
            continue

        if prop == "NFKC_CF":
            if val is not None:
                cps = [int(c, base=16) for c in val.split()]
            else:
                cps = None
            cps_len = len(cps or [])
            max_case_fold_len = max(max_case_fold_len, cps_len)

            assert cps_len > 0 or cps is None

            if cps is None:
                idx = 1  # Marks "maps to nothing"
            else:
                key = tuple(cps)

                # Only add sequences that are not in the table yet
                if key not in ident_case_index:
                    ident_case_index[key] = len(ident_case_table)
                    ident_case_table.extend(cps)

                idx = ident_case_index[key]

            info["nfkc_casefold_idx"] = idx
            info["nfkc_casefold_len"] = cps_len
            continue

        valmap = {"Y": "YES", "N": "NO", "M": "MAYBE"}

        if prop.endswith("_QC"):
            info[prop] = valmap[val or "Y"]
            continue

    # Invert the canonical pairs: rows[first][second] = composite
    rows: dict[int, dict[int, int]] = {}

    for composite, record in enumerate(records):
        norm = record.get("NORM", {})
        mapping = norm.get("mapping", [])

        # Only canonical (untagged), non-excluded pairs can be composed again
        if (
            norm.get("type") is None
            and len(mapping) == 2
            and not norm.get("exclusion")
        ):
            first, second = mapping
            rows.setdefault(first, {})[second] = composite

    # Flatten the rows into CSR form. Each first codepoint stores where its row
    # starts and how long it is
    comb_second: list[int] = []
    comb_combined: list[int] = []

    for first, row in sorted(rows.items()):
        records[first]["NORM"]["comb_index"] = len(comb_second)
        records[first]["NORM"]["comb_len"] = len(row)

        for second, composite in sorted(row.items()):
            records[second]["NORM"]["comb_is_second"] = True
            comb_second.append(second)
            comb_combined.append(composite)

    assert len(comb_second) <= USHORT_MAX

    for cp, fields in chain(
        grapheme_break_property.read(),
        word_break_property.read(),
        sentence_break_property.read(),
    ):
        records[cp].setdefault("SEGMENTATION", {}).update(fields)

    # Codepoints can have several core properties at once
    for cp, fields in derived_core_properties.read():
        # Indic_Conjunct_Break is a enum, so one codepoint can only have it at
        # once. However codepoints that do not have it still add it as "None".
        assert (
            "Indic_Conjunct_Break" not in records[cp].setdefault("PROPS", {})
            or records[cp].setdefault("PROPS", {})["Indic_Conjunct_Break"]
            is None
        )

        records[cp].setdefault("PROPS", {})["Indic_Conjunct_Break"] = fields[
            "Indic_Conjunct_Break"
        ]

        if fields["Property"] is not None:
            records[cp]["PROPS"].setdefault("Properties", []).append(
                fields["Property"]
            )

    # Core properties, emoji properties, and general categories are combined in
    # one struct.
    for cp, fields in emoji_data.read():
        records[cp].setdefault("PROPS", {}).setdefault("Emoji", []).append(
            fields["Property"]
        )

    for cp, fields in special_casing.read():
        # Ignore conditional mappings
        if fields["Condition"] is not None:
            continue

        upper: list[int] = fields["Upper"]
        lower: list[int] = fields["Lower"]
        title: list[int] = fields["Title"]

        records[cp].setdefault("CASING", {}).update(
            {
                "index": len(special_casing_table),
                "upper": len(upper),
                "lower": len(lower),
                "title": len(title),
            }
        )
        max_case_map_len = max(
            max_case_map_len, len(upper), len(lower), len(title)
        )
        special_casing_table.extend(upper + lower + title)

    simple_case_folding_table: list[int] = []
    full_case_folding_table: list[int] = []

    for cp, fields in case_folding.read():
        status: str = fields["Status"]
        cps: list[int] = fields["Mapping"]
        idx: int | None | tuple[int, int] = None

        if status == "F":
            assert len(cps) > 1
            idx = len(full_case_folding_table)
            full_case_folding_table.extend(cps)
        elif status == "C" or status == "S":
            assert len(cps) == 1

            # Check if simple mapping is the same in UnicodeData.txt. If so,
            # don't add it to the table.
            casing = records[cp].setdefault("CASING", {})

            # Is a delta
            if cp + casing.get("simple_lower") != cps[0]:
                idx = len(simple_case_folding_table)
                simple_case_folding_table.extend(cps)
        else:
            # Turkish
            continue

        clen: int | tuple[int, int] = len(cps) if idx is not None else 0
        max_case_fold_len = max(max_case_fold_len, clen)
        cmap = {"C": "COMMON", "F": "FULL", "S": "SIMPLE", "T": "TURKIC"}

        info = records[cp].setdefault("CaseFolding.txt", {})

        if info.get("status"):
            # Both full and simple
            assert info["status"] == "FULL" or info["status"] == "SIMPLE"
            existing_status: str = info["status"]
            existing_idx: int = info["index"]
            existing_len: int = info["len"]

            # Order is always: (simple, full)
            if existing_status == "SIMPLE":
                assert status == "F"
                idx = (existing_idx, idx or 0)
                clen = (existing_len, clen or 0)
            else:
                assert status == "S"
                idx = (idx or 0, existing_idx)
                clen = (clen or 0, existing_len)
            status = "FULL_SIMPLE"
        else:
            status = cmap[status]

        info.update({"status": status, "index": idx or 0, "len": clen})

    for cp, fields in east_asian_width.read():
        records[cp]["EastAsianWidth.txt"] = fields

    main_records: list[dict[str, Any] | None] = []
    norm_records: list[dict[str, Any] | None] = []

    for cp, record in enumerate(records):
        data = {k: v for k, v in record.items() if k != "NORM"}
        if data:
            # We must set the charwidth here, because it does some calculations
            # that are dependent on the codepoint (not record).
            data["Width"] = char_width(cp, data)

        main_records.append(data if data else None)
        norm_records.append(
            record.get("NORM", no_normalization) if data else None
        )

    uniq_records, stage1, stage2 = build_stages(main_records)
    uniq_norms, norm_stage1, norm_stage2 = build_stages(norm_records)

    print("<* AUTO GENERATED, DO NOT EDIT! *>")
    print("module unicode::data @private;")
    print()
    print("import unicode @public;")
    print()
    print("const ushort NONE_PROP       = ushort::max;")
    print(f"const ushort BLOCK_SIZE      = {BLOCK_SIZE};")
    print(f"const char MAX_CASE_MAP_LEN  = {max_case_map_len};")
    print(f"const char MAX_DECOMPOSE_LEN = {max_decompose_len};")
    print(f"const char MAX_FOLD_LEN      = {max_case_fold_len};")
    print("// c3fmt off")
    print()

    print_stages("", stage1, stage2)
    print_stages(
        "NORM_",
        norm_stage1,
        norm_stage2,
        " @feat(UNICODE_NORMALIZATION | UNICODE_CASE_FOLDING)",  # NFKC_Casefold property is from here
    )

    print(
        "const UnicodeBoundClass[*] BOUND_CLASSES @feat(UNICODE_TEXT_SEGMENTATION) = {"
    )
    for r in uniq_records:
        g: str | None = (
            r.get("SEGMENTATION", {})
            .get("Grapheme_Cluster_Break", "OTHER")
            .upper()
        )
        w: str | None = (
            r.get("SEGMENTATION", {}).get("Word_Break", "OTHER").upper()
        )
        s: str | None = (
            r.get("SEGMENTATION", {}).get("Sentence_Break", "OTHER").upper()
        )

        val = f"{{.grapheme = {g}, .word = {w}, .sentence = {s}}}"

        print(f"\t{val},")

    print("};")
    print()

    print("const UnicodeProperty[*] PROPS @feat(UNICODE_PROPERTIES) = {")
    for r in uniq_records:
        props: list[str] | None = r.get("PROPS", {}).get("Properties")
        indic: str | None = r.get("PROPS", {}).get("Indic_Conjunct_Break")
        emoji: list[str] | None = r.get("PROPS", {}).get("Emoji")

        if indic is None:
            indic = "NONE"
        else:
            indic = indic.upper()

        val = "\t{\n"

        if props is not None and len(props) > 0:
            for p in props:
                val += f"\t\t.{p.lower()},\n"

        val += f"\t\t.indic_conjunct_break = {indic},\n"

        if emoji is not None and len(emoji) > 0:
            for e in emoji:
                e = e.lower()
                if not e.startswith("emoji"):
                    e = f"emoji_{e}"
                val += f"\t\t.{e},\n"

        val += f"\t\t.charwidth = {r['Width']},\n"
        val += "\t}"

        print(f"{val},")

    print("};")
    print()

    print(
        "const UnicodeGeneralCategory[*] CATEGORIES @feat(UNICODE_CATEGORIES) = {"
    )
    for r in uniq_records:
        # "Cn" (unassigned) is used if UnicodeData.txt has no entry
        abbr: str = r.get("UnicodeData.txt", {}).get("General_Category", "Cn")

        print(f"\t{CATEGORY_NAMES[abbr]},")

    print("};")
    print()

    print("const Char32[*] CASE_TABLE @feat(UNICODE_CASING) = {")
    for r in special_casing_table:
        print(f"\t0x{r:04x},")

    print("};")
    print()

    print(
        "const UnicodeCaseMapping[*] CASE_MAPPINGS @feat(UNICODE_CASING) = {"
    )
    for r in uniq_records:
        info: dict[str, int] | None = r.get("CASING")

        if info is None:
            print("\t{},")
            continue

        val = "\t{\n"

        val += f"\t\t.simple_upper = {info['simple_upper']},\n"
        val += f"\t\t.simple_lower = {info['simple_lower']},\n"
        val += f"\t\t.simple_title = {info['simple_title']},\n"
        if "index" in info:
            val += "\t\t.special = {\n"
            val += f"\t\t\t.index = {info['index']},\n"
            val += f"\t\t\t.upper = {info['upper']},\n"
            val += f"\t\t\t.lower = {info['lower']},\n"
            val += f"\t\t\t.title = {info['title']},\n"
            val += "\t\t}\n"
        val += "\t},"
        print(val)

    print("};")
    print()

    print("const Char32[*] DECOMPOSE_TABLE @feat(UNICODE_NORMALIZATION) = {")
    for cp in decompose_table:
        assert cp <= UINT_MAX
        print(f"\t0x{cp:04x},")

    print("};")
    print()

    print(
        "const UnicodeDecomposeProperty[*] DECOMPOSE_PROPS @feat(UNICODE_NORMALIZATION) = {"
    )
    for r in uniq_norms:
        t: str = r.get("type") or "NONE"

        val = "\t{\n"
        val += f"\t\t.tag = {t.upper()},\n"
        val += f"\t\t.index = {r.get('index') or 0},\n"
        val += f"\t\t.len = {r.get('len') or 0},\n"
        val += "\t},"

        print(val)

    print("};")
    print()

    print(
        "const UnicodeComposeProperty[*] COMPOSE_PROPS @feat(UNICODE_NORMALIZATION) = {"
    )
    for r in uniq_norms:
        index: int = r.get("comb_index", 0)
        length: int = r.get("comb_len", 0)

        val = "\t{\n"
        val += f"\t\t.ccc = (UnicodeCCC){r.get('ccc') or 0},\n"
        val += f"\t\t.index = {index},\n"
        val += f"\t\t.len = {length},\n"
        if r.get("comb_is_second"):
            val += "\t\t.is_second,\n"
        if r.get("exclusion"):
            val += "\t\t.exclusion\n"
        val += "\t},"

        print(val)

    print("};")
    print()

    print(
        "const UnicodeNormalizeQCProperty[*] QC_PROPS @feat(UNICODE_NORMALIZATION) = {"
    )
    for r in uniq_norms:
        val = "\t{\n"
        val += f"\t\t.nfc = {r.get('NFC_QC', 'YES')},\n"
        val += f"\t\t.nfd = {r.get('NFD_QC', 'YES')},\n"
        val += f"\t\t.nfkc = {r.get('NFKC_QC', 'YES')},\n"
        val += f"\t\t.nfkd = {r.get('NFKD_QC', 'YES')},\n"
        val += "\t},"
        print(val)

    print("};")
    print()

    for name, table in (
        ("COMB_SECOND", comb_second),
        ("COMB_COMBINED", comb_combined),
    ):
        print(f"const Char32[*] {name} @feat(UNICODE_NORMALIZATION) = {{")
        for c in table:
            print(f"\t0x{c:06x},")

        print("};")
        print()

    print("const Char32[*] SIMPLE_FOLD_TABLE @feat(UNICODE_CASE_FOLDING) = {")
    for cp in simple_case_folding_table:
        print(f"\t0x{cp:04x},")

    print("};")
    print()

    print("const Char32[*] FULL_FOLD_TABLE @feat(UNICODE_CASE_FOLDING) = {")
    for cp in full_case_folding_table:
        print(f"\t0x{cp:04x},")

    print("};")
    print()

    print(
        "const Char32[*] NFKC_CASEFOLD_TABLE @feat(UNICODE_CASE_FOLDING) = {"
    )
    for cp in ident_case_table:
        print(f"\t0x{cp:04x},")

    print("};")
    print()

    print(
        "const UnicodeNFKCCaseFoldProperty[*] NFKC_FOLD_PROPS @feat(UNICODE_CASE_FOLDING) = {"
    )

    for info in uniq_norms:
        print(
            f"\t{{.index = {info.get('nfkc_casefold_idx', 0)}, .len = {info.get('nfkc_casefold_len', 0)}}},"
        )

    print("};")
    print()

    print(
        "const UnicodeCaseFoldProperty[*] FOLD_PROPS @feat(UNICODE_CASE_FOLDING) = {"
    )
    for r in uniq_records:
        info: dict[str, Any] | None = r.get("CaseFolding.txt")

        if info is None:
            print("\t{.status = NONE},")
            continue

        if isinstance(info["index"], tuple):
            assert isinstance(info["len"], tuple)
            val = f"\t{{.status = {info['status']}, .index = {info['index'][0]}, .len = {info['len'][0]}"
            val += f", .index2 = {info['index'][1]}, .len2 = {info['len'][1]}"
            print(f"{val}}},")
        else:
            print(
                f"\t{{.status = {info['status']}, .index = {info['index']}, .len = {info['len']}}},"
            )

    print("};")
    print()

    print("<*")
    print(" @require unicode::codepoint_is_valid(codepoint)")
    print("*>")
    print("macro @get_value($table_name, Char32 codepoint) @nodiscard")
    print("{")
    print(
        "	$assert((BLOCK_SIZE > 0) && ((BLOCK_SIZE & (BLOCK_SIZE - 1)) == 0));"
    )
    print()
    print(
        '	$if $table_name == "DECOMPOSE_PROPS" || $table_name == "COMPOSE_PROPS" || $table_name == "QC_PROPS" || $table_name == "NFKC_FOLD_PROPS":'
    )
    print("		ushort s1 = NORM_STAGE1[codepoint / BLOCK_SIZE];")
    print("		ushort s2 = NORM_STAGE2[s1 + codepoint % BLOCK_SIZE];")
    print("	$else")
    print("		ushort s1 = STAGE1[codepoint / BLOCK_SIZE];")
    print("		ushort s2 = STAGE2[s1 + codepoint % BLOCK_SIZE];")
    print("	$endif")
    print()
    print(
        "	if (@unlikely(s2 == NONE_PROP)) return unicode::UNAVAILABLE_PROPERTY~;"
    )
    print()
    print('	var $table = $eval("data::" +++ $table_name);')
    print()
    print("	assert(s2 < $table.len);")
    print("	return $table[s2];")
    print("}")
