--  CFF and CFF2 outlines: the table's INDEXes and DICTs read when a font
--  loads (CID-keyed fonts' font dicts and FDSelect, CFF2's variation store
--  for counting blend deltas), and a glyph's Type 2 charstring run into
--  cubic curves -- every path operator, flex, subroutines local and global,
--  the arithmetic operators, seac-style accents through endchar, and CFF2's
--  blend and vsindex at the default instance. Hints are counted, for
--  hintmask's length, and ignored.
--
--  A charstring is bounded as hostile fonts need it to be: subroutines
--  nest at most Max_Subroutine_Nesting deep, the argument stack holds what
--  the format allows, a glyph runs at most Max_Charstring_Operators
--  operators, and the points drawn come from the caller's budget. Every
--  read past the end of the font reads 0.
private package Textrender.Fonts.CFF is

   --  Read a font's CFF or CFF2 table, setting F.CFF (Present stays False
   --  when it cannot be read).
   --
   --  @param F The font being loaded.
   --  @param Table Where the table starts in the font's bytes.
   --  @param Version_2 True for a CFF2 table.
   procedure Parse (F : in out Font; Table : Natural; Version_2 : Boolean);

   --  A glyph's outline, step by step.
   --
   --  @param F A font whose CFF or CFF2 table was parsed.
   --  @param Glyph The glyph.
   --  @param M Font units to the caller's space.
   --  @param Emit Called with each step.
   --  @param Budget Points that may still be drawn; spent.
   procedure Outline
     (F      : Font;
      Glyph  : Natural;
      M      : Outline_Matrix;
      Emit   : not null access procedure (Segment : Outline_Segment);
      Budget : in out Natural);

end Textrender.Fonts.CFF;
