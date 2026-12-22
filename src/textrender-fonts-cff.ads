--  CFF and CFF2 outlines: the table's INDEXes and DICTs read when a font
--  loads (CID-keyed fonts' font dicts and FDSelect, CFF2's variation store
--  for counting blend deltas), and a glyph's Type 2 charstring run into
--  cubic curves -- every path operator, flex, subroutines local and global,
--  the arithmetic operators, seac-style accents through endchar, and CFF2's
--  blend and vsindex at the default instance. Hints are counted, for
--  hintmask's length, and ignored.
--
--  A charstring is bounded as hostile fonts need it to be: subroutines
--  nest at most the caller's Charstring_Bounds.Max_Nesting deep (by default
--  Max_Subroutine_Nesting), the argument stack holds what the format
--  allows, a glyph runs at most Max_Operators operators (by default
--  Max_Charstring_Operators), seac components included, and the points
--  drawn come from the caller's budget. Every read past the end of the font
--  reads 0.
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

   --  The glyph a string id (name-keyed) or CID (CID-keyed) names through
   --  the charset; id 0 is glyph 0.
   --
   --  @param F A font whose CFF table was parsed.
   --  @param Id The string id or CID.
   --  @param Glyph The glyph, 0 when not found.
   --  @return Whether the charset maps Id.
   function Glyph_Of_Id (F : Font; Id : Natural; Glyph : out Natural) return Boolean;

   --  The string id (or CID) the charset gives a glyph.
   --
   --  @param F A font whose CFF table was parsed.
   --  @param Glyph The glyph.
   --  @param Id The id when found.
   --  @return Whether the charset names Glyph.
   function Id_Of_Glyph (F : Font; Glyph : Natural; Id : out Natural) return Boolean;

   --  The string a string id stands for: a standard string or one of the
   --  font's String INDEX.
   --
   --  @param F A font whose CFF table was parsed.
   --  @param SID The string id.
   --  @return The string; "" when there is none.
   function SID_String (F : Font; SID : Natural) return String;

   --  The string id of a string.
   --
   --  @param F A font whose CFF table was parsed.
   --  @param Name The string.
   --  @param SID Its id when found.
   --  @return Whether the font or the standard strings have it.
   function SID_Of_String (F : Font; Name : String; SID : out Natural) return Boolean;

   --  The string id StandardEncoding gives a code (seac's base and accent).
   --
   --  @param Code The code, 0 .. 255.
   --  @return The string id; 0 (.notdef) when the encoding has none.
   function SID_Of (Code : Natural) return Natural;

   --  The glyph a code selects through the built-in encoding.
   --
   --  @param F A font whose CFF table was parsed.
   --  @param Code The code, 0 .. 255.
   --  @param Glyph The glyph, 0 when not found.
   --  @return Whether the encoding maps Code.
   function Glyph_Of_Code (F : Font; Code : Natural; Glyph : out Natural) return Boolean;

end Textrender.Fonts.CFF;
