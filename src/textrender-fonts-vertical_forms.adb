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
   procedure Add_Lookup (F : Font; Into : in out Vertical_Index; GSUB, Lookup_Index : Natural) is
      procedure Add (Offset, Kind : Natural) is
         Format : constant Natural := Safe_U16 (F, Offset);
      begin
         if Kind = 1 and then Format in 1 | 2 and then In_Table (F, Offset, 6)
           and then Into.Count < Max_Vertical_Subtables
         then
            declare
               Position : Positive := Into.Count + 1;
            begin
               --  After every record of a lower or the same lookup: a
               --  lookup's subtables keep their order.
               --  Sorted by lookup within the part being read (vrt2's, then vert's).
               while Position > Into.Primary + 1 and then Into.Subtables (Position - 1).Lookup > Lookup_Index loop
                  Into.Subtables (Position) := Into.Subtables (Position - 1);
                  Position := Position - 1;
               end loop;
               Into.Subtables (Position) := (Lookup => Lookup_Index, Offset => Offset);
               Into.Count := Into.Count + 1;
            end;
         end if;
      end Add;
   begin
      for I in 1 .. Into.Count loop
         if Into.Subtables (I).Lookup = Lookup_Index then
            return;
         end if;
      end loop;
      Layout_Tables.For_Each_Subtable (F, GSUB, Lookup_Index, Add'Access, Extension_Kind => 7);
   end Add_Lookup;

   type Tag_List is array (1 .. 2) of String (1 .. 4);

   --  The features read, in order of preference: vrt2 is vert plus the
   --  rotation of proportional glyphs, so a font with it wants it used. A
   --  glyph its vrt2 leaves alone takes vert's form, which some fonts have
   --  only there (Noto CJK's U+FF1A), as HarfBuzz draws it.
   Features : constant Tag_List := ["vrt2", "vert"];

   procedure Find_Table (F : in out Font) is
      GSUB : constant Natural := Table_Offset (F, "GSUB");
   begin
      F.Gsub_Table := (others => <>);
      if GSUB /= 0 and then Safe_U16 (F, GSUB) = 1 then
         F.Gsub_Table := (Found => True, Offset => GSUB, Length => Table_Length (F, "GSUB"));
      end if;
   end Find_Table;

   procedure Index (F : Font; Language : Language_Tag; Into : out Vertical_Index) is
      GSUB : constant Natural := F.Gsub_Table.Offset;

      procedure Visit (Lookup_Index : Natural) is
      begin
         Add_Lookup (F, Into, GSUB, Lookup_Index);
      end Visit;

      --  Each feature of Features, as the language systems of Language_Name
      --  ("" for the default ones) name it: the DFLT script's, else every
      --  script's. vrt2's subtables become the Primary part.
      procedure Read (Language_Name : String) is
         Before : Natural;
      begin
         for Feature of Features loop
            Before := Into.Count;
            Layout_Tables.For_Each_Lookup (F, GSUB, Feature, Visit'Access, Script => "DFLT",
                                           Language => Language_Name);
            if Into.Count = Before then
               Layout_Tables.For_Each_Lookup (F, GSUB, Feature, Visit'Access, Language => Language_Name);
            end if;
            if Feature = "vrt2" then
               Into.Primary := Into.Count;
            end if;
         end loop;
      end Read;
   begin
      Into := (others => <>);
      if not F.Gsub_Table.Found then
         return;
      end if;
      if Language /= Default_Language then
         Read (Language);
      end if;
      if Into.Count = 0 then
         Read ("");
      end if;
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

   function Substitute (F : Font; Forms : Vertical_Index; Glyph : Natural) return Natural is

      --  The lookups of subtables First .. Last applied in turn to Start.
      function Pass (First, Last : Positive; Start : Natural) return Natural is
         Current : Natural := Start;
         Done    : Boolean := False;
         Next    : Natural;
      begin
         for I in First .. Last loop
            if I > First and then Forms.Subtables (I).Lookup /= Forms.Subtables (I - 1).Lookup then
               Done := False;
            end if;
            --  Within a lookup the first subtable that covers the glyph decides.
            if not Done and then Apply (F, Forms.Subtables (I).Offset, Current, Next) then
               Current := Next;
               Done := True;
            end if;
         end loop;
         return Current;
      end Pass;

      Result : Natural := Glyph;
   begin
      if Forms.Primary > 0 then
         Result := Pass (1, Forms.Primary, Glyph);
      end if;
      if Result = Glyph and then Forms.Count > Forms.Primary then
         Result := Pass (Forms.Primary + 1, Forms.Count, Glyph);   --  vert, for a glyph vrt2 leaves alone
      end if;
      return Result;
   end Substitute;

end Textrender.Fonts.Vertical_Forms;
