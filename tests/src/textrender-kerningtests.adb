with Ada.Directories;
with Ada.Streams;
with Ada.Strings.Unbounded;
with AUnit.Assertions;
with Textrender.Fonts;

--  Pair kerning from fonts built in memory, glyphs 1 .. 6 mapped from
--  'A' .. 'F', and from a real font through the renderer.
--
--  The GPOS font has, under 'kern':
--
--  * lookup 0, PairPos: subtable 1 (format 1) covers A with pairs A-B -80
--    (a value format with XPlacement before XAdvance) and A-D -20; subtable 2
--    (format 2) covers A and C, classes A = 1, C = 2 and C, D = 1 on the
--    right, with A-C -50 and C-D -15;
--  * lookup 1, an Extension lookup to a format 1 PairPos covering C with
--    C-A +30 and C-D -5.
--
--  Lookup 2 kerns A-B by +1000 under 'liga' and must not be read. Scripts DFLT
--  and latn both name lookup 0, through different 'kern' features, and it
--  must be applied once.
package body Textrender.KerningTests is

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

   function "*" (Count : Natural; Item : String) return String is
     (if Count = 0 then "" else Item & (Count - 1) * Item);

   type String_List is array (Positive range <>) of Unbounded_String;
   type Natural_List is array (Positive range <>) of Natural;

   --  The sfnt: table directory (tags sorted) then the tables.
   function Sfnt (Tables : String_List) return String is
      Count  : constant Natural := Tables'Length / 2;
      Result : Unbounded_String;
      Data   : Unbounded_String;
      Offset : Natural := 12 + 16 * Count;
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
      Append (Result, U32 (16#0001_0000#) & U16 (Count) & U16 (0) & U16 (0) & U16 (0));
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

   Hmtx : constant String := Glyph_Count * (U16 (500) & I16 (0));

   --  (3,1) format 4: 'A' .. 'F' to glyphs 1 .. 6.
   Cmap : constant String :=
     U16 (0) & U16 (1) & U16 (3) & U16 (1) & U32 (12)
     & U16 (4) & U16 (32) & U16 (0)
     & U16 (4) & U16 (4) & U16 (1) & U16 (0)
     & U16 (16#46#) & U16 (16#FFFF#) & U16 (0) & U16 (16#41#) & U16 (16#FFFF#)
     & U16 (65_536 - 16#40#) & U16 (1) & U16 (0) & U16 (0);

   A : constant := 1;
   B : constant := 2;
   C : constant := 3;
   D : constant := 4;

   --  Coverage format 1 of sorted glyphs.
   function Coverage (Glyphs : Natural_List) return String is
      Result : Unbounded_String := +(U16 (1) & U16 (Glyphs'Length));
   begin
      for G of Glyphs loop
         Append (Result, U16 (G));
      end loop;
      return To_String (Result);
   end Coverage;

   --  PairPos format 1 with one pair set, for First, of (second, XAdvance) pairs.
   --  With_Placement gives value format 1 XPlacement 7 before the XAdvance.
   function Pair_Format_1 (First : Natural; Seconds : Natural_List; Advances : String;
                           With_Placement : Boolean := False) return String
   is
      Format  : constant Natural := (if With_Placement then 5 else 4);
      Pairs   : Unbounded_String := +U16 (Seconds'Length);
      Cover   : constant String := Coverage ([First]);
      Header  : constant Natural := 12;
   begin
      for I in Seconds'Range loop
         Append (Pairs, U16 (Seconds (I)) & (if With_Placement then I16 (7) else "")
                 & Advances (Advances'First + 2 * (I - Seconds'First) .. Advances'First + 2 * (I - Seconds'First) + 1));
      end loop;
      return U16 (1) & U16 (Header + Length (Pairs)) & U16 (Format) & U16 (0) & U16 (1) & U16 (Header)
        & To_String (Pairs) & Cover;
   end Pair_Format_1;

   --  PairPos format 2: covers A and C; left classes A = 1, C = 2 (format 1);
   --  right class 1 for C and D (format 2); A-C -50, C-D -15.
   function Pair_Format_2 return String is
      Cover   : constant String := Coverage ([A, C]);
      Class_1 : constant String := U16 (1) & U16 (A) & U16 (3) & U16 (1) & U16 (0) & U16 (2);
      Class_2 : constant String := U16 (2) & U16 (1) & U16 (C) & U16 (D) & U16 (1);
      Matrix  : constant String := I16 (0) & I16 (0) & I16 (0) & I16 (-50) & I16 (0) & I16 (-15);
      Header  : constant Natural := 16 + Matrix'Length;
   begin
      return U16 (2) & U16 (Header) & U16 (4) & U16 (0) & U16 (Header + Cover'Length)
        & U16 (Header + Cover'Length + Class_1'Length) & U16 (3) & U16 (2) & Matrix & Cover & Class_1 & Class_2;
   end Pair_Format_2;

   --  A lookup of the given type over its subtables.
   function Lookup (Kind : Natural; Subtables : String_List) return String is
      Header : constant Natural := 6 + 2 * Subtables'Length;
      Heads  : Unbounded_String := +(U16 (Kind) & U16 (0) & U16 (Subtables'Length));
      Bodies : Unbounded_String;
   begin
      for S of Subtables loop
         Append (Heads, U16 (Header + Length (Bodies)));
         Append (Bodies, S);
      end loop;
      return To_String (Heads & Bodies);
   end Lookup;

   --  A list of offset-addressed items: count, offsets, then the items.
   function Offset_List (Items : String_List) return String is
      Header : constant Natural := 2 + 2 * Items'Length;
      Heads  : Unbounded_String := +U16 (Items'Length);
      Bodies : Unbounded_String;
   begin
      for I of Items loop
         Append (Heads, U16 (Header + Length (Bodies)));
         Append (Bodies, I);
      end loop;
      return To_String (Heads & Bodies);
   end Offset_List;

   --  A list of tagged records: count, (tag, offset), then the items.
   function Tagged_List (Tags : String; Items : String_List) return String is
      Header : constant Natural := 2 + 6 * Items'Length;
      Heads  : Unbounded_String := +U16 (Items'Length);
      Bodies : Unbounded_String;
   begin
      for I in Items'Range loop
         Append (Heads, Tags (Tags'First + 4 * (I - Items'First) .. Tags'First + 4 * (I - Items'First) + 3)
                 & U16 (Header + Length (Bodies)));
         Append (Bodies, Items (I));
      end loop;
      return To_String (Heads & Bodies);
   end Tagged_List;

   function Index_List (Values : Natural_List) return String is
      Result : Unbounded_String := +U16 (Values'Length);
   begin
      for V of Values loop
         Append (Result, U16 (V));
      end loop;
      return To_String (Result);
   end Index_List;

   --  A script whose default language system names these features.
   function Script (Features : Natural_List) return String is
     (U16 (4) & U16 (0) & U16 (0) & U16 (16#FFFF#) & Index_List (Features));

   function GPOS return String is
      Extension_Target : constant String := Pair_Format_1 (C, [A, D], I16 (30) & I16 (-5));
      Extension        : constant String := U16 (1) & U16 (2) & U32 (8) & Extension_Target;
      Lookups : constant String := Offset_List
        ([+Lookup (2, [+Pair_Format_1 (A, [B, D], I16 (-80) & I16 (-20), With_Placement => True),
                       +Pair_Format_2]),
          +Lookup (9, [+Extension]),
          +Lookup (2, [+Pair_Format_1 (A, [B], I16 (1000))])]);
      Features : constant String := Tagged_List
        ("kernligakern", [+(U16 (0) & Index_List ([0, 1])), +(U16 (0) & Index_List ([2])),
                          +(U16 (0) & Index_List ([0]))]);
      Scripts  : constant String := Tagged_List ("DFLTlatn", [+Script ([0, 1]), +Script ([2, 1])]);
   begin
      return U16 (1) & U16 (0) & U16 (10) & U16 (10 + Scripts'Length) & U16 (10 + Scripts'Length + Features'Length)
        & Scripts & Features & Lookups;
   end GPOS;

   --  Legacy kern: a horizontal format 0 subtable with A-B -40 and B-C +25,
   --  then a minimum-values one that must be skipped.
   function Kern return String is
      function Subtable (Coverage : Natural; Pairs : String; Count : Natural) return String is
        (U16 (0) & U16 (14 + Pairs'Length) & U16 (Coverage) & U16 (Count) & U16 (0) & U16 (0) & U16 (0) & Pairs);
   begin
      return U16 (0) & U16 (2)
        & Subtable (1, U16 (A) & U16 (B) & I16 (-40) & U16 (B) & U16 (C) & I16 (25), 2)
        & Subtable (3, U16 (A) & U16 (B) & I16 (-999), 1);
   end Kern;

   function Base_Tables return String_List is
     [+"head", +Head_Table, +"hhea", +Hhea, +"maxp", +(U32 (16#0000_5000#) & U16 (Glyph_Count)),
      +"hmtx", +Hmtx, +"cmap", +Cmap,
      --  Empty outlines for every glyph: short loca offsets all 0, and a glyf
      --  table to point into.
      +"loca", +((Glyph_Count + 1) * U16 (0)), +"glyf", +U32 (0)];

   function Loaded (Data : String; F : in out Font) return Boolean is
      Bytes : Ada.Streams.Stream_Element_Array (1 .. Ada.Streams.Stream_Element_Offset (Data'Length));
   begin
      for I in Data'Range loop
         Bytes (Ada.Streams.Stream_Element_Offset (I - Data'First + 1)) :=
           Ada.Streams.Stream_Element (Character'Pos (Data (I)));
      end loop;
      return Load_From_Memory (F, Bytes) = Loaded;
   end Loaded;

   procedure Expect (F : Font; Left, Right : Natural; Value : Integer; Message : String) is
   begin
      Assert (Kerning (F, Left, Right) = Value,
              Message & ": got" & Integer'Image (Kerning (F, Left, Right)) & ", expected" & Value'Image);
   end Expect;

   procedure Test_GPOS (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      F : Font;
   begin
      Assert (Loaded (Sfnt (Base_Tables & [+"GPOS", +GPOS]), F), "GPOS font loads");
      Assert (Has_Kerning (F), "GPOS kerning found");
      Expect (F, A, B, -80, "format 1 pair after XPlacement, once, not the liga lookup");
      Expect (F, A, D, -20, "format 1 second pair");
      Expect (F, A, C, -50, "format 2 when format 1 has no pair for a covered glyph");
      Expect (F, C, D, -20, "format 2 plus the Extension lookup");
      Expect (F, C, A, 30, "Extension lookup");
      Expect (F, C, B, 0, "format 2 class 0");
      Expect (F, B, A, 0, "uncovered first glyph");
      Expect (F, A, 0, 0, "glyph 0");
      Expect (F, 60_000, 60_001, 0, "glyphs past the font");
      Reset (F);
   end Test_GPOS;

   procedure Test_Legacy (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      F : Font;
   begin
      Assert (Loaded (Sfnt (Base_Tables & [+"kern", +Kern]), F), "kern font loads");
      Assert (Has_Kerning (F), "legacy kerning found");
      Expect (F, A, B, -40, "legacy pair, minimum-values subtable skipped");
      Expect (F, B, C, 25, "legacy positive pair");
      Expect (F, A, C, 0, "legacy absent pair");
      Reset (F);
      Assert (Loaded (Sfnt (Base_Tables & [+"kern", +Kern, +"GPOS", +GPOS]), F), "font with both loads");
      Expect (F, A, B, -80, "GPOS kerning is preferred to the kern table");
      Expect (F, B, C, 0, "the kern table is not also read");
      Reset (F);
      Assert (Loaded (Sfnt (Base_Tables), F), "font without kerning loads");
      Assert (not Has_Kerning (F), "no kerning");
      Expect (F, A, B, 0, "no kerning gives 0");
      Reset (F);
      Expect (F, A, B, 0, "an unloaded font gives 0");
   end Test_Legacy;

   procedure Test_Malformed (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      Table : constant String := GPOS;
      F     : Font;
      Sink  : Integer := 0;
   begin
      --  Every truncation of the table, and the table filled with 16#FF#.
      for Cut in 0 .. Table'Length loop
         if Loaded (Sfnt (Base_Tables & [+"GPOS", +Table (Table'First .. Table'First + Cut - 1)]), F) then
            for L in 0 .. Glyph_Count loop
               for R in 0 .. Glyph_Count loop
                  Sink := Sink + Kerning (F, L, R) mod 7;
               end loop;
            end loop;
         end if;
         Reset (F);
      end loop;
      Assert (Loaded (Sfnt (Base_Tables & [+"GPOS", +(U16 (1) & Table'Length * U8 (255))]), F), "garbage loads");
      for L in 0 .. Glyph_Count loop
         Sink := Sink + Kerning (F, L, L + 1) mod 7;
      end loop;
      Reset (F);
      Assert (Loaded (Sfnt (Base_Tables & [+"kern", +(U16 (0) & U16 (65_535) & 64 * U8 (255))]), F),
              "garbage kern loads");
      Sink := Sink + Kerning (F, A, B) mod 7;
      Reset (F);
      Assert (Sink >= 0, "malformed tables read without exceptions");
   end Test_Malformed;

   --  Mark attachment. E (5) and F (6) are marks, A a base, B a two-part
   --  ligature. Under 'mark': lookup 0, mark-to-base, E (class 0, anchor
   --  50,0) and F (class 1, anchor 40,-10) on A, whose class 0 anchor is
   --  300,700 and which has no class 1 anchor; lookup 1, an Extension to a
   --  mark-to-ligature subtable, E on B's components at 100,600 and 400,650.
   --  Under 'mkmk': lookup 2, F (anchor 10,0) on E (anchor 60,900). Lookup 3,
   --  under 'kern', would attach F to A and must not be read.
   E_Mark : constant := 5;
   F_Mark : constant := 6;

   type Anchor_Spec is record
      Present : Boolean := True;
      X, Y    : Integer := 0;
   end record;
   type Anchor_List is array (Positive range <>) of Anchor_Spec;

   function Anchor (Spec : Anchor_Spec) return String is (U16 (1) & I16 (Spec.X) & I16 (Spec.Y));

   --  A MarkArray: count, (class, anchor offset) records, then the anchors.
   function Mark_Array (Classes : Natural_List; Anchors : Anchor_List) return String is
      Header  : constant Natural := 2 + 4 * Classes'Length;
      Records : Unbounded_String := +U16 (Classes'Length);
      Bodies  : Unbounded_String;
   begin
      for I in Classes'Range loop
         Append (Records, U16 (Classes (I)) & U16 (Header + Length (Bodies)));
         Append (Bodies, Anchor (Anchors (Anchors'First + I - Classes'First)));
      end loop;
      return To_String (Records & Bodies);
   end Mark_Array;

   --  A BaseArray, Mark2Array or LigatureAttach: count rows of Classes anchor
   --  offsets (0 for an absent anchor), then the anchors.
   function Anchor_Matrix (Classes : Positive; Cells : Anchor_List) return String is
      Header  : constant Natural := 2 + 2 * Cells'Length;
      Records : Unbounded_String := +U16 (Cells'Length / Classes);
      Bodies  : Unbounded_String;
   begin
      for Cell of Cells loop
         if Cell.Present then
            Append (Records, U16 (Header + Length (Bodies)));
            Append (Bodies, Anchor (Cell));
         else
            Append (Records, U16 (0));
         end if;
      end loop;
      return To_String (Records & Bodies);
   end Anchor_Matrix;

   --  A mark attachment subtable, format 1: the mark coverage, the coverage
   --  of what marks attach to, the class count, the marks and the bases.
   function Mark_Subtable (Marks, Bases : Natural_List; Classes : Positive; Mark_Part, Base_Part : String)
                           return String
   is
      Mark_Cover : constant String := Coverage (Marks);
      Base_Cover : constant String := Coverage (Bases);
   begin
      return U16 (1) & U16 (12) & U16 (12 + Mark_Cover'Length) & U16 (Classes)
        & U16 (12 + Mark_Cover'Length + Base_Cover'Length)
        & U16 (12 + Mark_Cover'Length + Base_Cover'Length + Mark_Part'Length)
        & Mark_Cover & Base_Cover & Mark_Part & Base_Part;
   end Mark_Subtable;

   --  Tags names the three features: the mark-to-base and mark-to-ligature
   --  lookups, the mark-to-mark lookup, and the kern lookup that is no mark.
   function Mark_GPOS (Tags : String := "markmkmkkern") return String is
      To_Base : constant String := Mark_Subtable
        ([E_Mark, F_Mark], [A], 2, Mark_Array ([0, 1], [(True, 50, 0), (True, 40, -10)]),
         Anchor_Matrix (2, [(True, 300, 700), (Present => False, others => 0)]));
      Ligature : constant String := Mark_Subtable
        ([E_Mark], [B], 1, Mark_Array ([0], [(True, 50, 0)]),
         Offset_List ([+Anchor_Matrix (1, [(True, 100, 600), (True, 400, 650)])]));
      To_Mark : constant String := Mark_Subtable
        ([F_Mark], [E_Mark], 1, Mark_Array ([0], [(True, 10, 0)]), Anchor_Matrix (1, [(True, 60, 900)]));
      Wrong   : constant String := Mark_Subtable
        ([F_Mark], [A], 1, Mark_Array ([0], [(True, 0, 0)]), Anchor_Matrix (1, [(True, 999, 999)]));
      Lookups : constant String := Offset_List
        ([+Lookup (4, [+To_Base]), +Lookup (9, [+(U16 (1) & U16 (5) & U32 (8) & Ligature)]),
          +Lookup (6, [+To_Mark]), +Lookup (4, [+Wrong])]);
      Features : constant String := Tagged_List
        (Tags, [+(U16 (0) & Index_List ([0, 1])), +(U16 (0) & Index_List ([2])),
                          +(U16 (0) & Index_List ([3]))]);
      Scripts  : constant String := Tagged_List ("DFLT", [+Script ([0, 1])]);
   begin
      return U16 (1) & U16 (0) & U16 (10) & U16 (10 + Scripts'Length) & U16 (10 + Scripts'Length + Features'Length)
        & Scripts & Features & Lookups;
   end Mark_GPOS;

   procedure Expect_Mark (F : Font; Base, Mark : Natural; Kind : Mark_Attachment_Kind; X, Y : Integer;
                          Message : String; Component : Natural := Natural'Last)
   is
      Found  : Boolean;
      DX, DY : Integer;
   begin
      Mark_Offset (F, Base, Mark, Kind, Found, DX, DY, Component);
      Assert (Found and then DX = X and then DY = Y,
              Message & ": got " & Found'Image & DX'Image & DY'Image & ", expected" & X'Image & Y'Image);
   end Expect_Mark;

   procedure Expect_No_Mark (F : Font; Base, Mark : Natural; Kind : Mark_Attachment_Kind; Message : String) is
      Found  : Boolean;
      DX, DY : Integer;
   begin
      Mark_Offset (F, Base, Mark, Kind, Found, DX, DY);
      Assert (not Found and then DX = 0 and then DY = 0, Message);
   end Expect_No_Mark;

   procedure Test_Marks (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      Table : constant String := Mark_GPOS;
      F     : Font;
      Sink  : Integer := 0;
   begin
      Assert (Loaded (Sfnt (Base_Tables & [+"GPOS", +Table]), F), "mark font loads");
      Assert (Has_Mark_Attachment (F) and then not Has_Kerning (F), "mark attachment found, no kerning");
      Expect_Mark (F, A, E_Mark, Mark_To_Base, 250, 700, "mark to base");
      Expect_No_Mark (F, A, F_Mark, Mark_To_Base, "a class without a base anchor, and not the kern lookup");
      Expect_No_Mark (F, C, E_Mark, Mark_To_Base, "an uncovered base");
      Expect_No_Mark (F, A, B, Mark_To_Base, "an uncovered mark");
      Expect_Mark (F, B, E_Mark, Mark_To_Ligature, 350, 650, "mark to the last ligature component");
      Expect_Mark (F, B, E_Mark, Mark_To_Ligature, 50, 600, "mark to the first component", Component => 0);
      Expect_No_Mark (F, B, E_Mark, Mark_To_Base, "a ligature is not a base here");
      Expect_Mark (F, E_Mark, F_Mark, Mark_To_Mark, 50, 900, "mark to mark");
      Expect_No_Mark (F, E_Mark, F_Mark, Mark_To_Base, "mark to mark only under its kind");
      Reset (F);
      --  Indic fonts attach marks above and below the base under abvm and blwm.
      Assert (Loaded (Sfnt (Base_Tables & [+"GPOS", +Mark_GPOS ("abvmblwmkern")]), F), "abvm font loads");
      Expect_Mark (F, A, E_Mark, Mark_To_Base, 250, 700, "mark to base under abvm");
      Expect_Mark (F, E_Mark, F_Mark, Mark_To_Mark, 50, 900, "mark to mark under blwm");
      Reset (F);
      Assert (Loaded (Sfnt (Base_Tables & [+"GPOS", +Mark_GPOS ("abcddefgkern")]), F), "other font loads");
      Assert (not Has_Mark_Attachment (F), "other features attach no marks");
      Reset (F);
      for Cut in 0 .. Table'Length loop
         if Loaded (Sfnt (Base_Tables & [+"GPOS", +Table (Table'First .. Table'First + Cut - 1)]), F) then
            for Kind in Mark_Attachment_Kind loop
               for L in 0 .. Glyph_Count loop
                  for M in 0 .. Glyph_Count loop
                     declare
                        Found  : Boolean;
                        DX, DY : Integer;
                     begin
                        Mark_Offset (F, L, M, Kind, Found, DX, DY, Component => M);
                        Sink := Sink + abs DX mod 7 + abs DY mod 7;
                     end;
                  end loop;
               end loop;
            end loop;
         end if;
         Reset (F);
      end loop;
      Assert (Loaded (Sfnt (Base_Tables), F) and then not Has_Mark_Attachment (F), "no mark attachment");
      Expect_No_Mark (F, A, E_Mark, Mark_To_Base, "a font without GPOS attaches nothing");
      Reset (F);
      Assert (Sink >= 0, "truncated mark tables read without exceptions");
   end Test_Marks;

   --  A cursive attachment subtable: A exits at (10, 20), B enters at
   --  (300, 40) and has no exit, C has neither. Flag is the lookup's flag.
   function Cursive_GPOS (Flag : Natural) return String is
      Cover : constant String := Coverage ([A, B, C]);
      Sub : constant String := U16 (1) & U16 (18) & U16 (3)
        & U16 (0) & U16 (28) & U16 (34) & U16 (0) & U16 (0) & U16 (0)
        & Cover & U16 (1) & I16 (10) & I16 (20) & U16 (1) & I16 (300) & I16 (40);
      Lookups : constant String := Offset_List ([+(U16 (3) & U16 (Flag) & U16 (1) & U16 (8) & Sub)]);
      Features : constant String := Tagged_List ("curs", [+(U16 (0) & Index_List ([0]))]);
      Scripts  : constant String := Tagged_List ("DFLT", [+Script ([0])]);
   begin
      return U16 (1) & U16 (0) & U16 (10) & U16 (10 + Scripts'Length) & U16 (10 + Scripts'Length + Features'Length)
        & Scripts & Features & Lookups;
   end Cursive_GPOS;

   procedure Test_Cursive (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      F : Font;
      Found, Backward : Boolean;
      EX, EY, NX, NY : Integer;
      Sink : Integer := 0;
   begin
      Assert (Loaded (Sfnt (Base_Tables & [+"GPOS", +Cursive_GPOS (0)]), F), "cursive font loads");
      Cursive (F, A, B, Found, EX, EY, NX, NY, Backward);
      Assert (Found and then EX = 10 and then EY = 20 and then NX = 300 and then NY = 40 and then not Backward,
              "A exits into B");
      Cursive (F, B, A, Found, EX, EY, NX, NY, Backward);
      Assert (not Found and then EX = 0 and then NX = 0, "B has no exit");
      Cursive (F, A, C, Found, EX, EY, NX, NY, Backward);
      Assert (not Found, "C has no entry");
      Cursive (F, A, 9, Found, EX, EY, NX, NY, Backward);
      Assert (not Found, "an uncovered glyph");
      Assert (not Has_Mark_Attachment (F), "cursive attachment is no mark attachment");
      Reset (F);
      Assert (Loaded (Sfnt (Base_Tables & [+"GPOS", +Cursive_GPOS (1)]), F), "right-to-left cursive font loads");
      Cursive (F, A, B, Found, EX, EY, NX, NY, Backward);
      Assert (Found and then Backward, "the RightToLeft flag");
      Reset (F);
      declare
         Table : constant String := Cursive_GPOS (1);
      begin
         for Cut in 0 .. Table'Length loop
            if Loaded (Sfnt (Base_Tables & [+"GPOS", +Table (Table'First .. Table'First + Cut - 1)]), F) then
               for L in 0 .. 9 loop
                  for M in 0 .. 9 loop
                     Cursive (F, L, M, Found, EX, EY, NX, NY, Backward);
                     Sink := Sink + abs EX mod 7 + abs NY mod 7;
                  end loop;
               end loop;
            end if;
            Reset (F);
         end loop;
      end;
      Assert (Sink >= 0, "every truncation reads safely");
   end Test_Cursive;

   --  A kerned proportional face each host has: DejaVu Sans on Linux, Arial
   --  on macOS and Windows. Both kern A V closer.
   --  Vertical forms. GSUB lookups over glyphs A .. F (E = 5, F = 6):
   --
   --  * 0: single format 1, A + 3 (A to D);
   --  * 1: Extension to single format 2, B to E and D to F;
   --  * 2: single format 1, C + 1 (under 'liga' only);
   --  * 3: single format 1, C + 2 (C to E);
   --  * 4: single format 2 giving E glyph 9, past the font's glyphs, then
   --    single format 1, E - 4 (E to A);
   --  * 5: a multiple substitution (type 2), never read.
   E_Glyph : constant := 5;
   F_Glyph : constant := 6;

   function Single_1 (Glyph : Natural; Delta_Value : Integer) return String is
     (U16 (1) & U16 (6) & I16 (Delta_Value) & Coverage ([Glyph]));

   function Single_2 (Glyphs, Substitutes : Natural_List) return String is
      Result : Unbounded_String := +(U16 (2) & U16 (6 + 2 * Substitutes'Length) & U16 (Substitutes'Length));
   begin
      for S of Substitutes loop
         Append (Result, U16 (S));
      end loop;
      return To_String (Result) & Coverage (Glyphs);
   end Single_2;

   --  A GSUB with the lookups above under the given feature and script lists.
   function Vertical_GSUB (Features, Scripts : String) return String is
      Lookups : constant String := Offset_List
        ([+Lookup (1, [+Single_1 (A, 3)]),
          +Lookup (7, [+(U16 (1) & U16 (1) & U32 (8) & Single_2 ([B, D], [E_Glyph, F_Glyph]))]),
          +Lookup (1, [+Single_1 (C, 1)]),
          +Lookup (1, [+Single_1 (C, 2)]),
          +Lookup (1, [+Single_2 ([E_Glyph], [9]), +Single_1 (E_Glyph, -4)]),
          +Lookup (2, [+Single_1 (B, 1)])]);
   begin
      return U16 (1) & U16 (0) & U16 (10) & U16 (10 + Scripts'Length) & U16 (10 + Scripts'Length + Features'Length)
        & Scripts & Features & Lookups;
   end Vertical_GSUB;

   --  'vert' names lookups 5, 1, 0 (out of order: applied in lookup order),
   --  'liga' lookup 2, 'vrt2' lookups 4, 3.
   Vert_Liga : constant String := Tagged_List
     ("vertligavrt2", [+(U16 (0) & Index_List ([5, 1, 0])), +(U16 (0) & Index_List ([2])),
                       +(U16 (0) & Index_List ([4, 3]))]);

   --  A script with no default language system and a JAN one naming these features.
   function Language_Only (Features : Natural_List) return String is
     (U16 (0) & U16 (1) & "JAN " & U16 (10) & U16 (0) & U16 (16#FFFF#) & Index_List (Features));

   procedure Expect_Vertical (F : Font; Glyphs : Natural_List; Message : String) is
   begin
      for G in Glyphs'Range loop
         Assert (Vertical_Glyph (F, G - Glyphs'First) = Glyphs (G),
                 Message & ": glyph" & Natural'Image (G - Glyphs'First) & " gives"
                 & Vertical_Glyph (F, G - Glyphs'First)'Image & ", expected" & Glyphs (G)'Image);
      end loop;
   end Expect_Vertical;

   function With_GSUB (Table : String) return String is (Sfnt (Base_Tables & [+"GSUB", +Table]));

   procedure Test_Vertical_Forms (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      F    : Font;
      Sink : Integer := 0;
   begin
      --  vert only (feature 0) under DFLT: A to D then D to F, B to E, D to F.
      Assert (Loaded (With_GSUB (Vertical_GSUB (Vert_Liga, Tagged_List ("DFLT", [+Script ([0, 1])]))), F),
              "vert font loads");
      Assert (Has_Vertical_Forms (F), "vert found");
      Expect_Vertical (F, [0, F_Glyph, E_Glyph, C, F_Glyph, E_Glyph, F_Glyph, 7], "vert");
      Reset (F);

      --  vrt2 preferred to vert: C to E then E to A, past the substitute out
      --  of range; a glyph vrt2 leaves alone takes vert's form (A to F, B to
      --  E, D to F), and vert is not applied after a vrt2 substitution.
      Assert (Loaded (With_GSUB (Vertical_GSUB (Vert_Liga, Tagged_List ("DFLT", [+Script ([0, 1, 2])]))), F),
              "vrt2 font loads");
      Expect_Vertical (F, [0, F_Glyph, E_Glyph, A, F_Glyph, A, F_Glyph], "vrt2, then vert");
      Reset (F);

      --  DFLT names only liga: the other scripts' default language systems
      --  are read; a script's other language systems are not.
      Assert (Loaded (With_GSUB (Vertical_GSUB
                (Vert_Liga, Tagged_List ("DFLThanikana", [+Script ([1]), +Language_Only ([2]), +Script ([0])]))), F),
              "kana font loads");
      Expect_Vertical (F, [0, F_Glyph, E_Glyph, C, F_Glyph], "kana's default language system");
      Reset (F);
      Assert (Loaded (With_GSUB (Vertical_GSUB (Vert_Liga, Tagged_List ("hani", [+Language_Only ([0, 2])]))), F),
              "JAN font loads");
      Assert (not Has_Vertical_Forms (F), "a language system other than the default is not read by default");
      Expect_Vertical (F, [0, A, B, C, D, E_Glyph], "JAN only");
      Reset (F);

      --  When DFLT names vert, another script's vert is not read.
      Assert (Loaded (With_GSUB (Vertical_GSUB
                (Tagged_List ("vertvert", [+(U16 (0) & Index_List ([0])), +(U16 (0) & Index_List ([1]))]),
                 Tagged_List ("DFLTkana", [+Script ([0]), +Script ([1])]))), F),
              "two-script font loads");
      Expect_Vertical (F, [0, D, B, C, D], "DFLT's vert only");
      Reset (F);

      --  No GSUB, another version, a feature with no single substitution.
      Assert (Loaded (Sfnt (Base_Tables), F), "font without GSUB loads");
      Assert (not Has_Vertical_Forms (F), "no GSUB, no vertical forms");
      Expect_Vertical (F, [0, A, B], "no GSUB");
      Reset (F);
      declare
         Table : constant String := Vertical_GSUB (Vert_Liga, Tagged_List ("DFLT", [+Script ([0])]));
      begin
         Assert (Loaded (With_GSUB (U16 (2) & Table (Table'First + 2 .. Table'Last)), F), "GSUB 2.0 loads");
         Assert (not Has_Vertical_Forms (F), "GSUB of another major version is not read");
         Reset (F);
         Assert (Loaded (With_GSUB (Vertical_GSUB
                   (Tagged_List ("vert", [+(U16 (0) & Index_List ([5]))]), Tagged_List ("DFLT", [+Script ([0])]))),
                   F), "multiple substitution font loads");
         Assert (not Has_Vertical_Forms (F), "a multiple substitution is not a vertical form");
         Reset (F);

         --  Every truncation of the table, and the table filled with 16#FF#.
         for Cut in 0 .. Table'Length loop
            if Loaded (With_GSUB (Table (Table'First .. Table'First + Cut - 1)), F) then
               for G in 0 .. Glyph_Count + 1 loop
                  Assert (Vertical_Glyph (F, G) < Glyph_Count or else Vertical_Glyph (F, G) = G,
                          "a substitute is a glyph of the font");
                  Sink := Sink + Vertical_Glyph (F, G) mod 7;
               end loop;
            end if;
            Reset (F);
         end loop;
         Assert (Loaded (With_GSUB (U16 (1) & Table'Length * U8 (255)), F), "garbage GSUB loads");
         for G in 0 .. Glyph_Count loop
            Sink := Sink + Vertical_Glyph (F, G) mod 7;
         end loop;
         Reset (F);
      end;
      Assert (Vertical_Glyph (F, A) = A, "an unloaded font substitutes nothing");
      Assert (Sink >= 0, "sink");
   end Test_Vertical_Forms;

   --  A language system: no lookup order, the required feature (16#FFFF#:
   --  none) and the features.
   function Lang_Sys (Features : Natural_List; Required : Natural := 16#FFFF#) return String is
     (U16 (0) & U16 (Required) & Index_List (Features));

   --  A script with a default language system (none when "") and language
   --  system records of the given tags.
   function Script_With (Default, Tags : String; Systems : String_List) return String is
      Header : constant Natural := 4 + 6 * Systems'Length;
      Heads  : Unbounded_String := +(U16 (if Default = "" then 0 else Header) & U16 (Systems'Length));
      Bodies : Unbounded_String := +Default;
   begin
      for I in Systems'Range loop
         Append (Heads, Tags (Tags'First + 4 * (I - Systems'First) .. Tags'First + 4 * (I - Systems'First) + 3)
                 & U16 (Header + Length (Bodies)));
         Append (Bodies, Systems (I));
      end loop;
      return To_String (Heads & Bodies);
   end Script_With;

   --  'vert' feature 0 names lookups 5, 1, 0 as above, 'vert' feature 1
   --  lookup 3 (C to E), 'liga' feature 2 lookup 2.
   Two_Verts : constant String := Tagged_List
     ("vertvertliga", [+(U16 (0) & Index_List ([5, 1, 0])), +(U16 (0) & Index_List ([3])),
                       +(U16 (0) & Index_List ([2]))]);

   type Language_Tag_List is array (Positive range <>) of Language_Tag;

   Default_Forms : constant Natural_List := [0, F_Glyph, E_Glyph, C, F_Glyph, E_Glyph, F_Glyph];
   Second_Forms  : constant Natural_List := [0, A, B, E_Glyph, D, E_Glyph, F_Glyph];
   No_Forms      : constant Natural_List := [0, A, B, C, D, E_Glyph, F_Glyph];

   procedure Expect_Language (F : Font; Language : Language_Tag; Glyphs : Natural_List; Message : String) is
   begin
      for G in Glyphs'Range loop
         Assert (Vertical_Glyph (F, G - Glyphs'First, Language) = Glyphs (G),
                 Message & " (" & Language & "): glyph" & Natural'Image (G - Glyphs'First) & " gives"
                 & Vertical_Glyph (F, G - Glyphs'First, Language)'Image & ", expected" & Glyphs (G)'Image);
      end loop;
   end Expect_Language;

   function Language_Font (Scripts : String) return String is
     (With_GSUB (Vertical_GSUB (Two_Verts, Scripts)));

   procedure Test_Vertical_Languages (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      F    : Font;
      Sink : Integer := 0;
   begin
      --  hani: the default language system names vert feature 0, JAN vert
      --  feature 1. JAN reads its own; other languages and none the default.
      Assert (Loaded (Language_Font (Tagged_List
                ("hani", [+Script_With (Lang_Sys ([0]), "KOR JAN ", [+Lang_Sys ([0]), +Lang_Sys ([1])])])), F),
              "JAN font loads");
      Expect_Vertical (F, Default_Forms, "no language");
      Expect_Language (F, "JAN ", Second_Forms, "JAN's own vert");
      Expect_Language (F, "ZHS ", Default_Forms, "a language without a record");
      Expect_Language (F, "KOR ", Default_Forms, "KOR's record");
      Assert (Has_Vertical_Forms (F, "JAN ") and then Has_Vertical_Forms (F, "ZHS "), "forms for every language");
      --  Prepared, and replaced by another prepared language.
      Prepare_Vertical_Forms (F, "JAN ");
      Expect_Language (F, "JAN ", Second_Forms, "JAN prepared");
      Expect_Language (F, "ZHT ", Default_Forms, "another language while JAN is prepared");
      Expect_Vertical (F, Default_Forms, "no language while JAN is prepared");
      Prepare_Vertical_Forms (F, "KOR ");
      Expect_Language (F, "KOR ", Default_Forms, "KOR prepared");
      Expect_Language (F, "JAN ", Second_Forms, "JAN after KOR is prepared");
      Reset (F);

      --  Only a JAN language system: read when JAN is asked for, not by default.
      Assert (Loaded (Language_Font (Tagged_List ("hani", [+Language_Only ([0, 2])])), F), "JAN-only font loads");
      Assert (not Has_Vertical_Forms (F), "the JAN language system is not read by default");
      Assert (Has_Vertical_Forms (F, "JAN ") and then not Has_Vertical_Forms (F, "ZHS "), "read for JAN only");
      Expect_Vertical (F, No_Forms, "JAN-only, no language");
      Expect_Language (F, "JAN ", Default_Forms, "JAN-only");
      Prepare_Vertical_Forms (F, "JAN ");
      Assert (Has_Vertical_Forms (F, "JAN "), "JAN-only prepared");
      Expect_Language (F, "JAN ", Default_Forms, "JAN-only prepared");
      Reset (F);

      --  A JAN record of another script comes before DFLT's default.
      Assert (Loaded (Language_Font (Tagged_List
                ("DFLTkana", [+Script ([0]), +Script_With (Lang_Sys ([0]), "JAN ", [+Lang_Sys ([1])])])), F),
              "DFLT and kana font loads");
      Expect_Vertical (F, Default_Forms, "DFLT's default");
      Expect_Language (F, "JAN ", Second_Forms, "kana's JAN before DFLT's default");
      Reset (F);

      --  DFLT's JAN record comes before another script's.
      Assert (Loaded (Language_Font (Tagged_List
                ("DFLTkana", [+Script_With (Lang_Sys ([2]), "JAN ", [+Lang_Sys ([1])]),
                              +Script_With (Lang_Sys ([2]), "JAN ", [+Lang_Sys ([0])])])), F),
              "two JAN records font loads");
      Expect_Language (F, "JAN ", Second_Forms, "DFLT's JAN");
      Expect_Vertical (F, No_Forms, "liga only by default");
      Reset (F);

      --  The required feature counts; a JAN record naming neither feature
      --  leaves the default.
      Assert (Loaded (Language_Font (Tagged_List
                ("hani", [+Script_With (Lang_Sys ([0]), "JAN ZHT ",
                                        [+Lang_Sys ([], Required => 1), +Lang_Sys ([2], Required => 2)])])), F),
              "required feature font loads");
      Expect_Language (F, "JAN ", Second_Forms, "JAN's required vert");
      Expect_Language (F, "ZHT ", Default_Forms, "ZHT names only liga");
      Reset (F);

      --  Malformed records: offset 0, past the table, a required feature
      --  out of range, a record count past the records; each leaves the
      --  default (or the record that follows).
      declare
         Default_System : constant String := Lang_Sys ([0]);
         Zero_Offset    : constant String :=
           U16 (16) & U16 (2) & "JAN " & U16 (0) & "JAN " & U16 (16 + Default_System'Length) & Default_System
           & Lang_Sys ([1]);
         Past_End       : constant String := U16 (10) & U16 (1) & "JAN " & U16 (60_000) & Lang_Sys ([1]);
         Bad_Required   : constant String :=
           U16 (10) & U16 (1) & "JAN " & U16 (10 + Default_System'Length) & Default_System
           & Lang_Sys ([], Required => 999);
         Many_Records   : constant String :=
           U16 (10) & U16 (16#FFFF#) & "JAN " & U16 (10 + Default_System'Length) & Default_System & Lang_Sys ([1]);
      begin
         Assert (Loaded (Language_Font (Tagged_List ("hani", [+Zero_Offset])), F), "offset 0 font loads");
         Expect_Language (F, "JAN ", Second_Forms, "a record of offset 0 is skipped");
         Expect_Vertical (F, Default_Forms, "offset 0 default");
         Reset (F);
         Assert (Loaded (Language_Font (Tagged_List ("hani", [+Past_End])), F), "past-end font loads");
         Expect_Language (F, "JAN ", Second_Forms, "a record past the font: the default");
         Reset (F);
         Assert (Loaded (Language_Font (Tagged_List ("hani", [+Bad_Required])), F), "bad required font loads");
         Expect_Language (F, "JAN ", Default_Forms, "a required feature out of range");
         Reset (F);
         Assert (Loaded (Language_Font (Tagged_List ("hani", [+Many_Records])), F), "many records font loads");
         Expect_Language (F, "JAN ", Second_Forms, "a record count past the records");
         Expect_Language (F, "KOR ", Default_Forms, "a record count past the records, KOR");
         Reset (F);

         --  Every truncation of a table with language systems.
         declare
            Table : constant String := Vertical_GSUB (Two_Verts, Tagged_List ("hani", [+Zero_Offset]));
         begin
            for Cut in 0 .. Table'Length loop
               if Loaded (With_GSUB (Table (Table'First .. Table'First + Cut - 1)), F) then
                  Prepare_Vertical_Forms (F, "JAN ");
                  for G in 0 .. Glyph_Count + 1 loop
                     for Language of Language_Tag_List'["JAN ", "KOR ", Default_Language] loop
                        Assert (Vertical_Glyph (F, G, Language) < Glyph_Count
                                or else Vertical_Glyph (F, G, Language) = G, "a substitute is a glyph of the font");
                        Sink := Sink + Vertical_Glyph (F, G, Language) mod 7;
                     end loop;
                  end loop;
               end if;
               Reset (F);
            end loop;
         end;
      end;
      Prepare_Vertical_Forms (F, "JAN ");
      Assert (Vertical_Glyph (F, A, "JAN ") = A and then not Has_Vertical_Forms (F, "JAN "),
              "an unloaded font substitutes nothing for a language");
      Assert (Sink >= 0, "sink");
   end Test_Vertical_Languages;

   Real_Font_Candidates : constant array (Positive range <>) of access constant String :=
     [new String'("/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf"),
      new String'("/usr/share/fonts/TTF/DejaVuSans.ttf"),
      new String'("/usr/share/fonts/dejavu-sans-fonts/DejaVuSans.ttf"),
      new String'("/System/Library/Fonts/Supplemental/Arial.ttf"),
      new String'("/Library/Fonts/Arial.ttf"),
      new String'("C:\Windows\Fonts\arial.ttf")];

   procedure Test_Renderer (T : in out AUnit.Test_Cases.Test_Case'Class) is
      pragma Unreferenced (T);
      R    : Textrender.Renderer;
      Path : Unbounded_String;
   begin
      for Candidate of Real_Font_Candidates loop
         if Ada.Directories.Exists (Candidate.all) then
            Path := +Candidate.all;
            exit;
         end if;
      end loop;
      Assert (Length (Path) > 0, "a kerned host font (DejaVu Sans or Arial) is installed");
      Assert (Textrender.Load_Font (R, To_String (Path), 32, 16, 32, 512, 512) = Textrender.Success,
              To_String (Path) & " loads");
      Assert (Textrender.Font_Index_For (R, Character'Pos ('A')) = 0, "A comes from the primary font");
      Assert (Textrender.Font_Path (R, 0) = To_String (Path) and then Textrender.Font_Path (R, 1) = "",
              "the primary font's file");
      Assert (Textrender.Add_Fallback_Font (R, To_String (Path)) = Textrender.Success
              and then Textrender.Font_Path (R, 1) = To_String (Path), "a fallback's file");
      Assert (Textrender.Kerning (R, Character'Pos ('A'), Character'Pos ('V')) < -0.5,
              "A V kerns closer");
      if Ada.Directories.Simple_Name (To_String (Path)) = "DejaVuSans.ttf" then
         Assert (Textrender.Kerning (R, Character'Pos ('T'), Character'Pos ('o')) < -0.5,
                 "T o kerns closer");
      end if;
      Assert (Textrender.Kerning (R, Character'Pos ('l'), Character'Pos ('l')) = 0.0,
              "l l does not kern");
      Assert (Textrender.Kerning (R, Character'Pos ('A'), 16#10FFFD#) = 0.0,
              "a codepoint no font maps does not kern");
      Assert (Textrender.Kerning_By_Index (R, 1, 2, Font_Index => 5) = 0.0, "an absent fallback gives 0");
      Assert (Textrender.Glyph_Index_For (R, Character'Pos ('A')) /= 0
              and then Textrender.Glyph_Index_For (R, 16#10FFFD#) = 0, "glyph index for a codepoint");
      Assert (Textrender.Kerning_By_Index (R, Textrender.Glyph_Index_For (R, Character'Pos ('A')),
                                           Textrender.Glyph_Index_For (R, Character'Pos ('V')))
              = Textrender.Kerning (R, Character'Pos ('A'), Character'Pos ('V')), "kerning by index agrees");
      if Ada.Directories.Simple_Name (To_String (Path)) = "DejaVuSans.ttf" then
         declare
            Found  : Boolean;
            DX, DY : Float;
         begin
            --  DejaVu Sans attaches the combining acute above a capital A.
            Textrender.Mark_Offset (R, Textrender.Glyph_Index_For (R, Character'Pos ('A')),
                                    Textrender.Glyph_Index_For (R, 16#301#), Textrender.Mark_To_Base, Found, DX, DY);
            Assert (Found and then DX > 0.0 and then DY > 4.0, "acute on A" & DX'Image & DY'Image);
         end;
      end if;
      Textrender.Reset (R);
      Assert (Textrender.Font_Path (R, 0) = "", "no file after a reset");
   end Test_Renderer;

   overriding function Name (T : Textrender_Kerning_Case) return AUnit.Message_String is
      pragma Unreferenced (T);
   begin
      return AUnit.Format ("Textrender kerning");
   end Name;

   overriding procedure Register_Tests (T : in out Textrender_Kerning_Case) is
   begin
      AUnit.Test_Cases.Registration.Register_Routine
        (T, Test_GPOS'Access, "GPOS pair kerning: formats 1 and 2, Extension, feature and script selection");
      AUnit.Test_Cases.Registration.Register_Routine
        (T, Test_Legacy'Access, "legacy kern table, and GPOS preferred to it");
      AUnit.Test_Cases.Registration.Register_Routine
        (T, Test_Malformed'Access, "truncated and garbage kerning tables");
      AUnit.Test_Cases.Registration.Register_Routine
        (T, Test_Renderer'Access, "renderer kerning in pixels for a real font");
      AUnit.Test_Cases.Registration.Register_Routine
        (T, Test_Marks'Access, "GPOS mark to base, ligature and mark, feature selection, truncation");
      AUnit.Test_Cases.Registration.Register_Routine
        (T, Test_Cursive'Access, "GPOS cursive entry and exit anchors, the RightToLeft flag, truncation");
      AUnit.Test_Cases.Registration.Register_Routine
        (T, Test_Vertical_Forms'Access,
         "GSUB vertical forms: vrt2 and vert, formats 1 and 2, Extension, script selection, truncation");
      AUnit.Test_Cases.Registration.Register_Routine
        (T, Test_Vertical_Languages'Access,
         "GSUB vertical forms by language system: own records, required feature, malformed records");
   end Register_Tests;

end Textrender.KerningTests;
