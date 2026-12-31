--  Ligature substitution (GSUB lookup type 4), for a whole sequence at once.
private package Textrender.Fonts.Ligatures is

   --  @param Feature The four letters of a GSUB feature.
   --  @return The glyph F's Feature makes of exactly Glyphs; 0 for none.
   function Find
     (F       : Font;
      Glyphs  : Glyph_List;
      Feature : String) return Natural;

end Textrender.Fonts.Ligatures;
