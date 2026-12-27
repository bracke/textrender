with AUnit.Assertions;

with Ada.Calendar;
with Ada.Directories;

with Ada.Strings.Unbounded;

with Textrender.Fonts;
with Textrender.Font_Faces;

package body Textrender.OutlineTests is

   use AUnit.Assertions;
   use Textrender.Fonts;

   Fonts_Dir : constant String := "fixtures/fonts/";

   CFF2_Font       : constant String := Fonts_Dir & "ImagelibCFF2Test.otf";
   Seac_Font       : constant String := Fonts_Dir & "ImagelibSeacTest.otf";
   CID_Font        : constant String := Fonts_Dir & "ImagelibCIDTest.otf";
   Hostile_Font    : constant String := Fonts_Dir & "ImagelibHostile.otf";
   Collection_Font : constant String := Fonts_Dir & "ImagelibCollection.otc";

   --  A TrueType font of the host, for the glyf side of Glyph_Outline; the
   --  tests that need it pass without it.
   Glyf_Candidates : constant array (Positive range <>) of access constant String :=
     [new String'("/usr/share/fonts/truetype/dejavu/DejaVuSansMono.ttf"),
      new String'("/usr/share/fonts/TTF/DejaVuSansMono.ttf"),
      new String'("/usr/share/fonts/dejavu-sans-mono-fonts/DejaVuSansMono.ttf")];

   function Glyf_Font return String is
   begin
      for Candidate of Glyf_Candidates loop
         if Ada.Directories.Exists (Candidate.all) then
            return Candidate.all;
         end if;
      end loop;
      return "";
   end Glyf_Font;

   --  What an outline came to: its steps by kind, and its points.
   type Kind_Counts is array (Segment_Kind) of Natural;

   type Outline_Summary is record
      Counts : Kind_Counts := [others => 0];
      Sum_X  : Long_Float := 0.0;
      Sum_Y  : Long_Float := 0.0;
      Points : Natural := 0;
      --  Whether every contour started with Move_To and ended with
      --  Close_Path.
      Closed : Boolean := True;
   end record;

   function Summary
     (F         : Font;
      Glyph     : Natural;
      Budget    : in out Natural;
      Transform : Outline_Matrix := Outline_Identity) return Outline_Summary
   is
      S    : Outline_Summary;
      Open : Boolean := False;

      procedure Point (P : Outline_Point) is
      begin
         S.Sum_X := S.Sum_X + P.X;
         S.Sum_Y := S.Sum_Y + P.Y;
         S.Points := S.Points + 1;
      end Point;

      procedure Each (Segment : Outline_Segment) is
      begin
         S.Counts (Segment.Kind) := S.Counts (Segment.Kind) + 1;
         case Segment.Kind is
            when Move_To =>
               if Open then
                  S.Closed := False;
               end if;
               Open := True;
               Point (Segment.To);
            when Line_To =>
               S.Closed := S.Closed and then Open;
               Point (Segment.To);
            when Quadratic_To =>
               S.Closed := S.Closed and then Open;
               Point (Segment.Control_1);
               Point (Segment.To);
            when Cubic_To =>
               S.Closed := S.Closed and then Open;
               Point (Segment.Control_1);
               Point (Segment.Control_2);
               Point (Segment.To);
            when Close_Path =>
               S.Closed := S.Closed and then Open;
               Open := False;
         end case;
      end Each;
   begin
      Glyph_Outline (F, Glyph, Budget, Each'Access, Transform);
      S.Closed := S.Closed and then not Open;
      return S;
   end Summary;

   function Summary (F : Font; Glyph : Natural) return Outline_Summary is
      Budget : Natural := 1_000_000;
   begin
      return Summary (F, Glyph, Budget);
   end Summary;

   function Glyph_Of (F : Font; C : Codepoint) return Natural is
      G : Natural;
   begin
      Assert (Glyph_Index_Of (F, C, G), "the font maps" & C'Image);
      return G;
   end Glyph_Of;

   function Opened (Path : String) return Font is
   begin
      return F : Font do
         Assert (Load (F, Path) = Loaded, Path & " loads");
      end return;
   end Opened;

   --  A CFF or CFF2 font loads, maps its characters, gives metrics and
   --  bounds, and draws through the Renderer like a TrueType one.
   procedure Test_CFF_Fonts_Load_And_Rasterize (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);

      procedure Check (Path : String; Format : Outline_Format; C : Codepoint) is
         F    : Font := Opened (Path);
         Info : Glyph_Info;
         R    : Renderer;
         M    : Glyph_Metric;
         Full : Boolean := False;
         First, Last : Natural;
      begin
         Assert (Outlines (F) = Format, Path & " has " & Format'Image & ", got " & Outlines (F)'Image);
         Assert (not Is_Bitmap_Only (F), Path & " is not bitmap-only");
         Assert (Lookup_Glyph (F, C, Info) = Glyph_Found, Path & ": the glyph is found");
         Assert (not Info.Is_Empty and then Info.Bounds.X_Max > Info.Bounds.X_Min
                 and then Info.Bounds.Y_Max > Info.Bounds.Y_Min, Path & ": the glyph has bounds");
         Assert (Info.Advance_X > 0 and then Info.Advance_X = Advance_Width (F, Info.Glyph_Index),
                 Path & ": the glyph has its hmtx advance");
         Assert (Ascent (F) > 0 and then Units_Per_Em (F) >= 16, Path & ": font metrics");
         Assert (not Glyph_Data_Range (F, Info.Glyph_Index, First, Last), Path & ": a CFF font has no glyf data");
         Reset (F);

         Assert (Load_Font (R, Path, Pixel_Size => 32, Cell_Width => 32, Cell_Height => 40, Atlas_Width => 128,
                            Atlas_Height => 128) = Success, Path & ": the renderer loads it");
         Assert (Can_Draw (R, C), Path & ": the renderer can draw it");
         Assert (Get_Glyph (R, C, M) = Success, Path & ": Get_Glyph succeeds");
         Assert (M.W > 0 and then M.H > 0 and then M.Advance_X > 0.0, Path & ": the glyph has a bitmap");
         for Row in M.Y .. M.Y + M.H - 1 loop
            for Column in M.X .. M.X + M.W - 1 loop
               Full := Full or else Atlas_Pixels (R) (Row * Atlas_Width (R) + Column) = 255;
            end loop;
         end loop;
         Assert (Full, Path & ": the glyph covers some pixel fully");
         Assert (Get_Glyph (R, C, M, Italic) = Success, Path & ": the italic draws too");
      end Check;
   begin
      Check (CFF2_Font, CFF2_Outlines, Character'Pos ('H'));
      Check (CFF2_Font, CFF2_Outlines, Character'Pos ('O'));
      Check (Seac_Font, CFF_Outlines, Character'Pos ('A'));
      Check (Seac_Font, CFF_Outlines, 16#C1#);
      Check (CID_Font, CFF_Outlines, 16#6F22#);
      Check (CID_Font, CFF_Outlines, 16#304B#);
   end Test_CFF_Fonts_Load_And_Rasterize;

   --  A seac glyph is its base with its accent drawn above it.
   procedure Test_Seac_Accent (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      F       : Font := Opened (Seac_Font);
      Base    : Glyph_Info;
      Accent  : Glyph_Info;
      Base_O  : constant Outline_Summary := Summary (F, Glyph_Of (F, Character'Pos ('A')));
      Accent_O : constant Outline_Summary := Summary (F, Glyph_Of (F, 16#C1#));
   begin
      Assert (Lookup_Glyph (F, Character'Pos ('A'), Base) = Glyph_Found, "A is found");
      Assert (Lookup_Glyph (F, 16#C1#, Accent) = Glyph_Found, "A acute is found");
      Assert (Accent.Bounds.Y_Max > Base.Bounds.Y_Max, "the accent stands above the base");
      Assert (Accent_O.Counts (Move_To) > Base_O.Counts (Move_To), "the accent adds contours");
      Reset (F);
   end Test_Seac_Accent;

   --  Each face of a collection opens, and the old Load opens the first.
   procedure Test_Collection_Faces (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);

      type Face_Check is record
         Format : Outline_Format;
         Code   : Codepoint;
      end record;
      Expected : constant array (Natural range 0 .. 2) of Face_Check :=
        [(CFF2_Outlines, Character'Pos ('O')), (CFF_Outlines, 16#C8#), (CFF_Outlines, 16#5B57#)];
      F : Font;
      G : Natural;
   begin
      Assert (Face_Count (Collection_Font) = 3, "the collection has three faces, got"
              & Face_Count (Collection_Font)'Image);
      Assert (Face_Count (Seac_Font) = 1, "a single font has one face");
      Assert (Face_Count (Fonts_Dir & "NOTICE") = 0, "a text file has none");
      Assert (Face_Count (Fonts_Dir & "missing.otf") = 0, "a missing file has none");

      for Index in Expected'Range loop
         Assert (Load (F, Collection_Font, Index) = Loaded, "face" & Index'Image & " loads");
         Assert (Outlines (F) = Expected (Index).Format, "face" & Index'Image & " has its outlines");
         Assert (Glyph_Index_Of (F, Expected (Index).Code, G) and then G > 0, "face" & Index'Image & " maps its text");
         for Other in Expected'Range loop
            if Other /= Index then
               Assert (not Glyph_Index_Of (F, Expected (Other).Code, G),
                       "face" & Index'Image & " has not face" & Other'Image & "'s text");
            end if;
         end loop;
      end loop;

      Assert (Load (F, Collection_Font, 3) = Load_Failed, "there is no face 3");
      Assert (not Loaded (F), "a failed load leaves nothing loaded");
      Assert (Load (F, Seac_Font, 1) = Load_Failed, "a single font has no face 1");
      Assert (Load (F, Seac_Font, 0) = Loaded, "a single font's face 0 is the font");
      Assert (Load (F, Collection_Font) = Loaded and then Outlines (F) = CFF2_Outlines,
              "Load without a face opens face 0");
      Assert (Load (F, "", 0) = Invalid_Input, "an empty path is invalid input");
      Reset (F);

      declare
         R : Renderer;
         M : Glyph_Metric;
      begin
         Assert (Load_Font (R, Collection_Font, 24, 24, 30, 128, 128) = Success, "the renderer loads face 0");
         Assert (Get_Glyph (R, Character'Pos ('O'), M) = Success and then M.W > 0, "and draws from it");
      end;
   end Test_Collection_Faces;

   --  Glyph_Outline over glyf: quadratics, every contour closed, a
   --  composite resolved, the transform applied, the budget kept.
   procedure Test_TrueType_Outline (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      Path : constant String := Glyf_Font;
      F    : Font;
   begin
      if Path = "" then
         Assert (True, "no DejaVu Sans Mono on this host; skipped");
         return;
      end if;
      Assert (Load (F, Path) = Loaded, "the TrueType font loads");
      Assert (Outlines (F) = TrueType_Outlines, "it has TrueType outlines");
      declare
         O       : constant Natural := Glyph_Of (F, Character'Pos ('O'));
         Plain   : constant Outline_Summary := Summary (F, O);
         Shifted : Outline_Summary;
         E       : constant Outline_Summary := Summary (F, Glyph_Of (F, Character'Pos ('e')));
         E_Acute : constant Outline_Summary := Summary (F, Glyph_Of (F, 16#E9#));
         Budget  : Natural := 1_000_000;
         Small   : Natural := 3;
         Nothing : Outline_Summary;
      begin
         Assert (Plain.Counts (Move_To) = 2 and then Plain.Counts (Close_Path) = 2, "O is two closed contours");
         Assert (Plain.Counts (Quadratic_To) > 0 and then Plain.Counts (Cubic_To) = 0, "O is quadratics");
         Assert (Plain.Closed, "every contour of O is closed");
         Shifted := Summary (F, O, Budget, (1.0, 0.0, 0.0, 1.0, 1_000.0, -50.0));
         Assert (Shifted.Points = Plain.Points
                 and then abs (Shifted.Sum_X - (Plain.Sum_X + 1_000.0 * Long_Float (Plain.Points))) < 1.0E-6
                 and then abs (Shifted.Sum_Y - (Plain.Sum_Y - 50.0 * Long_Float (Plain.Points))) < 1.0E-6,
                 "the transform moves every point");
         Assert (Budget < 1_000_000, "the points are taken off the budget");
         Assert (E_Acute.Counts (Move_To) > E.Counts (Move_To) and then E_Acute.Closed,
                 "a composite comes out with its components' contours");
         Nothing := Summary (F, O, Small);
         Assert (Nothing.Counts = Kind_Counts'[others => 0] and then Small = 3,
                 "a glyph the budget cannot pay for is skipped whole");
      end;
      Reset (F);
   end Test_TrueType_Outline;

   --  Glyph_Outline over CFF: cubics, closed contours, the budget kept.
   procedure Test_CFF_Outline (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      F : Font := Opened (CFF2_Font);
      O : constant Natural := Glyph_Of (F, Character'Pos ('O'));
      Plain : constant Outline_Summary := Summary (F, O);
      Budget : Natural := 2;
      Part   : Outline_Summary;
   begin
      Assert (Plain.Counts (Cubic_To) > 0 and then Plain.Counts (Quadratic_To) = 0, "a CFF2 O is cubics");
      Assert (Plain.Closed and then Plain.Counts (Move_To) >= 1, "its contours are closed");
      Part := Summary (F, O, Budget);
      Assert (Budget = 0 and then Part.Points <= 2 and then Part.Points < Plain.Points,
              "a glyph stops where the budget runs out");
      Reset (F);
   end Test_CFF_Outline;

   --  Hostile charstrings draw within their limits, and fonts cut short
   --  inside their CFF table load or fail cleanly, never raise.
   procedure Test_Hostile_CFF (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      use type Ada.Calendar.Time;
      type Code_List is array (Positive range <>) of Codepoint;
      Hostile : constant Code_List :=
        [16#E000#, 16#E001#, 16#E002#, 16#E003#, 16#E004#, 16#E005#, 16#E0F0#, 16#E0F1#];
      Kanji   : constant Code_List :=
        [16#6F22#, 16#5B57#, 16#306E#, 16#30C6#, 16#30B9#, 16#30C8#, 16#304B#, 16#306A#];
      Start : constant Ada.Calendar.Time := Ada.Calendar.Clock;
      F     : Font := Opened (Hostile_Font);
   begin
      Assert (Outlines (F) = CFF_Outlines, "the hostile font has CFF outlines");
      for Round in 1 .. 20 loop
         for C of Hostile loop
            declare
               S : constant Outline_Summary := Summary (F, Glyph_Of (F, C));
            begin
               Assert (S.Points <= 3 * Max_Charstring_Operators, "a hostile glyph is bounded");
               Assert (S.Closed, "a hostile glyph's contours are still closed");
            end;
         end loop;
      end loop;
      Reset (F);

      declare
         R : Renderer;
         M : Glyph_Metric;
         Status : Status_Code;
      begin
         Assert (Load_Font (R, Hostile_Font, 24, 24, 30, 256, 256) = Success, "the renderer loads it");
         for C of Hostile loop
            Status := Get_Glyph (R, C, M);
            Assert (Status /= Font_Not_Loaded, "a hostile glyph gives a status");
         end loop;
      end;

      for Percent of Code_List'[10, 50, 90] loop
         declare
            Image : constant String := Percent'Image;
            Path  : constant String := Fonts_Dir & "ImagelibTruncated" & Image (Image'First + 1 .. Image'Last) & ".otf";
            R     : Renderer;
            M     : Glyph_Metric;
            Status : Status_Code;
         begin
            Status := Load_Font (R, Path, 24, 24, 30, 256, 256);
            Assert (Status in Success | Font_Load_Failed, Path & " loads or fails cleanly");
            if Status = Success then
               for C of Kanji loop
                  Status := Get_Glyph (R, C, M);
                  Assert (Status /= Font_Not_Loaded, Path & ": a glyph gives a status");
               end loop;
            end if;
         end;
      end loop;
      Assert (Ada.Calendar.Clock - Start < 10.0, "hostile fonts are cut short");
   end Test_Hostile_CFF;

   overriding
   function Name
     (T : Textrender_Outline_Case) return AUnit.Message_String
   is
      pragma Unreferenced (T);
   begin
      return AUnit.Format ("Textrender outline tests");
   end Name;

   --  Describe reads a face's names and pitch from its tables alone, for
   --  every face of a collection, and refuses what is not a font.
   procedure Test_Face_Descriptions (T : in out AUnit.Test_Cases.Test_Case'Class);

   procedure Test_Face_Descriptions (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      use Ada.Strings.Unbounded;
      use Textrender.Font_Faces;
      function Family_Of (Index : Natural) return String is
        (case Index is
            when 0 => "Imagelib CFF2 Test",
            when 1 => "Imagelib Seac Test",
            when others => "Imagelib CID Test");
      Seac : constant Face_Description := Describe (Seac_Font);
   begin
      Assert (Seac.Valid and then To_String (Seac.Family) = "Imagelib Seac Test"
              and then To_String (Seac.Style) = "Regular"
              and then To_String (Seac.Full_Name) = "Imagelib Seac Test Regular",
              "a font's family, style and full name, got " & To_String (Seac.Full_Name));
      Assert (not Seac.Fixed_Pitch, "a proportional font is not fixed-pitch");
      for Index in 0 .. 2 loop
         declare
            Face : constant Face_Description := Describe (Collection_Font, Index);
         begin
            Assert (Face.Valid and then To_String (Face.Family) = Family_Of (Index),
                    "collection face" & Index'Image & " is " & Family_Of (Index) & ", got "
                    & To_String (Face.Family));
         end;
      end loop;
      Assert (not Describe (Collection_Font, 3).Valid, "a collection has no face past its last");
      --  A path can name a face: File#N.
      Assert (Textrender.Fonts.Face_Path (Collection_Font, 2) = Collection_Font & "#2"
              and then Textrender.Fonts.Face_Path (Collection_Font, 0) = Collection_Font,
              "a face's path is its file and #N, face 0 the file alone");
      Assert (Textrender.Fonts.Face_File (Collection_Font & "#2") = Collection_Font
              and then Textrender.Fonts.Face_Index (Collection_Font & "#2") = 2,
              "File#N names face N of File");
      Assert (Textrender.Fonts.Face_File (Seac_Font) = Seac_Font and then Textrender.Fonts.Face_Index (Seac_Font) = 0,
              "a plain path names its file's first face");
      Assert (Textrender.Fonts.Face_File (Fonts_Dir & "missing.otc#2") = Fonts_Dir & "missing.otc#2",
              "a #N after a file that is not there is part of the name");
      declare
         F : Textrender.Fonts.Font;
         G : Natural;
      begin
         Assert (Textrender.Fonts.Load (F, Collection_Font & "#2") = Textrender.Fonts.Loaded
                 and then Textrender.Fonts.Glyph_Index_Of (F, 16#5B57#, G) and then G > 0,
                 "loading File#2 opens the collection's third face");
      end;
      Assert (not Describe (Seac_Font, 1).Valid, "a single font has only face 0");
      Assert (not Describe (Fonts_Dir & "NOTICE").Valid, "a text file is not a font");
      Assert (not Describe (Fonts_Dir & "missing.otf").Valid, "a missing file is not a font");
      Assert (not Describe ("").Valid, "no path is not a font");
      if Glyf_Font /= "" then
         declare
            Mono : constant Face_Description := Describe (Glyf_Font);
         begin
            Assert (Mono.Valid and then To_String (Mono.Family) = "DejaVu Sans Mono" and then Mono.Fixed_Pitch,
                    "DejaVu Sans Mono is a fixed-pitch family, got " & To_String (Mono.Family));
         end;
      end if;
   end Test_Face_Descriptions;

   --  A font mapped from its file answers and draws as one read into memory
   --  does, is refused as it is, and can be loaded over and over.
   procedure Test_Mapped_Fonts (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);

      procedure Check (Path : String) is
         Copied, Mapped : Font;
         Result : constant Load_Result := Load (Copied, Path);
      begin
         Assert (Load_Mapped (Mapped, Path) = Result, Path & " loads mapped as it loads read: " & Result'Image);
         if Result = Loaded then
            for Glyph in 0 .. 40 loop
               Assert (Summary (Mapped, Glyph) = Summary (Copied, Glyph)
                       and then Advance_Width (Mapped, Glyph) = Advance_Width (Copied, Glyph),
                       Path & ": the same glyph" & Glyph'Image);
            end loop;
         end if;
         --  Loading anew, either way, lets the mapping go.
         Assert (Load_Mapped (Mapped, Path) = Result, Path & " loads mapped again");
         Assert (Load (Mapped, Path) = Result, Path & " is read over a mapped one");
         Reset (Mapped);
         Assert (not Loaded (Mapped), "a font reset holds nothing");
         Reset (Copied);
      end Check;

      R : Renderer;
      M : Glyph_Metric;
   begin
      Check (CFF2_Font);
      Check (Seac_Font);
      Check (CID_Font);
      Check (Hostile_Font);
      Check (Collection_Font);
      Check (Collection_Font & "#2");
      Check (Collection_Font & "#9");
      Check (Fonts_Dir & "ImagelibTruncated10.otf");
      Check (Fonts_Dir & "ImagelibTruncated50.otf");
      Check (Fonts_Dir & "ImagelibTruncated90.otf");
      Check (Fonts_Dir & "DejaVuMathTeXGyre.ttf");
      Check (Fonts_Dir & "NOTICE");
      Check (Fonts_Dir & "missing.otf");
      Check ("");
      Assert (Load_Font (R, Seac_Font, Pixel_Size => 32, Cell_Width => 32, Cell_Height => 40, Atlas_Width => 128,
                         Atlas_Height => 128, Mapped => True) = Success
              and then Add_Fallback_Font (R, Fonts_Dir & "DejaVuMathTeXGyre.ttf", Mapped => True) = Success,
              "a renderer maps its faces");
      Assert (Get_Glyph (R, 16#222B#, M) = Success and then M.W > 0, "it draws from a mapped fallback");
   end Test_Mapped_Fonts;

   overriding
   procedure Register_Tests
     (T : in out Textrender_Outline_Case) is
   begin
      AUnit.Test_Cases.Registration.Register_Routine
        (T, Test_Face_Descriptions'Access, "Describe reads a face's names and pitch, and refuses what is not a font");
      AUnit.Test_Cases.Registration.Register_Routine
        (T, Test_CFF_Fonts_Load_And_Rasterize'Access, "CFF and CFF2 fonts load and rasterize");
      AUnit.Test_Cases.Registration.Register_Routine
        (T, Test_Mapped_Fonts'Access, "a font mapped from its file is the font read from it");
      AUnit.Test_Cases.Registration.Register_Routine
        (T, Test_Seac_Accent'Access, "a seac glyph draws its accent above its base");
      AUnit.Test_Cases.Registration.Register_Routine
        (T, Test_Collection_Faces'Access, "every face of a collection loads");
      AUnit.Test_Cases.Registration.Register_Routine
        (T, Test_TrueType_Outline'Access, "Glyph_Outline gives a TrueType glyph's outline");
      AUnit.Test_Cases.Registration.Register_Routine
        (T, Test_CFF_Outline'Access, "Glyph_Outline gives a CFF glyph's outline");
      AUnit.Test_Cases.Registration.Register_Routine
        (T, Test_Hostile_CFF'Access, "hostile and truncated CFF fonts are bounded");
   end Register_Tests;

end Textrender.OutlineTests;
