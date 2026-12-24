with Textrender.Fonts.Layout_Tables;

package body Textrender.Fonts.Vertical_Forms is
   use Layout_Tables;

   --  Whether Size bytes at Offset lie inside F's GSUB table.
   function In_Table (F : Font; Offset, Size : Natural) return Boolean is
     (Offset >= F.Gsub_Table.Offset
      and then Offset - F.Gsub_Table.Offset <= F.Gsub_Table.Length
      and then Size <= F.Gsub_Table.Length - (Offset - F.Gsub_Table.Offset));

   --  Record the single substitution subtables of one lookup, once, keeping
   --  the records sorted by lookup index.
   procedure Add_Lookup (F : in out Font; GSUB, Lookup_Index : Natural) is
      procedure Add (Offset, Kind : Natural) is
         Format : constant Natural := Safe_U16 (F, Offset);
      begin
         if Kind = 1 and then Format in 1 | 2 and then In_Table (F, Offset, 6)
           and then F.Vertical_Count < Max_Vertical_Subtables
         then
            declare
               Position : Positive := F.Vertical_Count + 1;
            begin
               --  After every record of a lower or the same lookup: a
               --  lookup's subtables keep their order.
               while Position > 1 and then F.Vertical_Subtables (Position - 1).Lookup > Lookup_Index loop
                  F.Vertical_Subtables (Position) := F.Vertical_Subtables (Position - 1);
                  Position := Position - 1;
               end loop;
               F.Vertical_Subtables (Position) := (Lookup => Lookup_Index, Offset => Offset);
               F.Vertical_Count := F.Vertical_Count + 1;
            end;
         end if;
      end Add;
   begin
      for I in 1 .. F.Vertical_Count loop
         if F.Vertical_Subtables (I).Lookup = Lookup_Index then
            return;
         end if;
      end loop;
      Layout_Tables.For_Each_Subtable (F, GSUB, Lookup_Index, Add'Access, Extension_Kind => 7);
   end Add_Lookup;

   type Tag_List is array (1 .. 2) of String (1 .. 4);

   --  The features read, in order of preference: vrt2 is vert plus the
   --  rotation of proportional glyphs, so a font with it wants it used.
   Features : constant Tag_List := ["vrt2", "vert"];

   procedure Index (F : in out Font) is
      GSUB : constant Natural := Table_Offset (F, "GSUB");
   begin
      F.Vertical_Count := 0;
      F.Gsub_Table := (others => <>);
      if GSUB = 0 or else Safe_U16 (F, GSUB) /= 1 then
         return;
      end if;
      F.Gsub_Table := (Found => True, Offset => GSUB, Length => Table_Length (F, "GSUB"));
      declare
         procedure Visit (Lookup_Index : Natural) is
         begin
            Add_Lookup (F, GSUB, Lookup_Index);
         end Visit;
      begin
         for Feature of Features loop
            Layout_Tables.For_Each_Lookup (F, GSUB, Feature, Visit'Access, Script => "DFLT");
            if F.Vertical_Count = 0 then
               Layout_Tables.For_Each_Lookup (F, GSUB, Feature, Visit'Access);
            end if;
            exit when F.Vertical_Count > 0;
         end loop;
      end;
   end Index;

   --  Apply one single substitution subtable. True when it covers Glyph and
   --  gives a glyph of the font, in Result.
   function Apply (F : Font; Subtable, Glyph : Natural; Result : out Natural) return Boolean is
      Format   : constant Natural := Safe_U16 (F, Subtable);
      Coverage : constant Natural := Subtable + Safe_U16 (F, Subtable + 2);
      Covered  : Integer;
      Value    : Natural;
   begin
      Result := Glyph;
      --  The whole coverage table: its records are 2 (format 1) or 6 (format 2) bytes.
      if not In_Table (F, Coverage, 4)
        or else not In_Table
          (F, Coverage, 4 + (if Safe_U16 (F, Coverage) = 1 then 2 else 6) * Safe_U16 (F, Coverage + 2))
      then
         return False;
      end if;
      Covered := Coverage_Index (F, Coverage, Glyph);
      if Covered < 0 then
         return False;
      end if;
      if Format = 1 then
         Value := (Glyph + Safe_U16 (F, Subtable + 4)) mod 65_536;
      elsif Format = 2 and then Covered < Safe_U16 (F, Subtable + 4)
        and then In_Table (F, Subtable + 6 + 2 * Covered, 2)
      then
         Value := Safe_U16 (F, Subtable + 6 + 2 * Covered);
      else
         return False;
      end if;
      if Value >= F.Num_Glyphs_V then
         return False;
      end if;
      Result := Value;
      return True;
   end Apply;

   function Substitute (F : Font; Glyph : Natural) return Natural is
      Current : Natural := Glyph;
      Done    : Boolean := False;
      Next    : Natural;
   begin
      for I in 1 .. F.Vertical_Count loop
         if I > 1 and then F.Vertical_Subtables (I).Lookup /= F.Vertical_Subtables (I - 1).Lookup then
            Done := False;
         end if;
         --  Within a lookup the first subtable that covers the glyph decides.
         if not Done and then Apply (F, F.Vertical_Subtables (I).Offset, Current, Next) then
            Current := Next;
            Done := True;
         end if;
      end loop;
      return Current;
   end Substitute;

end Textrender.Fonts.Vertical_Forms;
