package body Textrender.Fonts.Layout_Tables is

   function Tag_Is (F : Font; Offset : Natural; Tag : String) return Boolean is
     (Safe_U8 (F, Offset) = Character'Pos (Tag (Tag'First))
      and then Safe_U8 (F, Offset + 1) = Character'Pos (Tag (Tag'First + 1))
      and then Safe_U8 (F, Offset + 2) = Character'Pos (Tag (Tag'First + 2))
      and then Safe_U8 (F, Offset + 3) = Character'Pos (Tag (Tag'First + 3)));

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

   procedure For_Each_Lookup
     (F        : Font;
      GPOS     : Natural;
      Feature  : String;
      Visit    : not null access procedure (Lookup_Index : Natural);
      Script   : String := "";
      Language : String := "")
   is
      Scripts  : constant Natural := GPOS + Safe_U16 (F, GPOS + 4);
      Features : constant Natural := GPOS + Safe_U16 (F, GPOS + 6);
      Feature_Count : constant Natural := Safe_U16 (F, Features);

      --  The lookups of feature Feature_Index when it is a Feature feature.
      procedure Visit_Feature (Feature_Index : Natural) is
         Feature_Record : constant Natural := Features + 2 + 6 * Feature_Index;
      begin
         if Feature_Index < Feature_Count and then Tag_Is (F, Feature_Record, Feature) then
            declare
               Table   : constant Natural := Features + Safe_U16 (F, Feature_Record + 4);
               Lookups : constant Natural := Natural'Min (Safe_U16 (F, Table + 2), Max_Records);
            begin
               for L in 0 .. Lookups - 1 loop
                  Visit (Safe_U16 (F, Table + 4 + 2 * L));
               end loop;
            end;
         end if;
      end Visit_Feature;

      --  The language system at offset System: lookupOrder, the required
      --  feature (16#FFFF#: none), the feature count and indices. One whose
      --  header runs past the font names nothing (not a required feature 0).
      procedure Visit_System (System : Natural) is
         Required : constant Natural := Safe_U16 (F, System + 2);
      begin
         if not Has_Bytes (F, System, 6) then
            return;
         elsif Required /= 16#FFFF# then
            Visit_Feature (Required);
         end if;
         for J in 0 .. Natural'Min (Safe_U16 (F, System + 4), Max_Records) - 1 loop
            Visit_Feature (Safe_U16 (F, System + 6 + 2 * J));
         end loop;
      end Visit_System;
   begin
      for I in 0 .. Natural'Min (Safe_U16 (F, Scripts), Max_Records) - 1 loop
         declare
            Script_Table : constant Natural := Scripts + Safe_U16 (F, Scripts + 2 + 6 * I + 4);
            Default      : constant Natural := Safe_U16 (F, Script_Table);
         begin
            if Script = "" or else Tag_Is (F, Scripts + 2 + 6 * I, Script) then
               if Language = "" then
                  if Default /= 0 then
                     Visit_System (Script_Table + Default);
                  end if;
               else
                  --  The language system records: tag and offset, 6 bytes each.
                  for K in 0 .. Natural'Min (Safe_U16 (F, Script_Table + 2), Max_Records) - 1 loop
                     declare
                        Item   : constant Natural := Script_Table + 4 + 6 * K;
                        System : constant Natural := Safe_U16 (F, Item + 4);
                     begin
                        if System /= 0 and then Tag_Is (F, Item, Language) then
                           Visit_System (Script_Table + System);
                           exit;
                        end if;
                     end;
                  end loop;
               end if;
            end if;
         end;
      end loop;
   end For_Each_Lookup;

   procedure For_Each_Subtable
     (F              : Font;
      GPOS           : Natural;
      Lookup_Index   : Natural;
      Visit          : not null access procedure (Offset, Kind : Natural);
      Extension_Kind : Natural := 9)
   is
      List : constant Natural := GPOS + Safe_U16 (F, GPOS + 8);
   begin
      if Lookup_Index >= Safe_U16 (F, List) then
         return;
      end if;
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
               if Kind = Extension_Kind then
                  if Safe_U16 (F, Subtable) = 1 then
                     Type_Of := Safe_U16 (F, Subtable + 2);
                     Subtable := Subtable + Safe_U32 (F, Subtable + 4);
                  else
                     Type_Of := 0;
                  end if;
               end if;
               Visit (Subtable, Type_Of);
            end;
         end loop;
      end;
   end For_Each_Subtable;

end Textrender.Fonts.Layout_Tables;
