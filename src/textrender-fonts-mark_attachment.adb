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

   procedure Index (F : in out Font) is
      GPOS : constant Natural := Table_Offset (F, "GPOS");
      procedure Visit (Lookup_Index : Natural) is
      begin
         Add_Lookup (F, GPOS, Lookup_Index);
      end Visit;
   begin
      F.Mark_Count := 0;
      if GPOS /= 0 and then Safe_U16 (F, GPOS) = 1 then
         For_Each_Lookup (F, GPOS, "mark", Visit'Access);
         For_Each_Lookup (F, GPOS, "mkmk", Visit'Access);
         --  Indic fonts attach marks above and below the base through these.
         For_Each_Lookup (F, GPOS, "abvm", Visit'Access);
         For_Each_Lookup (F, GPOS, "blwm", Visit'Access);
      end if;
   end Index;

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
