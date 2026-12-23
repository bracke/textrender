with Textrender.Fonts.Layout_Tables;

package body Textrender.Fonts.Mark_Attachment is
   use Layout_Tables;

   Type_Of : constant array (Mark_Attachment_Kind) of Natural :=
     [Mark_To_Base => 4, Mark_To_Ligature => 5, Mark_To_Mark => 6];

   procedure Add_Lookup (F : in out Font; GPOS, Lookup_Index : Natural) is
      procedure Add (Offset, Kind : Natural) is
      begin
         if Kind in 4 .. 6 and then Safe_U16 (F, Offset) = 1 and then F.Mark_Count < Max_Mark_Subtables then
            F.Mark_Count := F.Mark_Count + 1;
            F.Mark_Subtables (F.Mark_Count) := (Lookup => Lookup_Index, Offset => Offset, Kind => Kind);
         end if;
      end Add;
   begin
      for I in 1 .. F.Mark_Count loop
         if F.Mark_Subtables (I).Lookup = Lookup_Index then
            return;
         end if;
      end loop;
      For_Each_Subtable (F, GPOS, Lookup_Index, Add'Access);
   end Add_Lookup;

   procedure Add_Cursive (F : in out Font; GPOS, Lookup_Index : Natural) is
      List : constant Natural := GPOS + Safe_U16 (F, GPOS + 8);
      Flag : constant Natural :=
        (if Lookup_Index < Safe_U16 (F, List) then Safe_U16 (F, List + Safe_U16 (F, List + 2 + 2 * Lookup_Index) + 2)
         else 0);
      procedure Add (Offset, Kind : Natural) is
      begin
         if Kind = 3 and then Safe_U16 (F, Offset) = 1 and then F.Cursive_Count < Max_Cursive_Subtables
           and then (for all I in 1 .. F.Cursive_Count => F.Cursive_Subtables (I).Offset /= Offset)
         then
            F.Cursive_Count := F.Cursive_Count + 1;
            F.Cursive_Subtables (F.Cursive_Count) := (Offset => Offset, Right_To_Left => Flag mod 2 = 1);
         end if;
      end Add;
   begin
      For_Each_Subtable (F, GPOS, Lookup_Index, Add'Access);
   end Add_Cursive;

   procedure Index (F : in out Font) is
      GPOS : constant Natural := Table_Offset (F, "GPOS");
      procedure Visit (Lookup_Index : Natural) is
      begin
         Add_Lookup (F, GPOS, Lookup_Index);
      end Visit;
      procedure Visit_Cursive (Lookup_Index : Natural) is
      begin
         Add_Cursive (F, GPOS, Lookup_Index);
      end Visit_Cursive;
   begin
      F.Mark_Count := 0;
      F.Cursive_Count := 0;
      if GPOS /= 0 and then Safe_U16 (F, GPOS) = 1 then
         For_Each_Lookup (F, GPOS, "mark", Visit'Access);
         For_Each_Lookup (F, GPOS, "mkmk", Visit'Access);
         --  Indic fonts attach marks above and below the base through these.
         For_Each_Lookup (F, GPOS, "abvm", Visit'Access);
         For_Each_Lookup (F, GPOS, "blwm", Visit'Access);
         For_Each_Lookup (F, GPOS, "curs", Visit_Cursive'Access);
      end if;
   end Index;

   procedure Cursive
     (F                : Font;
      Exit_Glyph       : Natural;
      Entry_Glyph      : Natural;
      Found            : out Boolean;
      Exit_X, Exit_Y   : out Integer;
      Entry_X, Entry_Y : out Integer;
      Right_To_Left    : out Boolean)
   is
   begin
      Found := False;
      Exit_X := 0;
      Exit_Y := 0;
      Entry_X := 0;
      Entry_Y := 0;
      Right_To_Left := False;
      for I in 1 .. F.Cursive_Count loop
         declare
            Table : constant Natural := F.Cursive_Subtables (I).Offset;
            Cover : constant Natural := Table + Safe_U16 (F, Table + 2);
            Count : constant Natural := Safe_U16 (F, Table + 4);
            Out_Index : constant Integer := Coverage_Index (F, Cover, Exit_Glyph);
            In_Index : constant Integer := Coverage_Index (F, Cover, Entry_Glyph);
         begin
            if Out_Index in 0 .. Count - 1 and then In_Index in 0 .. Count - 1 then
               declare
                  Exit_Anchor : constant Natural := Safe_U16 (F, Table + 6 + 4 * Out_Index + 2);
                  Entry_Anchor : constant Natural := Safe_U16 (F, Table + 6 + 4 * In_Index);
               begin
                  if Exit_Anchor /= 0 and then Entry_Anchor /= 0
                    and then Safe_U16 (F, Table + Exit_Anchor) in 1 .. 3
                    and then Safe_U16 (F, Table + Entry_Anchor) in 1 .. 3
                  then
                     Exit_X := Safe_I16 (F, Table + Exit_Anchor + 2);
                     Exit_Y := Safe_I16 (F, Table + Exit_Anchor + 4);
                     Entry_X := Safe_I16 (F, Table + Entry_Anchor + 2);
                     Entry_Y := Safe_I16 (F, Table + Entry_Anchor + 4);
                     Right_To_Left := F.Cursive_Subtables (I).Right_To_Left;
                     Found := True;
                     return;
                  end if;
               end;
            end if;
         end;
      end loop;
   end Cursive;

   procedure Offset
     (F         : Font;
      Base      : Natural;
      Mark      : Natural;
      Kind      : Mark_Attachment_Kind;
      Component : Natural;
      Found     : out Boolean;
      DX, DY    : out Integer)
   is
   begin
      Found := False;
      DX := 0;
      DY := 0;
      for I in 1 .. F.Mark_Count loop
         if F.Mark_Subtables (I).Kind = Type_Of (Kind) then
            declare
               Table       : constant Natural := F.Mark_Subtables (I).Offset;
               Mark_Index  : constant Integer := Coverage_Index (F, Table + Safe_U16 (F, Table + 2), Mark);
               Base_Index  : constant Integer := Coverage_Index (F, Table + Safe_U16 (F, Table + 4), Base);
               Classes     : constant Natural := Safe_U16 (F, Table + 6);
               Marks       : constant Natural := Table + Safe_U16 (F, Table + 8);
               Bases       : constant Natural := Table + Safe_U16 (F, Table + 10);
            begin
               if Mark_Index >= 0 and then Base_Index >= 0 and then Mark_Index < Safe_U16 (F, Marks)
                 and then Base_Index < Safe_U16 (F, Bases)
               then
                  declare
                     Class       : constant Natural := Safe_U16 (F, Marks + 2 + 4 * Mark_Index);
                     Mark_Anchor : constant Natural := Safe_U16 (F, Marks + 4 + 4 * Mark_Index);
                     Anchors     : Natural := 0;  --  The base record's anchor offsets, and what they count from.
                     From        : Natural := Bases;
                  begin
                     if Class < Classes and then Mark_Anchor /= 0 then
                        if Kind = Mark_To_Ligature then
                           declare
                              Attach : constant Natural := Bases + Safe_U16 (F, Bases + 2 + 2 * Base_Index);
                              Count  : constant Natural := Safe_U16 (F, Attach);
                           begin
                              if Count > 0 then
                                 From := Attach;
                                 Anchors := Attach + 2 + 2 * Classes * Natural'Min (Component, Count - 1);
                              end if;
                           end;
                        else
                           Anchors := Bases + 2 + 2 * Classes * Base_Index;
                        end if;
                        if Anchors /= 0 and then Safe_U16 (F, Anchors + 2 * Class) /= 0 then
                           declare
                              Base_Anchor : constant Natural := From + Safe_U16 (F, Anchors + 2 * Class);
                              Own         : constant Natural := Marks + Mark_Anchor;
                           begin
                              if Safe_U16 (F, Base_Anchor) in 1 .. 3 and then Safe_U16 (F, Own) in 1 .. 3 then
                                 DX := Safe_I16 (F, Base_Anchor + 2) - Safe_I16 (F, Own + 2);
                                 DY := Safe_I16 (F, Base_Anchor + 4) - Safe_I16 (F, Own + 4);
                                 Found := True;
                                 return;
                              end if;
                           end;
                        end if;
                     end if;
                  end;
               end if;
            end;
         end if;
      end loop;
   end Offset;

end Textrender.Fonts.Mark_Attachment;
