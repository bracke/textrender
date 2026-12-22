--  Reading OpenType layout tables (GPOS here): coverage and class
--  definitions, and the lookups a feature of every script's default language
--  system names. Shared by pair kerning and mark attachment.
--
--  Every read goes through the bounded readers, which answer 0 past the end
--  of the font, so a hostile or truncated table yields nothing rather than an
--  exception, and every count read is capped.
private package Textrender.Fonts.Layout_Tables is

   --  How many script, feature, lookup and subtable records a scan reads at
   --  most. Real fonts stay far below this; a hostile count cannot make a
   --  scan slow.
   Max_Records : constant := 1_024;

   --  @return Whether the four bytes at Offset spell Tag.
   function Tag_Is (F : Font; Offset : Natural; Tag : String) return Boolean;

   --  @return The glyph's coverage index in a Coverage table; -1 when not covered.
   function Coverage_Index (F : Font; Table, Glyph : Natural) return Integer;

   --  @return The glyph's class in a ClassDef table; 0 for none or for no table.
   function Class_Of (F : Font; Table, Glyph : Natural) return Natural;

   --  Call Visit with the index of each lookup that a Feature feature of
   --  some script's default language system names, in feature order. A
   --  lookup named twice is visited twice; Visit deduplicates.
   --
   --  @param GPOS Where the GPOS table starts.
   procedure For_Each_Lookup
     (F       : Font;
      GPOS    : Natural;
      Feature : String;
      Visit   : not null access procedure (Lookup_Index : Natural));

   --  Call Visit with each subtable of the lookup, its offset and its type,
   --  resolving Extension (type 9) subtables to the subtable they point at.
   procedure For_Each_Subtable
     (F            : Font;
      GPOS         : Natural;
      Lookup_Index : Natural;
      Visit        : not null access procedure (Offset, Kind : Natural));

end Textrender.Fonts.Layout_Tables;
