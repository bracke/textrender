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
