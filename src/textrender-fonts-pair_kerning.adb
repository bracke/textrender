package body Textrender.Fonts.Pair_Kerning is

   --  How many script, feature and subtable records a scan reads at most.
   --  Real fonts stay far below these; a hostile count cannot make Index slow.
   Max_Records : constant := 1_024;

   --  How many legacy kern subtables are read at most.
   Max_Legacy_Subtables : constant := 64;

   function Tag_Is (F : Font; Offset : Natural; Tag : String) return Boolean is
     (Safe_U8 (F, Offset) = Character'Pos (Tag (Tag'First))
      and then Safe_U8 (F, Offset + 1) = Character'Pos (Tag (Tag'First + 1))
      and then Safe_U8 (F, Offset + 2) = Character'Pos (Tag (Tag'First + 2))
      and then Safe_U8 (F, Offset + 3) = Character'Pos (Tag (Tag'First + 3)));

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

   --  The glyph's coverage index in a Coverage table, or -1 when not covered.
   function Coverage_Index (F : Font; Table, Glyph : Natural) return Integer is
      Format : constant Natural := Safe_U16 (F, Table);
      Count  : constant Natural := Safe_U16 (F, Table + 2);
      Low    : Integer := 0;
      High   : Integer := Count - 1;
      Middle : Integer;
   begin
      while Low <= High loop
         Middle := (Low + High) / 2;
         if Format = 1 then
            declare
               Value : constant Natural := Safe_U16 (F, Table + 4 + 2 * Middle);
            begin
               if Value = Glyph then
                  return Middle;
               elsif Value < Glyph then
                  Low := Middle + 1;
               else
                  High := Middle - 1;
               end if;
            end;
         elsif Format = 2 then
            declare
               Range_Offset : constant Natural := Table + 4 + 6 * Middle;
               First        : constant Natural := Safe_U16 (F, Range_Offset);
               Last         : constant Natural := Safe_U16 (F, Range_Offset + 2);
            begin
               if Glyph < First then
                  High := Middle - 1;
               elsif Glyph > Last then
                  Low := Middle + 1;
               else
                  return Safe_U16 (F, Range_Offset + 4) + (Glyph - First);
               end if;
            end;
         else
            return -1;
         end if;
      end loop;
      return -1;
   end Coverage_Index;

   --  The glyph's class in a ClassDef table; 0 for none or for no table.
   function Class_Of (F : Font; Table, Glyph : Natural) return Natural is
      Format : constant Natural := Safe_U16 (F, Table);
   begin
      if Format = 1 then
         declare
            First : constant Natural := Safe_U16 (F, Table + 2);
            Count : constant Natural := Safe_U16 (F, Table + 4);
         begin
            return (if Glyph >= First and then Glyph - First < Count
                    then Safe_U16 (F, Table + 6 + 2 * (Glyph - First)) else 0);
         end;
      elsif Format = 2 then
         declare
            Low    : Integer := 0;
            High   : Integer := Safe_U16 (F, Table + 2) - 1;
            Middle : Integer;
         begin
            while Low <= High loop
               Middle := (Low + High) / 2;
               declare
                  Range_Offset : constant Natural := Table + 4 + 6 * Middle;
                  First        : constant Natural := Safe_U16 (F, Range_Offset);
                  Last         : constant Natural := Safe_U16 (F, Range_Offset + 2);
               begin
                  if Glyph < First then
                     High := Middle - 1;
                  elsif Glyph > Last then
                     Low := Middle + 1;
                  else
                     return Safe_U16 (F, Range_Offset + 4);
                  end if;
               end;
            end loop;
         end;
      end if;
      return 0;
   end Class_Of;

   --  Record the pair-adjustment subtables of one lookup, once.
   procedure Add_Lookup (F : in out Font; GPOS, Lookup_Index : Natural) is
      List  : constant Natural := GPOS + Safe_U16 (F, GPOS + 8);
      Count : constant Natural := Safe_U16 (F, List);
   begin
      if Lookup_Index >= Count then
         return;
      end if;
      for I in 1 .. F.Kern_Count loop
         if F.Kern_Subtables (I).Lookup = Lookup_Index then
            return;
         end if;
      end loop;
      declare
         Lookup    : constant Natural := List + Safe_U16 (F, List + 2 + 2 * Lookup_Index);
         Kind      : constant Natural := Safe_U16 (F, Lookup);
         Subtables : constant Natural := Natural'Min (Safe_U16 (F, Lookup + 4), Max_Records);
      begin
         for S in 0 .. Subtables - 1 loop
            declare
               Subtable : Natural := Lookup + Safe_U16 (F, Lookup + 6 + 2 * S);
               Type_Of  : Natural := Kind;
            begin
               if Kind = 9 then
                  if Safe_U16 (F, Subtable) = 1 then
                     Type_Of := Safe_U16 (F, Subtable + 2);
                     Subtable := Subtable + Safe_U32 (F, Subtable + 4);
                  else
                     Type_Of := 0;
                  end if;
               end if;
               if Type_Of = 2 and then Safe_U16 (F, Subtable) in 1 | 2 then
                  exit when F.Kern_Count = Max_Kern_Subtables;
                  F.Kern_Count := F.Kern_Count + 1;
                  F.Kern_Subtables (F.Kern_Count) := (Lookup => Lookup_Index, Offset => Subtable);
               end if;
            end;
         end loop;
      end;
   end Add_Lookup;

   --  Record the lookups of every 'kern' feature a language system names.
   procedure Add_Language_System (F : in out Font; GPOS, Features, System : Natural) is
      Feature_Count : constant Natural := Safe_U16 (F, Features);
      Indices       : constant Natural := Natural'Min (Safe_U16 (F, System + 4), Max_Records);
   begin
      for I in 0 .. Indices - 1 loop
         declare
            Feature_Index : constant Natural := Safe_U16 (F, System + 6 + 2 * I);
            Feature_Record : constant Natural := Features + 2 + 6 * Feature_Index;
         begin
            if Feature_Index < Feature_Count and then Tag_Is (F, Feature_Record, "kern") then
               declare
                  Feature : constant Natural := Features + Safe_U16 (F, Feature_Record + 4);
                  Lookups : constant Natural := Natural'Min (Safe_U16 (F, Feature + 2), Max_Records);
               begin
                  for L in 0 .. Lookups - 1 loop
                     Add_Lookup (F, GPOS, Safe_U16 (F, Feature + 4 + 2 * L));
                  end loop;
               end;
            end if;
         end;
      end loop;
   end Add_Language_System;

   procedure Index (F : in out Font) is
      GPOS : constant Natural := Table_Offset (F, "GPOS");
      Kern : constant Natural := Table_Offset (F, "kern");
   begin
      F.Kern_Count := 0;
      F.Legacy_Kern := (others => <>);
      if GPOS /= 0 and then Safe_U16 (F, GPOS) = 1 then
         declare
            Scripts  : constant Natural := GPOS + Safe_U16 (F, GPOS + 4);
            Features : constant Natural := GPOS + Safe_U16 (F, GPOS + 6);
            Count    : constant Natural := Natural'Min (Safe_U16 (F, Scripts), Max_Records);
         begin
            for I in 0 .. Count - 1 loop
               declare
                  Script  : constant Natural := Scripts + Safe_U16 (F, Scripts + 2 + 6 * I + 4);
                  Default : constant Natural := Safe_U16 (F, Script);
               begin
                  if Default /= 0 then
                     Add_Language_System (F, GPOS, Features, Script + Default);
                  end if;
               end;
            end loop;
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
