with Ada.Strings.Unbounded;

--  What a font file says about itself, for a font chooser: its names and
--  whether its glyphs all have one width. Only the file's table directory and
--  its name, post and OS/2 tables are read, so a folder of large fonts is
--  described without loading any of them (Textrender.Fonts.Load reads the
--  whole file).
package Textrender.Font_Faces is

   --  A face's names, in UTF-8, as its name table gives them: in English
   --  when it has them, else in the first language it has.
   type Face_Description is record
      --  The file is a font whose table directory and names could be read.
      Valid       : Boolean := False;
      --  The family (the typographic family when the font has one, as in
      --  "Noto Sans Mono"), and the style within it ("Bold Italic").
      Family      : Ada.Strings.Unbounded.Unbounded_String;
      Style       : Ada.Strings.Unbounded.Unbounded_String;
      --  The full name ("Noto Sans Mono Bold"); Family and Style joined
      --  when the font gives none.
      Full_Name   : Ada.Strings.Unbounded.Unbounded_String;
      --  Every glyph has one advance: post's isFixedPitch, or an OS/2
      --  PANOSE that says monospaced.
      Fixed_Pitch : Boolean := False;
   end record;

   --  Describe one face of a font file.
   --
   --  @param Path The font file (.ttf, .otf, or a .ttc or .otc collection).
   --  @param Face_Index Which face of a collection, counted from 0; a single
   --    font has only face 0.
   --  @return The face's description; Valid is False when the file cannot be
   --    read, is not a font, has no such face, or names nothing.
   function Describe
     (Path       : String;
      Face_Index : Natural := 0)
      return Face_Description;

end Textrender.Font_Faces;
