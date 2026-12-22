with Ada.Directories;
with Ada.Streams;
with Ada.Streams.Stream_IO;

with AUnit.Assertions;

with Textrender.Fonts;

package body Textrender.EmbeddingTests is

   use AUnit.Assertions;
   use Textrender.Fonts;
   use type Ada.Streams.Stream_Element_Offset;

   subtype Bytes is Ada.Streams.Stream_Element_Array;

   Fonts_Dir : constant String := "fixtures/fonts/";

   CFF2_Font       : constant String := Fonts_Dir & "ImagelibCFF2Test.otf";
   Seac_Font       : constant String := Fonts_Dir & "ImagelibSeacTest.otf";
   CID_Font        : constant String := Fonts_Dir & "ImagelibCIDTest.otf";
   Hostile_Font    : constant String := Fonts_Dir & "ImagelibHostile.otf";
   Collection_Font : constant String := Fonts_Dir & "ImagelibCollection.otc";

   --  A TrueType font of the host, for the glyf side; the checks that need it
   --  are skipped without it.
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

   --  A file's bytes.
   function Read (Path : String) return Bytes is
      use Ada.Streams.Stream_IO;
      File : File_Type;
      Size : constant Ada.Streams.Stream_Element_Offset :=
        Ada.Streams.Stream_Element_Offset (Ada.Directories.Size (Path));
      Data : Bytes (1 .. Size);
      Last : Ada.Streams.Stream_Element_Offset;
   begin
      Open (File, In_File, Path);
      Read (File, Data, Last);
      Close (File);
      Assert (Last = Size, Path & " read whole");
      return Data;
   end Read;

   --  A loaded font's table, as bytes.
   function Table (F : Font; Tag : String) return Bytes is
      Offset : constant Natural := Table_Offset (F, Tag);
      Length : constant Natural := Table_Length (F, Tag);
      Data   : Bytes (1 .. Ada.Streams.Stream_Element_Offset (Length));
   begin
      Assert (Offset > 0 and then Length > 0, "the font has a " & Tag & " table");
      for I in Data'Range loop
         Data (I) := Ada.Streams.Stream_Element (Byte_At (F, Offset + Natural (I) - 1));
      end loop;
      return Data;
   end Table;

   function Opened (Path : String; Face : Natural := 0) return Font is
   begin
      return F : Font do
         Assert (Load (F, Path, Face) = Loaded, Path & " loads");
      end return;
   end Opened;

   --  What an outline came to.
   type Kind_Counts is array (Segment_Kind) of Natural;

   type Outline_Summary is record
      Counts : Kind_Counts := [others => 0];
      Sum_X  : Long_Float := 0.0;
      Sum_Y  : Long_Float := 0.0;
      Status : Outline_Status := Outline_Complete;
   end record;

   function Summary
     (F      : Font;
      Glyph  : Natural;
      Budget : Natural := 1_000_000;
      Bounds : Charstring_Bounds := Default_Charstring_Bounds) return Outline_Summary
   is
      S    : Outline_Summary;
      Left : Natural := Budget;

      procedure Each (Segment : Outline_Segment) is
      begin
         S.Counts (Segment.Kind) := S.Counts (Segment.Kind) + 1;
         S.Sum_X := S.Sum_X + Segment.To.X + Segment.Control_1.X + Segment.Control_2.X;
         S.Sum_Y := S.Sum_Y + Segment.To.Y + Segment.Control_1.Y + Segment.Control_2.Y;
      end Each;
   begin
      Glyph_Outline (F, Glyph, Left, Each'Access, S.Status, Bounds);
      return S;
   end Summary;

   function Same (A, B : Outline_Summary) return Boolean is
     (A.Counts = B.Counts and then abs (A.Sum_X - B.Sum_X) < 1.0E-6 and then abs (A.Sum_Y - B.Sum_Y) < 1.0E-6
      and then A.Status = B.Status);

   --  Every glyph of Expected draws the same from Actual.
   procedure Same_Outlines (Expected, Actual : Font; What : String) is
   begin
      Assert (Num_Glyphs (Expected) = Num_Glyphs (Actual), What & ": same glyph count");
      for G in 0 .. Num_Glyphs (Expected) - 1 loop
         Assert (Same (Summary (Expected, G), Summary (Actual, G)), What & ": glyph" & G'Image & " differs");
      end loop;
   end Same_Outlines;

   ---------------------------------------------------------------------------

   --  A font loaded from memory is the font loaded from its file.
   procedure Test_Load_From_Memory (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);

      procedure Check (Path : String; Face : Natural := 0) is
         From_File : Font := Opened (Path, Face);
         In_Memory : Font;
      begin
         Assert (Load_From_Memory (In_Memory, Read (Path), Face) = Loaded, Path & " loads from memory");
         Assert (Outlines (In_Memory) = Outlines (From_File), Path & ": same outline format");
         Assert (Units_Per_Em (In_Memory) = Units_Per_Em (From_File), Path & ": same units");
         Assert (Ascent (In_Memory) = Ascent (From_File), Path & ": same ascent");
         Same_Outlines (From_File, In_Memory, Path);
         Reset (From_File);
         Reset (In_Memory);
      end Check;

      F : Font;
      Not_A_Font : constant Bytes (1 .. 64) := [others => 16#41#];
   begin
      Check (Seac_Font);
      Check (CID_Font);
      Check (CFF2_Font);
      Check (Collection_Font, 1);
      if Glyf_Font /= "" then
         Check (Glyf_Font);
      end if;
      Assert (Load_From_Memory (F, Bytes'(1 .. 0 => 0)) = Invalid_Input, "no bytes");
      Assert (Load_From_Memory (F, Not_A_Font) = Load_Failed, "not a font");
      Assert (Load_From_Memory (F, Read (Seac_Font), 1) = Load_Failed, "a single font has no face 1");
      --  Cut short anywhere, a font loads or fails, never raises.
      declare
         Whole : constant Bytes := Read (CID_Font);
         Ignored : Outline_Summary;
      begin
         for Percent in 1 .. 19 loop
            declare
               Cut : constant Ada.Streams.Stream_Element_Offset := Whole'Length * Ada.Streams.Stream_Element_Offset
                 (Percent * 5) / 100;
            begin
               if Load_From_Memory (F, Whole (1 .. Cut)) = Loaded then
                  for G in 0 .. Num_Glyphs (F) - 1 loop
                     Ignored := Summary (F, G);
                  end loop;
               end if;
            end;
         end loop;
      end;
      Reset (F);
   end Test_Load_From_Memory;

   --  A bare CFF table loads and draws as the OpenType font holding it.
   procedure Test_Bare_CFF (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);

      procedure Check (Path : String) is
         Wrapped : Font := Opened (Path);
         Bare    : Font;
         Info    : Glyph_Info;
      begin
         Assert (Load_CFF (Bare, Table (Wrapped, "CFF ")) = Loaded, Path & ": its CFF table loads");
         Assert (Is_Bare_CFF (Bare) and then not Is_Bare_CFF (Wrapped), Path & ": bare");
         Assert (Outlines (Bare) = CFF_Outlines, Path & ": CFF outlines");
         Assert (Font_Matrix (Bare) = Font_Matrix (Wrapped), Path & ": the same FontMatrix");
         Assert (Units_Per_Em (Bare) = 1_000, Path & ": units from the FontMatrix");
         Assert (Is_CID_Keyed (Bare) = Is_CID_Keyed (Wrapped), Path & ": keyed the same way");
         Same_Outlines (Wrapped, Bare, Path & " bare");
         for G in 0 .. Num_Glyphs (Bare) - 1 loop
            Assert (Summary (Bare, G).Status = Outline_Complete, Path & ": glyph" & G'Image & " complete");
         end loop;
         --  No character map and no metrics, and asking does not raise.
         Assert (not Has_Glyph (Bare, Character'Pos ('A')), Path & ": no character map");
         Assert (Advance_Width (Bare, 1) = 0, Path & ": no metrics");
         Assert (Lookup_Glyph_By_Index (Bare, 1, Info) = Glyph_Not_Found or else Info.Advance_X = 0,
                 Path & ": by index, with no advance");
         Reset (Wrapped);
         Reset (Bare);
      end Check;

      F       : Font;
      Variable : Font := Opened (CFF2_Font);
   begin
      Check (Seac_Font);
      Check (CID_Font);
      Assert (Load_CFF (F, Table (Variable, "CFF2")) = Load_Failed, "a CFF2 table is not a bare CFF font");
      Assert (Load_CFF (F, Bytes'(1 .. 0 => 0)) = Invalid_Input, "no bytes");
      --  Cut short anywhere, a CFF font loads or fails, never raises, and
      --  each glyph gives a status.
      declare
         Wrapped : Font := Opened (CID_Font);
         Whole   : constant Bytes := Table (Wrapped, "CFF ");
         S       : Outline_Summary;
      begin
         for Percent in 1 .. 19 loop
            declare
               Cut : constant Ada.Streams.Stream_Element_Offset := Whole'Length * Ada.Streams.Stream_Element_Offset
                 (Percent * 5) / 100;
            begin
               if Load_CFF (F, Whole (1 .. Cut)) = Loaded then
                  for G in 0 .. Num_Glyphs (F) - 1 loop
                     S := Summary (F, G);
                     Assert (S.Status'Valid, "a status");
                  end loop;
               end if;
            end;
         end loop;
         Reset (Wrapped);
      end;
      Reset (F);
      Reset (Variable);
   end Test_Bare_CFF;

   --  Charsets map glyph names and CIDs both ways; the built-in encoding maps
   --  codes.
   procedure Test_Charsets (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      Named  : Font := Opened (Seac_Font);
      Keyed  : Font := Opened (CID_Font);
      Glyph  : Natural;
      CID    : Natural;
      Names  : Natural := 0;

      procedure Check_Named (F : Font) is
      begin
         Assert (not Is_CID_Keyed (F), "name-keyed");
         Assert (Glyph_Name (F, 0) = ".notdef", "glyph 0 is .notdef");
         Assert (Glyph_Of_Name (F, ".notdef", Glyph) and then Glyph = 0, ".notdef is glyph 0");
         for G in 1 .. Num_Glyphs (F) - 1 loop
            declare
               Name : constant String := Glyph_Name (F, G);
            begin
               if Name /= "" then
                  Names := Names + 1;
                  Assert (Glyph_Of_Name (F, Name, Glyph) and then Glyph = G, "the name " & Name & " is its glyph");
               end if;
            end;
         end loop;
         Assert (not Glyph_Of_Name (F, "no-such-glyph-name", Glyph), "an unknown name");
         Assert (not Glyph_Of_CID (F, 1, Glyph), "no CIDs in a name-keyed font");
         Assert (CFF_Encoding (F) /= No_Encoding, "a built-in encoding");
         --  Through the standard encoding, code 65 is the glyph named A.
         if CFF_Encoding (F) = Standard_Encoding and then Glyph_Of_Name (F, "A", Glyph) then
            declare
               By_Code : Natural;
            begin
               Assert (Glyph_Of_Code (F, 65, By_Code) and then By_Code = Glyph, "code 65 is A");
            end;
         end if;
         Assert (not Glyph_Of_Code (F, 256, Glyph), "codes are bytes");
      end Check_Named;

   begin
      --  Name-keyed, wrapped and bare alike.
      declare
         Bare : Font;
      begin
         Assert (Load_CFF (Bare, Table (Named, "CFF ")) = Loaded, "bare");
         Check_Named (Named);
         Check_Named (Bare);
         Assert (Names > 0, "the font names its glyphs");
         Reset (Bare);
      end;

      --  CID-keyed: glyph to CID and back, for every glyph.
      Assert (Is_CID_Keyed (Keyed), "CID-keyed");
      Assert (CFF_Encoding (Keyed) = No_Encoding, "a CID-keyed font has no encoding");
      Assert (Glyph_Of_CID (Keyed, 0, Glyph) and then Glyph = 0, "CID 0 is glyph 0");
      for G in 0 .. Num_Glyphs (Keyed) - 1 loop
         Assert (CID_Of_Glyph (Keyed, G, CID), "glyph" & G'Image & " has a CID");
         Assert (Glyph_Of_CID (Keyed, CID, Glyph) and then Glyph = G, "CID" & CID'Image & " is its glyph");
      end loop;
      Assert (not CID_Of_Glyph (Keyed, Num_Glyphs (Keyed), CID), "past the last glyph");
      Assert (Glyph_Name (Keyed, 1) = "" and then not Glyph_Of_Name (Keyed, "A", Glyph), "no names when CID-keyed");

      --  A TrueType font has no CFF charset.
      if Glyf_Font /= "" then
         declare
            F : Font := Opened (Glyf_Font);
         begin
            Assert (not Is_CID_Keyed (F) and then CFF_Encoding (F) = No_Encoding, "no CFF");
            Assert (Glyph_Name (F, 1) = "" and then not Glyph_Of_Code (F, 65, Glyph), "nothing to map");
            Reset (F);
         end;
      end if;
      Reset (Named);
      Reset (Keyed);
   end Test_Charsets;

   --  Glyph_Outline says whether a glyph came out whole.
   procedure Test_Outline_Status (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);

      procedure All_Complete (F : Font; What : String) is
      begin
         for G in 0 .. Num_Glyphs (F) - 1 loop
            Assert (Summary (F, G).Status = Outline_Complete, What & ": glyph" & G'Image & " complete");
         end loop;
         Assert (Summary (F, Num_Glyphs (F)).Status = Outline_No_Such_Glyph, What & ": past the last glyph");
      end All_Complete;

      --  A glyph with points, for the budget.
      function Drawn (F : Font) return Natural is
      begin
         for G in 1 .. Num_Glyphs (F) - 1 loop
            declare
               S : constant Outline_Summary := Summary (F, G);
            begin
               if S.Counts (Move_To) > 0 then
                  return G;
               end if;
            end;
         end loop;
         raise Program_Error with "no glyph with points";
      end Drawn;

      Raised  : exception;

      procedure Raising (Segment : Outline_Segment) is
         pragma Unreferenced (Segment);
      begin
         raise Raised;
      end Raising;

      Seac    : Font := Opened (Seac_Font);
      CID     : Font := Opened (CID_Font);
      Var     : Font := Opened (CFF2_Font);
      Hostile : Font := Opened (Hostile_Font);
      None    : Font;
      Status  : Outline_Status;
      Budget  : Natural;
      Hostile_Codes : constant array (Positive range <>) of Codepoint :=
        [16#E000#, 16#E001#, 16#E002#, 16#E003#, 16#E004#, 16#E005#, 16#E0F0#, 16#E0F1#];
   begin
      All_Complete (Seac, "seac");
      All_Complete (CID, "CID");
      All_Complete (Var, "CFF2");
      Assert (Summary (Seac, Drawn (Seac), Budget => 1).Status = Outline_Budget_Exhausted, "CFF budget");
      Assert (Summary (None, 1).Status = Outline_No_Such_Glyph, "an unloaded font");

      --  Every hostile charstring is reported, none as complete.
      for C of Hostile_Codes loop
         declare
            G : Natural;
         begin
            Assert (Glyph_Index_Of (Hostile, C, G), "the hostile font maps" & C'Image);
            Status := Summary (Hostile, G).Status;
            Assert (Status in Outline_Limit_Exceeded | Outline_Malformed | Outline_Budget_Exhausted,
                    "hostile glyph" & C'Image & " is not complete: " & Status'Image);
         end;
      end loop;

      if Glyf_Font /= "" then
         declare
            F : Font := Opened (Glyf_Font);
         begin
            All_Complete (F, "glyf");
            Assert (Summary (F, Drawn (F), Budget => 1).Status = Outline_Budget_Exhausted, "glyf budget");
            Reset (F);
         end;
      end if;

      --  An exception of Emit reaches the caller of the status variant, and
      --  not the caller of the old one.
      Budget := 1_000;
      begin
         Glyph_Outline (Seac, Drawn (Seac), Budget, Raising'Access, Status);
         Assert (False, "Emit's exception propagates");
      exception
         when Raised =>
            null;
      end;
      Budget := 1_000;
      Glyph_Outline (Seac, Drawn (Seac), Budget, Raising'Access);

      Reset (Seac);
      Reset (CID);
      Reset (Var);
      Reset (Hostile);
   end Test_Outline_Status;

   procedure Test_Charstring_Bounds (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      Calls_Seen : Boolean := False;

      --  Glyphs complete under the defaults: equal under explicit defaults,
      --  stopped by one operator, and, when they call a subroutine, by no
      --  nesting; the operator count spans seac components.
      procedure Check (Path : String) is
         F : Font := Opened (Path);
      begin
         for G in 1 .. Num_Glyphs (F) - 1 loop
            declare
               Default  : constant Outline_Summary := Summary (F, G);
               Explicit : constant Outline_Summary :=
                 Summary (F, G, Bounds => (Max_Operators => Max_Charstring_Operators,
                                           Max_Nesting   => Max_Subroutine_Nesting));
               Wide     : constant Outline_Summary :=
                 Summary (F, G, Bounds => (Max_Operators => 10_000_000, Max_Nesting => Max_Allowed_Nesting));
               One      : constant Outline_Summary := Summary (F, G, Bounds => (Max_Operators => 1, Max_Nesting => 10));
               Flat     : constant Outline_Summary := Summary (F, G, Bounds => (Max_Operators => 50_000,
                                                                               Max_Nesting   => 0));
            begin
               Assert (Default.Status = Outline_Complete, Path & ": glyph" & G'Image & " complete");
               Assert (Same (Default, Explicit) and then Explicit.Status = Outline_Complete
                       and then Same (Default, Wide) and then Wide.Status = Outline_Complete,
                       Path & ": explicit bounds draw the same");
               Assert (One.Status in Outline_Complete | Outline_Limit_Exceeded, Path & ": one operator");
               if Default.Counts (Move_To) > 1 then
                  Assert (One.Status = Outline_Limit_Exceeded, Path & ": glyph" & G'Image & " stopped by one operator");
               end if;
               Assert (Flat.Status in Outline_Complete | Outline_Limit_Exceeded, Path & ": no nesting");
               Calls_Seen := Calls_Seen or else Flat.Status = Outline_Limit_Exceeded;
            end;
         end loop;
         Reset (F);
      end Check;
   begin
      Check (Seac_Font);
      Check (CID_Font);
      Check (CFF2_Font);
      Assert (Calls_Seen, "some fixture glyph calls a subroutine, and no nesting stops it");
   end Test_Charstring_Bounds;

   overriding
   function Name
     (T : Textrender_Embedding_Case) return AUnit.Message_String
   is
      pragma Unreferenced (T);
   begin
      return AUnit.Format ("Textrender embedding tests");
   end Name;

   overriding
   procedure Register_Tests
     (T : in out Textrender_Embedding_Case) is
   begin
      AUnit.Test_Cases.Registration.Register_Routine
        (T, Test_Load_From_Memory'Access, "Load_From_Memory equals loading the file");
      AUnit.Test_Cases.Registration.Register_Routine
        (T, Test_Bare_CFF'Access, "Load_CFF loads a bare CFF table");
      AUnit.Test_Cases.Registration.Register_Routine
        (T, Test_Charsets'Access, "CFF charsets map names, CIDs and codes");
      AUnit.Test_Cases.Registration.Register_Routine
        (T, Test_Outline_Status'Access, "Glyph_Outline reports whether a glyph is complete");
      AUnit.Test_Cases.Registration.Register_Routine
        (T, Test_Charstring_Bounds'Access, "Glyph_Outline applies the caller's charstring bounds");
   end Register_Tests;

end Textrender.EmbeddingTests;
