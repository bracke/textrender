--  Mark attachment: where a combining mark goes on the glyph before it.
--  Index finds, once per font, the GPOS mark-to-base (type 4) and
--  mark-to-ligature (type 5) subtables the 'mark' feature selects and the
--  mark-to-mark (type 6) subtables the 'mkmk' feature selects (also behind
--  Extension lookups), from every script's default language system. Offset
--  then reads one attachment with binary searches only.
--
--  Every read goes through the bounded readers, which answer 0 past the end
--  of the font, so a hostile or truncated table yields no attachment rather
--  than an exception.
private package Textrender.Fonts.Mark_Attachment is

   --  Find F's mark attachment subtables, recording them in F. Call once F's
   --  table directory has been read and F is marked loaded.
   procedure Index (F : in out Font);

   --  Where Mark's origin goes relative to Base's origin, in font units: the
   --  base's anchor for the mark's class less the mark's own anchor. The
   --  first subtable of Kind that covers both glyphs decides.
   --
   --  @param Base The glyph attached to: a base, a ligature or a mark.
   --  @param Component Which ligature component, from 0; past the last means the last.
   procedure Cursive
     (F                : Font;
      Exit_Glyph       : Natural;
      Entry_Glyph      : Natural;
      Found            : out Boolean;
      Exit_X, Exit_Y   : out Integer;
      Entry_X, Entry_Y : out Integer;
      Right_To_Left    : out Boolean);

   procedure Offset
     (F         : Font;
      Base      : Natural;
      Mark      : Natural;
      Kind      : Mark_Attachment_Kind;
      Component : Natural;
      Found     : out Boolean;
      DX, DY    : out Integer);

end Textrender.Fonts.Mark_Attachment;
