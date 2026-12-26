--  The OpenType MATH table: what a maths font tells a formula typesetter.
--
--  Constants give the font's own measures for scripts, fractions, radicals,
--  limits and rules; glyph information gives italic corrections and where
--  an accent sits over a glyph; variants give a glyph's larger forms in
--  one direction and, past the largest, the parts it is assembled from.
--
--  Every read goes through the bounded readers, which answer 0 past the end
--  of the font, so a hostile or truncated table yields nothing rather than an
--  exception, and every count read is capped. Values are in font units
--  (Units_Per_Em to an em), the three percentages excepted.
package Textrender.Fonts.Math is

   --  Whether F has a MATH table of version 1.
   function Has_Math (F : Font) return Boolean;

   --  The MathConstants of the table, in their order there.
   type Constant_Name is
     (Script_Percent_Scale_Down,
      Script_Script_Percent_Scale_Down,
      Delimited_Sub_Formula_Min_Height,
      Display_Operator_Min_Height,
      Math_Leading,
      Axis_Height,
      Accent_Base_Height,
      Flattened_Accent_Base_Height,
      Subscript_Shift_Down,
      Subscript_Top_Max,
      Subscript_Baseline_Drop_Min,
      Superscript_Shift_Up,
      Superscript_Shift_Up_Cramped,
      Superscript_Bottom_Min,
      Superscript_Baseline_Drop_Max,
      Sub_Superscript_Gap_Min,
      Superscript_Bottom_Max_With_Subscript,
      Space_After_Script,
      Upper_Limit_Gap_Min,
      Upper_Limit_Baseline_Rise_Min,
      Lower_Limit_Gap_Min,
      Lower_Limit_Baseline_Drop_Min,
      Stack_Top_Shift_Up,
      Stack_Top_Display_Style_Shift_Up,
      Stack_Bottom_Shift_Down,
      Stack_Bottom_Display_Style_Shift_Down,
      Stack_Gap_Min,
      Stack_Display_Style_Gap_Min,
      Stretch_Stack_Top_Shift_Up,
      Stretch_Stack_Bottom_Shift_Down,
      Stretch_Stack_Gap_Above_Min,
      Stretch_Stack_Gap_Below_Min,
      Fraction_Numerator_Shift_Up,
      Fraction_Numerator_Display_Style_Shift_Up,
      Fraction_Denominator_Shift_Down,
      Fraction_Denominator_Display_Style_Shift_Down,
      Fraction_Numerator_Gap_Min,
      Fraction_Num_Display_Style_Gap_Min,
      Fraction_Rule_Thickness,
      Fraction_Denominator_Gap_Min,
      Fraction_Denom_Display_Style_Gap_Min,
      Skewed_Fraction_Horizontal_Gap,
      Skewed_Fraction_Vertical_Gap,
      Overbar_Vertical_Gap,
      Overbar_Rule_Thickness,
      Overbar_Extra_Ascender,
      Underbar_Vertical_Gap,
      Underbar_Rule_Thickness,
      Underbar_Extra_Descender,
      Radical_Vertical_Gap,
      Radical_Display_Style_Vertical_Gap,
      Radical_Rule_Thickness,
      Radical_Extra_Ascender,
      Radical_Kern_Before_Degree,
      Radical_Kern_After_Degree,
      Radical_Degree_Bottom_Raise_Percent);

   --  One constant: font units, or a percentage for the two script scales
   --  and Radical_Degree_Bottom_Raise_Percent; 0 without a MATH table.
   function Math_Constant (F : Font; Name : Constant_Name) return Integer;

   --  A glyph's italic correction: how much further a superscript after it
   --  goes, and how much less a subscript or a lower limit; 0 for none.
   function Italic_Correction (F : Font; Glyph : Natural) return Integer;

   --  Where above a glyph an accent is centred, from its origin; Found is
   --  False when the font gives none (the middle of its advance is meant).
   procedure Top_Accent_Attachment
     (F     : Font;
      Glyph : Natural;
      X     : out Integer;
      Found : out Boolean);

   --  Whether the font marks Glyph an extended shape (taller than a letter
   --  such as a large operator), which scripts are placed against as such.
   function Is_Extended_Shape (F : Font; Glyph : Natural) return Boolean;

   --  How much two parts of an assembly overlap at least, in font units.
   function Min_Connector_Overlap (F : Font) return Natural;

   --  How many larger forms Glyph has in one direction, itself included
   --  first where the font lists it so; 0 for none. At most Max_Variants.
   Max_Variants : constant := 64;
   function Variant_Count (F : Font; Glyph : Natural; Vertical : Boolean) return Natural;

   --  The Nth form (1 .. Variant_Count) and its size in that direction:
   --  its height for Vertical, else its width; 0 and 0 past the count.
   procedure Variant
     (F        : Font;
      Glyph    : Natural;
      Vertical : Boolean;
      N        : Positive;
      Form     : out Natural;
      Advance  : out Natural);

   --  A part of an assembly, bottom to top or left to right: its glyph,
   --  how much of each end may overlap the next part, its whole size in
   --  the direction, and whether it repeats as often as needed.
   type Part is record
      Glyph           : Natural := 0;
      Start_Connector : Natural := 0;
      End_Connector   : Natural := 0;
      Full_Advance    : Natural := 0;
      Extender        : Boolean := False;
   end record;

   --  How many parts Glyph's assembly in one direction has; 0 for none.
   --  At most Max_Parts.
   Max_Parts : constant := 32;
   function Part_Count (F : Font; Glyph : Natural; Vertical : Boolean) return Natural;

   --  The Nth part (1 .. Part_Count), a default part past the count.
   function Part_At (F : Font; Glyph : Natural; Vertical : Boolean; N : Positive) return Part;

   --  The italic correction of an assembled glyph, in font units.
   function Assembly_Italic_Correction (F : Font; Glyph : Natural; Vertical : Boolean) return Integer;

end Textrender.Fonts.Math;
