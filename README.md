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

## Rendering quality

The default `Classic` mode preserves the existing 8×8 grayscale rasterizer
and metrics. To opt in on a renderer, before or after loading a font, use

```ada
R.Set_Rendering_Options ((Mode => Enhanced, others => <>));
```

`Enhanced` flattens curves adaptively in pixel space, integrates nonzero
winding spans over each pixel, and includes fractional side bearings in
the mask. Draw the returned rectangle at its original size. Use integer
cell origins with `Place_Glyph_In_Cell` for pixel-aligned text. The bitmap
is cropped to the glyph with room for filtering, so bearings and rectangle
sizes can differ from Classic. The grid advance stays the same.

* `Auto_Hint` aligns the baseline and adjusts vertical coordinates using
  the face's x and H heights. It reduces overshoot at those heights and
  the baseline. For upright grayscale text it matches opposing edges,
  centres narrow horizontal and vertical strokes and adjusts their widths
  together. Grid fitting and darkening fade out between 14 and 24 pixels. `Unhinted` leaves the outline coordinates alone.
* `Gamma` defaults to 1.15. Values above 1 increase partial coverage.
  `Darkening` blends in neighbouring ink at small sizes. It defaults to 0.0.
  Use 1.0 and 0.0 respectively for unadjusted coverage.
* `Stripes => RGB` or `BGR` enables filtered horizontal subpixel rendering.
  `LCD_Pixels` holds three coverage bytes per pixel in red, green, blue
  order for either physical stripe order. Blend each channel separately
  against a known opaque background at 1:1 scale. Use grayscale for
  rotated, scaled, transparent or unknown display targets. `Atlas_Pixels`
  still provides a grayscale mask. Both buffers share dirty flags, atlas
  dimensions and coordinates. Reacquire them after growth or option changes.

Options survive reset and font loads. Changing options clears the outline
atlas, increments its generation when loaded and invalidates earlier metrics.
The separate colour image sheet is unaffected.

### Optional native TrueType hinting

The default build needs no FreeType. To enable the font's own TrueType
instructions, install the FreeType development headers and library and
set `TEXTRENDER_HINTS=freetype` when building the application. Set
`FREETYPE_INCLUDE` to the directory containing `ft2build.h` if it differs
from `/usr/include/freetype2`. This build also uses a C compiler.

```ada
R.Set_Rendering_Options ((Mode => Enhanced, Hinting => Native_Hint, others => <>));
```

`Native_Hinting_Available` reports whether the backend was compiled in.
Native hinting uses FreeType to obtain a hinted outline on cache misses.
Missing backend, unsupported outlines and native load failures fall back
to the Ada auto-hinter. Use `Auto_Hint` to avoid running font bytecode.

### Visual comparison

From `tests/`, build the comparison tool and pass a monospaced font path.

```sh
alr exec -- gprbuild -P tests.gpr compare_quality.adb
./bin/compare_quality /usr/share/fonts/truetype/dejavu/DejaVuSansMono.ttf > comparison.pgm
```

The left column shows Classic and the right shows Enhanced at the same
size and cell spacing. View at 100% zoom for editor text on light and dark
backgrounds. The bottom rows show individual pixels enlarged five times.
Regression tests cover upright and italic ASCII at 9, 11, 12, 14, 16, 24
and 48 px on DejaVu Sans Mono.

![DejaVu Sans Mono, Classic on the left and Enhanced on the right](tests/quality-comparison.png)

### Files on Vulkan

The [Files comparison](tests/files-vulkan.png) shows Noto Sans Mono at
13 px in 8 × 16 cells on the dark theme. These rows are cropped from Files
windows on Mesa Lavapipe at 100% scale. The lower section enlarges the
same pixels five times. The first row uses the previous Files executable.
All other rows use Guikit's corrected pixel snapping. An integer glyph width
must reach the screen unchanged, since adding 0.5 before Ada's integer
conversion stretches the quad by a pixel with nearest-neighbour sampling.

Select a row by setting `FILES_TEXT_RENDERING` to `classic`, `enhanced`,
`native` or `dark` when starting Files. Native uses the FreeType build
above. Dark uses Enhanced with gamma 0.75 to reduce partial coverage
when blending light text over a dark background in linear light.

To compare the two portable renderers without a window, run from `tests/`

```sh
alr exec -- gprbuild -P tests.gpr compare_files.adb
./bin/compare_files > files.ppm
```

This [standalone preview](tests/files-comparison.png) uses rounded palette
bytes, linear-light blending and the same grid at 13 and 16 px.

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
