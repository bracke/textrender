with Ada.Containers.Vectors;
with Ada.Streams;
with Ada.Strings.Unbounded;
with Interfaces;

with AUnit.Assertions;

with Textrender.Fonts;

--  Type 1 fonts built here byte by byte: charstrings with every operator,
--  the standard flex and hint-replacement OtherSubrs, seac, subroutines,
--  and the eexec part as binary, hexadecimal and PFB segments.
package body Textrender.Type1Tests is

   use AUnit.Assertions;
   use Textrender.Fonts;
   use Ada.Strings.Unbounded;
   use type Ada.Streams.Stream_Element_Offset;

   subtype Bytes is Ada.Streams.Stream_Element_Array;

   function B (V : Natural) return String is [1 => Character'Val (V)];

   --  A charstring number in its shortest Type 1 encoding.
   function N (V : Integer) return String is
   begin
      if V in -107 .. 107 then
         return B (V + 139);
      elsif V in 108 .. 1131 then
         return B (247 + (V - 108) / 256) & B ((V - 108) mod 256);
      elsif V in -1131 .. -108 then
         return B (251 + (-V - 108) / 256) & B ((-V - 108) mod 256);
      end if;
      declare
         U : constant Long_Long_Integer :=
           (if V < 0 then 2 ** 32 + Long_Long_Integer (V) else Long_Long_Integer (V));
      begin
         return B (255) & B (Natural (U / 2 ** 24)) & B (Natural (U / 2 ** 16 mod 256))
           & B (Natural (U / 256 mod 256)) & B (Natural (U mod 256));
      end;
   end N;

   Hstem          : constant String := B (1);
   Vmoveto        : constant String := B (4);
   Rlineto        : constant String := B (5);
   Hlineto        : constant String := B (6);
   Vlineto        : constant String := B (7);
   Rrcurveto      : constant String := B (8);
   Closepath      : constant String := B (9);
   Callsubr       : constant String := B (10);
   Ret            : constant String := B (11);
   Hsbw           : constant String := B (13);
   Endchar        : constant String := B (14);
   Rmoveto        : constant String := B (21);
   Hmoveto        : constant String := B (22);
   Vhcurveto      : constant String := B (30);
   Hvcurveto      : constant String := B (31);
   Dotsection     : constant String := B (12) & B (0);
   Seac           : constant String := B (12) & B (6);
   Sbw            : constant String := B (12) & B (7);
   Div            : constant String := B (12) & B (12);
   Callothersubr  : constant String := B (12) & B (16);
   Pop            : constant String := B (12) & B (17);
   Setcurrentpoint : constant String := B (12) & B (33);

   --  hsbw 0 1000, as most glyphs begin.
   Start : constant String := N (0) & N (1000) & Hsbw;

   --  Type 1 encryption: Prefix zero bytes, then Plain.
   function Encrypt (Plain : String; Key : Natural; Prefix : Natural) return String is
      use type Interfaces.Unsigned_8;
      Text   : constant String := [1 .. Prefix => Character'Val (0)] & Plain;
      Result : String (Text'Range);
      R      : Long_Long_Integer := Long_Long_Integer (Key);
   begin
      for I in Text'Range loop
         declare
            C : constant Natural :=
              Natural (Interfaces.Unsigned_8 (Character'Pos (Text (I))) xor Interfaces.Unsigned_8 (R / 256));
         begin
            Result (I) := Character'Val (C);
            R := ((Long_Long_Integer (C) + R) * 52_845 + 22_719) mod 65_536;
         end;
      end loop;
      return Result;
   end Encrypt;

   type Glyph is record
      Name, Program : Unbounded_String;
   end record;

   type Glyph_List is array (Positive range <>) of Glyph;
   type Program_List is array (Natural range <>) of Unbounded_String;

   function G (Name, Program : String) return Glyph is (To_Unbounded_String (Name), To_Unbounded_String (Program));

   function Image (V : Integer) return String is
      S : constant String := V'Image;
   begin
      return (if V < 0 then S else S (S'First + 1 .. S'Last));
   end Image;

   --  A charstring as the font stores it.
   function Stored (Program : String; Len_IV : Integer) return String is
     (if Len_IV < 0 then Program else Encrypt (Program, 4_330, Len_IV));

   --  The private part, before eexec encryption.
   function Private_Part (Glyphs : Glyph_List; Subrs : Program_List; Len_IV : Integer) return String is
      Text : Unbounded_String :=
        To_Unbounded_String
          ("dup /Private 8 dict dup begin" & ASCII.LF
           & "/RD {string currentfile exch readstring pop} executeonly def" & ASCII.LF
           & "/ND {noaccess def} executeonly def" & ASCII.LF
           & "/NP {noaccess put} executeonly def" & ASCII.LF
           & "/BlueValues [-20 0 700 720] def" & ASCII.LF
           & "/lenIV " & Image (Len_IV) & " def" & ASCII.LF
           & "/OtherSubrs [ {} {} {} {systemdict /internaldict known not {pop 3} {(x) pop} ifelse} executeonly ]"
           & " noaccess def" & ASCII.LF
           & "/Subrs " & Image (Subrs'Length) & " array" & ASCII.LF);
   begin
      for I in Subrs'Range loop
         declare
            Program : constant String := Stored (To_String (Subrs (I)), Len_IV);
         begin
            Append (Text, "dup " & Image (I) & " " & Image (Program'Length) & " RD " & Program & " NP" & ASCII.LF);
         end;
      end loop;
      Append (Text, "ND" & ASCII.LF & "2 index /CharStrings " & Image (Glyphs'Length) & " dict dup begin" & ASCII.LF);
      for Item of Glyphs loop
         declare
            Program : constant String := Stored (To_String (Item.Program), Len_IV);
         begin
            Append (Text, "/" & To_String (Item.Name) & " " & Image (Program'Length) & " -| " & Program & " |-"
                    & ASCII.LF);
         end;
      end loop;
      Append (Text, "end" & ASCII.LF & "end" & ASCII.LF & "readonly put" & ASCII.LF & "noaccess put" & ASCII.LF
              & "dup /FontName get exch definefont pop" & ASCII.LF & "mark currentfile closefile" & ASCII.LF);
      return To_String (Text);
   end Private_Part;

   function Clear_Part (Matrix : String; Encoding : String) return String is
     ("%!PS-AdobeFont-1.0: Test 001.000" & ASCII.LF
      & "%%Title: a test font" & ASCII.LF
      & "12 dict begin" & ASCII.LF
      & "/FontInfo 2 dict dup begin" & ASCII.LF
      & "/Notice (A string (nested) with \) and /FontMatrix inside) readonly def" & ASCII.LF
      & "end readonly def" & ASCII.LF
      & "/FontName /Test def" & ASCII.LF
      & "/PaintType 0 def" & ASCII.LF
      & "/FontType 1 def" & ASCII.LF
      & "/FontMatrix [" & Matrix & "] readonly def" & ASCII.LF
      & Encoding
      & "/FontBBox {0 0 1000 1000} readonly def" & ASCII.LF
      & "currentdict end" & ASCII.LF
      & "currentfile eexec" & ASCII.CR);

   Custom_Encoding_Text : constant String :=
     "/Encoding 256 array" & ASCII.LF
     & "0 1 255 {1 index exch /.notdef put} for" & ASCII.LF
     & "dup 65 /square put" & ASCII.LF
     & "dup 66 /bearing put" & ASCII.LF
     & "dup 67 /Aacute put" & ASCII.LF
     & "readonly def" & ASCII.LF;

   Standard_Encoding_Text : constant String := "/Encoding StandardEncoding def" & ASCII.LF;

   Trailer : constant String :=
     [1 .. 8 * 65 => '0'] & ASCII.LF & "cleartomark" & ASCII.LF;

   function To_Bytes (S : String) return Bytes is
      Result : Bytes (1 .. S'Length);
   begin
      for I in S'Range loop
         Result (Ada.Streams.Stream_Element_Offset (I - S'First + 1)) :=
           Ada.Streams.Stream_Element (Character'Pos (S (I)));
      end loop;
      return Result;
   end To_Bytes;

   function Hex (S : String) return String is
      Digit : constant String := "0123456789abcdef";
      Text  : Unbounded_String;
   begin
      for I in S'Range loop
         Append (Text, Digit (Character'Pos (S (I)) / 16 + 1) & Digit (Character'Pos (S (I)) mod 16 + 1));
         if (I - S'First) mod 32 = 31 then
            Append (Text, ASCII.LF);
         end if;
      end loop;
      return To_String (Text);
   end Hex;

   function Segment (Kind : Natural; Data : String) return String is
     (B (16#80#) & B (Kind) & B (Data'Length mod 256) & B (Data'Length / 256 mod 256)
      & B (Data'Length / 65_536 mod 256) & B (Data'Length / 16_777_216) & Data);

   type Form is (Binary, Hexadecimal, PFB);

   function Font_Bytes
     (Glyphs   : Glyph_List;
      Subrs    : Program_List;
      Shape    : Form := Binary;
      Len_IV   : Integer := 4;
      Matrix   : String := "0.001 0 0 0.001 0 0";
      Encoding : String := Custom_Encoding_Text) return String
   is
      Clear  : constant String := Clear_Part (Matrix, Encoding);
      Cipher : constant String := Encrypt (Private_Part (Glyphs, Subrs, Len_IV), 55_665, 4);
   begin
      case Shape is
         when Binary => return Clear & Cipher & Trailer;
         when Hexadecimal => return Clear & Hex (Cipher) & ASCII.LF & Trailer;
         when PFB => return Segment (1, Clear) & Segment (2, Cipher) & Segment (1, Trailer) & B (16#80#) & B (3);
      end case;
   end Font_Bytes;

   --  The standard subroutines 0 .. 4 (flex end, flex start, flex point,
   --  no-op, hint replacement) and three of the test's own.
   Standard_Subrs : constant Program_List :=
     [To_Unbounded_String (N (3) & N (0) & Callothersubr & Pop & Pop & Setcurrentpoint & Ret),
      To_Unbounded_String (N (0) & N (1) & Callothersubr & Ret),
      To_Unbounded_String (N (0) & N (2) & Callothersubr & Ret),
      To_Unbounded_String (Ret),
      To_Unbounded_String (N (10) & N (20) & Hstem & Ret),
      To_Unbounded_String (N (100) & N (0) & Rlineto & Ret),
      To_Unbounded_String (N (6) & Callsubr & Ret),
      To_Unbounded_String (N (5) & Callsubr & Ret)];

   --  The flex of the Type 1 specification's example: a reference point and
   --  six points, then flexheight and the end point.
   Flex_Program : constant String :=
     Start & N (0) & N (0) & Rmoveto & N (1) & Callsubr
     & N (100) & N (0) & Rmoveto & N (2) & Callsubr
     & N (25) & N (10) & Rmoveto & N (2) & Callsubr
     & N (25) & N (10) & Rmoveto & N (2) & Callsubr
     & N (50) & N (0) & Rmoveto & N (2) & Callsubr
     & N (50) & N (0) & Rmoveto & N (2) & Callsubr
     & N (25) & N (-10) & Rmoveto & N (2) & Callsubr
     & N (25) & N (-10) & Rmoveto & N (2) & Callsubr
     & N (50) & N (300) & N (0) & N (0) & Callsubr
     & N (0) & N (100) & Rlineto & Closepath & Endchar;

   Test_Glyphs : constant Glyph_List :=
     [G ("square", Start & N (100) & N (100) & Rmoveto & N (500) & N (0) & Rlineto & N (0) & N (500) & Rlineto
         & N (-500) & N (0) & Rlineto & Closepath & Endchar),
      G (".notdef", N (0) & N (500) & Hsbw & Endchar),
      G ("bearing", N (50) & N (1000) & Hsbw & N (0) & N (0) & Rmoveto & N (10) & N (0) & Rlineto & Closepath
         & N (0) & N (10) & Rmoveto & N (10) & N (0) & Rlineto & Closepath & Endchar),
      G ("curves", Start & N (0) & N (0) & Rmoveto & N (10) & N (20) & N (30) & N (40) & N (50) & N (60) & Rrcurveto
         & N (10) & N (20) & N (30) & N (40) & Vhcurveto & N (10) & N (20) & N (30) & N (40) & Hvcurveto
         & Closepath & Endchar),
      G ("lines", Start & Dotsection & N (100) & Hmoveto & N (50) & Vmoveto & N (10) & Hlineto & N (20) & Vlineto
         & Dotsection & Closepath & Endchar),
      G ("flex", Flex_Program),
      G ("hints", Start & N (4) & N (1) & N (3) & Callothersubr & Pop & Callsubr & N (0) & N (0) & Rmoveto
         & N (10) & N (0) & Rlineto & Closepath & Endchar),
      G ("unknown", Start & N (7) & N (8) & N (2) & N (15) & Callothersubr & Pop & Pop & Rmoveto & N (10) & N (0)
         & Rlineto & Closepath & Endchar),
      G ("divide", Start & N (300) & N (3) & Div & N (0) & Rmoveto & N (1) & N (0) & Rlineto & Closepath
         & Endchar),
      G ("subroutine", Start & N (0) & N (0) & Rmoveto & N (5) & Callsubr & N (0) & N (100) & Rlineto & Closepath
         & Endchar),
      G ("nested", Start & N (0) & N (0) & Rmoveto & N (7) & Callsubr & Closepath & Endchar),
      G ("big", Start & N (100_000) & N (-2_000) & Rmoveto & N (1) & N (0) & Rlineto & Closepath & Endchar),
      G ("sidebearing", N (10) & N (20) & N (1000) & N (0) & Sbw & N (0) & N (0) & Rmoveto & N (1) & N (0) & Rlineto
         & Closepath & Endchar),
      G ("A", Start & N (0) & N (0) & Rmoveto & N (100) & N (0) & Rlineto & Closepath & Endchar),
      G ("acute", N (20) & N (500) & Hsbw & N (0) & N (0) & Rmoveto & N (10) & N (0) & Rlineto & Closepath & Endchar),
      G ("Aacute", Start & N (20) & N (300) & N (400) & N (65) & N (194) & Seac),
      G ("C", Start & N (0) & N (0) & N (0) & N (65) & N (194) & Seac),
      --  Malformed glyphs.
      G ("noend", Start & N (0) & N (0) & Rmoveto & N (10) & N (0) & Rlineto),
      G ("overflow", Start & [1 .. 25 => Character'Val (139)] & Rmoveto & Endchar),
      G ("zero", Start & N (1) & N (0) & Div & Endchar),
      G ("badsubr", Start & N (99) & Callsubr & Endchar),
      G ("recursion", Start & N (6) & Callsubr & Endchar),
      G ("nopop", Start & Pop & Endchar),
      G ("badflex", Start & N (0) & N (0) & Rmoveto & N (50) & N (1) & N (2) & N (3) & N (0) & Callothersubr
         & Endchar),
      G ("missing", Start & N (0) & N (0) & N (0) & N (66) & N (194) & Seac),
      G ("seacseac", Start & N (0) & N (0) & N (0) & N (65) & N (67) & Seac)];

   function Load (Data : String; Clear_Length : Natural := 0) return Font is
      F : Font;
   begin
      Assert (Load_Type1 (F, To_Bytes (Data), Clear_Length) = Loaded, "the test font loads");
      return F;
   end Load;

   --  A segment, coordinates rounded to 1e-6.
   type Step is record
      Kind               : Segment_Kind := Close_Path;
      X1, Y1, X2, Y2, X, Y : Long_Float := 0.0;
   end record;

   package Step_Vectors is new Ada.Containers.Vectors (Positive, Step);

   type Step_List is array (Positive range <>) of Step;

   function Mv (X, Y : Long_Float) return Step is ((Move_To, 0.0, 0.0, 0.0, 0.0, X, Y));
   function Ln (X, Y : Long_Float) return Step is ((Line_To, 0.0, 0.0, 0.0, 0.0, X, Y));
   function Cu (X1, Y1, X2, Y2, X, Y : Long_Float) return Step is ((Cubic_To, X1, Y1, X2, Y2, X, Y));
   Cl : constant Step := (others => <>);

   procedure Draw
     (F      : Font;
      Glyph  : Natural;
      Steps  : out Step_Vectors.Vector;
      Status : out Outline_Status;
      Bounds : Charstring_Bounds := Default_Charstring_Bounds;
      Budget : Natural := 100_000)
   is
      Left : Natural := Budget;

      procedure Add (S : Outline_Segment) is
      begin
         case S.Kind is
            when Move_To => Steps.Append (Mv (S.To.X, S.To.Y));
            when Line_To => Steps.Append (Ln (S.To.X, S.To.Y));
            when Cubic_To =>
               Steps.Append (Cu (S.Control_1.X, S.Control_1.Y, S.Control_2.X, S.Control_2.Y, S.To.X, S.To.Y));
            when Quadratic_To =>
               Steps.Append (Step'(Quadratic_To, S.Control_1.X, S.Control_1.Y, 0.0, 0.0, S.To.X, S.To.Y));
            when Close_Path => Steps.Append (Cl);
         end case;
      end Add;
   begin
      Steps.Clear;
      Glyph_Outline (F, Glyph, Left, Add'Access, Status, Bounds, (1.0, 0.0, 0.0, 1.0, 0.0, 0.0));
   end Draw;

   function Same (A, B : Step) return Boolean is
     (A.Kind = B.Kind and then abs (A.X - B.X) < 1.0E-6 and then abs (A.Y - B.Y) < 1.0E-6
      and then abs (A.X1 - B.X1) < 1.0E-6 and then abs (A.Y1 - B.Y1) < 1.0E-6
      and then abs (A.X2 - B.X2) < 1.0E-6 and then abs (A.Y2 - B.Y2) < 1.0E-6);

   function Show (S : Step) return String is
     (S.Kind'Image & Integer (S.X)'Image & Integer (S.Y)'Image);

   procedure Expect (F : Font; Name : String; Steps : Step_List) is
      Glyph  : Natural;
      Got    : Step_Vectors.Vector;
      Status : Outline_Status;
   begin
      Assert (Glyph_Of_Name (F, Name, Glyph), Name & " is a glyph");
      Draw (F, Glyph, Got, Status);
      Assert (Status = Outline_Complete, Name & ": " & Status'Image);
      Assert (Natural (Got.Length) = Steps'Length, Name & ":" & Got.Length'Image & " steps");
      for K in Steps'Range loop
         Assert (Same (Got (K - Steps'First + 1), Steps (K)),
                 Name & " step" & K'Image & ": " & Show (Got (K - Steps'First + 1)) & ", expected " & Show (Steps (K)));
      end loop;
   end Expect;

   function Outcome (F : Font; Name : String; Bounds : Charstring_Bounds := Default_Charstring_Bounds;
                     Budget : Natural := 100_000) return Outline_Status
   is
      Glyph  : Natural;
      Got    : Step_Vectors.Vector;
      Status : Outline_Status;
   begin
      Assert (Glyph_Of_Name (F, Name, Glyph), Name & " is a glyph");
      Draw (F, Glyph, Got, Status, Bounds, Budget);
      return Status;
   end Outcome;

   ---------------------------------------------------------------------------

   procedure Test_Loading (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      Data : constant String := Font_Bytes (Test_Glyphs, Standard_Subrs);
      F    : Font := Load (Data);
      Glyph : Natural;
   begin
      Assert (Is_Type1 (F) and then not Is_Bare_CFF (F), "a Type 1 font");
      Assert (Outlines (F) = Type1_Outlines, "Type 1 outlines");
      Assert (Num_Glyphs (F) = Test_Glyphs'Length, "every charstring is a glyph");
      Assert (Glyph_Name (F, 0) = ".notdef", ".notdef is glyph 0");
      Assert (Glyph_Of_Name (F, "square", Glyph) and then Glyph = 1, "the glyph .notdef displaced is moved");
      Assert (Units_Per_Em (F) = 1000, "units per em from the FontMatrix");
      Assert (Font_Matrix (F) = (0.001, 0.0, 0.0, 0.001, 0.0, 0.0), "the FontMatrix");
      Assert (CFF_Encoding (F) = Custom_Encoding, "a custom encoding");
      Assert (Glyph_Of_Code (F, 65, Glyph) and then Glyph_Name (F, Glyph) = "square", "code 65");
      Assert (Glyph_Of_Code (F, 67, Glyph) and then Glyph_Name (F, Glyph) = "Aacute", "code 67");
      Assert (not Glyph_Of_Code (F, 68, Glyph), "a code the encoding leaves at .notdef");
      Assert (Glyph = 0, "no glyph for it");
      Assert (not Glyph_Of_Name (F, "nonexistent", Glyph), "an unknown name");
      Assert (Glyph_Name (F, Num_Glyphs (F)) = "", "no glyph past the last");
      declare
         Info : Glyph_Info;
         pragma Warnings (Off, Info);
      begin
         Assert (Lookup_Glyph (F, Character'Pos ('A'), Info) /= Glyph_Found, "no character map");
      end;
      Assert (Advance_Width (F, 1) = 0, "no metrics");
      --  The same font as hexadecimal, as PFB, through Length1, and with
      --  other lenIV values draws the same.
      declare
         Reference : Step_Vectors.Vector;
         Status    : Outline_Status;

         procedure Same_Font (Other : Font; What : String) is
            Got : Step_Vectors.Vector;
         begin
            Assert (Num_Glyphs (Other) = Num_Glyphs (F), What & ": glyphs");
            for Glyph_Index in 0 .. Num_Glyphs (F) - 1 loop
               Draw (F, Glyph_Index, Reference, Status);
               Draw (Other, Glyph_Index, Got, Status);
               Assert (Natural (Got.Length) = Natural (Reference.Length)
                       and then (for all K in 1 .. Natural (Got.Length) => Same (Got (K), Reference (K))),
                       What & ": glyph" & Glyph_Index'Image & " the same");
            end loop;
         end Same_Font;

         Clear : constant Natural := Clear_Part ("0.001 0 0 0.001 0 0", Custom_Encoding_Text)'Length;
         H     : Font := Load (Font_Bytes (Test_Glyphs, Standard_Subrs, Hexadecimal));
         P     : Font := Load (Font_Bytes (Test_Glyphs, Standard_Subrs, PFB));
         L     : Font := Load (Data, Clear_Length => Clear);
         Wrong : Font := Load (Data, Clear_Length => 10);   --  no eexec before it: ignored
         Raw   : Font := Load (Font_Bytes (Test_Glyphs, Standard_Subrs, Len_IV => -1));
         Zero  : Font := Load (Font_Bytes (Test_Glyphs, Standard_Subrs, Len_IV => 0));
      begin
         Same_Font (H, "hexadecimal");
         Same_Font (P, "PFB");
         Same_Font (L, "Length1");
         Same_Font (Wrong, "a Length1 without eexec");
         Same_Font (Raw, "lenIV -1");
         Same_Font (Zero, "lenIV 0");
         Reset (H);
         Reset (P);
         Reset (L);
         Reset (Wrong);
         Reset (Raw);
         Reset (Zero);
      end;
      --  StandardEncoding, another FontMatrix, and no .notdef at all.
      declare
         S : Font := Load (Font_Bytes ([G ("A", Start & Endchar), G ("B", Start & Endchar)], Standard_Subrs,
                                       Matrix => "0.0005 0 0 0.0005 0 0", Encoding => Standard_Encoding_Text));
      begin
         Assert (CFF_Encoding (S) = Standard_Encoding, "StandardEncoding");
         Assert (Glyph_Of_Code (S, 66, Glyph) and then Glyph_Name (S, Glyph) = "B", "StandardEncoding code 66");
         Assert (Units_Per_Em (S) = 2000, "a 0.0005 FontMatrix");
         Assert (Num_Glyphs (S) = 3 and then Glyph_Name (S, 0) = ".notdef", "an empty .notdef is made");
         Assert (Outcome (S, ".notdef") = Outline_Complete, "the made .notdef draws nothing, completely");
         Reset (S);
      end;
      Reset (F);
   end Test_Loading;

   procedure Test_Refusals (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      F    : Font;
      Data : constant String := Font_Bytes (Test_Glyphs, Standard_Subrs);
   begin
      Assert (Load_Type1 (F, Bytes'(1 .. 0 => 0)) = Invalid_Input, "no bytes");
      Assert (Load_Type1 (F, To_Bytes ("%!PS-AdobeFont-1.0 no encrypted part")) = Load_Failed, "no eexec");
      Assert (Load_Type1 (F, To_Bytes (Clear_Part ("0.001 0 0 0.001 0 0", "") & Encrypt ("nothing", 55_665, 4)))
              = Load_Failed, "no CharStrings");
      Assert (Load_Type1 (F, To_Bytes (Font_Bytes (Test_Glyphs, Standard_Subrs, Matrix => "0 0 0 0 0 0")))
              = Load_Failed, "a singular FontMatrix");
      Assert (Load_Type1 (F, To_Bytes (Font_Bytes (Test_Glyphs, Standard_Subrs, Matrix => "1 0 0")))
              = Load_Failed, "a short FontMatrix");
      Assert (not Is_Type1 (F) and then not Loaded (F), "a refused font is not loaded");
      --  Every prefix loads or is refused, and every glyph of what loads is
      --  complete or says why not.
      for Cut in 1 .. Data'Length - 1 loop
         if Cut mod 7 = 0 or else Cut > Data'Length - 600 then
            if Load_Type1 (F, To_Bytes (Data (Data'First .. Data'First + Cut - 1))) = Loaded then
               for Glyph_Index in 0 .. Num_Glyphs (F) - 1 loop
                  declare
                     Got    : Step_Vectors.Vector;
                     Status : Outline_Status;
                  begin
                     Draw (F, Glyph_Index, Got, Status);
                  end;
               end loop;
            end if;
         end if;
      end loop;
      Reset (F);
   end Test_Refusals;

   procedure Test_Charstrings (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      F : Font := Load (Font_Bytes (Test_Glyphs, Standard_Subrs));
   begin
      Expect (F, "square", [Mv (100.0, 100.0), Ln (600.0, 100.0), Ln (600.0, 600.0), Ln (100.0, 600.0), Cl]);
      --  hsbw's side bearing; closepath leaves the current point.
      Expect (F, "bearing", [Mv (50.0, 0.0), Ln (60.0, 0.0), Cl, Mv (60.0, 10.0), Ln (70.0, 10.0), Cl]);
      Expect (F, "curves", [Mv (0.0, 0.0), Cu (10.0, 20.0, 40.0, 60.0, 90.0, 120.0),
                            Cu (90.0, 130.0, 110.0, 160.0, 150.0, 160.0),
                            Cu (160.0, 160.0, 180.0, 190.0, 180.0, 230.0), Cl]);
      --  A moveto after a moveto closes the empty contour, as for CFF.
      Expect (F, "lines", [Mv (100.0, 0.0), Cl, Mv (100.0, 50.0), Ln (110.0, 50.0), Ln (110.0, 70.0), Cl]);
      --  Flex: two curves through the six points after the reference, then
      --  the current point from setcurrentpoint.
      Expect (F, "flex", [Mv (0.0, 0.0), Cu (125.0, 10.0, 150.0, 20.0, 200.0, 20.0),
                          Cu (250.0, 20.0, 275.0, 10.0, 300.0, 0.0), Ln (300.0, 100.0), Cl]);
      --  Hint replacement selects subroutine 3, which returns.
      Expect (F, "hints", [Mv (0.0, 0.0), Ln (10.0, 0.0), Cl]);
      --  An OtherSubr without a native meaning returns its arguments.
      Expect (F, "unknown", [Mv (8.0, 7.0), Ln (18.0, 7.0), Cl]);
      Expect (F, "divide", [Mv (100.0, 0.0), Ln (101.0, 0.0), Cl]);
      Expect (F, "subroutine", [Mv (0.0, 0.0), Ln (100.0, 0.0), Ln (100.0, 100.0), Cl]);
      Expect (F, "nested", [Mv (0.0, 0.0), Ln (100.0, 0.0), Cl]);
      Expect (F, "big", [Mv (100_000.0, -2_000.0), Ln (100_001.0, -2_000.0), Cl]);
      Expect (F, "sidebearing", [Mv (10.0, 20.0), Ln (11.0, 20.0), Cl]);
      --  seac: the base, and the accent moved by adx - asb, ady.
      Expect (F, "Aacute", [Mv (0.0, 0.0), Ln (100.0, 0.0), Cl, Mv (300.0, 400.0), Ln (310.0, 400.0), Cl]);
      --  Malformed charstrings are reported, never drawn as if whole.
      Assert (Outcome (F, "noend") = Outline_Malformed, "no endchar");
      Assert (Outcome (F, "overflow") = Outline_Malformed, "25 arguments");
      Assert (Outcome (F, "zero") = Outline_Malformed, "division by zero");
      Assert (Outcome (F, "badsubr") = Outline_Malformed, "a subroutine the font does not have");
      Assert (Outcome (F, "nopop") = Outline_Malformed, "pop with nothing to pop");
      Assert (Outcome (F, "badflex") = Outline_Malformed, "flex end without a flex");
      Assert (Outcome (F, "missing") = Outline_Malformed, "a seac component the font does not have");
      Assert (Outcome (F, "seacseac") = Outline_Malformed, "a seac component that is a seac");
      --  Bounds.
      Assert (Outcome (F, "recursion") = Outline_Limit_Exceeded, "endless recursion stops at the nesting bound");
      Assert (Outcome (F, "nested", Bounds => (Max_Operators => 1_000, Max_Nesting => 1)) = Outline_Limit_Exceeded,
              "two levels of subroutines past a bound of one");
      Assert (Outcome (F, "nested", Bounds => (Max_Operators => 1_000, Max_Nesting => 2)) = Outline_Complete,
              "two levels within a bound of two");
      Assert (Outcome (F, "square", Bounds => (Max_Operators => 6, Max_Nesting => 10)) = Outline_Limit_Exceeded,
              "seven operators past a bound of six");
      Assert (Outcome (F, "square", Bounds => (Max_Operators => 7, Max_Nesting => 10)) = Outline_Complete,
              "seven operators within seven");
      Assert (Outcome (F, "Aacute", Bounds => (Max_Operators => 9, Max_Nesting => 10)) = Outline_Limit_Exceeded,
              "seac components count against the same bound");
      Assert (Outcome (F, "square", Budget => 3) = Outline_Budget_Exhausted, "the points budget");
      Assert (Outcome (F, "square", Budget => 4) = Outline_Complete, "four points within four");
      Reset (F);
   end Test_Charstrings;

   overriding
   function Name
     (T : Textrender_Type1_Case) return AUnit.Message_String
   is
      pragma Unreferenced (T);
   begin
      return AUnit.Format ("Textrender Type 1 tests");
   end Name;

   overriding
   procedure Register_Tests
     (T : in out Textrender_Type1_Case) is
   begin
      AUnit.Test_Cases.Registration.Register_Routine
        (T, Test_Loading'Access, "Load_Type1 reads binary, hexadecimal and PFB fonts, names and encodings");
      AUnit.Test_Cases.Registration.Register_Routine
        (T, Test_Refusals'Access, "Load_Type1 refuses what it cannot read; prefixes never raise");
      AUnit.Test_Cases.Registration.Register_Routine
        (T, Test_Charstrings'Access, "Type 1 charstrings: operators, flex, hints, seac, malformed, bounds");
   end Register_Tests;

end Textrender.Type1Tests;
