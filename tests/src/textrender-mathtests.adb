with Ada.Directories;
with Ada.Streams.Stream_IO;
with AUnit.Assertions;
with Textrender.Fonts.Math;

package body Textrender.MathTests is
   use AUnit.Assertions;
   use Textrender.Fonts;
   use Textrender.Fonts.Math;

   Fonts_Dir : constant String := "fixtures/fonts/";
   Math_Font : constant String := Fonts_Dir & "DejaVuMathTeXGyre.ttf";

   overriding function Name (T : Textrender_Math_Case) return AUnit.Message_String is
     (AUnit.Format ("Textrender MATH table"));

   function Glyph (F : Font; C : Codepoint) return Natural is
      Index : Natural := 0;
   begin
      if not Glyph_Index_Of (F, C, Index) then
         raise Program_Error with "no glyph for" & C'Image;
      end if;
      return Index;
   end Glyph;

   function Bytes_Of (Path : String) return Ada.Streams.Stream_Element_Array is
      use Ada.Streams;
      File : Stream_IO.File_Type;
   begin
      Stream_IO.Open (File, Stream_IO.In_File, Path);
      return Data : Stream_Element_Array (1 .. Stream_Element_Offset (Stream_IO.Size (File))) do
         declare
            Last : Stream_Element_Offset;
         begin
            Stream_IO.Read (File, Data, Last);
         end;
         Stream_IO.Close (File);
      end return;
   end Bytes_Of;

   procedure Test_Constants (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      F, Plain, Empty : Font;
   begin
      Assert (Load (F, Math_Font) = Loaded, "DejaVu Math TeX Gyre loads");
      Assert (Has_Math (F), "it has a MATH table");
      Assert (not Has_Math (Empty) and then Math_Constant (Empty, Axis_Height) = 0, "an unloaded font has none");
      Assert (Load (Plain, Fonts_Dir & "ImagelibCFF2Test.otf") = Loaded and then not Has_Math (Plain)
              and then Math_Constant (Plain, Fraction_Rule_Thickness) = 0
              and then Variant_Count (Plain, 1, True) = 0 and then Min_Connector_Overlap (Plain) = 0,
              "a font without MATH answers 0");
      --  The values, as the table holds them.
      Assert (Math_Constant (F, Script_Percent_Scale_Down) = 80, "script scale");
      Assert (Math_Constant (F, Script_Script_Percent_Scale_Down) = 65, "script-script scale");
      Assert (Math_Constant (F, Delimited_Sub_Formula_Min_Height) = 1333, "delimited formula height");
      Assert (Math_Constant (F, Display_Operator_Min_Height) = 1333, "display operator height");
      Assert (Math_Constant (F, Math_Leading) = 120, "the first value record");
      Assert (Math_Constant (F, Axis_Height) = 275, "the axis");
      Assert (Math_Constant (F, Subscript_Shift_Down) = 277, "subscript shift");
      Assert (Math_Constant (F, Superscript_Shift_Up) = 381, "superscript shift");
      Assert (Math_Constant (F, Space_After_Script) = 40, "space after a script");
      Assert (Math_Constant (F, Lower_Limit_Baseline_Drop_Min) = 511, "lower limit drop");
      Assert (Math_Constant (F, Fraction_Numerator_Display_Style_Shift_Up) = 635, "display numerator");
      Assert (Math_Constant (F, Fraction_Rule_Thickness) = 64, "fraction rule");
      Assert (Math_Constant (F, Overbar_Rule_Thickness) = 52, "overbar rule");
      Assert (Math_Constant (F, Radical_Kern_Before_Degree) = 40, "kern before a degree");
      Assert (Math_Constant (F, Radical_Kern_After_Degree) = -526, "the last value record, negative");
      Assert (Math_Constant (F, Radical_Degree_Bottom_Raise_Percent) = 55, "the trailing percentage");
      Reset (F);
      Reset (Plain);
   end Test_Constants;

   procedure Test_Glyph_Info (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      F : Font;
      X : Integer;
      Found : Boolean;
   begin
      Assert (Load (F, Math_Font) = Loaded, "loads");
      Assert (Italic_Correction (F, Glyph (F, 16#222B#)) = 153, "an integral's italic correction");
      Assert (Italic_Correction (F, Glyph (F, Character'Pos ('f'))) = 88, "f's");
      Assert (Italic_Correction (F, Glyph (F, Character'Pos ('('))) = 0, "none for a parenthesis");
      Top_Accent_Attachment (F, Glyph (F, Character'Pos ('a')), X, Found);
      Assert (Found and then X = 263, "an accent over a sits at 263");
      Top_Accent_Attachment (F, Glyph (F, Character'Pos ('f')), X, Found);
      Assert (Found and then X = 310, "and over f at 310");
      Top_Accent_Attachment (F, Glyph (F, Character'Pos ('(')), X, Found);
      Assert (not Found and then X = 0, "none given for a parenthesis");
      Assert (Is_Extended_Shape (F, Glyph (F, 16#222B#)) and then Is_Extended_Shape (F, Glyph (F, 16#2211#)),
              "large operators are extended shapes");
      Assert (not Is_Extended_Shape (F, Glyph (F, Character'Pos ('a'))), "a letter is not");
      Reset (F);
   end Test_Glyph_Info;

   procedure Test_Variants (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      F : Font;
      Form, Advance : Natural;
      Paren, Brace, Arrow, Sum : Natural;
      P : Part;
   begin
      Assert (Load (F, Math_Font) = Loaded, "loads");
      Paren := Glyph (F, Character'Pos ('('));
      Brace := Glyph (F, Character'Pos ('{'));
      Arrow := Glyph (F, 16#2192#);
      Sum := Glyph (F, 16#2211#);
      Assert (Min_Connector_Overlap (F) = 40, "connectors overlap by 40 at least");
      Assert (Variant_Count (F, Paren, True) = 7 and then Variant_Count (F, Paren, False) = 0,
              "a parenthesis grows upwards in seven sizes, not sideways");
      Variant (F, Paren, True, 1, Form, Advance);
      Assert (Form = Paren and then Advance = 903, "the first size is itself");
      Variant (F, Paren, True, 7, Form, Advance);
      Assert (Form = 3583 and then Advance = 2591, "the largest");
      Variant (F, Paren, True, 8, Form, Advance);
      Assert (Form = 0 and then Advance = 0, "none past the count");
      Assert (Part_Count (F, Paren, True) = 3 and then Part_Count (F, Paren, False) = 0, "three parts");
      P := Part_At (F, Paren, True, 1);
      Assert (P.Glyph = 3587 and then P.Start_Connector = 0 and then P.End_Connector = 209
              and then P.Full_Advance = 1295 and then not P.Extender, "the bottom part");
      P := Part_At (F, Paren, True, 2);
      Assert (P.Glyph = 3588 and then P.Start_Connector = 418 and then P.End_Connector = 418
              and then P.Full_Advance = 418 and then P.Extender, "the middle part repeats");
      P := Part_At (F, Paren, True, 4);
      Assert (P.Glyph = 0 and then not P.Extender, "a default part past the count");
      Assert (Part_Count (F, Brace, True) = 5 and then Part_At (F, Brace, True, 3).Glyph = 3603
              and then not Part_At (F, Brace, True, 3).Extender and then Part_At (F, Brace, True, 4).Extender,
              "a brace has its middle between two extenders");
      Variant (F, Arrow, False, 2, Form, Advance);
      Assert (Form = 2976 and then Advance = 1257, "the arrow's wider form");
      Assert (Variant_Count (F, Arrow, False) = 2 and then Variant_Count (F, Arrow, True) = 0
              and then Part_Count (F, Arrow, False) = 3 and then Part_At (F, Arrow, False, 2).Extender,
              "an arrow grows sideways");
      Variant (F, Sum, True, 2, Form, Advance);
      Assert (Variant_Count (F, Sum, True) = 2 and then Form = 4232 and then Advance = 1513
              and then Part_Count (F, Sum, True) = 0, "a sum has a display size and no assembly");
      Assert (Assembly_Italic_Correction (F, Glyph (F, 16#222B#), True) = 0
              and then Assembly_Italic_Correction (F, Sum, True) = 0, "no italic correction assembled");
      Reset (F);
   end Test_Variants;

   --  A table that lies: offsets past it, counts beyond any font, another
   --  version. Answers stay bounded and nothing is raised.
   procedure Test_Hostile (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      use Ada.Streams;
      Original : constant Stream_Element_Array := Bytes_Of (Math_Font);
      Math_At : Stream_Element_Offset := 0;
      function Changed (Field : Stream_Element_Offset; High, Low : Stream_Element) return Stream_Element_Array is
      begin
         return Result : Stream_Element_Array := Original do
            Result (Math_At + Field) := High;
            Result (Math_At + Field + 1) := Low;
         end return;
      end Changed;
      F : Font;
      Form, Advance : Natural;
      Paren : Natural;
   begin
      --  The table directory's MATH entry gives where the table is.
      for I in 0 .. 63 loop
         declare
            Record_At : constant Stream_Element_Offset := Original'First + 12 + Stream_Element_Offset (16 * I);
         begin
            if Character'Val (Original (Record_At)) = 'M' and then Character'Val (Original (Record_At + 1)) = 'A'
              and then Character'Val (Original (Record_At + 2)) = 'T'
              and then Character'Val (Original (Record_At + 3)) = 'H'
            then
               Math_At := Original'First;
               for K in 8 .. 11 loop
                  Math_At := Math_At + Stream_Element_Offset (Original (Record_At + Stream_Element_Offset (K)))
                    * 256 ** (11 - K);
               end loop;
            end if;
         end;
      end loop;
      Assert (Math_At > 0, "the MATH table is found");
      --  Version 2: not read.
      Assert (Load_From_Memory (F, Changed (0, 0, 2)) = Loaded, "loads with version 2");
      Paren := Glyph (F, Character'Pos ('('));
      Assert (not Has_Math (F) and then Math_Constant (F, Axis_Height) = 0 and then Variant_Count (F, Paren, True) = 0
              and then Part_Count (F, Paren, True) = 0 and then Italic_Correction (F, 1) = 0,
              "another version is not read");
      Reset (F);
      --  Each subtable's offset pointing far past it.
      for Field in Stream_Element_Offset'(4) .. 8 loop
         if Field mod 2 = 0 then
            Assert (Load_From_Memory (F, Changed (Field, 16#FF#, 16#FF#)) = Loaded, "loads");
            declare
               Sink : Integer := 0;
               Found : Boolean;
               X : Integer;
            begin
               for N in Constant_Name loop
                  Sink := Sink + Math_Constant (F, N) mod 7;
               end loop;
               for G in 0 .. 4_400 loop
                  Sink := Sink + Italic_Correction (F, G) mod 3;
                  Top_Accent_Attachment (F, G, X, Found);
                  Assert (Variant_Count (F, G, True) <= Max_Variants
                          and then Variant_Count (F, G, False) <= Max_Variants
                          and then Part_Count (F, G, True) <= Max_Parts, "counts stay capped");
                  Variant (F, G, True, Max_Variants, Form, Advance);
                  Sink := Sink + Part_At (F, G, False, Max_Parts).Full_Advance mod 5
                    + (if Is_Extended_Shape (F, G) then 1 else 0);
               end loop;
               Assert (Sink >= 0, "read through");
            end;
            Reset (F);
         end if;
      end loop;
      --  Counts beyond any font: the vertical glyphs, and the variants of a parenthesis.
      Assert (Load_From_Memory (F, Original) = Loaded, "loads unchanged");
      Paren := Glyph (F, Character'Pos ('('));
      Assert (Variant_Count (F, Paren, True) = 7, "unchanged, seven");
      Reset (F);
      --  Fewer vertical constructions than glyphs covered: the second glyph,
      --  a closing parenthesis, then has none. (The count sits at 11546 in
      --  this font's table.)
      Assert (Load_From_Memory (F, Changed (11_546, 0, 1)) = Loaded, "loads with one construction");
      Assert (Variant_Count (F, Glyph (F, Character'Pos ('(')), True) = 7
              and then Variant_Count (F, Glyph (F, Character'Pos (')')), True) = 0, "past the count, none");
      Reset (F);
      --  An italic correction in the parenthesis's assembly, at 15212.
      Assert (Load_From_Memory (F, Changed (15_212, 0, 100)) = Loaded, "loads with an italic correction");
      Assert (Assembly_Italic_Correction (F, Glyph (F, Character'Pos ('(')), True) = 100
              and then Assembly_Italic_Correction (F, Glyph (F, Character'Pos ('(')), False) = 0,
              "an assembly's italic correction");
      Reset (F);
      Assert (Ada.Directories.Exists (Math_Font), "fixture");
   end Test_Hostile;

   --  A glyph's ink, from the font of the chain that draws it.
   procedure Test_Glyph_Ink (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      R : Textrender.Renderer;
      Up, Down, X_Up, X_Down, G_Up, G_Down : Float;
   begin
      Assert (Textrender.Glyph_Ink (R, Character'Pos ('x'), Up, Down) = Textrender.Font_Not_Loaded,
              "before a font");
      Assert (Textrender.Load_Font (R, Path => Math_Font, Pixel_Size => 100, Cell_Width => 50, Cell_Height => 120,
                                    Atlas_Width => 256, Atlas_Height => 256) = Textrender.Success, "load");
      Assert (Textrender.Glyph_Ink (R, Character'Pos ('X'), Up, Down) = Textrender.Success
              and then Textrender.Glyph_Ink (R, Character'Pos ('x'), X_Up, X_Down) = Textrender.Success
              and then Textrender.Glyph_Ink (R, Character'Pos ('g'), G_Up, G_Down) = Textrender.Success,
              "found");
      Assert (Up > X_Up + 10.0 and then Up < 100.0 and then abs Down < 2.0 and then G_Down > 10.0
              and then abs (X_Up - G_Up) < 5.0, "the ink" & Up'Image & X_Up'Image & G_Down'Image);
      Assert (Textrender.Glyph_Ink (R, Character'Pos (' '), Up, Down) = Textrender.Success
              and then Up = 0.0 and then Down = 0.0, "a space has none");
      Assert (Textrender.Glyph_Ink (R, 16#E000#, Up, Down) = Textrender.Glyph_Missing, "a missing glyph");
   end Test_Glyph_Ink;

   overriding procedure Register_Tests (T : in out Textrender_Math_Case) is
   begin
      AUnit.Test_Cases.Registration.Register_Routine (T, Test_Constants'Access, "MATH constants");
      AUnit.Test_Cases.Registration.Register_Routine (T, Test_Glyph_Info'Access, "MATH glyph information");
      AUnit.Test_Cases.Registration.Register_Routine (T, Test_Variants'Access, "MATH variants and assemblies");
      AUnit.Test_Cases.Registration.Register_Routine (T, Test_Hostile'Access, "a hostile MATH table");
      AUnit.Test_Cases.Registration.Register_Routine (T, Test_Glyph_Ink'Access, "a glyph's ink");
   end Register_Tests;

end Textrender.MathTests;
