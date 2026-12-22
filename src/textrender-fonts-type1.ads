--  Type 1 fonts (Adobe Type 1 Font Format, 1990): a PFB, a PFA, or the
--  clear and encrypted parts of a PDF FontFile stream, read into the font's
--  buffer and run without PostScript.
--
--  Loading decrypts the eexec portion (binary or hexadecimal) and each
--  charstring, and reads only fixed tokens: /FontMatrix and /Encoding in the
--  clear text; /lenIV, /Subrs and /CharStrings in the private part. Nothing
--  else of the program is interpreted.
--
--  A glyph's charstring is run into cubic curves: every Type 1 path and
--  arithmetic operator, subroutines, seac accents through StandardEncoding,
--  and the four standard OtherSubrs, natively: 0 to 2 flex (drawn as its two
--  curves) and 3 hint replacement (no hints are applied, so it selects
--  subroutine 3). Any other OtherSubr returns its arguments, which is what a
--  renderer without that procedure does; none is ever run. Hints are read
--  and ignored. The bounds are those of CFF: Charstring_Bounds for operators
--  (seac components included) and subroutine nesting, the caller's point
--  budget, a 24-entry argument stack and a 24-entry OtherSubr stack.
private package Textrender.Fonts.Type1 is

   --  The most glyphs and subroutines a font may have.
   Max_Glyphs : constant := 65_535;

   --  Read a Type 1 font into F, which must have been reset: F.Data holds
   --  the rebuilt font and F.T1 its tables (F.T1.Present stays False when it
   --  cannot be read).
   --
   --  @param F The font being loaded.
   --  @param Data The font program.
   --  @param Clear_Length Where the encrypted part starts (a PDF stream's
   --  /Length1), or 0 to find it after the eexec token.
   procedure Parse (F : in out Font; Data : Ada.Streams.Stream_Element_Array; Clear_Length : Natural);

   --  A glyph's outline, step by step.
   --
   --  @param F A Type 1 font.
   --  @param Glyph The glyph.
   --  @param M Glyph space (charstring units) to the caller's space.
   --  @param Emit Called with each step.
   --  @param Budget Points that may still be drawn; spent.
   --  @param Status Kept when not Outline_Complete; else why the outline stopped.
   --  @param Bounds Operators of the whole glyph and subroutine nesting.
   procedure Outline
     (F      : Font;
      Glyph  : Natural;
      M      : Outline_Matrix;
      Emit   : not null access procedure (Segment : Outline_Segment);
      Budget : in out Natural;
      Status : in out Outline_Status;
      Bounds : Charstring_Bounds := Default_Charstring_Bounds);

   --  @param F A Type 1 font.
   --  @param Name A glyph name.
   --  @param Glyph The glyph, 0 when not found.
   --  @return Whether the font has a charstring of that name (.notdef is glyph 0).
   function Glyph_Of_Name (F : Font; Name : String; Glyph : out Natural) return Boolean;

   --  @param F A Type 1 font.
   --  @param Glyph The glyph.
   --  @return Its name; "" for a glyph the font does not have.
   function Glyph_Name (F : Font; Glyph : Natural) return String;

   --  @param F A Type 1 font.
   --  @param Code The code, 0 .. 255.
   --  @param Glyph The glyph, 0 when not found.
   --  @return Whether the built-in encoding maps Code to a glyph other than .notdef.
   function Glyph_Of_Code (F : Font; Code : Natural; Glyph : out Natural) return Boolean;

end Textrender.Fonts.Type1;
