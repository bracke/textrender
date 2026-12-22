--  The 391 standard strings of the Compact Font Format (Adobe Technical
--  Note #5176, Appendix A): string ids 0 .. 390, which every CFF font may use
--  without storing them, for glyph names in charsets and encodings.
private package Textrender.Fonts.CFF_Standard_Strings is

   --  How many standard strings there are.
   Count : constant := 391;

   --  A standard string.
   --
   --  @param SID The string id, 0 .. Count - 1.
   --  @return The string; "" for an id past the standard ones.
   function Standard_String (SID : Natural) return String;

   --  The id of a standard string.
   --
   --  @param Name The string.
   --  @return Its id, or -1 when Name is not a standard string.
   function Standard_SID (Name : String) return Integer;

end Textrender.Fonts.CFF_Standard_Strings;
