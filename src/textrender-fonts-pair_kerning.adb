with Textrender.Fonts.Layout_Tables;

package body Textrender.Fonts.Pair_Kerning is
   use Layout_Tables;

   --  How many legacy kern subtables are read at most.
   Max_Legacy_Subtables : constant := 64;

   --  Bits set in the low byte of a value format: one 16-bit field each.
   function Fields (Format : Natural) return Natural is
      Bits  : Natural := Format mod 256;
      Count : Natural := 0;
   begin
      while Bits > 0 loop
         Count := Count + Bits mod 2;
         Bits := Bits / 2;
      end loop;
      return Count;
   end Fields;

   --  A value record's XAdvance, or 0 when its format has none. XPlacement
   --  and YPlacement, when present, come before it.
   function X_Advance (F : Font; Record_Offset, Format : Natural) return Integer is
     (if Format / 4 mod 2 = 0 then 0
      else Safe_I16 (F, Record_Offset + 2 * Fields (Format mod 4)));

   --  Record the pair-adjustment subtables of one lookup, once.
   procedure Add_Lookup (F : in out Font; GPOS, Lookup_Index : Natural) is
      procedure Add (Offset, Kind : Natural) is
      begin
         if Kind = 2 and then Safe_U16 (F, Offset) in 1 | 2 and then F.Kern_Count < Max_Kern_Subtables then
            F.Kern_Count := F.Kern_Count + 1;
            F.Kern_Subtables (F.Kern_Count) := (Lookup => Lookup_Index, Offset => Offset);
         end if;
      end Add;
   begin
      for I in 1 .. F.Kern_Count loop
         if F.Kern_Subtables (I).Lookup = Lookup_Index then
            return;
         end if;
      end loop;
      Layout_Tables.For_Each_Subtable (F, GPOS, Lookup_Index, Add'Access);
   end Add_Lookup;

   procedure Index (F : in out Font) is
      GPOS : constant Natural := Table_Offset (F, "GPOS");
      Kern : constant Natural := Table_Offset (F, "kern");
   begin
      F.Kern_Count := 0;
      F.Legacy_Kern := (others => <>);
      if GPOS /= 0 and then Safe_U16 (F, GPOS) = 1 then
         declare
            procedure Visit (Lookup_Index : Natural) is
            begin
               Add_Lookup (F, GPOS, Lookup_Index);
            end Visit;
         begin
            Layout_Tables.For_Each_Lookup (F, GPOS, "kern", Visit'Access);
            --  Indic fonts adjust distances between glyphs through dist.
            Layout_Tables.For_Each_Lookup (F, GPOS, "dist", Visit'Access);
         end;
      end if;
      if F.Kern_Count = 0 and then Kern /= 0 and then Safe_U16 (F, Kern) = 0 then
         F.Legacy_Kern := (Found => True, Offset => Kern, Length => Table_Length (F, "kern"));
      end if;
   end Index;

   --  Apply one pair-adjustment subtable. True when it covers Left, which
   --  ends the search within its lookup.
   function Apply
     (F           : Font;
      Subtable    : Natural;
      Left, Right : Natural;
      Total       : in out Integer) return Boolean
   is
      Format   : constant Natural := Safe_U16 (F, Subtable);
      Covered  : constant Integer := Coverage_Index (F, Subtable + Safe_U16 (F, Subtable + 2), Left);
      Format_1 : constant Natural := Safe_U16 (F, Subtable + 4);
      Format_2 : constant Natural := Safe_U16 (F, Subtable + 6);
      Size     : constant Natural := 2 * (Fields (Format_1) + Fields (Format_2));
   begin
      if Covered < 0 then
         return False;
      elsif Format = 1 then
         if Covered >= Safe_U16 (F, Subtable + 8) then
            return False;
         end if;
         declare
            Set    : constant Natural := Subtable + Safe_U16 (F, Subtable + 10 + 2 * Covered);
            Step   : constant Natural := 2 + Size;
            Low    : Integer := 0;
            High   : Integer := Safe_U16 (F, Set) - 1;
            Middle : Integer;
         begin
            while Low <= High loop
               Middle := (Low + High) / 2;
               declare
                  Pair   : constant Natural := Set + 2 + Step * Middle;
                  Second : constant Natural := Safe_U16 (F, Pair);
               begin
                  if Second = Right then
                     Total := Total + X_Advance (F, Pair + 2, Format_1);
                     return True;
                  elsif Second < Right then
                     Low := Middle + 1;
                  else
                     High := Middle - 1;
                  end if;
               end;
            end loop;
            return False;
         end;
      else
         declare
            Class_1 : constant Natural :=
              (if Safe_U16 (F, Subtable + 8) = 0 then 0
               else Class_Of (F, Subtable + Safe_U16 (F, Subtable + 8), Left));
            Class_2 : constant Natural :=
              (if Safe_U16 (F, Subtable + 10) = 0 then 0
               else Class_Of (F, Subtable + Safe_U16 (F, Subtable + 10), Right));
            Count_1 : constant Natural := Safe_U16 (F, Subtable + 12);
            Count_2 : constant Natural := Safe_U16 (F, Subtable + 14);
         begin
            if Class_1 < Count_1 and then Class_2 < Count_2 then
               Total := Total + X_Advance (F, Subtable + 16 + (Class_1 * Count_2 + Class_2) * Size, Format_1);
            end if;
            return True;
         end;
      end if;
   end Apply;

   --  The legacy kern table's horizontal format 0 pairs.
   function Legacy (F : Font; Left, Right : Natural) return Integer is
      Table  : constant Natural := F.Legacy_Kern.Offset;
      Limit  : constant Natural := Table + F.Legacy_Kern.Length;
      Offset : Natural := Table + 4;
      Total  : Integer := 0;
      Key    : constant Long_Long_Integer := Long_Long_Integer (Left) * 65_536 + Long_Long_Integer (Right);
   begin
      for T in 1 .. Natural'Min (Safe_U16 (F, Table + 2), Max_Legacy_Subtables) loop
         exit when Offset + 6 > Limit;
         declare
            Length   : constant Natural := Safe_U16 (F, Offset + 2);
            Coverage : constant Natural := Safe_U16 (F, Offset + 4);
         begin
            --  Format 0, horizontal, not minimum values, not cross-stream.
            if Coverage / 256 = 0 and then Coverage mod 2 = 1 and then Coverage / 2 mod 2 = 0
              and then Coverage / 4 mod 2 = 0
            then
               declare
                  Low    : Integer := 0;
                  High   : Integer := Safe_U16 (F, Offset + 6) - 1;
                  Middle : Integer;
               begin
                  while Low <= High loop
                     Middle := (Low + High) / 2;
                     declare
                        Pair  : constant Natural := Offset + 14 + 6 * Middle;
                        Value : constant Long_Long_Integer :=
                          Long_Long_Integer (Safe_U16 (F, Pair)) * 65_536 + Long_Long_Integer (Safe_U16 (F, Pair + 2));
                     begin
                        if Value = Key then
                           Total := (if Coverage / 8 mod 2 = 1 then 0 else Total) + Safe_I16 (F, Pair + 4);
                           exit;
                        elsif Value < Key then
                           Low := Middle + 1;
                        else
                           High := Middle - 1;
                        end if;
                     end;
                  end loop;
               end;
            end if;
            exit when Length < 6;
            Offset := Offset + Length;
         end;
      end loop;
      return Total;
   end Legacy;

   function Adjustment
     (F     : Font;
      Left  : Natural;
      Right : Natural) return Integer
   is
      Total : Integer := 0;
      I     : Positive := 1;
   begin
      if F.Kern_Count = 0 then
         return (if F.Legacy_Kern.Found then Legacy (F, Left, Right) else 0);
      end if;
      while I <= F.Kern_Count loop
         declare
            Lookup  : constant Natural := F.Kern_Subtables (I).Lookup;
            Applied : Boolean := False;
         begin
            while I <= F.Kern_Count and then F.Kern_Subtables (I).Lookup = Lookup loop
               if not Applied then
                  Applied := Apply (F, F.Kern_Subtables (I).Offset, Left, Right, Total);
               end if;
               I := I + 1;
            end loop;
         end;
      end loop;
      return Total;
   end Adjustment;

end Textrender.Fonts.Pair_Kerning;
