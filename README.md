# Textrender

Textrender renders TrueType and OpenType glyphs into a monospace text atlas for
editor-style rendering.

Fonts may have TrueType (glyf) or CFF/CFF2 (OpenType `.otf`) outlines: Type 2
charstrings with subroutines, CID-keyed fonts, seac accents, and CFF2 variable
fonts at their default instance, bounded against hostile fonts (subroutine
nesting, stack depth, operators and points per glyph). Any face of a `.ttc` or
`.otc` collection loads with `Textrender.Fonts.Load (F, Path, Face_Index)`, and
`Textrender.Fonts.Face_Count` counts them; `Load (F, Path)` opens the first.

`Textrender.Fonts.Glyph_Outline` gives a glyph's outline as path segments in
font units -- move, line, quadratic and cubic, composites resolved -- for a
caller that draws it with its own transform, under a caller-given points budget.

`Glyph_Outline` also comes with an `Outline_Status`: `Outline_Complete`, or
why the glyph is not whole -- `Outline_No_Such_Glyph`, `Outline_Budget_Exhausted`,
`Outline_Limit_Exceeded` (operators, subroutine nesting, composite depth or
components) or `Outline_Malformed` (stack errors, missing subroutines or seac
components, reserved operators, decreasing contour end points, data past the
glyph's end) -- so a caller never mistakes part of a glyph for all of it.

A CFF glyph runs at most `Max_Charstring_Operators` (50,000) operators, its
subroutines and seac components included, with subroutines nested at most
`Max_Subroutine_Nesting` (10) deep. A caller with its own limits passes a
`Charstring_Bounds` to the `Glyph_Outline` variant that takes one (nesting up
to `Max_Allowed_Nesting`, 64).

Fonts can be loaded from memory, for a caller holding embedded font bytes:
`Load_From_Memory (F, Data, Face_Index)` reads a TrueType, OpenType or
collection font exactly as `Load` reads the file, and `Load_CFF (F, Data)`
loads a bare CFF font (the Compact Font Format on its own, as PDF embeds
`FontFile3` `/Type1C` and `/CIDFontType0C`), name-keyed or CID-keyed, with its
`Font_Matrix`. A CFF font's charset and built-in encoding are readable:
`Glyph_Of_Name` and `Glyph_Name` (name-keyed), `Glyph_Of_CID` and
`CID_Of_Glyph` (CID-keyed), `CFF_Encoding` and `Glyph_Of_Code`.

`Load_Type1 (F, Data, Clear_Length)` loads a Type 1 font: a PFB, a PFA, or a
PDF `FontFile` stream (pass its `/Length1`, or 0 to find the encrypted part
after `eexec`), binary or hexadecimal. Only fixed tokens are read --
`/FontMatrix` and `/Encoding` in the clear text, `/lenIV`, `/Subrs` and
`/CharStrings` in the decrypted private part -- and no PostScript is run. Its
glyphs draw from their Type 1 charstrings (`Type1_Outlines`), bounded like CFF
glyphs: every path and arithmetic operator, subroutines, seac accents, and the
standard OtherSubrs natively (flex as its two curves, hint replacement as
subroutine 3); any other OtherSubr just returns its arguments. Its charstring
names and built-in encoding (StandardEncoding or the font's own) are read with
the CFF functions above.

Embedded bitmap strikes are read too: `Coverage_Bitmap_For (F, Glyph, Pixel_Size)`
finds a glyph's monochrome or 2-, 4- or 8-bit grey bitmap in an EBLC/EBDT (or
Apple bloc/bdat) strike -- among the strikes holding the glyph, the smallest at
least `Pixel_Size`, else the largest -- and `Read_Coverage` decodes it into
0 .. 255 coverage. Index formats 1 to 5 and image formats 1, 2, 5, 6 and 7 are
read, and composites (8, 9) of those. A font with such strikes and no outlines
loads (`Is_Bitmap_Only`), as a colour-bitmap font does. Every read stays within
the EBDT table and the file; malformed data answers "no bitmap".

The OpenType MATH table is read by `Textrender.Fonts.Math`, for a formula
typesetter: `Has_Math`, every MathConstants value (`Math_Constant`, in font
units or as the table's percentages), italic corrections, top accent
attachments, extended shapes, and each glyph's larger forms in either
direction (`Variant_Count`, `Variant`) and the parts it is assembled from past
the largest (`Part_Count`, `Part_At`, `Min_Connector_Overlap`). Device tables
and MathKernInfo are not read. Every read is bounded and every count capped.

Vertical forms for vertical writing come from GSUB:
`Textrender.Fonts.Vertical_Glyph (F, Glyph)` gives the glyph a font substitutes
under its `vrt2` feature, or under `vert` when `vrt2` leaves the glyph alone (CJK
punctuation, brackets, small kana and the prolonged sound mark; some fonts, such as
Noto CJK for U+FF1A, have a form only in `vert`), and `Has_Vertical_Forms` says
whether it has any. The
DFLT script's default language system is read, or when that names neither
feature, every script's default language system. An optional OpenType language
tag (`Vertical_Glyph (F, Glyph, "JAN ")`; `"ZHS "`, `"ZHT "`, `"ZHH "`, `"KOR "`...)
reads the language system records of that tag first, the DFLT script's, else
every script's, and falls back to the default language systems only when no
such record names either feature; a language system's required feature counts.
`Prepare_Vertical_Forms (F, Language)` reads one language's forms once for the
calls that follow. Single substitutions (lookup type 1, formats 1 and 2, also
behind Extension lookups) only, applied in lookup order. Every subtable,
coverage table and substitute must lie inside GSUB and name a glyph of the
font; malformed data means no substitution.

The public API supports both Unicode codepoint lookup (`Get_Glyph`) and direct
primary-font glyph-index lookup (`Get_Glyph_By_Index`) for callers that perform
text shaping externally.

## Toolchain

Textrender must be built and validated with Alire GNAT 15. The root and tests
crates pin `gnat_native = "=15.2.1"`. Confirm with:

```sh
alr exec -- gnatls --version
```

Do not run plain system `gnat*`, `gnatmake`, `gnatls`, `gnatprove`, or
`gprbuild` in this workspace. Use `alr exec -- ...` for compiler and builder
commands so PATH cannot select a different GNAT installation.

## Build And Test

```sh
alr build
alr exec -- gprbuild -P textrender.gpr
cd tests && alr build
cd tests && ./bin/tests
alr test
```
