with Textrender.Fonts.Layout_Tables;

package body Textrender.Fonts.Math is

   --  Where the MATH table starts, 0 for none or another version.
   function Table (F : Font) return Natural is
      At_Offset : constant Natural := Table_Offset (F, "MATH");
   begin
      return (if At_Offset /= 0 and then Safe_U16 (F, At_Offset) = 1 then At_Offset else 0);
   end Table;

   --  The subtable an offset at Field of Base names, 0 for a null offset.
   function Sub (F : Font; Base, Field : Natural) return Natural is
     (if Base = 0 or else Safe_U16 (F, Base + Field) = 0 then 0 else Base + Safe_U16 (F, Base + Field));

   function Has_Math (F : Font) return Boolean is (Table (F) /= 0);

   function Math_Constant (F : Font; Name : Constant_Name) return Integer is
      Constants : constant Natural := Sub (F, Table (F), 4);
      Position  : constant Natural := Constant_Name'Pos (Name);
   begin
      if Constants = 0 then
         return 0;
      elsif Position < 4 then
         --  Two percentages and two heights, plain 16-bit values.
         return Safe_I16 (F, Constants + 2 * Position);
      elsif Name = Radical_Degree_Bottom_Raise_Percent then
         return Safe_I16 (F, Constants + 8 + 4 * 51);
      end if;
      --  A MathValueRecord: the value, then a device table this ignores.
      return Safe_I16 (F, Constants + 8 + 4 * (Position - 4));
   end Math_Constant;

   --  A glyph's value in a table of a coverage and one MathValueRecord per
   --  covered glyph (italic corrections, top accent attachments).
   procedure Covered_Value (F : Font; At_Table, Glyph : Natural; Value : out Integer; Found : out Boolean) is
      Coverage : constant Natural := Sub (F, At_Table, 0);
      Index    : constant Integer :=
        (if Coverage = 0 then -1 else Layout_Tables.Coverage_Index (F, Coverage, Glyph));
   begin
      Found := Index >= 0 and then Index < Safe_U16 (F, At_Table + 2);
      Value := (if Found then Safe_I16 (F, At_Table + 4 + 4 * Index) else 0);
   end Covered_Value;

   function Glyph_Info (F : Font) return Natural is (Sub (F, Table (F), 6));

   function Italic_Correction (F : Font; Glyph : Natural) return Integer is
      Info  : constant Natural := Sub (F, Glyph_Info (F), 0);
      Value : Integer;
      Found : Boolean;
   begin
      if Info = 0 then
         return 0;
      end if;
      Covered_Value (F, Info, Glyph, Value, Found);
      return Value;
   end Italic_Correction;

   procedure Top_Accent_Attachment
     (F     : Font;
      Glyph : Natural;
      X     : out Integer;
      Found : out Boolean)
   is
      Info : constant Natural := Sub (F, Glyph_Info (F), 2);
   begin
      if Info = 0 then
         X := 0;
         Found := False;
      else
         Covered_Value (F, Info, Glyph, X, Found);
      end if;
   end Top_Accent_Attachment;

   function Is_Extended_Shape (F : Font; Glyph : Natural) return Boolean is
      Coverage : constant Natural := Sub (F, Glyph_Info (F), 4);
   begin
      return Coverage /= 0 and then Layout_Tables.Coverage_Index (F, Coverage, Glyph) >= 0;
   end Is_Extended_Shape;

   function Variants (F : Font) return Natural is (Sub (F, Table (F), 8));

   function Min_Connector_Overlap (F : Font) return Natural is
     (if Variants (F) = 0 then 0 else Safe_U16 (F, Variants (F)));

   --  Where Glyph's MathGlyphConstruction in one direction starts, 0 for none.
   function Construction (F : Font; Glyph : Natural; Vertical : Boolean) return Natural is
      V          : constant Natural := Variants (F);
      Coverage   : constant Natural := Sub (F, V, (if Vertical then 2 else 4));
      Vertical_N : constant Natural := Safe_U16 (F, V + 6);
      Count      : constant Natural := Safe_U16 (F, V + (if Vertical then 6 else 8));
      Index      : Integer;
   begin
      if Coverage = 0 then
         return 0;
      end if;
      Index := Layout_Tables.Coverage_Index (F, Coverage, Glyph);
      if Index < 0 or else Index >= Count then
         return 0;
      end if;
      return Sub (F, V, 10 + 2 * ((if Vertical then 0 else Vertical_N) + Index));
   end Construction;

   function Variant_Count (F : Font; Glyph : Natural; Vertical : Boolean) return Natural is
      At_Construction : constant Natural := Construction (F, Glyph, Vertical);
   begin
      return (if At_Construction = 0 then 0
              else Natural'Min (Max_Variants, Safe_U16 (F, At_Construction + 2)));
   end Variant_Count;

   procedure Variant
     (F        : Font;
      Glyph    : Natural;
      Vertical : Boolean;
      N        : Positive;
      Form     : out Natural;
      Advance  : out Natural)
   is
      At_Construction : constant Natural := Construction (F, Glyph, Vertical);
   begin
      if N > Variant_Count (F, Glyph, Vertical) then
         Form := 0;
         Advance := 0;
      else
         Form := Safe_U16 (F, At_Construction + 4 + 4 * (N - 1));
         Advance := Safe_U16 (F, At_Construction + 6 + 4 * (N - 1));
      end if;
   end Variant;

   --  Where Glyph's GlyphAssembly in one direction starts, 0 for none.
   function Assembly (F : Font; Glyph : Natural; Vertical : Boolean) return Natural is
     (Sub (F, Construction (F, Glyph, Vertical), 0));

   function Part_Count (F : Font; Glyph : Natural; Vertical : Boolean) return Natural is
      At_Assembly : constant Natural := Assembly (F, Glyph, Vertical);
   begin
      return (if At_Assembly = 0 then 0 else Natural'Min (Max_Parts, Safe_U16 (F, At_Assembly + 4)));
   end Part_Count;

   function Part_At (F : Font; Glyph : Natural; Vertical : Boolean; N : Positive) return Part is
      At_Assembly : constant Natural := Assembly (F, Glyph, Vertical);
      Record_At   : constant Natural := At_Assembly + 6 + 10 * (N - 1);
   begin
      if N > Part_Count (F, Glyph, Vertical) then
         return (others => <>);
      end if;
      return (Glyph           => Safe_U16 (F, Record_At),
              Start_Connector => Safe_U16 (F, Record_At + 2),
              End_Connector   => Safe_U16 (F, Record_At + 4),
              Full_Advance    => Safe_U16 (F, Record_At + 6),
              Extender        => Safe_U16 (F, Record_At + 8) mod 2 = 1);
   end Part_At;

   function Assembly_Italic_Correction (F : Font; Glyph : Natural; Vertical : Boolean) return Integer is
      At_Assembly : constant Natural := Assembly (F, Glyph, Vertical);
   begin
      return (if At_Assembly = 0 then 0 else Safe_I16 (F, At_Assembly));
   end Assembly_Italic_Correction;

end Textrender.Fonts.Math;
