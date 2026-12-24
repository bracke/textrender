--  Vertical forms: the glyphs a font draws in vertical writing in place of
--  its horizontal ones, from GSUB single substitutions. Index finds the
--  subtables of the 'vrt2' feature, else of the 'vert' feature, for one
--  language: first the language system records of that tag (the DFLT
--  script's, else every script's), then, when none names either feature or
--  no language is asked for, the DFLT script's default language system, or
--  when that names neither, every script's default language system. Lookup
--  type 1 (formats 1 and 2), also behind Extension (type 7) lookups; other
--  lookup types are skipped. Substitute then applies them, lookup by lookup
--  in lookup list order, with binary searches only.
--
--  Every read goes through the bounded readers, and every subtable, coverage
--  table and substitute must lie inside the GSUB table, so a hostile or
--  truncated table yields no substitution rather than an exception.
private package Textrender.Fonts.Vertical_Forms is

   --  Find F's GSUB table, recording it in F. Call once F's table directory
   --  has been read and F is marked loaded.
   --
   --  @param F The font.
   procedure Find_Table (F : in out Font);

   --  Find F's vertical substitution subtables for a language.
   --
   --  @param F The font, its table found.
   --  @param Language The language system tag, or Default_Language.
   --  @param Into The subtables.
   procedure Index (F : Font; Language : Language_Tag; Into : out Vertical_Index);

   --  The vertical form of a glyph.
   --
   --  @param F The font, its table found.
   --  @param Forms Subtables Index found for F.
   --  @param Glyph The glyph's index.
   --  @return The glyph the substitutions give; Glyph itself when none applies.
   function Substitute (F : Font; Forms : Vertical_Index; Glyph : Natural) return Natural;

end Textrender.Fonts.Vertical_Forms;
