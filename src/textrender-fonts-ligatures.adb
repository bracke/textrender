with Textrender.Fonts.Layout_Tables;

package body Textrender.Fonts.Ligatures is

   function Find
     (F       : Font;
      Glyphs  : Glyph_List;
      Feature : String) return Natural
   is
      GSUB   : constant Natural := F.Gsub_Table.Offset;
      Result : Natural := 0;

      --  The ligature table at Offset, when it is of Glyphs.
      procedure Match (Offset : Natural) is
      begin
         if Safe_U16 (F, Offset + 2) /= Glyphs'Length then
            return;
         end if;
         for I in 1 .. Glyphs'Length - 1 loop
            if Safe_U16 (F, Offset + 2 + 2 * I) /= Glyphs (Glyphs'First + I) then
               return;
            end if;
         end loop;
         if Safe_U16 (F, Offset) < F.Num_Glyphs_V then
            Result := Safe_U16 (F, Offset);
         end if;
      end Match;

      procedure Search (Offset, Kind : Natural) is
         Covered : Integer;
         Set     : Natural;
      begin
         if Result /= 0 or else Kind /= 4 or else Safe_U16 (F, Offset) /= 1 then
            return;
         end if;
         Covered := Layout_Tables.Coverage_Index (F, Offset + Safe_U16 (F, Offset + 2), Glyphs (Glyphs'First));
         if Covered < 0 or else Covered >= Safe_U16 (F, Offset + 4) then
            return;
         end if;
         Set := Offset + Safe_U16 (F, Offset + 6 + 2 * Covered);
         for I in 1 .. Natural'Min (Safe_U16 (F, Set), Layout_Tables.Max_Records) loop
            Match (Set + Safe_U16 (F, Set + 2 * I));
            exit when Result /= 0;
         end loop;
      end Search;

      procedure Visit (Lookup_Index : Natural) is
      begin
         if Result = 0 then
            Layout_Tables.For_Each_Subtable (F, GSUB, Lookup_Index, Search'Access, Extension_Kind => 7);
         end if;
      end Visit;
   begin
      if F.Gsub_Table.Found and then Glyphs'Length >= 2 then
         Layout_Tables.For_Each_Lookup (F, GSUB, Feature, Visit'Access);
      end if;
      return Result;
   end Find;

end Textrender.Fonts.Ligatures;
