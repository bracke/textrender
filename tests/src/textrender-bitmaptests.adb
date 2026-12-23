with Ada.Streams;
with Ada.Strings.Unbounded;
with AUnit.Assertions;
with Textrender.Fonts;

--  Bitmap-only fonts of EBLC/EBDT strikes, built in memory. Glyphs 1 .. 6
--  are mapped from 'A' .. 'F'; their bitmaps are spread over three strikes
--  so that every index format (1 .. 5) and image format (1, 2, 5 .. 9) is
--  read:
--
--  * strike 0, 12 ppem, 1 bit: glyph 1 (index 1, image 1), glyph 2 (index 3,
--    image 2), glyph 3 (index 4, image 8: glyphs 1 and 2), glyphs 4 and 5
--    (index 2, image 5);
--  * strike 1, 24 ppem, 8 bits: glyph 2 (index 5, image 5), glyph 3 (index 3,
--    image 9: glyphs 2 and 4), glyph 4 (index 1, image 7), glyph 6 (index 1,
--    image 6);
--  * strike 2, 48 ppem, 2 bits: glyph 1 (index 1, image 2).
package body Textrender.BitmapTests is

   use AUnit.Assertions;
   use Ada.Strings.Unbounded;
   use Textrender.Fonts;

   function "+" (S : String) return Unbounded_String renames To_Unbounded_String;

   function U8 (Value : Natural) return String is [1 => Character'Val (Value mod 256)];
   function U16 (Value : Natural) return String is (U8 (Value / 256) & U8 (Value));
   function I16 (Value : Integer) return String is (U16 (if Value < 0 then Value + 65_536 else Value));
   function U32 (Value : Natural) return String is (U16 (Value / 65_536) & U16 (Value mod 65_536));
   function Pad4 (Data : String) return String is
     (Data & [1 .. (4 - Data'Length mod 4) mod 4 => Character'Val (0)]);

   type String_List is array (Positive range <>) of Unbounded_String;
   type Natural_List is array (Positive range <>) of Natural;

   --  The sfnt: table directory (tags sorted) then the tables.
   function Sfnt (Tables : String_List) return String is
      Count  : constant Natural := Tables'Length / 2;   --  tag, data, tag, data ...
      Result : Unbounded_String;
      Data   : Unbounded_String;
      Offset : Natural := 12 + 16 * Count;
      Power  : Natural := 1;
      Log    : Natural := 0;
      Order  : Natural_List (1 .. Count);
   begin
      for I in Order'Range loop
         Order (I) := I;
      end loop;
      for I in Order'Range loop
         for J in I + 1 .. Order'Last loop
            if Tables (2 * Order (J) - 1) < Tables (2 * Order (I) - 1) then
               declare
                  T : constant Natural := Order (I);
               begin
                  Order (I) := Order (J);
                  Order (J) := T;
               end;
            end if;
         end loop;
      end loop;
      while Power * 2 <= Count loop
         Power := Power * 2;
         Log := Log + 1;
      end loop;
      Append (Result, U32 (16#0001_0000#) & U16 (Count) & U16 (16 * Power) & U16 (Log)
              & U16 (16 * Count - 16 * Power));
      for K of Order loop
         Append (Result, To_String (Tables (2 * K - 1)) & U32 (0) & U32 (Offset)
                 & U32 (Length (Tables (2 * K))));
         Append (Data, Pad4 (To_String (Tables (2 * K))));
         Offset := Offset + Pad4 (To_String (Tables (2 * K)))'Length;
      end loop;
      return To_String (Result & Data);
   end Sfnt;

   Glyph_Count : constant := 7;

   Head_Table : constant String :=
     U32 (16#0001_0000#) & U32 (16#0001_0000#) & U32 (0) & U32 (16#5F0F_3CF5#) & U16 (0) & U16 (1000)
     & U32 (0) & U32 (0) & U32 (0) & U32 (0)
     & I16 (0) & I16 (0) & I16 (1000) & I16 (1000) & U16 (0) & U16 (8) & I16 (2) & I16 (0) & I16 (0);

   Hhea : constant String :=
     U32 (16#0001_0000#) & I16 (800) & I16 (-200) & I16 (0) & U16 (1000) & I16 (0) & I16 (0) & I16 (1000)
     & I16 (1) & I16 (0) & I16 (0) & I16 (0) & I16 (0) & I16 (0) & I16 (0) & I16 (0) & U16 (Glyph_Count);

   function Hmtx return String is
      Result : Unbounded_String;
   begin
      for G in 0 .. Glyph_Count - 1 loop
         Append (Result, U16 (500) & I16 (0));
      end loop;
      return To_String (Result);
   end Hmtx;

   --  (3,1) format 4: 'A' .. 'F' to glyphs 1 .. 6.
   Cmap : constant String :=
     U16 (0) & U16 (1) & U16 (3) & U16 (1) & U32 (12)
     & U16 (4) & U16 (32) & U16 (0)
     & U16 (4) & U16 (4) & U16 (1) & U16 (0)
     & U16 (16#46#) & U16 (16#FFFF#) & U16 (0) & U16 (16#41#) & U16 (16#FFFF#)
     & U16 (65_536 - 16#40#) & U16 (1) & U16 (0) & U16 (0);

   --  Glyph metrics: small (5 bytes) and big (8 bytes).
   function Small (Height, Width : Natural; Bearing_X, Bearing_Y : Integer; Advance : Natural) return String is
     (U8 (Height) & U8 (Width) & U8 (Bearing_X mod 256) & U8 (Bearing_Y mod 256) & U8 (Advance));

   function Big (Height, Width : Natural; Bearing_X, Bearing_Y : Integer; Advance : Natural) return String is
     (Small (Height, Width, Bearing_X, Bearing_Y, Advance) & U8 (0) & U8 (0) & U8 (0));

   function Component (Glyph : Natural; X, Y : Integer) return String is
     (U16 (Glyph) & U8 (X mod 256) & U8 (Y mod 256));

   --  One index subtable: its glyph range, its bytes before the glyph data
   --  offsets are known, and the glyph images it places in EBDT.
   type Subtable is record
      First, Last  : Natural;
      Index_Format : Natural;
      Image_Format : Natural;
      Images       : Unbounded_String;   --  each image's bytes, back to back
      Sizes        : Unbounded_String;   --  each image's length, as U16
      Ids          : Unbounded_String;   --  glyph IDs (index formats 4 and 5), as U16
      Metrics      : Unbounded_String;   --  big metrics (index formats 2 and 5)
   end record;

   type Subtable_List is array (Positive range <>) of Subtable;

   function Sub (First, Last, Index_Format, Image_Format : Natural; Images : String_List;
                 Ids : Natural_List := [1 .. 0 => 0]; Metrics : String := "") return Subtable
   is
      Result : Subtable := (First, Last, Index_Format, Image_Format, others => <>);
   begin
      for I of Images loop
         Append (Result.Images, I);
         Append (Result.Sizes, U16 (Length (I)));
      end loop;
      for Id of Ids loop
         Append (Result.Ids, U16 (Id));
      end loop;
      Result.Metrics := +Metrics;
      return Result;
   end Sub;

   function Size_Of (S : Subtable; K : Positive) return Natural is
     (Character'Pos (Element (S.Sizes, 2 * K - 1)) * 256 + Character'Pos (Element (S.Sizes, 2 * K)));

   --  Builds EBLC and EBDT for strikes of subtables. Truncate cuts that many
   --  bytes off the end of EBDT.
   procedure Build_Strikes
     (Ppems, Depths : Natural_List; Ranges : Natural_List; Subs : Subtable_List;
      EBLC, EBDT : out Unbounded_String; Truncate : Natural := 0)
   is
      --  Ranges: for strike K, its subtables are Subs (Ranges (2K-1) .. Ranges (2K)).
      Count  : constant Natural := Ppems'Length;
      Arrays : Unbounded_String;
      Header : Unbounded_String;
      Data   : Unbounded_String := +U32 (16#0002_0000#);
      Arrays_At : constant Natural := 8 + 48 * Count;
   begin
      for K in 1 .. Count loop
         declare
            From : constant Positive := Ranges (2 * K - 1);
            To   : constant Natural := Ranges (2 * K);
            N    : constant Natural := To - From + 1;
            Index_Array : Unbounded_String;
            Tables      : Unbounded_String;
            Array_At    : constant Natural := Arrays_At + Length (Arrays);
         begin
            for J in From .. To loop
               declare
                  S       : Subtable renames Subs (J);
                  Data_At : constant Natural := Length (Data);
                  Images  : constant Natural := Length (S.Sizes) / 2;
                  Table   : Unbounded_String := +(U16 (S.Index_Format) & U16 (S.Image_Format) & U32 (Data_At));
                  Offset  : Natural := 0;
               begin
                  Append (Data, S.Images);
                  case S.Index_Format is
                     when 1 | 3 =>
                        for G in S.First .. S.Last + 1 loop
                           Append (Table, (if S.Index_Format = 1 then U32 (Offset) else U16 (Offset)));
                           if G <= S.Last then
                              Offset := Offset + Size_Of (S, G - S.First + 1);
                           end if;
                        end loop;
                     when 2 =>
                        Append (Table, U32 (Size_Of (S, 1)) & To_String (S.Metrics));
                     when 4 =>
                        Append (Table, U32 (Images));
                        for I in 1 .. Images loop
                           Append (Table, Slice (S.Ids, 2 * I - 1, 2 * I) & U16 (Offset));
                           Offset := Offset + Size_Of (S, I);
                        end loop;
                        Append (Table, U16 (0) & U16 (Offset));
                     when others =>   --  5
                        Append (Table, U32 (Size_Of (S, 1)) & To_String (S.Metrics) & U32 (Length (S.Ids) / 2)
                                & To_String (S.Ids));
                  end case;
                  Append (Index_Array, U16 (S.First) & U16 (S.Last) & U32 (8 * N + Length (Tables)));
                  Append (Tables, Pad4 (To_String (Table)));
               end;
            end loop;
            Append (Arrays, Index_Array & Tables);
            Append (Header, U32 (Array_At) & U32 (Length (Index_Array & Tables)) & U32 (N) & U32 (0)
                    & [1 .. 24 => Character'Val (0)]
                    & U16 (Subs (From).First) & U16 (Subs (To).Last)
                    & U8 (Ppems (K)) & U8 (Ppems (K)) & U8 (Depths (K)) & U8 (1));
         end;
      end loop;
      EBLC := U32 (16#0002_0000#) & U32 (Count) & Header & Arrays;
      EBDT := Head (Data, Length (Data) - Truncate);
   end Build_Strikes;

   --  The font. Nested makes strike 0's composite include itself; Truncate
   --  cuts bytes off EBDT (the last image is strike 2's glyph 1); Without
   --  leaves EBDT out.
   function Bitmap_Font (Nested : Boolean := False; Truncate : Natural := 0; Without : Boolean := False)
     return String
   is
      Subs : constant Subtable_List :=
        [Sub (1, 1, 1, 1, [+(Small (3, 5, 1, 3, 6) & U8 (16#A8#) & U8 (16#F8#) & U8 (16#20#))]),
         Sub (2, 2, 3, 2, [+(Small (3, 3, 0, 3, 4) & U8 (16#EB#) & U8 (16#80#))]),
         Sub (3, 3, 4, 8, [+(Small (4, 6, 0, 4, 7) & U8 (0) & U16 (2) & Component (1, 0, 0)
                              & Component ((if Nested then 3 else 2), 3, 1))], Ids => [3]),
         Sub (4, 5, 2, 5, [+U8 (16#F0#), +U8 (16#0F#)], Metrics => Big (2, 4, 0, 2, 5)),
         Sub (2, 2, 5, 5, [+(U8 (0) & U8 (85) & U8 (170) & U8 (255))], Ids => [2],
              Metrics => Big (2, 2, 0, 2, 3)),
         Sub (3, 3, 3, 9, [+(Big (2, 3, 0, 2, 4) & U16 (2) & Component (2, 0, 0) & Component (4, 2, 0))]),
         Sub (4, 4, 1, 7, [+(Big (2, 1, 0, 2, 2) & U8 (10) & U8 (200))]),
         Sub (6, 6, 1, 6, [+(Big (1, 2, 0, 1, 3) & U8 (255) & U8 (0))]),
         Sub (1, 1, 1, 2, [+(Small (1, 4, 0, 1, 5) & U8 (16#1B#))])];
      EBLC, EBDT : Unbounded_String;
   begin
      Build_Strikes ([12, 24, 48], [1, 8, 2], [1, 4, 5, 8, 9, 9], Subs, EBLC, EBDT, Truncate);
      if Without then
         return Sfnt ([+"head", +Head_Table, +"hhea", +Hhea, +"maxp", +(U32 (16#0000_5000#) & U16 (Glyph_Count)),
                       +"hmtx", +Hmtx, +"cmap", +Cmap, +"EBLC", EBLC]);
      end if;
      return Sfnt ([+"head", +Head_Table, +"hhea", +Hhea, +"maxp", +(U32 (16#0000_5000#) & U16 (Glyph_Count)),
                    +"hmtx", +Hmtx, +"cmap", +Cmap, +"EBLC", EBLC, +"EBDT", EBDT]);
   end Bitmap_Font;

   function Loaded (Data : String; F : in out Font) return Boolean is
      Bytes : Ada.Streams.Stream_Element_Array (1 .. Ada.Streams.Stream_Element_Offset (Data'Length));
   begin
      for I in Data'Range loop
         Bytes (Ada.Streams.Stream_Element_Offset (I - Data'First + 1)) :=
           Ada.Streams.Stream_Element (Character'Pos (Data (I)));
      end loop;
      return Load_From_Memory (F, Bytes) = Loaded;
   end Loaded;

   --  Glyph G's coverage at Size, as 0 .. 255 values.
   function Coverage (F : Font; G : Natural; Size : Positive; B : out Coverage_Bitmap) return Natural_List is
   begin
      B := Coverage_Bitmap_For (F, G, Size);
      if not B.Found then
         return [1 .. 0 => 0];
      end if;
      declare
         Pixels : Coverage_Buffer (0 .. B.Width * B.Height - 1);
         Result : Natural_List (1 .. B.Width * B.Height);
      begin
         Assert (Read_Coverage (F, G, B, Pixels), "glyph" & G'Image & " read");
         for I in Result'Range loop
            Result (I) := Natural (Pixels (I - 1));
         end loop;
         return Result;
      end;
   end Coverage;

   --  1-bit rows as 0/255.
   function Bits (Rows : String) return Natural_List is
      Result : Natural_List (1 .. Rows'Length);
   begin
      for I in Rows'Range loop
         Result (I - Rows'First + 1) := (if Rows (I) = '1' then 255 else 0);
      end loop;
      return Result;
   end Bits;

   --  An sbix-only font of one 40 ppem strike: glyph 1 a PNG (9 x 4), 2 a
   --  JPEG (7 x 5, after an APP0 and a fill byte), 3 a little-endian TIFF with
   --  SHORT sizes (6 x 3), 4 a big-endian TIFF with LONG sizes (300 x 2), 5 a
   --  JPEG whose scan comes before any frame, 6 a TIFF of width 0. The
   --  pictures are headers only: textrender reads sizes, never pixels.
   function Sbix_Font return String is
      Png  : constant String :=
        U8 (137) & "PNG" & U8 (13) & U8 (10) & U8 (26) & U8 (10) & U32 (13) & "IHDR" & U32 (9) & U32 (4)
        & U8 (8) & U8 (6) & U8 (0) & U8 (0) & U8 (0) & U32 (0);
      Jpeg : constant String :=
        U8 (16#FF#) & U8 (16#D8#) & U8 (16#FF#) & U8 (16#E0#) & U16 (16) & "JFIF" & U8 (0) & U16 (16#0101#)
        & U8 (0) & U16 (1) & U16 (1) & U8 (0) & U8 (0) & U8 (16#FF#)
        & U8 (16#FF#) & U8 (16#C0#) & U16 (11) & U8 (8) & U16 (5) & U16 (7) & U8 (1) & U8 (1) & U8 (16#11#)
        & U8 (0) & U8 (16#FF#) & U8 (16#D9#);
      Tiff_LE : constant String :=
        "II" & U8 (42) & U8 (0) & U8 (8) & U8 (0) & U8 (0) & U8 (0) & U8 (2) & U8 (0)
        & U8 (0) & U8 (1) & U8 (3) & U8 (0) & U8 (1) & U8 (0) & U8 (0) & U8 (0) & U8 (6) & U8 (0) & U8 (0) & U8 (0)
        & U8 (1) & U8 (1) & U8 (3) & U8 (0) & U8 (1) & U8 (0) & U8 (0) & U8 (0) & U8 (3) & U8 (0) & U8 (0) & U8 (0)
        & U32 (0);
      Tiff_BE : constant String :=
        "MM" & U16 (42) & U32 (8) & U16 (3)
        & U16 (259) & U16 (3) & U32 (1) & U16 (1) & U16 (0)
        & U16 (256) & U16 (4) & U32 (1) & U32 (300)
        & U16 (257) & U16 (4) & U32 (1) & U32 (2) & U32 (0);
      No_Frame : constant String :=
        U8 (16#FF#) & U8 (16#D8#) & U8 (16#FF#) & U8 (16#DA#) & U16 (8) & U8 (1) & U8 (1) & U8 (0) & U8 (0)
        & U8 (63) & U8 (0) & U8 (16#FF#) & U8 (16#D9#);
      No_Width : constant String :=
        "MM" & U16 (42) & U32 (8) & U16 (2)
        & U16 (256) & U16 (3) & U32 (1) & U16 (0) & U16 (0)
        & U16 (257) & U16 (3) & U32 (1) & U16 (2) & U16 (0) & U32 (0);
      Records : constant String_List :=
        [+(I16 (1) & I16 (-2) & "png " & Png), +(I16 (0) & I16 (0) & "jpg " & Jpeg),
         +(I16 (0) & I16 (0) & "tiff" & Tiff_LE), +(I16 (0) & I16 (0) & "tiff" & Tiff_BE),
         +(I16 (0) & I16 (0) & "jpg " & No_Frame), +(I16 (0) & I16 (0) & "tiff" & No_Width)];
      Offsets : Unbounded_String;
      Data    : Unbounded_String;
      Next    : Natural := 4 + 4 * (Glyph_Count + 1);
   begin
      --  numGlyphs + 1 offsets: glyph 0 is empty, the last one ends glyph 6.
      Append (Offsets, U32 (Next) & U32 (Next));
      for R of Records loop
         Append (Data, R);
         Next := Next + Length (R);
         Append (Offsets, U32 (Next));
      end loop;
      return Sfnt ([+"head", +Head_Table, +"hhea", +Hhea, +"maxp", +(U32 (16#0000_5000#) & U16 (Glyph_Count)),
                    +"hmtx", +Hmtx, +"cmap", +Cmap,
                    +"sbix", +(U16 (1) & U16 (1) & U32 (1) & U32 (12) & U16 (40) & U16 (72)) & Offsets & Data]);
   end Sbix_Font;

   procedure Test_Sbix_Formats (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      F : Font;

      procedure Check (Glyph : Natural; Any : Boolean; Format : Colour_Image_Format; W, H : Natural;
                       Label : String) is
         B : constant Colour_Bitmap := Colour_Bitmap_For (F, Glyph, 40, Any_Format => Any);
      begin
         Assert (B.Format = Format, Label & ": format " & B.Format'Image);
         if Format /= No_Colour_Image then
            Assert (B.Width = W and then B.Height = H, Label & ": size" & B.Width'Image & B.Height'Image);
            Assert (B.Source = Sbix_Source and then B.Ppem = 40 and then B.Data_Length > 0, Label & ": strike");
         end if;
      end Check;
   begin
      Assert (Loaded (Sbix_Font, F), "an sbix-only font loads");
      Assert (Has_Colour_Bitmaps (F) and then Is_Bitmap_Only (F), "colour bitmaps, no outlines");
      Check (1, False, Png_Colour_Image, 9, 4, "PNG by default");
      Check (2, False, No_Colour_Image, 0, 0, "JPEG not offered by default");
      Check (3, False, No_Colour_Image, 0, 0, "TIFF not offered by default");
      Check (1, True, Png_Colour_Image, 9, 4, "PNG with Any_Format");
      Check (2, True, Jpeg_Colour_Image, 7, 5, "JPEG frame size after APP0 and a fill byte");
      Check (3, True, Tiff_Colour_Image, 6, 3, "little-endian TIFF, SHORT sizes");
      Check (4, True, Tiff_Colour_Image, 300, 2, "big-endian TIFF, LONG sizes");
      Check (5, True, No_Colour_Image, 0, 0, "JPEG with its scan before any frame");
      Check (6, True, No_Colour_Image, 0, 0, "TIFF of width 0");
      declare
         B : constant Colour_Bitmap := Colour_Bitmap_For (F, 1, 40);
      begin
         Assert (B.Bearing_X = 1 and then B.Bearing_Y = -2, "the origin offsets");
      end;
   end Test_Sbix_Formats;

   procedure Test_Formats (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      F : Font;
      B : Coverage_Bitmap;
      G : Natural;
   begin
      Assert (Loaded (Bitmap_Font, F), "a bitmap-only font loads");
      Assert (Is_Bitmap_Only (F) and then Has_Coverage_Bitmaps (F) and then not Has_Colour_Bitmaps (F),
              "bitmap only, coverage bitmaps");
      Assert (Outlines (F) = No_Outlines, "no outlines");
      Assert (Glyph_Index_Of (F, 16#41#, G) and then G = 1, "the cmap maps A to glyph 1");

      --  Strike 0, 1 bit: index 1 / image 1 (byte-aligned rows, small metrics).
      Assert (Coverage (F, 1, 10, B) = Bits ("10101" & "11111" & "00100"), "image format 1");
      Assert (B.Ppem = 12 and then B.Ppem_X = 12 and then B.Bit_Depth = 1 and then B.Width = 5
              and then B.Height = 3 and then B.Bearing_X = 1 and then B.Bearing_Y = 3 and then B.Advance = 6,
              "image format 1 metrics");
      --  Index 3 / image 2 (bit-aligned).
      Assert (Coverage (F, 2, 10, B) = Bits ("111" & "010" & "111"), "image format 2");
      Assert (B.Width = 3 and then B.Height = 3 and then B.Advance = 4, "image format 2 metrics");
      --  Index 4 / image 8: glyph 1 at (0, 0) and glyph 2 at (3, 1).
      Assert (Coverage (F, 3, 10, B) = Bits ("101010" & "111111" & "001010" & "000111"), "image format 8");
      Assert (B.Width = 6 and then B.Height = 4 and then B.Advance = 7, "composite metrics");
      --  Index 2 / image 5: metrics from the index, constant image size.
      Assert (Coverage (F, 4, 10, B) = Bits ("1111" & "0000"), "index format 2, glyph 4");
      Assert (B.Width = 4 and then B.Ppem = 12, "glyph 4 metrics");
      Assert (Coverage (F, 5, 10, B) = Bits ("0000" & "1111"), "index format 2, glyph 5");
      Assert (B.Width = 4 and then B.Height = 2 and then B.Bearing_Y = 2 and then B.Advance = 5,
              "index format 2 metrics");

      --  Strike 1, 8 bits: index 5 / image 5.
      Assert (Coverage (F, 2, 20, B) = [0, 85, 170, 255], "index format 5, 8-bit grey");
      Assert (B.Ppem = 24 and then B.Bit_Depth = 8, "strike 1");
      --  Index 1 / image 7, and image 6.
      Assert (Coverage (F, 4, 20, B) = [10, 200], "image format 7");
      Assert (B.Width = 1 and then B.Height = 2 and then B.Bearing_Y = 2 and then B.Advance = 2,
              "image format 7 metrics");
      Assert (Coverage (F, 6, 20, B) = [255, 0], "image format 6");
      Assert (B.Width = 2 and then B.Height = 1 and then B.Advance = 3, "image format 6 metrics");
      --  Index 3 / image 9: glyph 2 at (0, 0), glyph 4 at (2, 0).
      Assert (Coverage (F, 3, 20, B) = [0, 85, 10, 170, 255, 200], "image format 9");
      Assert (B.Width = 3 and then B.Height = 2 and then B.Advance = 4, "image format 9 metrics");

      --  Strike 2, 2 bits.
      Assert (Coverage (F, 1, 40, B) = [0, 85, 170, 255], "2-bit grey");
      Assert (B.Ppem = 48 and then B.Bit_Depth = 2, "strike 2");
   end Test_Formats;

   procedure Test_Strike_Choice (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      F : Font;
   begin
      Assert (Loaded (Bitmap_Font, F), "loads");
      --  Among the strikes holding the glyph: the smallest at least as big,
      --  else the largest.
      Assert (Coverage_Bitmap_For (F, 1, 10).Ppem = 12, "glyph 1 at 10: 12");
      Assert (Coverage_Bitmap_For (F, 1, 20).Ppem = 48, "glyph 1 at 20: 48 (24 lacks it)");
      Assert (Coverage_Bitmap_For (F, 1, 100).Ppem = 48, "glyph 1 at 100: the largest");
      Assert (Coverage_Bitmap_For (F, 2, 20).Ppem = 24, "glyph 2 at 20: 24");
      Assert (Coverage_Bitmap_For (F, 2, 100).Ppem = 24, "glyph 2 at 100: its largest");
      Assert (Coverage_Bitmap_For (F, 5, 100).Ppem = 12, "glyph 5 only in strike 0");
      Assert (not Coverage_Bitmap_For (F, 0, 12).Found, ".notdef has no bitmap");
      Assert (not Coverage_Bitmap_For (F, 7, 12).Found, "past the last glyph");
      Assert (not Coverage_Bitmap_For (F, 60_000, 12).Found, "far past the last glyph");
   end Test_Strike_Choice;

   procedure Test_Malformed (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      F : Font;
   begin
      --  A composite holding a composite (here itself) reads as nothing.
      Assert (Loaded (Bitmap_Font (Nested => True), F), "nested composite font loads");
      declare
         B      : constant Coverage_Bitmap := Coverage_Bitmap_For (F, 3, 10);
         Pixels : Coverage_Buffer (0 .. B.Width * B.Height - 1);
         pragma Warnings (Off, Pixels);   --  what a refused read leaves is unspecified
      begin
         Assert (B.Found, "the composite is found");
         Assert (not Read_Coverage (F, 3, B, Pixels) and then Pixels'Length = 24,
                 "a composite inside a composite is refused");
      end;
      --  EBDT cut short by one byte (hidden by the table's padding): strike
      --  2's image of glyph 1 ends past the table, so strike 0 answers.
      Reset (F);
      Assert (Loaded (Bitmap_Font (Truncate => 1), F), "truncated EBDT still loads");
      Assert (Coverage_Bitmap_For (F, 1, 40).Found and then Coverage_Bitmap_For (F, 1, 40).Ppem = 12,
              "glyph 1 at 40: strike 2's image is cut short, strike 0's is used");
      Assert (Coverage_Bitmap_For (F, 2, 40).Ppem = 24, "strike 1 is intact");
      --  EBLC alone draws nothing: the font does not load.
      Reset (F);
      Assert (not Loaded (Bitmap_Font (Without => True), F), "EBLC without EBDT does not load");
   end Test_Malformed;

   overriding
   function Name (T : Textrender_Bitmap_Case) return AUnit.Message_String is
      pragma Unreferenced (T);
   begin
      return AUnit.Format ("Coverage bitmap strikes (EBLC/EBDT)");
   end Name;

   overriding
   procedure Register_Tests (T : in out Textrender_Bitmap_Case) is
   begin
      AUnit.Test_Cases.Registration.Register_Routine
        (T, Test_Formats'Access, "index formats 1-5, image formats 1, 2, 5-9, 1/2/8-bit depths");
      AUnit.Test_Cases.Registration.Register_Routine
        (T, Test_Strike_Choice'Access, "strike choice among the strikes holding a glyph");
      AUnit.Test_Cases.Registration.Register_Routine
        (T, Test_Malformed'Access, "nested composites, truncated data, EBLC without EBDT");
      AUnit.Test_Cases.Registration.Register_Routine
        (T, Test_Sbix_Formats'Access, "sbix PNG, JPEG and TIFF pictures and their sizes");
   end Register_Tests;

end Textrender.BitmapTests;
