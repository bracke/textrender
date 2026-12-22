--  Pair kerning: the horizontal adjustment between two glyphs set side by
--  side. Index finds, once per font, the GPOS pair-adjustment subtables the
--  'kern' feature selects (PairPos formats 1 and 2, also behind Extension
--  lookups) from every script's default language system, or else the legacy
--  kern table. Adjustment then reads one pair with binary searches only.
--
--  Every read goes through the bounded readers, which answer 0 past the end
--  of the font, so a hostile or truncated table yields no kerning rather
--  than an exception.
private package Textrender.Fonts.Pair_Kerning is

   --  Find F's kerning subtables, recording them in F. Call once F's table
   --  directory has been read and F is marked loaded.
   --
   --  @param F The font.
   procedure Index (F : in out Font);

   --  The adjustment to Left's advance when Right follows it, in font units.
   --
   --  @param F The font, indexed.
   --  @param Left The first glyph's index.
   --  @param Right The second glyph's index.
   --  @return The sum of the adjustments of every kerning lookup; 0 for none.
   function Adjustment
     (F     : Font;
      Left  : Natural;
      Right : Natural) return Integer;

end Textrender.Fonts.Pair_Kerning;
