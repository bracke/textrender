with Ada.Unchecked_Conversion;
with Ada.Directories;
with Ada.Exceptions;
with Ada.Numerics;
with Ada.Numerics.Elementary_Functions; use Ada.Numerics.Elementary_Functions;
with Ada.Streams.Stream_IO;
with Ada.Unchecked_Deallocation;
with System;

with Textrender.File_Maps;
with Textrender.Fonts.CFF;
with Textrender.Fonts.Ligatures;
with Textrender.Fonts.Mark_Attachment;
with Textrender.Fonts.Pair_Kerning;
with Textrender.Fonts.Type1;
with Textrender.Fonts.Vertical_Forms;

package body Textrender.Fonts is

   procedure Free is new Ada.Unchecked_Deallocation
     (Font_Buffer, Font_Buffer_Access);

   type Array_Bounds is record
      First : Positive := 1;
      Last  : Natural := 0;
   end record with Convention => C;

   type Font_Mapping is record
      Map    : File_Maps.File_Map;
      Bounds : aliased Array_Bounds;
   end record;

   procedure Free is new Ada.Unchecked_Deallocation
     (Font_Mapping, Font_Mapping_Access);

   --  An access to an unconstrained array as GNAT lays it out: where the
   --  elements are and where the bounds are.
   type Array_View is record
      Elements : System.Address;
      Bounds   : System.Address;
   end record;

   pragma Compile_Time_Error
     (Font_Buffer_Access'Size /= Array_View'Size, "an access to an unconstrained array is not two addresses");

   --  Data as the Size bytes mapped at Elements, its bounds kept in Mapping:
   --  every index into it is then checked, as into a copy. Both are written
   --  through overlays, which the compiler assumes may alias anything.
   procedure View_Mapped
     (Data     : out Font_Buffer_Access;
      Mapping  : not null Font_Mapping_Access;
      Elements : System.Address;
      Size     : Positive)
   is
      Bounds : Array_Bounds with Import, Address => Mapping.Bounds'Address;
      Result : aliased Font_Buffer_Access := null;
      View   : Array_View with Import, Address => Result'Address;
   begin
      Bounds := (First => 1, Last => Size);
      View := (Elements => Elements, Bounds => Mapping.Bounds'Address);
      Data := Result;
   end View_Mapped;

   procedure Unmap (Mapping : in out Font_Mapping_Access) is
   begin
      File_Maps.Close (Mapping.Map);
      Free (Mapping);
   end Unmap;

   procedure Reset (F : in out Font) is
   begin
      if F.Mapping /= null then
         F.Data := null;
         Unmap (F.Mapping);
      elsif F.Data /= null then
         Free (F.Data);
         F.Data := null;
      end if;

      F := (others => <>);
   end Reset;

   function Loaded (F : Font) return Boolean is
   begin
      return F.Is_Loaded;
   end Loaded;

   function Units_Per_Em (F : Font) return Positive is
   begin
      return F.Units_Per_Em_V;
   end Units_Per_Em;

      function Num_Glyphs (F : Font) return Natural is
      begin
         return F.Num_Glyphs_V;
      end Num_Glyphs;

   function Ascent (F : Font) return Integer is
   begin
      return F.Ascent_V;
   end Ascent;

   function Descent (F : Font) return Integer is
   begin
      return F.Descent_V;
   end Descent;

   function Line_Gap (F : Font) return Integer is
   begin
      return F.Line_Gap_V;
   end Line_Gap;

   function Font_Size (F : Font) return Natural is
   begin
      if F.Data = null then
         return 0;
      else
         return F.Data'Length;
      end if;
   end Font_Size;

   function Has_Bytes
     (F      : Font;
      Offset : Natural;
      Count  : Natural) return Boolean
   is
   begin
      return F.Data /= null
        and then Offset <= Font_Size (F)
        and then Count <= Font_Size (F) - Offset;
   end Has_Bytes;

   function Byte_At
     (F      : Font;
      Offset : Natural) return Natural
   is
   begin
      return Natural (F.Data (Offset + 1));
   end Byte_At;

   function U16
     (F      : Font;
      Offset : Natural) return Natural
   is
   begin
      return Byte_At (F, Offset) * 16#100#
        + Byte_At (F, Offset + 1);
   end U16;

   function I16
     (F      : Font;
      Offset : Natural) return Integer
   is
      V : constant Natural := U16 (F, Offset);
   begin
      if V >= 16#8000# then
         return Integer (V) - 16#10000#;
      else
         return Integer (V);
      end if;
   end I16;

   function U32
     (F      : Font;
      Offset : Natural) return Natural
   is
   begin
      return Byte_At (F, Offset) * 16#1000000#
        + Byte_At (F, Offset + 1) * 16#10000#
        + Byte_At (F, Offset + 2) * 16#100#
        + Byte_At (F, Offset + 3);
   end U32;

   function Tag_Matches
     (F      : Font;
      Offset : Natural;
      A, B, C, D : Character) return Boolean
   is
   begin
      return Character'Val (Byte_At (F, Offset))         = A
        and then Character'Val (Byte_At (F, Offset + 1)) = B
        and then Character'Val (Byte_At (F, Offset + 2)) = C
        and then Character'Val (Byte_At (F, Offset + 3)) = D;
   end Tag_Matches;

   function Bit_Set
     (Value : Natural;
      Mask  : Natural) return Boolean
   is
   begin
      return (Value / Mask) mod 2 = 1;
   end Bit_Set;

   ---------------------------------------------------------------------------
   --  Outlines
   ---------------------------------------------------------------------------

   function Outlines (F : Font) return Outline_Format is
     (if F.Is_Loaded then F.Outline_Kind else No_Outlines);

   function Advance_Width
     (F           : Font;
      Glyph_Index : Natural) return Natural is
   begin
      if not F.Is_Loaded or else Glyph_Index >= F.Num_Glyphs_V or else F.Number_Of_HMetrics_V = 0 then
         return 0;
      end if;
      return Safe_U16 (F, F.Hmtx_Table.Offset + 4 * Natural'Min (Glyph_Index, F.Number_Of_HMetrics_V - 1));
   end Advance_Width;

   --  A table of the face, found as long as it starts inside the file, its
   --  length cut at the end of the file.
   function Find_Table_In_File
     (F   : Font;
      Tag : String) return Table_Info
   is
      Num_Tables : Natural;
      Record_Off : Natural;
   begin
      if Tag'Length /= 4 or else not Has_Bytes (F, F.Sfnt_Base, 12) then
         return (others => <>);
      end if;

      Num_Tables := Natural'Min (U16 (F, F.Sfnt_Base + 4), 512);

      for I in 0 .. Num_Tables - 1 loop
         Record_Off := F.Sfnt_Base + 12 + I * 16;
         exit when not Has_Bytes (F, Record_Off, 16);

         if Tag_Matches (F, Record_Off, Tag (Tag'First), Tag (Tag'First + 1), Tag (Tag'First + 2),
                         Tag (Tag'First + 3))
         then
            declare
               Offset : constant Natural := Safe_U32 (F, Record_Off + 8);
               Length : constant Natural := Safe_U32 (F, Record_Off + 12);
            begin
               if Length = 0 or else Offset = 0 or else not Has_Bytes (F, Offset, 1) then
                  return (others => <>);
               end if;
               return (Found  => True,
                       Offset => Offset,
                       Length => Natural'Min (Length, Font_Size (F) - Offset));
            end;
         end if;
      end loop;

      return (others => <>);
   end Find_Table_In_File;

   function Has_Kerning (F : Font) return Boolean is
     (F.Is_Loaded and then (F.Kern_Count > 0 or else F.Legacy_Kern.Found));

   function Kerning
     (F     : Font;
      Left  : Natural;
      Right : Natural) return Integer is
   begin
      return (if Has_Kerning (F) then Pair_Kerning.Adjustment (F, Left, Right) else 0);
   end Kerning;

   function Ligature
     (F       : Font;
      Glyphs  : Glyph_List;
      Feature : String := "ccmp") return Natural is
     (if F.Is_Loaded then Ligatures.Find (F, Glyphs, Feature) else 0);

   function Has_Mark_Attachment (F : Font) return Boolean is (F.Is_Loaded and then F.Mark_Count > 0);

   --  Language's vertical substitution subtables: kept when the default or
   --  the prepared language, else read now.
   function Vertical_Of (F : Font; Language : Language_Tag) return Vertical_Index is
   begin
      if Language = Default_Language then
         return F.Vertical;
      elsif Language = F.Prepared_Language then
         return F.Language_Vertical;
      end if;
      return Result : Vertical_Index do
         Vertical_Forms.Index (F, Language, Result);
      end return;
   end Vertical_Of;

   function Has_Vertical_Forms (F : Font; Language : Language_Tag := Default_Language) return Boolean is
     (F.Is_Loaded and then Vertical_Of (F, Language).Count > 0);

   function Vertical_Glyph
     (F        : Font;
      Glyph    : Natural;
      Language : Language_Tag := Default_Language) return Natural
   is
   begin
      if not F.Is_Loaded then
         return Glyph;
      elsif Language = Default_Language then
         return Vertical_Forms.Substitute (F, F.Vertical, Glyph);
      elsif Language = F.Prepared_Language then
         return Vertical_Forms.Substitute (F, F.Language_Vertical, Glyph);
      end if;
      return Vertical_Forms.Substitute (F, Vertical_Of (F, Language), Glyph);
   end Vertical_Glyph;

   procedure Prepare_Vertical_Forms (F : in out Font; Language : Language_Tag) is
   begin
      if F.Is_Loaded and then Language /= Default_Language and then Language /= F.Prepared_Language then
         declare
            Forms : Vertical_Index;
         begin
            Vertical_Forms.Index (F, Language, Forms);
            F.Language_Vertical := Forms;
            F.Prepared_Language := Language;
         end;
      end if;
   end Prepare_Vertical_Forms;

   procedure Cursive
     (F                : Font;
      Exit_Glyph       : Natural;
      Entry_Glyph      : Natural;
      Found            : out Boolean;
      Exit_X, Exit_Y   : out Integer;
      Entry_X, Entry_Y : out Integer;
      Right_To_Left    : out Boolean) is
   begin
      if F.Is_Loaded then
         Mark_Attachment.Cursive (F, Exit_Glyph, Entry_Glyph, Found, Exit_X, Exit_Y, Entry_X, Entry_Y,
                                  Right_To_Left);
      else
         Found := False;
         Exit_X := 0;
         Exit_Y := 0;
         Entry_X := 0;
         Entry_Y := 0;
         Right_To_Left := False;
      end if;
   end Cursive;

   procedure Mark_Offset
     (F         : Font;
      Base      : Natural;
      Mark      : Natural;
      Kind      : Mark_Attachment_Kind;
      Found     : out Boolean;
      DX, DY    : out Integer;
      Component : Natural := Natural'Last) is
   begin
      if Has_Mark_Attachment (F) then
         Mark_Attachment.Offset (F, Base, Mark, Kind, Component, Found, DX, DY);
      else
         Found := False;
         DX := 0;
         DY := 0;
      end if;
   end Mark_Offset;

   function Table_Offset
     (F   : Font;
      Tag : String) return Natural is
   begin
      return (if F.Is_Loaded then Find_Table_In_File (F, Tag).Offset else 0);
   end Table_Offset;

   function Table_Length
     (F   : Font;
      Tag : String) return Natural is
   begin
      return (if F.Is_Loaded then Find_Table_In_File (F, Tag).Length else 0);
   end Table_Length;

   --  Where a glyph's glyf data lies, checked against the glyf table.
   function Checked_Glyph_Range
     (F           : Font;
      Glyph_Index : Natural;
      First, Last : out Natural) return Boolean
   is
      Start, Stop : Natural;
   begin
      First := 0;
      Last := 0;
      if Glyph_Index >= F.Num_Glyphs_V or else not F.Glyf_Table.Found then
         return False;
      end if;
      if F.Index_To_Loc_Format_V = 1 then
         Start := Safe_U32 (F, F.Loca_Table.Offset + 4 * Glyph_Index);
         Stop := Safe_U32 (F, F.Loca_Table.Offset + 4 * Glyph_Index + 4);
      else
         Start := 2 * Safe_U16 (F, F.Loca_Table.Offset + 2 * Glyph_Index);
         Stop := 2 * Safe_U16 (F, F.Loca_Table.Offset + 2 * Glyph_Index + 2);
      end if;
      if Start > Stop or else Stop > F.Glyf_Table.Length then
         return False;
      end if;
      First := F.Glyf_Table.Offset + Start;
      Last := F.Glyf_Table.Offset + Stop;
      return True;
   end Checked_Glyph_Range;

   --  A TrueType glyph's outline: each contour's quadratic splines, a point
   --  midway between two off-curve points implied; a composite's components
   --  each placed and transformed.
   procedure TrueType_Outline
     (F      : Font;
      Glyph  : Natural;
      M      : Outline_Matrix;
      Emit   : not null access procedure (Segment : Outline_Segment);
      Budget : in out Natural;
      Status : in out Outline_Status)
   is
      subtype Real is Long_Float;

      --  The first reason the outline is not whole is the one kept.
      procedure Fail (Reason : Outline_Status) is
      begin
         if Status = Outline_Complete then
            Status := Reason;
         end if;
      end Fail;

      function U8 (F : Font; Offset : Natural) return Natural renames Safe_U8;
      function U16 (F : Font; Offset : Natural) return Natural renames Safe_U16;
      function I16 (F : Font; Offset : Natural) return Integer renames Safe_I16;

      procedure Glyph_Outline (G : Natural; T : Outline_Matrix; Depth : Natural) is
         First, Last : Natural;
      begin
         if Depth > 8 then
            Fail (Outline_Limit_Exceeded);
            return;
         elsif not Checked_Glyph_Range (F, G, First, Last) then
            Fail (if Depth = 0 and then G >= F.Num_Glyphs_V then Outline_No_Such_Glyph else Outline_Malformed);
            return;
         elsif Last <= First then
            return;   --  an empty glyph, such as a space
         elsif not Has_Bytes (F, First, 10) then
            Fail (Outline_Malformed);
            return;
         end if;
         declare
            Contours : constant Integer := I16 (F, First);
         begin
            if Contours >= 0 then
               declare
                  Ends_At : constant Natural := First + 10;
                  Count   : constant Natural := (if Contours = 0 then 0 else U16 (F, Ends_At + 2 * (Contours - 1)) + 1);
                  Code    : constant Natural := Ends_At + 2 * Contours;
                  Flags_At : Natural;
                  type Point_Data is record
                     X, Y : Integer := 0;
                     On   : Boolean := True;
                  end record;
                  type Point_Array is array (Natural range <>) of Point_Data;
               begin
                  if Count = 0 then
                     return;
                  elsif Count > 65_535 or else Code + 2 > Last then
                     Fail (Outline_Malformed);
                     return;
                  elsif Count > Budget then
                     Fail (Outline_Budget_Exhausted);
                     return;
                  end if;
                  --  Contour end points must increase.
                  for C in 1 .. Contours - 1 loop
                     if U16 (F, Ends_At + 2 * C) <= U16 (F, Ends_At + 2 * (C - 1)) then
                        Fail (Outline_Malformed);
                        return;
                     end if;
                  end loop;
                  Budget := Budget - Count;
                  Flags_At := Code + 2 + U16 (F, Code);
                  declare
                     Points : Point_Array (0 .. Count - 1);
                     Flags  : array (0 .. Count - 1) of Natural := [others => 0];
                     Pos    : Natural := Flags_At;
                     I      : Natural := 0;
                     V      : Integer := 0;
                  begin
                     while I < Count loop
                        declare
                           Flag   : constant Natural := U8 (F, Pos);
                           Repeat : Natural := 0;
                        begin
                           Pos := Pos + 1;
                           if (Flag / 8) mod 2 = 1 then
                              Repeat := U8 (F, Pos);
                              Pos := Pos + 1;
                           end if;
                           for K in 0 .. Repeat loop
                              exit when I >= Count;
                              Flags (I) := Flag;
                              I := I + 1;
                           end loop;
                        end;
                     end loop;
                     for K in 0 .. Count - 1 loop
                        declare
                           Flag : constant Natural := Flags (K);
                        begin
                           if (Flag / 2) mod 2 = 1 then
                              V := V + (if (Flag / 16) mod 2 = 1 then U8 (F, Pos)
                                        else -U8 (F, Pos));
                              Pos := Pos + 1;
                           elsif (Flag / 16) mod 2 = 0 then
                              V := V + I16 (F, Pos);
                              Pos := Pos + 2;
                           end if;
                           Points (K).X := V;
                           Points (K).On := Flag mod 2 = 1;
                        end;
                     end loop;
                     V := 0;
                     for K in 0 .. Count - 1 loop
                        declare
                           Flag : constant Natural := Flags (K);
                        begin
                           if (Flag / 4) mod 2 = 1 then
                              V := V + (if (Flag / 32) mod 2 = 1 then U8 (F, Pos)
                                        else -U8 (F, Pos));
                              Pos := Pos + 1;
                           elsif (Flag / 32) mod 2 = 0 then
                              V := V + I16 (F, Pos);
                              Pos := Pos + 2;
                           end if;
                           Points (K).Y := V;
                        end;
                     end loop;
                     if Pos > Last then
                        --  The flags or coordinates run past the glyph's data.
                        Fail (Outline_Malformed);
                        return;
                     end if;
                     declare
                        Start : Natural := 0;
                     begin
                        for C in 0 .. Contours - 1 loop
                           declare
                              Stop : constant Natural := Natural'Min (Count - 1, U16 (F, Ends_At + 2 * C));
                              N    : constant Integer := Stop - Start + 1;

                              function At_Index (K : Natural) return Outline_Point is
                                (Apply (T, (Real (Points (Start + K mod N).X), Real (Points (Start + K mod N).Y))));
                              function Is_On (K : Natural) return Boolean is (Points (Start + K mod N).On);

                              First_On : Integer := -1;
                              Begin_P  : Outline_Point;
                              Control  : Outline_Point;
                              Pending  : Boolean := False;

                              procedure Quad (Ctrl, To : Outline_Point) is
                              begin
                                 Emit ((Kind => Quadratic_To, Control_1 => Ctrl, To => To, others => <>));
                              end Quad;
                           begin
                              if N >= 1 and then Stop >= Start then
                                 for K in 0 .. N - 1 loop
                                    if Is_On (K) then
                                       First_On := K;
                                       exit;
                                    end if;
                                 end loop;
                                 if First_On < 0 then
                                    --  All off-curve: start midway between
                                    --  the first two.
                                    Begin_P := ((At_Index (0).X + At_Index (1).X) / 2.0,
                                                (At_Index (0).Y + At_Index (1).Y) / 2.0);
                                    Emit ((Kind => Move_To, To => Begin_P, others => <>));
                                    Control := At_Index (1);
                                    for K in 2 .. N + 1 loop
                                       declare
                                          Q : constant Outline_Point := At_Index (K);
                                       begin
                                          Quad (Control, ((Control.X + Q.X) / 2.0, (Control.Y + Q.Y) / 2.0));
                                          Control := Q;
                                       end;
                                    end loop;
                                 else
                                    Begin_P := At_Index (First_On);
                                    Emit ((Kind => Move_To, To => Begin_P, others => <>));
                                    for J in 1 .. N loop
                                       declare
                                          K : constant Natural := First_On + J;
                                          Q : constant Outline_Point := At_Index (K);
                                       begin
                                          if Is_On (K) then
                                             if Pending then
                                                Quad (Control, Q);
                                                Pending := False;
                                             elsif J < N then
                                                Emit ((Kind => Line_To, To => Q, others => <>));
                                             end if;
                                          elsif Pending then
                                             Quad (Control, ((Control.X + Q.X) / 2.0, (Control.Y + Q.Y) / 2.0));
                                             Control := Q;
                                          else
                                             Control := Q;
                                             Pending := True;
                                          end if;
                                       end;
                                    end loop;
                                    if Pending then
                                       Quad (Control, Begin_P);
                                    end if;
                                 end if;
                                 Emit ((Kind => Close_Path, others => <>));
                              end if;
                              Start := Stop + 1;
                           end;
                           exit when Start >= Count;
                        end loop;
                     end;
                  end;
               end;
            else
               --  A composite: its components, each placed and transformed.
               declare
                  Pos  : Natural := First + 10;
                  More : Boolean := True;
                  Components : Natural := 0;
               begin
                  while More and then Components < 64 loop
                     Components := Components + 1;
                     declare
                        Flags : constant Natural := U16 (F, Pos);
                        Index : constant Natural := U16 (F, Pos + 2);
                        DX, DY : Integer := 0;
                        A, B, C, D : Real := 1.0;
                        Is_XY : constant Boolean := (Flags / 2) mod 2 = 1;

                        function F2Dot14 (At_Offset : Natural) return Real is (Real (I16 (F, At_Offset)) / 16_384.0);
                     begin
                        B := 0.0;
                        C := 0.0;
                        Pos := Pos + 4;
                        if Flags mod 2 = 1 then
                           DX := I16 (F, Pos);
                           DY := I16 (F, Pos + 2);
                           Pos := Pos + 4;
                        else
                           DX := U8 (F, Pos);
                           DY := U8 (F, Pos + 1);
                           if DX >= 128 then
                              DX := DX - 256;
                           end if;
                           if DY >= 128 then
                              DY := DY - 256;
                           end if;
                           Pos := Pos + 2;
                        end if;
                        if not Is_XY then
                           --  Points matched rather than offsets: not placed.
                           DX := 0;
                           DY := 0;
                        end if;
                        if (Flags / 8) mod 2 = 1 then
                           A := F2Dot14 (Pos);
                           D := A;
                           Pos := Pos + 2;
                        elsif (Flags / 64) mod 2 = 1 then
                           A := F2Dot14 (Pos);
                           D := F2Dot14 (Pos + 2);
                           Pos := Pos + 4;
                        elsif (Flags / 128) mod 2 = 1 then
                           A := F2Dot14 (Pos);
                           B := F2Dot14 (Pos + 2);
                           C := F2Dot14 (Pos + 4);
                           D := F2Dot14 (Pos + 6);
                           Pos := Pos + 8;
                        end if;
                        Glyph_Outline (Index, T * (A, B, C, D, Real (DX), Real (DY)), Depth + 1);
                        More := (Flags / 32) mod 2 = 1;
                     end;
                  end loop;
                  if More then
                     Fail (Outline_Limit_Exceeded);   --  more than 64 components
                  elsif Pos > Last then
                     Fail (Outline_Malformed);
                  end if;
               end;
            end if;
         end;
      end Glyph_Outline;
   begin
      Glyph_Outline (Glyph, M, 0);
   end TrueType_Outline;

   procedure Glyph_Outline
     (F           : Font;
      Glyph_Index : Natural;
      Budget      : in out Natural;
      Emit        : not null access procedure (Segment : Outline_Segment);
      Transform   : Outline_Matrix := Outline_Identity)
   is
      Ignored : Outline_Status;
   begin
      Glyph_Outline (F, Glyph_Index, Budget, Emit, Ignored, Transform);
   exception
      when others =>
         null;   --  this variant never raised, not even for an exception of Emit
   end Glyph_Outline;

   --  Raised through the outline readers to stop them when Emit raised.
   Emit_Raised : exception;

   procedure Glyph_Outline
     (F           : Font;
      Glyph_Index : Natural;
      Budget      : in out Natural;
      Emit        : not null access procedure (Segment : Outline_Segment);
      Status      : out Outline_Status;
      Transform   : Outline_Matrix := Outline_Identity) is
   begin
      Glyph_Outline (F, Glyph_Index, Budget, Emit, Status, Default_Charstring_Bounds, Transform);
   end Glyph_Outline;

   procedure Glyph_Outline
     (F           : Font;
      Glyph_Index : Natural;
      Budget      : in out Natural;
      Emit        : not null access procedure (Segment : Outline_Segment);
      Status      : out Outline_Status;
      Bounds      : Charstring_Bounds;
      Transform   : Outline_Matrix := Outline_Identity)
   is
      Caller_Error : Ada.Exceptions.Exception_Occurrence;
      Raised       : Boolean := False;

      --  Emit, with an exception of the caller's kept to re-raise once the
      --  readers have stopped.
      procedure Forward (Segment : Outline_Segment) is
      begin
         if not Raised then
            Emit (Segment);
         end if;
      exception
         when E : others =>
            Ada.Exceptions.Save_Occurrence (Caller_Error, E);
            Raised := True;
            raise Emit_Raised;
      end Forward;
   begin
      Status := Outline_Complete;
      if not F.Is_Loaded then
         Status := Outline_No_Such_Glyph;
         return;
      end if;
      begin
         case F.Outline_Kind is
            when CFF_Outlines | CFF2_Outlines =>
               Textrender.Fonts.CFF.Outline (F, Glyph_Index, Transform, Forward'Access, Budget, Status, Bounds);
            when Type1_Outlines =>
               Textrender.Fonts.Type1.Outline (F, Glyph_Index, Transform, Forward'Access, Budget, Status, Bounds);
            when TrueType_Outlines =>
               TrueType_Outline (F, Glyph_Index, Transform, Forward'Access, Budget, Status);
            when No_Outlines =>
               Status := Outline_No_Such_Glyph;
         end case;
      exception
         when others =>
            if Status = Outline_Complete then
               Status := Outline_Malformed;
            end if;
      end;
      if Raised then
         Ada.Exceptions.Reraise_Occurrence (Caller_Error);
      end if;
   end Glyph_Outline;

   --  The most points read for a CFF glyph's bounds.
   Bounds_Budget : constant := 200_000;

   --  A CFF glyph's bounds: those of its points, control points included,
   --  out to whole font units. A glyph that draws nothing has empty bounds.
   function CFF_Glyph_Bounds
     (F           : Font;
      Glyph_Index : Natural) return Glyph_Bounds
   is
      Budget : Natural := Bounds_Budget;
      Any    : Boolean := False;
      X0, Y0 : Long_Float := 0.0;
      X1, Y1 : Long_Float := 0.0;

      procedure Take (P : Outline_Point) is
      begin
         if not Any then
            X0 := P.X;
            X1 := P.X;
            Y0 := P.Y;
            Y1 := P.Y;
            Any := True;
         else
            X0 := Long_Float'Min (X0, P.X);
            X1 := Long_Float'Max (X1, P.X);
            Y0 := Long_Float'Min (Y0, P.Y);
            Y1 := Long_Float'Max (Y1, P.Y);
         end if;
      end Take;

      procedure Each (S : Outline_Segment) is
      begin
         case S.Kind is
            when Move_To | Line_To =>
               Take (S.To);
            when Quadratic_To =>
               Take (S.Control_1);
               Take (S.To);
            when Cubic_To =>
               Take (S.Control_1);
               Take (S.Control_2);
               Take (S.To);
            when Close_Path =>
               null;
         end case;
      end Each;

      Limit : constant Long_Float := 32_000.0;
   begin
      Glyph_Outline (F, Glyph_Index, Budget, Each'Access);
      if not Any then
         return (others => <>);
      end if;
      return (X_Min => Integer (Long_Float'Floor (Long_Float'Max (-Limit, X0))),
              Y_Min => Integer (Long_Float'Floor (Long_Float'Max (-Limit, Y0))),
              X_Max => Integer (Long_Float'Ceiling (Long_Float'Min (Limit, X1))),
              Y_Max => Integer (Long_Float'Ceiling (Long_Float'Min (Limit, Y1))));
   exception
      when others =>
         return (others => <>);
   end CFF_Glyph_Bounds;

   function Find_Table
     (F          : Font;
      A, B, C, D : Character;
      T          : out Table_Info) return Boolean
   is
      Num_Tables   : Natural;
      Record_Off   : Natural;
      Table_Offset : Natural;
      Table_Length : Natural;
   begin
      T := (Found => False, Offset => 0, Length => 0);

      if not Has_Bytes (F, F.Sfnt_Base, 12) then
         return False;
      end if;

      Num_Tables := U16 (F, F.Sfnt_Base + 4);

      if not Has_Bytes (F, F.Sfnt_Base + 12, Num_Tables * 16) then
         return False;
      end if;

      for I in 0 .. Num_Tables - 1 loop
         Record_Off := F.Sfnt_Base + 12 + I * 16;

         if Tag_Matches (F, Record_Off, A, B, C, D) then
            Table_Offset := U32 (F, Record_Off + 8);
            Table_Length := U32 (F, Record_Off + 12);

            if not Has_Bytes (F, Table_Offset, Table_Length) then
               return False;
            end if;

            T :=
              (Found  => True,
               Offset => Table_Offset,
               Length => Table_Length);

            return True;
         end if;
      end loop;

      return False;
   end Find_Table;

   function Glyph_Offset
     (F           : Font;
      Glyph_Index : Natural) return Natural
   is
   begin
      if F.Index_To_Loc_Format_V = 0 then
         return F.Glyf_Table.Offset
           + U16 (F, F.Loca_Table.Offset + Glyph_Index * 2) * 2;
      else
         return F.Glyf_Table.Offset
           + U32 (F, F.Loca_Table.Offset + Glyph_Index * 4);
      end if;
   end Glyph_Offset;

   function Glyph_Data_Range
     (F           : Font;
      Glyph_Index : Natural;
      First       : out Natural;
      Last        : out Natural) return Boolean
   is
   begin
      First := 0;
      Last  := 0;

      --  A CFF font has no glyf data.
      if Glyph_Index >= F.Num_Glyphs_V or else F.Outline_Kind in CFF_Outlines | CFF2_Outlines | Type1_Outlines then
         return False;
      end if;

      First := Glyph_Offset (F, Glyph_Index);
      Last  := Glyph_Offset (F, Glyph_Index + 1);

      return True;
   end Glyph_Data_Range;

   function Metric_Glyph_Index
     (F           : Font;
      Glyph_Index : Natural;
      Depth       : Natural := 0) return Natural
   is
      G0 : Natural;
      G1 : Natural;

      Number_Of_Contours : Integer;

      Off             : Natural;
      Flags           : Natural;
      Component_Glyph : Natural;

      Args_Are_Words  : Boolean;
      More_Components : Boolean;

      Has_Scale    : Boolean;
      Has_XY_Scale : Boolean;
      Has_2x2      : Boolean;
   begin
      if Depth > Max_Composite_Depth or else F.Outline_Kind in CFF_Outlines | CFF2_Outlines | Type1_Outlines then
         return Glyph_Index;
      end if;

      if Glyph_Index >= F.Num_Glyphs_V then
         return Glyph_Index;
      end if;

      G0 := Glyph_Offset (F, Glyph_Index);
      G1 := Glyph_Offset (F, Glyph_Index + 1);

      if G1 <= G0 then
         return Glyph_Index;
      end if;

      if not Has_Bytes (F, G0, 10) then
         return Glyph_Index;
      end if;

      Number_Of_Contours := I16 (F, G0);

      --  Simple glyph: own metrics.
      if Number_Of_Contours >= 0 then
         return Glyph_Index;
      end if;

      --  Composite glyph.
      Off := G0 + 10;

      loop
         if not Has_Bytes (F, Off, 4) then
            return Glyph_Index;
         end if;

         Flags           := U16 (F, Off);
         Component_Glyph := U16 (F, Off + 2);
         Off := Off + 4;

         if Bit_Set (Flags, 16#0200#) then
            return Metric_Glyph_Index
              (F           => F,
               Glyph_Index => Component_Glyph,
               Depth       => Depth + 1);
         end if;

         Args_Are_Words  := Bit_Set (Flags, 16#0001#);
         More_Components := Bit_Set (Flags, 16#0020#);

         Has_Scale    := Bit_Set (Flags, 16#0008#);
         Has_XY_Scale := Bit_Set (Flags, 16#0040#);
         Has_2x2      := Bit_Set (Flags, 16#0080#);

         if Args_Are_Words then
            Off := Off + 4;
         else
            Off := Off + 2;
         end if;

         if Has_Scale then
            Off := Off + 2;
         elsif Has_XY_Scale then
            Off := Off + 4;
         elsif Has_2x2 then
            Off := Off + 8;
         end if;

         exit when not More_Components;
      end loop;

      return Glyph_Index;
   end Metric_Glyph_Index;
   function Read_Glyph_Bounds
     (F           : Font;
      Glyph_Index : Natural;
      B           : out Glyph_Bounds) return Boolean
   is
      G0 : Natural;
      G1 : Natural;
   begin
      B := (others => <>);

      if Glyph_Index >= F.Num_Glyphs_V then
         return False;
      end if;

      if F.Outline_Kind in CFF_Outlines | CFF2_Outlines | Type1_Outlines then
         B := CFF_Glyph_Bounds (F, Glyph_Index);
         return True;
      end if;

      G0 := Glyph_Offset (F, Glyph_Index);
      G1 := Glyph_Offset (F, Glyph_Index + 1);

      if G1 < G0 then
         return False;
      elsif G1 = G0 then
         return True;
      end if;

      if G0 < F.Glyf_Table.Offset
        or else G1 > F.Glyf_Table.Offset + F.Glyf_Table.Length
        or else not Has_Bytes (F, G0, 10)
      then
         return False;
      end if;

      B.X_Min := I16 (F, G0 + 2);
      B.Y_Min := I16 (F, G0 + 4);
      B.X_Max := I16 (F, G0 + 6);
      B.Y_Max := I16 (F, G0 + 8);

      return True;
   end Read_Glyph_Bounds;

   function Read_Advance_X
     (F           : Font;
      Glyph_Index : Natural) return Natural
   is
      Metric_Off : Natural;
      Last_Off   : Natural;
   begin
      if F.Number_Of_HMetrics_V = 0 then
         return 0;   --  no hmtx: a bare CFF font
      elsif Glyph_Index < F.Number_Of_HMetrics_V then
         Metric_Off := F.Hmtx_Table.Offset + Glyph_Index * 4;
         return U16 (F, Metric_Off);
      else
         Last_Off := F.Hmtx_Table.Offset + (F.Number_Of_HMetrics_V - 1) * 4;
         return U16 (F, Last_Off);
      end if;
   end Read_Advance_X;

   function Read_Left_Side_Bearing
     (F           : Font;
      Glyph_Index : Natural) return Integer
   is
      Metric_Off : Natural;
      Lsb_Off    : Natural;
   begin
      if F.Number_Of_HMetrics_V = 0 then
         return 0;   --  no hmtx: a bare CFF font
      elsif Glyph_Index < F.Number_Of_HMetrics_V then
         Metric_Off := F.Hmtx_Table.Offset + Glyph_Index * 4;
         return I16 (F, Metric_Off + 2);
      else
         Lsb_Off :=
           F.Hmtx_Table.Offset
           + F.Number_Of_HMetrics_V * 4
           + (Glyph_Index - F.Number_Of_HMetrics_V) * 2;

         return I16 (F, Lsb_Off);
      end if;
   end Read_Left_Side_Bearing;

   function Lookup_Cmap_Format_0
     (F     : Font;
      Table : Natural;
      C     : Codepoint;
      Glyph : out Natural) return Boolean
   is
      Code : constant Natural := C;
   begin
      Glyph := 0;

      if Code > 255 then
         return False;
      end if;

      --  format(2), length(2), language(2), glyphIdArray(256)
      if not Has_Bytes (F, Table, 262) then
         return False;
      end if;

      Glyph := Byte_At (F, Table + 6 + Code);

      return Glyph /= 0;
   end Lookup_Cmap_Format_0;

   function Lookup_Cmap_Format_4
     (F     : Font;
      Table : Natural;
      C     : Codepoint;
      Glyph : out Natural) return Boolean
   is
      Seg_Count       : Natural;
      End_Count_Off   : Natural;
      Start_Count_Off : Natural;
      Id_Delta_Off    : Natural;
      Id_Range_Off    : Natural;

      Code : constant Natural := C;
      End_Code   : Natural;
      Start_Code : Natural;
      D          : Integer;
      Range_Off  : Natural;
      Glyph_Off  : Natural;
      G          : Natural;
   begin
      Glyph := 0;

      if Code > 16#FFFF# then
         return False;
      end if;

      if not Has_Bytes (F, Table, 16) then
         return False;
      end if;

      Seg_Count := U16 (F, Table + 6) / 2;

      End_Count_Off   := Table + 14;
      Start_Count_Off := End_Count_Off + Seg_Count * 2 + 2;
      Id_Delta_Off    := Start_Count_Off + Seg_Count * 2;
      Id_Range_Off    := Id_Delta_Off + Seg_Count * 2;

      if not Has_Bytes (F, Id_Range_Off, Seg_Count * 2) then
         return False;
      end if;

      if Seg_Count = 0 then
         return False;
      end if;

      declare
         Lo : Integer := 0;
         Hi : Integer := Seg_Count - 1;
         I  : Natural;
      begin
         --  endCode[] is sorted ascending (the final segment ends at 0xFFFF), so
         --  binary-search for the first segment whose endCode >= Code instead of
         --  scanning every segment; then confirm Code is within its startCode.
         while Lo < Hi loop
            declare
               Mid : constant Integer := Lo + (Hi - Lo) / 2;
            begin
               if U16 (F, End_Count_Off + Mid * 2) >= Code then
                  Hi := Mid;
               else
                  Lo := Mid + 1;
               end if;
            end;
         end loop;

         I          := Natural (Lo);
         End_Code   := U16 (F, End_Count_Off + I * 2);
         Start_Code := U16 (F, Start_Count_Off + I * 2);

         if Code >= Start_Code and then Code <= End_Code then
            D         := I16 (F, Id_Delta_Off + I * 2);
            Range_Off := U16 (F, Id_Range_Off + I * 2);

            if Range_Off = 0 then
               G := Natural ((Integer (Code) + D) mod 65536);
            else
               Glyph_Off :=
                 Id_Range_Off
                 + I * 2
                 + Range_Off
                 + (Code - Start_Code) * 2;

               if not Has_Bytes (F, Glyph_Off, 2) then
                  return False;
               end if;

               G := U16 (F, Glyph_Off);

               if G /= 0 then
                  G := Natural ((Integer (G) + D) mod 65536);
               end if;
            end if;

            Glyph := G;
            return G /= 0;
         end if;
      end;

      return False;
   end Lookup_Cmap_Format_4;

      function Lookup_Cmap_Format_6
     (F     : Font;
      Table : Natural;
      C     : Codepoint;
      Glyph : out Natural) return Boolean
      is
         Code : constant Natural := C;
         First_Code  : Natural;
         Entry_Count : Natural;
         Index       : Natural;
      begin
         Glyph := 0;

         --  format(2), length(2), language(2), firstCode(2), entryCount(2)
         if not Has_Bytes (F, Table, 10) then
            return False;
         end if;

         First_Code  := U16 (F, Table + 6);
         Entry_Count := U16 (F, Table + 8);

         if Code < First_Code
           or else Code >= First_Code + Entry_Count
         then
            return False;
         end if;

         if not Has_Bytes (F, Table + 10, Entry_Count * 2) then
            return False;
         end if;

         Index := Code - First_Code;

         Glyph := U16 (F, Table + 10 + Index * 2);

         return Glyph /= 0;
      end Lookup_Cmap_Format_6;

   function Lookup_Cmap_Format_12
     (F     : Font;
      Table : Natural;
      C     : Codepoint;
      Glyph : out Natural) return Boolean
   is
      Groups     : Natural;
      Group_Off  : Natural;
      Start_Char : Natural;
      End_Char   : Natural;
      Start_Gid  : Natural;
      Code : constant Natural := C;
   begin
      Glyph := 0;

      if not Has_Bytes (F, Table, 16) then
         return False;
      end if;

      Groups := U32 (F, Table + 12);

      if not Has_Bytes (F, Table + 16, Groups * 12) then
         return False;
      end if;

      if Groups = 0 then
         return False;
      end if;

      declare
         Lo : Integer := 0;
         Hi : Integer := Groups - 1;
      begin
         --  Groups are sorted by startCharCode (ascending, non-overlapping), so
         --  endCharCode is ascending too: binary-search for the first group whose
         --  endCharCode >= Code, then confirm Code is at or above its startCode.
         while Lo < Hi loop
            declare
               Mid : constant Integer := Lo + (Hi - Lo) / 2;
            begin
               if U32 (F, Table + 16 + Mid * 12 + 4) >= Code then
                  Hi := Mid;
               else
                  Lo := Mid + 1;
               end if;
            end;
         end loop;

         Group_Off  := Table + 16 + Natural (Lo) * 12;
         Start_Char := U32 (F, Group_Off);
         End_Char   := U32 (F, Group_Off + 4);
         Start_Gid  := U32 (F, Group_Off + 8);

         if Code >= Start_Char and then Code <= End_Char then
            Glyph := Start_Gid + (Code - Start_Char);
            return Glyph /= 0;
         end if;
      end;

      return False;
   end Lookup_Cmap_Format_12;

   function Lookup_Glyph_Index
     (F     : Font;
      C     : Codepoint;
      Glyph : out Natural) return Boolean
   is
      Num_Subtables : Natural;
      Rec_Off       : Natural;
      Platform_ID   : Natural;
      Encoding_ID   : Natural;
      Sub_Offset    : Natural;
      Subtable      : Natural;
      Format        : Natural;

      Best_0  : Natural := 0;
      Best_4  : Natural := 0;
      Best_6  : Natural := 0;
      Best_12 : Natural := 0;
      Have_0  : Boolean := False;
      Have_4  : Boolean := False;
      Have_6  : Boolean := False;
      Have_12 : Boolean := False;

      --  A symbol font's map (Windows platform, symbol encoding), tried
      --  last: it maps its characters where a symbol font puts them, at
      --  U+F000 and up, so a character below 256 is tried there too.
      Symbol        : Natural := 0;
      Symbol_Format : Natural := 0;
      Have_Symbol   : Boolean := False;

      function Lookup_Symbol (Code : Codepoint) return Boolean is
        (case Symbol_Format is
            when 0 => Lookup_Cmap_Format_0 (F, Symbol, Code, Glyph),
            when 4 => Lookup_Cmap_Format_4 (F, Symbol, Code, Glyph),
            when 6 => Lookup_Cmap_Format_6 (F, Symbol, Code, Glyph),
            when 12 => Lookup_Cmap_Format_12 (F, Symbol, Code, Glyph),
            when others => False);
   begin
      Glyph := 0;

      if not F.Cmap_Table.Found or else not Has_Bytes (F, F.Cmap_Table.Offset, 4) then
         return False;
      end if;

      Num_Subtables := U16 (F, F.Cmap_Table.Offset + 2);

      if not Has_Bytes (F, F.Cmap_Table.Offset + 4, Num_Subtables * 8) then
         return False;
      end if;

      for I in 0 .. Num_Subtables - 1 loop
         Rec_Off     := F.Cmap_Table.Offset + 4 + I * 8;
         Platform_ID := U16 (F, Rec_Off);
         Encoding_ID := U16 (F, Rec_Off + 2);
         Sub_Offset  := U32 (F, Rec_Off + 4);
         Subtable    := F.Cmap_Table.Offset + Sub_Offset;

         if Has_Bytes (F, Subtable, 2) then
            Format := U16 (F, Subtable);

            if Format = 12
              and then
                ((Platform_ID = 3 and then Encoding_ID = 10)
                 or else Platform_ID = 0)
            then
               Best_12 := Subtable;
               Have_12 := True;

            elsif Format = 4
              and then
                ((Platform_ID = 3 and then Encoding_ID = 1)
                 or else Platform_ID = 0)
            then
               Best_4 := Subtable;
               Have_4 := True;

            elsif Format = 6 then
               Best_6 := Subtable;
               Have_6 := True;

            elsif Format = 0 then
               Best_0 := Subtable;
               Have_0 := True;
            end if;

            if Platform_ID = 3 and then Encoding_ID = 0 and then Format in 0 | 4 | 6 | 12 then
               Symbol := Subtable;
               Symbol_Format := Format;
               Have_Symbol := True;
            end if;
         end if;
      end loop;

      if Have_12 and then Lookup_Cmap_Format_12 (F, Best_12, C, Glyph) then
         return True;
      end if;

      if Have_4 and then Lookup_Cmap_Format_4 (F, Best_4, C, Glyph) then
         return True;
      end if;

      if Have_6 and then Lookup_Cmap_Format_6 (F, Best_6, C, Glyph) then
         return True;
      end if;

      if Have_0 and then Lookup_Cmap_Format_0 (F, Best_0, C, Glyph) then
         return True;
      end if;

      if Have_Symbol
        and then (Lookup_Symbol (C) or else (C < 256 and then Lookup_Symbol (C + 16#F000#)))
      then
         return True;
      end if;

      return False;
   end Lookup_Glyph_Index;

   function Has_Glyph
     (F : Font;
      C : Codepoint) return Boolean
   is
      Glyph_Index : Natural;
   begin
      if not F.Is_Loaded then
         return False;
      end if;

      return Lookup_Glyph_Index (F, C, Glyph_Index);
   end Has_Glyph;

   --  How far right of its origin the outline of G begins, whose metrics are
   --  those of the glyph Metrics_Index: G itself, or the component a composite
   --  takes them from. The component says where the origin is, not where the
   --  whole begins, which may be left of the component: a circumflex wider
   --  than its i, a vowel sign whose stroke reaches over the letter before.
   function Left_Edge
     (F             : Font;
      Metrics_Index : Natural;
      G             : Glyph_Info) return Integer
   is
      Bearing   : constant Integer := Read_Left_Side_Bearing (F, Metrics_Index);
      Component : Glyph_Bounds;
   begin
      if Metrics_Index = G.Glyph_Index
        or else not Read_Glyph_Bounds (F, Metrics_Index, Component)
      then
         return Bearing;
      end if;
      return G.Bounds.X_Min - (Component.X_Min - Bearing);
   end Left_Edge;

   function Lookup_Glyph
     (F : Font;
      C : Codepoint;
      G : out Glyph_Info) return Glyph_Lookup_Result
   is
      Glyph_Index : Natural;
      Bounds      : Glyph_Bounds;
      Result      : Glyph_Lookup_Result := Glyph_Found;
   begin
      G := (others => <>);

      if not F.Is_Loaded then
         return Glyph_Not_Found;
      end if;

      if not Lookup_Glyph_Index (F, C, Glyph_Index) then
         Result := Glyph_Used_Fallback;

         if not Lookup_Glyph_Index (F, 16#FFFD#, Glyph_Index)
           and then not Lookup_Glyph_Index (F, Character'Pos ('?'), Glyph_Index)
         then
            Glyph_Index := 0;
         end if;
      end if;

      if Glyph_Index >= F.Num_Glyphs_V then
         return Glyph_Not_Found;
      end if;

      if not Read_Glyph_Bounds (F, Glyph_Index, Bounds) then
         return Glyph_Not_Found;
      end if;

      declare
         Metrics_Index : constant Natural :=
           Metric_Glyph_Index
             (F           => F,
              Glyph_Index => Glyph_Index);
      begin
         G.Glyph_Index       := Glyph_Index;
         G.Bounds            := Bounds;
         G.Advance_X         := Read_Advance_X (F, Metrics_Index);
         G.Left_Side_Bearing := Left_Edge (F, Metrics_Index, G);
      end;
      G.Is_Empty          :=
        Bounds.X_Max <= Bounds.X_Min or else Bounds.Y_Max <= Bounds.Y_Min;
      G.Used_Fallback     := Result = Glyph_Used_Fallback;

      return Result;
   end Lookup_Glyph;

   function Lookup_Glyph_By_Index
     (F           : Font;
      Glyph_Index : Natural;
      G           : out Glyph_Info) return Glyph_Lookup_Result
   is
      Bounds : Glyph_Bounds;
   begin
      G := (others => <>);

      if not F.Is_Loaded or else Glyph_Index >= F.Num_Glyphs_V then
         return Glyph_Not_Found;
      end if;

      if not Read_Glyph_Bounds (F, Glyph_Index, Bounds) then
         return Glyph_Not_Found;
      end if;

      declare
         Metrics_Index : constant Natural :=
           Metric_Glyph_Index
             (F           => F,
              Glyph_Index => Glyph_Index);
      begin
         G.Glyph_Index       := Glyph_Index;
         G.Bounds            := Bounds;
         G.Advance_X         := Read_Advance_X (F, Metrics_Index);
         G.Left_Side_Bearing := Left_Edge (F, Metrics_Index, G);
      end;

      G.Is_Empty :=
        Bounds.X_Max <= Bounds.X_Min or else Bounds.Y_Max <= Bounds.Y_Min;
      G.Used_Fallback := False;

      return Glyph_Found;
   end Lookup_Glyph_By_Index;

   function Glyph_Index_Of
     (F           : Font;
      C           : Codepoint;
      Glyph_Index : out Natural)
      return Boolean is
   begin
      Glyph_Index := 0;
      return F.Is_Loaded and then Lookup_Glyph_Index (F, C, Glyph_Index);
   end Glyph_Index_Of;

   function Has_Colour_Bitmaps (F : Font) return Boolean is
   begin
      return (F.Cblc_Table.Found and then F.Cbdt_Table.Found)
        or else F.Sbix_Table.Found;
   end Has_Colour_Bitmaps;

   function Has_Colour_Layers (F : Font) return Boolean is
   begin
      --  Both tables are needed: layers without a palette have no colours, and
      --  the outlines they name have to be rasterizable.
      return F.Colr_Table.Found
        and then F.Cpal_Table.Found
        and then F.Loca_Table.Found
        and then F.Glyf_Table.Found;
   end Has_Colour_Layers;

   --  COLR v0: a header, then baseGlyphRecords sorted by glyph id, each naming a
   --  run of layerRecords. Found by binary search, as the sort invites.
   procedure Find_Colour_Base
     (F           : Font;
      Glyph_Index : Natural;
      Found       : out Boolean;
      First_Layer : out Natural;
      Count       : out Natural);

   procedure Find_Colour_Base
     (F           : Font;
      Glyph_Index : Natural;
      Found       : out Boolean;
      First_Layer : out Natural;
      Count       : out Natural)
   is
      Base : constant Natural := F.Colr_Table.Offset;
      Num_Base    : Natural;
      Base_Offset : Natural;
      Low, High   : Integer;
   begin
      Found := False;
      First_Layer := 0;
      Count := 0;

      if not Has_Colour_Layers (F) or else not Has_Bytes (F, Base, 14) then
         return;
      end if;

      --  Version 0 is the layer model. Version 1 adds gradients and its own
      --  records; its v0 part is still readable, so it is not refused here.
      Num_Base := U16 (F, Base + 2);
      Base_Offset := Base + U32 (F, Base + 4);

      Low := 0;
      High := Num_Base - 1;

      while Low <= High loop
         declare
            Middle : constant Natural := Natural ((Low + High) / 2);
            At_Rec : constant Natural := Base_Offset + Middle * 6;
            Gid    : Natural;
         begin
            exit when not Has_Bytes (F, At_Rec, 6);

            Gid := U16 (F, At_Rec);

            if Gid = Glyph_Index then
               First_Layer := U16 (F, At_Rec + 2);
               Count := U16 (F, At_Rec + 4);
               Found := Count > 0;
               return;
            elsif Gid < Glyph_Index then
               Low := Middle + 1;
            else
               High := Middle - 1;
            end if;
         end;
      end loop;
   end Find_Colour_Base;

   function Colour_Layer_Count
     (F           : Font;
      Glyph_Index : Natural)
      return Natural
   is
      Found : Boolean;
      First : Natural;
      Count : Natural;
   begin
      Find_Colour_Base (F, Glyph_Index, Found, First, Count);
      return (if Found then Count else 0);
   exception
      when others =>
         return 0;
   end Colour_Layer_Count;

   function Colour_Layer_At
     (F           : Font;
      Glyph_Index : Natural;
      Layer       : Natural)
      return Colour_Layer
   is
      Result : Colour_Layer;
      Found  : Boolean;
      First  : Natural;
      Count  : Natural;
   begin
      Find_Colour_Base (F, Glyph_Index, Found, First, Count);

      if not Found or else Layer >= Count then
         return Result;
      end if;

      declare
         Colr        : constant Natural := F.Colr_Table.Offset;
         Layer_Base  : constant Natural := Colr + U32 (F, Colr + 8);
         At_Layer    : constant Natural := Layer_Base + (First + Layer) * 4;
         Palette_Idx : Natural;
      begin
         if not Has_Bytes (F, At_Layer, 4) then
            return Result;
         end if;

         Result.Glyph_Index := U16 (F, At_Layer);
         Palette_Idx := U16 (F, At_Layer + 2);

         --  0xFFFF means "the text colour", which this crate does not know here.
         --  Left at opaque black; a caller wanting its own colour can tint it.
         if Palette_Idx = 16#FFFF# then
            return Result;
         end if;

         declare
            Cpal        : constant Natural := F.Cpal_Table.Offset;
            Num_Entries : Natural;
            Records_Off : Natural;
            At_Colour   : Natural;
         begin
            if not Has_Bytes (F, Cpal, 12) then
               return Result;
            end if;

            Num_Entries := U16 (F, Cpal + 2);
            Records_Off := Cpal + U32 (F, Cpal + 8);

            if Palette_Idx >= Num_Entries then
               return Result;
            end if;

            At_Colour := Records_Off + Palette_Idx * 4;

            if not Has_Bytes (F, At_Colour, 4) then
               return Result;
            end if;

            --  CPAL stores colour records blue first, not red.
            Result.Blue  := Byte_At (F, At_Colour);
            Result.Green := Byte_At (F, At_Colour + 1);
            Result.Red   := Byte_At (F, At_Colour + 2);
            Result.Alpha := Byte_At (F, At_Colour + 3);
         end;
      end;

      return Result;
   exception
      when others =>
         return Colour_Layer'(others => <>);
   end Colour_Layer_At;

   function Colr_Version (F : Font) return Natural is
     (if F.Colr_Table.Found and then Has_Bytes (F, F.Colr_Table.Offset, 2)
      then U16 (F, F.Colr_Table.Offset)
      else 0);

   function Has_Colour_Paints (F : Font) return Boolean is
   begin
      return F.Colr_Table.Found
        and then F.Cpal_Table.Found
        and then F.Loca_Table.Found
        and then F.Glyf_Table.Found
        and then Colr_Version (F) >= 1
        and then Has_Bytes (F, F.Colr_Table.Offset, 34);
   end Has_Colour_Paints;

   --  A 24-bit offset, which is what the paint tables use for their children.
   function U24 (F : Font; Offset : Natural) return Natural is
     (Byte_At (F, Offset) * 16#10000#
      + Byte_At (F, Offset + 1) * 16#100#
      + Byte_At (F, Offset + 2));

   --  F2Dot14: a signed fixed-point fraction, used for scales and stop offsets.
   function F2Dot14 (F : Font; Offset : Natural) return Float is
     (Float (I16 (F, Offset)) / 16384.0);

   --  F16Dot16, used by the affine transform entries.
   function F16Dot16 (F : Font; Offset : Natural) return Float is
      --  Read as two halves rather than through U32: a negative value has its
      --  top bit set, and U32 answers a Natural, which cannot hold that.
      High  : constant Natural := U16 (F, Offset);
      Low   : constant Natural := U16 (F, Offset + 2);
      Whole : constant Float :=
        (if High >= 16#8000# then Float (High) - 65536.0 else Float (High));
   begin
      return Whole + Float (Low) / 65536.0;
   end F16Dot16;

   --  The colour a palette entry holds, with the paint's own alpha folded in.
   procedure Palette_Colour
     (F       : Font;
      Index   : Natural;
      Opacity : Float;
      Red     : out Natural;
      Green   : out Natural;
      Blue    : out Natural;
      Alpha   : out Natural);

   procedure Palette_Colour
     (F       : Font;
      Index   : Natural;
      Opacity : Float;
      Red     : out Natural;
      Green   : out Natural;
      Blue    : out Natural;
      Alpha   : out Natural)
   is
      Cpal        : constant Natural := F.Cpal_Table.Offset;
      Num_Entries : Natural;
      Records_Off : Natural;
      At_Colour   : Natural;
      Scale       : constant Float := Float'Max (0.0, Float'Min (1.0, Opacity));
   begin
      --  Opaque black is the fallback, and also what 0xFFFF (the text colour)
      --  resolves to here: this layer does not know the caller's ink.
      Red := 0;
      Green := 0;
      Blue := 0;
      Alpha := Natural (255.0 * Scale);

      if Index = 16#FFFF# or else not Has_Bytes (F, Cpal, 12) then
         return;
      end if;

      Num_Entries := U16 (F, Cpal + 2);
      Records_Off := Cpal + U32 (F, Cpal + 8);

      if Index >= Num_Entries then
         return;
      end if;

      At_Colour := Records_Off + Index * 4;

      if not Has_Bytes (F, At_Colour, 4) then
         return;
      end if;

      --  CPAL records are blue first.
      Blue  := Byte_At (F, At_Colour);
      Green := Byte_At (F, At_Colour + 1);
      Red   := Byte_At (F, At_Colour + 2);
      Alpha := Natural (Float (Byte_At (F, At_Colour + 3)) * Scale);
   end Palette_Colour;

   --  A ColorLine: an extend mode, then a run of stops.
   --
   --  Only the pad extend is honoured, which is every gradient in the fonts this
   --  was built against; repeat and reflect fall back to pad rather than being
   --  refused, so such a gradient is flat at its ends instead of absent.
   procedure Read_Colour_Line
     (F      : Font;
      Offset : Natural;
      Fill   : in out Paint_Fill);

   procedure Read_Colour_Line
     (F      : Font;
      Offset : Natural;
      Fill   : in out Paint_Fill)
   is
      Count : Natural;
   begin
      Fill.Stop_Count := 0;

      if not Has_Bytes (F, Offset, 3) then
         return;
      end if;

      Count := Natural'Min (U16 (F, Offset + 1), Max_Colour_Stops);

      for Index in 1 .. Count loop
         declare
            At_Stop : constant Natural := Offset + 3 + (Index - 1) * 6;
            Stop    : Colour_Stop;
         begin
            exit when not Has_Bytes (F, At_Stop, 6);

            Stop.Position := F2Dot14 (F, At_Stop);
            Palette_Colour
              (F, U16 (F, At_Stop + 2), F2Dot14 (F, At_Stop + 4),
               Stop.Red, Stop.Green, Stop.Blue, Stop.Alpha);

            Fill.Stops (Index) := Stop;
            Fill.Stop_Count := Index;
         end;
      end loop;
   end Read_Colour_Line;

   --  Where a version 1 base glyph's paint tree starts. The records are sorted
   --  by glyph id, so this is a binary search like the version 0 one.
   procedure Find_Base_Paint
     (F           : Font;
      Glyph_Index : Natural;
      Found       : out Boolean;
      Paint       : out Natural);

   procedure Find_Base_Paint
     (F           : Font;
      Glyph_Index : Natural;
      Found       : out Boolean;
      Paint       : out Natural)
   is
      Colr      : constant Natural := F.Colr_Table.Offset;
      Base_List : Natural;
      Num       : Natural;
      Low, High : Integer;
   begin
      Found := False;
      Paint := 0;

      if not Has_Colour_Paints (F) then
         return;
      end if;

      Base_List := Colr + U32 (F, Colr + 14);

      if not Has_Bytes (F, Base_List, 4) then
         return;
      end if;

      Num := U32 (F, Base_List);
      Low := 0;
      High := Num - 1;

      while Low <= High loop
         declare
            Middle : constant Natural := Natural ((Low + High) / 2);
            At_Rec : constant Natural := Base_List + 4 + Middle * 6;
            Gid    : Natural;
         begin
            exit when not Has_Bytes (F, At_Rec, 6);

            Gid := U16 (F, At_Rec);

            if Gid = Glyph_Index then
               Paint := Base_List + U32 (F, At_Rec + 2);
               Found := Has_Bytes (F, Paint, 1);
               return;
            elsif Gid < Glyph_Index then
               Low := Middle + 1;
            else
               High := Middle - 1;
            end if;
         end;
      end loop;
   end Find_Base_Paint;

   function Has_Paint_Graph
     (F           : Font;
      Glyph_Index : Natural)
      return Boolean
   is
      Found : Boolean;
      Paint : Natural;
   begin
      Find_Base_Paint (F, Glyph_Index, Found, Paint);
      return Found;
   exception
      when others =>
         return False;
   end Has_Paint_Graph;

   Max_Paint_Depth : constant := 24;

   function Colour_Draws_For
     (F           : Font;
      Glyph_Index : Natural;
      Draws       : out Colour_Draw_Array;
      Count       : out Natural)
      return Boolean
   is
      Colr       : constant Natural := F.Colr_Table.Offset;
      Layer_List : Natural;
      Total      : Natural := 0;

      --  Walks the tree, carrying the transform in force and the glyph the
      --  nearest enclosing PaintGlyph named. A fill only becomes a draw when
      --  both are known.
      procedure Walk
        (Paint : Natural;
         XX, XY, YX, YY, DX, DY : Float;
         Glyph : Natural;
         Depth : Natural);

      procedure Emit
        (Glyph : Natural;
         XX, XY, YX, YY, DX, DY : Float;
         Fill  : Paint_Fill) is
      begin
         if Total >= Max_Colour_Draws or else Glyph = 0 then
            return;
         end if;

         Total := Total + 1;
         Draws (Total) :=
           (Glyph_Index => Glyph,
            XX => XX, XY => XY, YX => YX, YY => YY, DX => DX, DY => DY,
            Fill => Fill);
      end Emit;

      procedure Walk
        (Paint : Natural;
         XX, XY, YX, YY, DX, DY : Float;
         Glyph : Natural;
         Depth : Natural)
      is
         Format : Natural;

         --  The child at Paint + 1 under the affine (Xx, Yx, Xy, Yy) about
         --  the centre (Cx, Cy), composed with what is in force.
         procedure Walk_Affine (At_Paint : Natural; Xx_A, Yx_A, Xy_A, Yy_A, Cx, Cy : Float) is
            --  About a centre: translate it to the origin, apply, translate back.
            Ex : constant Float := Cx - (Xx_A * Cx + Xy_A * Cy);
            Ey : constant Float := Cy - (Yx_A * Cx + Yy_A * Cy);
         begin
            Walk (At_Paint + U24 (F, At_Paint + 1),
                  XX * Xx_A + XY * Yx_A, XX * Xy_A + XY * Yy_A,
                  YX * Xx_A + YY * Yx_A, YX * Xy_A + YY * Yy_A,
                  DX + XX * Ex + XY * Ey, DY + YX * Ex + YY * Ey,
                  Glyph, Depth + 1);
         end Walk_Affine;
      begin
         if Depth > Max_Paint_Depth
           or else Total >= Max_Colour_Draws
           or else not Has_Bytes (F, Paint, 1)
         then
            return;
         end if;

         Format := Byte_At (F, Paint);

         case Format is
            when 1 =>
               --  PaintColrLayers: a run of paints in the layer list.
               declare
                  Num   : constant Natural := Byte_At (F, Paint + 1);
                  First : constant Natural := U32 (F, Paint + 2);
               begin
                  for Index in 0 .. Num - 1 loop
                     exit when Total >= Max_Colour_Draws;
                     exit when not Has_Bytes (F, Layer_List + 4 + (First + Index) * 4, 4);
                     Walk (Layer_List + U32 (F, Layer_List + 4 + (First + Index) * 4),
                           XX, XY, YX, YY, DX, DY, Glyph, Depth + 1);
                  end loop;
               end;

            when 2 | 3 =>
               --  PaintSolid, and its variable form read as its default.
               declare
                  Fill : Paint_Fill;
               begin
                  Palette_Colour
                    (F, U16 (F, Paint + 1), F2Dot14 (F, Paint + 3),
                     Fill.Red, Fill.Green, Fill.Blue, Fill.Alpha);
                  Emit (Glyph, XX, XY, YX, YY, DX, DY, Fill);
               end;

            when 4 | 5 =>
               declare
                  Fill : Paint_Fill;
               begin
                  Fill.Kind := Linear_Gradient;
                  Read_Colour_Line (F, Paint + U24 (F, Paint + 1), Fill);
                  Fill.X0 := Float (I16 (F, Paint + 4));
                  Fill.Y0 := Float (I16 (F, Paint + 6));
                  Fill.X1 := Float (I16 (F, Paint + 8));
                  Fill.Y1 := Float (I16 (F, Paint + 10));
                  Fill.X2 := Float (I16 (F, Paint + 12));
                  Fill.Y2 := Float (I16 (F, Paint + 14));
                  Emit (Glyph, XX, XY, YX, YY, DX, DY, Fill);
               end;

            when 6 | 7 =>
               declare
                  Fill : Paint_Fill;
               begin
                  Fill.Kind := Radial_Gradient;
                  Read_Colour_Line (F, Paint + U24 (F, Paint + 1), Fill);
                  Fill.X0 := Float (I16 (F, Paint + 4));
                  Fill.Y0 := Float (I16 (F, Paint + 6));
                  Fill.Radius_0 := Float (U16 (F, Paint + 8));
                  Fill.X1 := Float (I16 (F, Paint + 10));
                  Fill.Y1 := Float (I16 (F, Paint + 12));
                  Fill.Radius_1 := Float (U16 (F, Paint + 14));
                  Emit (Glyph, XX, XY, YX, YY, DX, DY, Fill);
               end;

            when 10 =>
               --  PaintGlyph: names the outline its child paint fills.
               Walk (Paint + U24 (F, Paint + 1),
                     XX, XY, YX, YY, DX, DY, U16 (F, Paint + 4), Depth + 1);

            when 11 =>
               --  PaintColrGlyph: another base glyph's paint, reused.
               declare
                  Other : constant Natural := U16 (F, Paint + 1);
                  Found : Boolean;
                  At_Paint : Natural;
               begin
                  Find_Base_Paint (F, Other, Found, At_Paint);

                  if Found then
                     Walk (At_Paint, XX, XY, YX, YY, DX, DY, Glyph, Depth + 1);
                  end if;
               end;

            when 12 | 13 =>
               --  PaintTransform: an affine, composed with what is in force.
               declare
                  Child : constant Natural := Paint + U24 (F, Paint + 1);
                  At_Aff : constant Natural := Paint + U24 (F, Paint + 4);
                  A : constant Float := F16Dot16 (F, At_Aff);
                  B : constant Float := F16Dot16 (F, At_Aff + 4);
                  C : constant Float := F16Dot16 (F, At_Aff + 8);
                  D : constant Float := F16Dot16 (F, At_Aff + 12);
                  E : constant Float := F16Dot16 (F, At_Aff + 16);
                  G : constant Float := F16Dot16 (F, At_Aff + 20);
               begin
                  Walk (Child,
                        XX * A + XY * B, XX * C + XY * D,
                        YX * A + YY * B, YX * C + YY * D,
                        DX + XX * E + XY * G, DY + YX * E + YY * G,
                        Glyph, Depth + 1);
               end;

            when 14 | 15 =>
               declare
                  Child : constant Natural := Paint + U24 (F, Paint + 1);
                  Tx : constant Float := Float (I16 (F, Paint + 4));
                  Ty : constant Float := Float (I16 (F, Paint + 6));
               begin
                  Walk (Child, XX, XY, YX, YY,
                        DX + XX * Tx + XY * Ty, DY + YX * Tx + YY * Ty,
                        Glyph, Depth + 1);
               end;

            when 16 | 17 =>
               declare
                  Child : constant Natural := Paint + U24 (F, Paint + 1);
                  Sx : constant Float := F2Dot14 (F, Paint + 4);
                  Sy : constant Float := F2Dot14 (F, Paint + 6);
               begin
                  Walk (Child, XX * Sx, XY * Sy, YX * Sx, YY * Sy, DX, DY,
                        Glyph, Depth + 1);
               end;

            when 8 | 9 =>
               --  PaintSweepGradient: a colour line around a centre, from
               --  one angle to another (in half turns, counter-clockwise).
               declare
                  Fill : Paint_Fill;
               begin
                  Fill.Kind := Sweep_Gradient;
                  Read_Colour_Line (F, Paint + U24 (F, Paint + 1), Fill);
                  Fill.X0 := Float (I16 (F, Paint + 4));
                  Fill.Y0 := Float (I16 (F, Paint + 6));
                  Fill.Start_Angle := 180.0 * F2Dot14 (F, Paint + 8);
                  Fill.End_Angle := 180.0 * F2Dot14 (F, Paint + 10);
                  Emit (Glyph, XX, XY, YX, YY, DX, DY, Fill);
               end;

            when 18 | 19 =>
               --  PaintScaleAroundCenter.
               Walk_Affine
                 (Paint, F2Dot14 (F, Paint + 4), 0.0, 0.0, F2Dot14 (F, Paint + 6),
                  Float (I16 (F, Paint + 8)), Float (I16 (F, Paint + 10)));

            when 20 | 21 =>
               --  PaintScaleUniform.
               declare
                  S : constant Float := F2Dot14 (F, Paint + 4);
               begin
                  Walk_Affine (Paint, S, 0.0, 0.0, S, 0.0, 0.0);
               end;

            when 22 | 23 =>
               --  PaintScaleUniformAroundCenter.
               declare
                  S : constant Float := F2Dot14 (F, Paint + 4);
               begin
                  Walk_Affine (Paint, S, 0.0, 0.0, S, Float (I16 (F, Paint + 6)), Float (I16 (F, Paint + 8)));
               end;

            when 24 .. 27 =>
               --  PaintRotate, and around a centre: the angle in half turns,
               --  counter-clockwise.
               declare
                  Angle : constant Float := Ada.Numerics.Pi * F2Dot14 (F, Paint + 4);
                  Cos_A : constant Float := Cos (Angle);
                  Sin_A : constant Float := Sin (Angle);
               begin
                  Walk_Affine
                    (Paint, Cos_A, Sin_A, -Sin_A, Cos_A,
                     (if Format >= 26 then Float (I16 (F, Paint + 6)) else 0.0),
                     (if Format >= 26 then Float (I16 (F, Paint + 8)) else 0.0));
               end;

            when 28 .. 31 =>
               --  PaintSkew, and around a centre: x and y skew angles in half
               --  turns; x' = x - tan (x skew) * y, y' = tan (y skew) * x + y.
               declare
                  X_Skew : constant Float := Ada.Numerics.Pi * F2Dot14 (F, Paint + 4);
                  Y_Skew : constant Float := Ada.Numerics.Pi * F2Dot14 (F, Paint + 6);
               begin
                  Walk_Affine
                    (Paint, 1.0, Tan (Y_Skew), -Tan (X_Skew), 1.0,
                     (if Format >= 30 then Float (I16 (F, Paint + 8)) else 0.0),
                     (if Format >= 30 then Float (I16 (F, Paint + 10)) else 0.0));
               end;

            when 32 =>
               --  PaintComposite. The blend modes are not implemented; both
               --  sides are drawn in order instead, which for the common
               --  source-over case is exactly right and for the clipping modes
               --  shows too much rather than nothing.
               Walk (Paint + U24 (F, Paint + 5), XX, XY, YX, YY, DX, DY, Glyph, Depth + 1);
               Walk (Paint + U24 (F, Paint + 1), XX, XY, YX, YY, DX, DY, Glyph, Depth + 1);

            when others =>
               --  Formats this version does not define: not drawn.
               null;
         end case;
      end Walk;

      Found    : Boolean;
      At_Paint : Natural;
   begin
      Draws := [others => <>];
      Count := 0;

      if not Has_Colour_Paints (F) then
         return False;
      end if;

      Layer_List := Colr + U32 (F, Colr + 18);

      Find_Base_Paint (F, Glyph_Index, Found, At_Paint);

      if not Found then
         return False;
      end if;

      Walk (At_Paint, 1.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0, 0);
      Count := Total;
      return Count > 0;
   exception
      when others =>
         Count := 0;
         return False;
   end Colour_Draws_For;

   function Is_Bitmap_Only (F : Font) return Boolean is
   begin
      return (Has_Colour_Bitmaps (F) or else Has_Coverage_Bitmaps (F))
        and then not (F.Loca_Table.Found and then F.Glyf_Table.Found)
        and then F.Outline_Kind not in CFF_Outlines | CFF2_Outlines | Type1_Outlines;
   end Is_Bitmap_Only;

   --  A signed byte read as Ada sees it: CBDT's small metrics store bearings as
   --  int8, and reading them unsigned puts a glyph 256 pixels the wrong way.
   function I8 (F : Font; Offset : Natural) return Integer is
      Raw : constant Natural := Byte_At (F, Offset);
   begin
      return (if Raw >= 128 then Raw - 256 else Raw);
   end I8;

   --  CBLC: pick a strike, find the index subtable covering the glyph, and read
   --  the image's position out of CBDT.
   --
   --  Only what real fonts use is implemented, deliberately: index formats 1 and
   --  3 (a 32- or 16-bit offset array) and image formats 17, 18 and 19 (small
   --  metrics, big metrics, or metrics inherited from the strike). Noto Color
   --  Emoji is index format 1 with image format 17 throughout. Anything else
   --  answers "no bitmap" rather than guessing at bytes.
   function Cbdt_Bitmap_For
     (F           : Font;
      Glyph_Index : Natural;
      Pixel_Size  : Positive)
      return Colour_Bitmap
   is
      Result     : Colour_Bitmap;
      Cblc       : constant Natural := F.Cblc_Table.Offset;
      Num_Sizes  : Natural;
      Best_Strike : Natural := 0;
      Best_Ppem   : Natural := 0;
      Found_Strike : Boolean := False;
   begin
      if not Has_Bytes (F, Cblc, 8) then
         return Result;
      end if;

      Num_Sizes := U32 (F, Cblc + 4);

      --  Choose the smallest strike that is at least the requested size, and the
      --  largest available when they are all smaller: downscaling a bitmap keeps
      --  more of it than magnifying one.
      for Strike in 0 .. Num_Sizes - 1 loop
         declare
            Base : constant Natural := Cblc + 8 + Strike * 48;
         begin
            exit when not Has_Bytes (F, Base, 48);

            declare
               Ppem : constant Natural := Byte_At (F, Base + 44);
            begin
               if Ppem > 0 then
                  if not Found_Strike then
                     Best_Strike := Strike;
                     Best_Ppem := Ppem;
                     Found_Strike := True;
                  elsif Best_Ppem < Pixel_Size then
                     --  Everything so far is too small; anything larger is better.
                     if Ppem > Best_Ppem then
                        Best_Strike := Strike;
                        Best_Ppem := Ppem;
                     end if;
                  elsif Ppem >= Pixel_Size and then Ppem < Best_Ppem then
                     Best_Strike := Strike;
                     Best_Ppem := Ppem;
                  end if;
               end if;
            end;
         end;
      end loop;

      if not Found_Strike then
         return Result;
      end if;

      declare
         Base       : constant Natural := Cblc + 8 + Best_Strike * 48;
         Array_Off  : constant Natural := U32 (F, Base);
         Num_Tables : constant Natural := U32 (F, Base + 8);
      begin
         for Entry_Index in 0 .. Num_Tables - 1 loop
            declare
               Rec : constant Natural := Cblc + Array_Off + Entry_Index * 8;
            begin
               exit when not Has_Bytes (F, Rec, 8);

               declare
                  First_Glyph : constant Natural := U16 (F, Rec);
                  Last_Glyph  : constant Natural := U16 (F, Rec + 2);
                  Sub_Off     : constant Natural := U32 (F, Rec + 4);
               begin
                  --  Strike coverage is sparse: real fonts leave gaps between
                  --  subtables, so a glyph in a gap simply has no bitmap.
                  if Glyph_Index >= First_Glyph and then Glyph_Index <= Last_Glyph then
                     declare
                        Header       : constant Natural := Cblc + Array_Off + Sub_Off;
                        Index_Format : Natural;
                        Image_Format : Natural;
                        Data_Base    : Natural;
                        Slot         : constant Natural := Glyph_Index - First_Glyph;
                        Start_Off    : Natural := 0;
                        End_Off      : Natural := 0;
                     begin
                        exit when not Has_Bytes (F, Header, 8);

                        Index_Format := U16 (F, Header);
                        Image_Format := U16 (F, Header + 2);
                        Data_Base    := F.Cbdt_Table.Offset + U32 (F, Header + 4);

                        if Index_Format = 1 then
                           exit when not Has_Bytes (F, Header + 8 + Slot * 4, 8);
                           Start_Off := U32 (F, Header + 8 + Slot * 4);
                           End_Off   := U32 (F, Header + 8 + (Slot + 1) * 4);
                        elsif Index_Format = 3 then
                           exit when not Has_Bytes (F, Header + 8 + Slot * 2, 4);
                           Start_Off := U16 (F, Header + 8 + Slot * 2);
                           End_Off   := U16 (F, Header + 8 + (Slot + 1) * 2);
                        else
                           exit;
                        end if;

                        if End_Off <= Start_Off then
                           --  An empty slot: this glyph is in range but has no image.
                           exit;
                        end if;

                        declare
                           Glyph_Data : constant Natural := Data_Base + Start_Off;
                        begin
                           if Image_Format = 17 then
                              exit when not Has_Bytes (F, Glyph_Data, 9);
                              Result.Height    := Byte_At (F, Glyph_Data);
                              Result.Width     := Byte_At (F, Glyph_Data + 1);
                              Result.Bearing_X := I8 (F, Glyph_Data + 2);
                              Result.Bearing_Y := I8 (F, Glyph_Data + 3);
                              Result.Advance   := Byte_At (F, Glyph_Data + 4);
                              Result.Data_Length := U32 (F, Glyph_Data + 5);
                              Result.Data_Offset := Glyph_Data + 9;
                           elsif Image_Format = 18 then
                              exit when not Has_Bytes (F, Glyph_Data, 12);
                              Result.Height    := Byte_At (F, Glyph_Data);
                              Result.Width     := Byte_At (F, Glyph_Data + 1);
                              Result.Bearing_X := I8 (F, Glyph_Data + 2);
                              Result.Bearing_Y := I8 (F, Glyph_Data + 3);
                              Result.Advance   := Byte_At (F, Glyph_Data + 4);
                              Result.Data_Length := U32 (F, Glyph_Data + 8);
                              Result.Data_Offset := Glyph_Data + 12;
                           elsif Image_Format = 19 then
                              Result.Data_Length := End_Off - Start_Off;
                              Result.Data_Offset := Glyph_Data;
                           else
                              exit;
                           end if;

                           if Result.Data_Length > 0
                             and then Has_Bytes (F, Result.Data_Offset, Result.Data_Length)
                           then
                              Result.Format := Png_Colour_Image;
                              Result.Ppem := Positive'Max (1, Best_Ppem);
                           else
                              Result.Format := No_Colour_Image;
                           end if;
                        end;

                        exit;
                     end;
                  end if;
               end;
            end;
         end loop;
      end;

      return Result;
   end Cbdt_Bitmap_For;

   --  The frame size of a JPEG stream of Length bytes at Offset: the first
   --  start-of-frame header (SOF0 .. SOF15 but DHT, JPG and DAC), found by
   --  walking the marker segments from SOI. False when there is none before
   --  the scan, or the stream ends first.
   function Jpeg_Size
     (F : Font; Offset, Length : Natural; Width, Height : out Natural) return Boolean
   is
      Last : constant Natural := Offset + Length;   --  one past the end
      Pos  : Natural := Offset + 2;
   begin
      Width := 0;
      Height := 0;
      if Length < 4 or else Byte_At (F, Offset) /= 16#FF# or else Byte_At (F, Offset + 1) /= 16#D8# then
         return False;
      end if;
      while Pos + 4 <= Last loop
         if Byte_At (F, Pos) /= 16#FF# then
            return False;
         end if;
         declare
            Marker : constant Natural := Byte_At (F, Pos + 1);
         begin
            if Marker = 16#FF# then
               Pos := Pos + 1;   --  a fill byte
            elsif Marker = 16#01# or else Marker in 16#D0# .. 16#D7# then
               Pos := Pos + 2;   --  no length
            elsif Marker in 16#D8# | 16#D9# | 16#DA# then
               return False;     --  a second SOI, EOI or the scan before any frame
            else
               declare
                  Segment : constant Natural := U16 (F, Pos + 2);
               begin
                  if Segment < 2 or else Pos + 2 + Segment > Last then
                     return False;
                  end if;
                  if Marker in 16#C0# .. 16#CF# and then Marker not in 16#C4# | 16#C8# | 16#CC# then
                     if Segment < 8 then
                        return False;
                     end if;
                     Height := U16 (F, Pos + 5);
                     Width := U16 (F, Pos + 7);
                     return True;
                  end if;
                  Pos := Pos + 2 + Segment;
               end;
            end if;
         end;
      end loop;
      return False;
   end Jpeg_Size;

   --  The size of the first image of a TIFF file of Length bytes at Offset:
   --  the ImageWidth (256) and ImageLength (257) entries of its first image
   --  file directory, SHORT or LONG, in the file's byte order.
   function Tiff_Size
     (F : Font; Offset, Length : Natural; Width, Height : out Natural) return Boolean
   is
      Little : Boolean;

      function Get16 (At_Offset : Natural) return Natural is
        (if Little then Byte_At (F, Offset + At_Offset) + 256 * Byte_At (F, Offset + At_Offset + 1)
         else 256 * Byte_At (F, Offset + At_Offset) + Byte_At (F, Offset + At_Offset + 1));

      function Get32 (At_Offset : Natural) return Long_Long_Integer is
        (if Little then Long_Long_Integer (Get16 (At_Offset)) + 65_536 * Long_Long_Integer (Get16 (At_Offset + 2))
         else 65_536 * Long_Long_Integer (Get16 (At_Offset)) + Long_Long_Integer (Get16 (At_Offset + 2)));

      Directory : Long_Long_Integer;
      Count     : Natural;
   begin
      Width := 0;
      Height := 0;
      if Length < 8 then
         return False;
      end if;
      if Byte_At (F, Offset) = Character'Pos ('I') and then Byte_At (F, Offset + 1) = Character'Pos ('I') then
         Little := True;
      elsif Byte_At (F, Offset) = Character'Pos ('M') and then Byte_At (F, Offset + 1) = Character'Pos ('M') then
         Little := False;
      else
         return False;
      end if;
      if Get16 (2) /= 42 then
         return False;   --  BigTIFF (43) and anything else
      end if;
      Directory := Get32 (4);
      if Directory < 8 or else Directory + 2 > Long_Long_Integer (Length) then
         return False;
      end if;
      Count := Get16 (Natural (Directory));
      if Directory + 2 + 12 * Long_Long_Integer (Count) > Long_Long_Integer (Length) then
         return False;
      end if;
      for E in 0 .. Count - 1 loop
         declare
            Entry_At : constant Natural := Natural (Directory) + 2 + 12 * E;
            Tag      : constant Natural := Get16 (Entry_At);
            Kind     : constant Natural := Get16 (Entry_At + 2);
            Value    : Long_Long_Integer;
         begin
            if Tag in 256 | 257 then
               if Get32 (Entry_At + 4) /= 1 then
                  return False;
               end if;
               if Kind = 3 then
                  Value := Long_Long_Integer (Get16 (Entry_At + 8));
               elsif Kind = 4 then
                  Value := Get32 (Entry_At + 8);
               else
                  return False;
               end if;
               if Value > 16_384 then
                  return False;
               end if;
               if Tag = 256 then
                  Width := Natural (Value);
               else
                  Height := Natural (Value);
               end if;
            end if;
         end;
      end loop;
      return Width > 0 and then Height > 0;
   end Tiff_Size;

   --  sbix: strikes of per-glyph images, each prefixed by its origin offset and
   --  a four-character type tag. "png " is read, and with Any_Format "jpg "
   --  and "tiff", the other two Apple allows (no emoji font is known to use
   --  them). Masks ("mask") and duplicates ("dupe") are not read.
   function Sbix_Bitmap_For
     (F           : Font;
      Glyph_Index : Natural;
      Pixel_Size  : Positive;
      Any_Format  : Boolean)
      return Colour_Bitmap
   is
      Result      : Colour_Bitmap;
      Sbix        : constant Natural := F.Sbix_Table.Offset;
      Num_Strikes : Natural;
      Best_Offset : Natural := 0;
      Best_Ppem   : Natural := 0;
      Found       : Boolean := False;
      Kind        : Colour_Image_Format := No_Colour_Image;
   begin
      if not Has_Bytes (F, Sbix, 8) then
         return Result;
      end if;

      Num_Strikes := U32 (F, Sbix + 4);

      for Strike in 0 .. Num_Strikes - 1 loop
         exit when not Has_Bytes (F, Sbix + 8 + Strike * 4, 4);

         declare
            Strike_Off : constant Natural := Sbix + U32 (F, Sbix + 8 + Strike * 4);
         begin
            exit when not Has_Bytes (F, Strike_Off, 4);

            declare
               Ppem : constant Natural := U16 (F, Strike_Off);
            begin
               if Ppem > 0 then
                  if not Found then
                     Best_Offset := Strike_Off;
                     Best_Ppem := Ppem;
                     Found := True;
                  elsif Best_Ppem < Pixel_Size then
                     if Ppem > Best_Ppem then
                        Best_Offset := Strike_Off;
                        Best_Ppem := Ppem;
                     end if;
                  elsif Ppem >= Pixel_Size and then Ppem < Best_Ppem then
                     Best_Offset := Strike_Off;
                     Best_Ppem := Ppem;
                  end if;
               end if;
            end;
         end;
      end loop;

      if not Found then
         return Result;
      end if;

      declare
         --  glyphDataOffsets is numGlyphs + 1 entries after the 4-byte header.
         Offsets : constant Natural := Best_Offset + 4;
         Start_Off : Natural;
         End_Off   : Natural;
      begin
         if not Has_Bytes (F, Offsets + Glyph_Index * 4, 8) then
            return Result;
         end if;

         Start_Off := U32 (F, Offsets + Glyph_Index * 4);
         End_Off   := U32 (F, Offsets + (Glyph_Index + 1) * 4);

         --  Equal offsets mean this glyph has no image in this strike.
         if End_Off <= Start_Off or else End_Off - Start_Off <= 8 then
            return Result;
         end if;

         declare
            Record_Off : constant Natural := Best_Offset + Start_Off;
         begin
            if not Has_Bytes (F, Record_Off, 8) then
               return Result;
            end if;

            --  graphicType is the 4 bytes after the two origin offsets.
            declare
               Tag : constant String :=
                 [Character'Val (Byte_At (F, Record_Off + 4)), Character'Val (Byte_At (F, Record_Off + 5)),
                  Character'Val (Byte_At (F, Record_Off + 6)), Character'Val (Byte_At (F, Record_Off + 7))];
            begin
               if Tag = "png " then
                  Kind := Png_Colour_Image;
               elsif Any_Format and then Tag = "jpg " then
                  Kind := Jpeg_Colour_Image;
               elsif Any_Format and then Tag = "tiff" then
                  Kind := Tiff_Colour_Image;
               else
                  return Result;
               end if;
            end;

            Result.Source := Sbix_Source;
            Result.Bearing_X := I16 (F, Record_Off);
            Result.Bearing_Y := I16 (F, Record_Off + 2);
            Result.Data_Offset := Record_Off + 8;
            Result.Data_Length := (End_Off - Start_Off) - 8;

            if Has_Bytes (F, Result.Data_Offset, Result.Data_Length) then
               --  sbix keeps no size of its own. A record is an origin, a format
               --  tag, and then the picture -- so unlike CBDT, whose glyph record
               --  states height and width, the only place the dimensions exist is
               --  inside the image. Read them from PNG's IHDR, where they sit as
               --  big-endian words at fixed offsets 16 and 20. That is reading a
               --  header, not decoding an image, which this crate leaves to its
               --  caller.
               if Kind = Jpeg_Colour_Image then
                  declare
                     W, H : Natural;
                  begin
                     if Jpeg_Size (F, Result.Data_Offset, Result.Data_Length, W, H)
                       and then W in 1 .. 16_384 and then H in 1 .. 16_384
                     then
                        Result.Width := W;
                        Result.Height := H;
                     end if;
                  end;
               elsif Kind = Tiff_Colour_Image then
                  declare
                     W, H : Natural;
                  begin
                     if Tiff_Size (F, Result.Data_Offset, Result.Data_Length, W, H) then
                        Result.Width := W;
                        Result.Height := H;
                     end if;
                  end;
               elsif Result.Data_Length >= 24
                 and then Has_Bytes (F, Result.Data_Offset, 24)
               then
                  declare
                     W : constant Natural := U32 (F, Result.Data_Offset + 16);
                     H : constant Natural := U32 (F, Result.Data_Offset + 20);
                  begin
                     --  A dimension in a header is not a promise.
                     if W in 1 .. 16_384 and then H in 1 .. 16_384 then
                        Result.Width := W;
                        Result.Height := H;
                     end if;
                  end;
               end if;

               --  A picture whose size could not be established is no use to a
               --  caller that has to allocate for it, so it is not offered.
               if Result.Width > 0 and then Result.Height > 0 then
                  Result.Format := Kind;
                  Result.Ppem := Positive'Max (1, Best_Ppem);
                  Result.Advance := Result.Width;
               end if;
            end if;
         end;
      end;

      return Result;
   end Sbix_Bitmap_For;

   function Colour_Bitmap_For
     (F           : Font;
      Glyph_Index : Natural;
      Pixel_Size  : Positive;
      Any_Format  : Boolean := False)
      return Colour_Bitmap
   is
      Result : Colour_Bitmap;
   begin
      if F.Cblc_Table.Found and then F.Cbdt_Table.Found then
         Result := Cbdt_Bitmap_For (F, Glyph_Index, Pixel_Size);

         if Result.Format /= No_Colour_Image then
            return Result;
         end if;
      end if;

      if F.Sbix_Table.Found then
         return Sbix_Bitmap_For (F, Glyph_Index, Pixel_Size, Any_Format);
      end if;

      return Result;
   exception
      when others =>
         return (Format => No_Colour_Image, others => <>);
   end Colour_Bitmap_For;

   ---------------------------------------------------------------------------
   --  Coverage bitmaps: EBLC indexes strikes, EBDT holds the glyph images.

   function Has_Coverage_Bitmaps (F : Font) return Boolean is
     (F.Eblc_Table.Found and then F.Ebdt_Table.Found);

   --  Where a glyph's data sits in a strike.
   type Strike_Glyph is record
      Image_Format  : Natural := 0;
      Data          : Natural := 0;   --  the glyph's data, from the start of the font
      Length        : Natural := 0;
      Index_Metrics : Natural := 0;   --  big metrics in EBLC (index formats 2 and 5), else 0
   end record;

   --  The most components a composite bitmap may have.
   Max_Strike_Components : constant := 255;

   --  Finds Glyph_Index in a strike's index subtables.
   function Locate_In_Strike (F : Font; Strike, Glyph_Index : Natural; G : out Strike_Glyph) return Boolean is
      Eblc : constant Natural := F.Eblc_Table.Offset;
      Base : constant Natural := Eblc + 8 + Strike * 48;
   begin
      G := (others => <>);
      if not Has_Bytes (F, Base, 48) then
         return False;
      end if;
      declare
         Array_At   : constant Natural := Eblc + U32 (F, Base);
         Num_Tables : constant Natural := Natural'Min (U32 (F, Base + 8), 65_536);
      begin
         for Entry_Index in 0 .. Num_Tables - 1 loop
            declare
               Rec : constant Natural := Array_At + Entry_Index * 8;
            begin
               exit when not Has_Bytes (F, Rec, 8);
               if Glyph_Index in U16 (F, Rec) .. U16 (F, Rec + 2) then
                  declare
                     Header    : constant Natural := Array_At + U32 (F, Rec + 4);
                     Slot      : constant Natural := Glyph_Index - U16 (F, Rec);
                     Start_Off : Natural := 0;
                     End_Off   : Natural := 0;
                  begin
                     if not Has_Bytes (F, Header, 8) then
                        return False;
                     end if;
                     G.Image_Format := U16 (F, Header + 2);
                     case U16 (F, Header) is
                        when 1 =>
                           if not Has_Bytes (F, Header + 8 + Slot * 4, 8) then
                              return False;
                           end if;
                           Start_Off := U32 (F, Header + 8 + Slot * 4);
                           End_Off := U32 (F, Header + 12 + Slot * 4);
                        when 3 =>
                           if not Has_Bytes (F, Header + 8 + Slot * 2, 4) then
                              return False;
                           end if;
                           Start_Off := U16 (F, Header + 8 + Slot * 2);
                           End_Off := U16 (F, Header + 10 + Slot * 2);
                        when 2 =>
                           --  imageSize, then big metrics shared by every glyph.
                           if not Has_Bytes (F, Header + 8, 12) then
                              return False;
                           end if;
                           Start_Off := U32 (F, Header + 8) * Slot;
                           End_Off := Start_Off + U32 (F, Header + 8);
                           G.Index_Metrics := Header + 12;
                        when 4 =>
                           --  numGlyphs, then (glyphID, offset) pairs, one more than numGlyphs.
                           if not Has_Bytes (F, Header + 8, 4) then
                              return False;
                           end if;
                           for K in 0 .. Natural'Min (U32 (F, Header + 8), 65_536) - 1 loop
                              exit when not Has_Bytes (F, Header + 12 + K * 4, 8);
                              if U16 (F, Header + 12 + K * 4) = Glyph_Index then
                                 Start_Off := U16 (F, Header + 14 + K * 4);
                                 End_Off := U16 (F, Header + 18 + K * 4);
                                 exit;
                              end if;
                           end loop;
                        when 5 =>
                           --  imageSize, big metrics, numGlyphs, then the glyph IDs.
                           if not Has_Bytes (F, Header + 8, 16) then
                              return False;
                           end if;
                           for K in 0 .. Natural'Min (U32 (F, Header + 20), 65_536) - 1 loop
                              exit when not Has_Bytes (F, Header + 24 + K * 2, 2);
                              if U16 (F, Header + 24 + K * 2) = Glyph_Index then
                                 Start_Off := U32 (F, Header + 8) * K;
                                 End_Off := Start_Off + U32 (F, Header + 8);
                                 G.Index_Metrics := Header + 12;
                                 exit;
                              end if;
                           end loop;
                        when others =>
                           return False;
                     end case;
                     if End_Off <= Start_Off then
                        return False;   --  in range, but no image
                     end if;
                     G.Data := F.Ebdt_Table.Offset + U32 (F, Header + 4) + Start_Off;
                     G.Length := End_Off - Start_Off;
                     --  Within EBDT itself, not just the file: padding or the
                     --  next table must not pass for a glyph's bytes.
                     return G.Data + G.Length <= F.Ebdt_Table.Offset + F.Ebdt_Table.Length
                       and then Has_Bytes (F, G.Data, G.Length);
                  end;
               end if;
            end;
         end loop;
      end;
      return False;
   end Locate_In_Strike;

   --  Of the strikes holding Glyph_Index, the one best matching Pixel_Size:
   --  the smallest at least that big, or the largest when all are smaller.
   procedure Choose_Strike
     (F : Font; Glyph_Index : Natural; Pixel_Size : Positive; Strike : out Natural; Found : out Boolean)
   is
      Eblc      : constant Natural := F.Eblc_Table.Offset;
      Best_Ppem : Natural := 0;
      G         : Strike_Glyph;
   begin
      Strike := 0;
      Found := False;
      if not Has_Bytes (F, Eblc, 8) then
         return;
      end if;
      for S in 0 .. Natural'Min (U32 (F, Eblc + 4), 65_536) - 1 loop
         exit when not Has_Bytes (F, Eblc + 8 + S * 48, 48);
         declare
            Ppem  : constant Natural := Byte_At (F, Eblc + 8 + S * 48 + 45);
            Depth : constant Natural := Byte_At (F, Eblc + 8 + S * 48 + 46);
         begin
            if Ppem > 0 and then Depth in 1 | 2 | 4 | 8
              and then (not Found
                        or else (Best_Ppem < Pixel_Size and then Ppem > Best_Ppem)
                        or else (Ppem >= Pixel_Size and then Ppem < Best_Ppem))
              and then Locate_In_Strike (F, S, Glyph_Index, G)
            then
               Strike := S;
               Best_Ppem := Ppem;
               Found := True;
            end if;
         end;
      end loop;
   end Choose_Strike;

   --  A located glyph's metrics, and where its bits (or components) start.
   function Strike_Metrics (F : Font; G : Strike_Glyph; M : in out Coverage_Bitmap; Bits : out Natural)
     return Boolean
   is
      procedure Small (At_Offset : Natural) is
      begin
         M.Height := Byte_At (F, At_Offset);
         M.Width := Byte_At (F, At_Offset + 1);
         M.Bearing_X := I8 (F, At_Offset + 2);
         M.Bearing_Y := I8 (F, At_Offset + 3);
         M.Advance := Byte_At (F, At_Offset + 4);
      end Small;
   begin
      Bits := 0;
      case G.Image_Format is
         when 1 | 2 =>
            if G.Length < 5 then
               return False;
            end if;
            Small (G.Data);
            Bits := G.Data + 5;
         when 8 =>
            if G.Length < 8 then
               return False;
            end if;
            Small (G.Data);
            Bits := G.Data + 6;   --  a pad byte, then the component count
         when 6 | 7 | 9 =>
            if G.Length < 8 then
               return False;
            end if;
            Small (G.Data);   --  big metrics begin as small ones do
            Bits := G.Data + 8;
         when 5 =>
            if G.Index_Metrics = 0 or else not Has_Bytes (F, G.Index_Metrics, 8) then
               return False;
            end if;
            Small (G.Index_Metrics);
            Bits := G.Data;
         when others =>
            return False;
      end case;
      return True;
   end Strike_Metrics;

   --  Draws a non-composite glyph's bits into Into (Into_Width wide) with its
   --  top-left at (X0, Y0), keeping the larger coverage where they overlap.
   function Blit_Strike_Bits
     (F : Font; G : Strike_Glyph; M : Coverage_Bitmap; Bits : Natural;
      Into : in out Coverage_Buffer; Into_Width, Into_Height : Natural; X0, Y0 : Integer) return Boolean
   is
      Depth   : constant Natural := M.Bit_Depth;
      Aligned : constant Boolean := G.Image_Format in 1 | 6;
      Stride  : constant Natural := (M.Width * Depth + 7) / 8;
      Needed  : constant Natural :=
        (if Aligned then M.Height * Stride else (M.Width * M.Height * Depth + 7) / 8);
      Top     : constant Natural := 2 ** Depth - 1;
   begin
      if G.Image_Format not in 1 | 2 | 5 | 6 | 7 or else Bits + Needed > G.Data + G.Length
        or else not Has_Bytes (F, Bits, Needed)
      then
         return False;
      end if;
      for Row in 0 .. M.Height - 1 loop
         for Column in 0 .. M.Width - 1 loop
            declare
               Bit   : constant Natural :=
                 (if Aligned then Row * Stride * 8 + Column * Depth else (Row * M.Width + Column) * Depth);
               Value : constant Natural :=
                 (Byte_At (F, Bits + Bit / 8) / 2 ** (8 - Depth - Bit mod 8)) mod 2 ** Depth;
               X     : constant Integer := X0 + Column;
               Y     : constant Integer := Y0 + Row;
            begin
               if X in 0 .. Into_Width - 1 and then Y in 0 .. Into_Height - 1 then
                  declare
                     Cell  : Textrender.Alpha renames Into (Into'First + Y * Into_Width + X);
                     Level : constant Textrender.Alpha := Textrender.Alpha (Value * 255 / Top);
                  begin
                     if Level > Cell then
                        Cell := Level;
                     end if;
                  end;
               end if;
            end;
         end loop;
      end loop;
      return True;
   end Blit_Strike_Bits;

   function Coverage_Bitmap_For
     (F           : Font;
      Glyph_Index : Natural;
      Pixel_Size  : Positive)
      return Coverage_Bitmap
   is
      Result : Coverage_Bitmap;
      Strike : Natural;
      Found  : Boolean;
      G      : Strike_Glyph;
      Bits   : Natural;
   begin
      if not Has_Coverage_Bitmaps (F) then
         return Result;
      end if;
      Choose_Strike (F, Glyph_Index, Pixel_Size, Strike, Found);
      if not Found or else not Locate_In_Strike (F, Strike, Glyph_Index, G) then
         return Result;
      end if;
      declare
         Base : constant Natural := F.Eblc_Table.Offset + 8 + Strike * 48;
      begin
         Result.Ppem_X := Positive'Max (1, Byte_At (F, Base + 44));
         Result.Ppem := Positive'Max (1, Byte_At (F, Base + 45));
         Result.Bit_Depth := Byte_At (F, Base + 46);
      end;
      Result.Strike := Strike;
      if Strike_Metrics (F, G, Result, Bits) and then Result.Width > 0 and then Result.Height > 0 then
         Result.Found := True;
      else
         Result := (others => <>);
      end if;
      return Result;
   exception
      when Constraint_Error =>
         return (others => <>);   --  offsets past what a font can address
   end Coverage_Bitmap_For;

   function Read_Coverage
     (F           : Font;
      Glyph_Index : Natural;
      Bitmap      : Coverage_Bitmap;
      Pixels      : out Coverage_Buffer)
      return Boolean
   is
      G    : Strike_Glyph;
      M    : Coverage_Bitmap := Bitmap;
      Bits : Natural;
   begin
      Pixels := [others => 0];
      if not Has_Coverage_Bitmaps (F) or else not Locate_In_Strike (F, Bitmap.Strike, Glyph_Index, G)
        or else not Strike_Metrics (F, G, M, Bits)
        or else M.Width /= Bitmap.Width or else M.Height /= Bitmap.Height
      then
         return False;
      end if;
      if G.Image_Format not in 8 | 9 then
         return Blit_Strike_Bits (F, G, M, Bits, Pixels, M.Width, M.Height, 0, 0);
      end if;
      --  A composite: numComponents, then (glyphID, xOffset, yOffset) each,
      --  placing a component's top-left within the composite.
      if not Has_Bytes (F, Bits, 2) then
         return False;
      end if;
      declare
         Count : constant Natural := U16 (F, Bits);
      begin
         if Count > Max_Strike_Components or else Bits + 2 + Count * 4 > G.Data + G.Length then
            return False;
         end if;
         for K in 0 .. Count - 1 loop
            declare
               Part      : constant Natural := Bits + 2 + K * 4;
               Inner     : Strike_Glyph;
               Inner_M   : Coverage_Bitmap := Bitmap;
               Inner_At  : Natural;
            begin
               if not Locate_In_Strike (F, Bitmap.Strike, U16 (F, Part), Inner)
                 or else Inner.Image_Format in 8 | 9   --  a composite inside a composite
                 or else not Strike_Metrics (F, Inner, Inner_M, Inner_At)
                 or else not Blit_Strike_Bits (F, Inner, Inner_M, Inner_At, Pixels, M.Width, M.Height,
                                               I8 (F, Part + 2), I8 (F, Part + 3))
               then
                  return False;
               end if;
            end;
         end loop;
      end;
      return True;
   exception
      when Constraint_Error =>
         return False;   --  offsets past what a font can address
   end Read_Coverage;

   function Parse_Tables (F : in out Font) return Boolean is
      --  Find_Table writes its out parameter before it reads F, so passing a
      --  component of F directly made the actual overlap the writable formal
      --  and left the result dependent on by-copy vs by-reference passing.
      --  Collect into a local and store afterwards.
      Info : Table_Info;
   begin
      if not Find_Table (F, 'h', 'e', 'a', 'd', Info) then
         return False;
      end if;
      F.Head_Table := Info;

      if not Find_Table (F, 'h', 'h', 'e', 'a', Info) then
         return False;
      end if;
      F.Hhea_Table := Info;

      if not Find_Table (F, 'm', 'a', 'x', 'p', Info) then
         return False;
      end if;
      F.Maxp_Table := Info;

      if not Find_Table (F, 'h', 'm', 't', 'x', Info) then
         return False;
      end if;
      F.Hmtx_Table := Info;

      if not Find_Table (F, 'c', 'm', 'a', 'p', Info) then
         return False;
      end if;
      F.Cmap_Table := Info;

      --  Colour bitmap strikes, all optional.
      if Find_Table (F, 'C', 'B', 'L', 'C', Info) then
         F.Cblc_Table := Info;
      end if;

      if Find_Table (F, 'C', 'B', 'D', 'T', Info) then
         F.Cbdt_Table := Info;
      end if;

      if Find_Table (F, 's', 'b', 'i', 'x', Info) then
         F.Sbix_Table := Info;
      end if;

      --  Coverage bitmap strikes, optional: EBLC and EBDT, or Apple's bloc and bdat.
      if Find_Table (F, 'E', 'B', 'L', 'C', Info) then
         F.Eblc_Table := Info;
      elsif Find_Table (F, 'b', 'l', 'o', 'c', Info) then
         F.Eblc_Table := Info;
      end if;

      if Find_Table (F, 'E', 'B', 'D', 'T', Info) then
         F.Ebdt_Table := Info;
      elsif Find_Table (F, 'b', 'd', 'a', 't', Info) then
         F.Ebdt_Table := Info;
      end if;

      --  Layered colour glyphs: outlines plus a palette, rather than pictures.
      if Find_Table (F, 'C', 'O', 'L', 'R', Info) then
         F.Colr_Table := Info;
      end if;

      if Find_Table (F, 'C', 'P', 'A', 'L', Info) then
         F.Cpal_Table := Info;
      end if;

      --  Outlines are optional when the font carries colour bitmaps instead.
      --  This used to refuse any font without glyf and loca, which is every
      --  colour emoji font: Noto Color Emoji has neither table, so it could not
      --  be loaded at all, let alone held in a fallback chain. A bitmap-only
      --  font now loads and answers every outline query as empty.
      if Find_Table (F, 'l', 'o', 'c', 'a', Info) then
         F.Loca_Table := Info;
      end if;

      if Find_Table (F, 'g', 'l', 'y', 'f', Info) then
         F.Glyf_Table := Info;
      end if;

      if F.Loca_Table.Found and then F.Glyf_Table.Found then
         F.Outline_Kind := TrueType_Outlines;
      else
         --  PostScript outlines: a CFF table, or a CFF2 one. The table is
         --  taken as far as the file holds it, as every read of it is bounded.
         declare
            Table     : Table_Info := Find_Table_In_File (F, "CFF ");
            Version_2 : Boolean := False;
         begin
            if not Table.Found then
               Table := Find_Table_In_File (F, "CFF2");
               Version_2 := Table.Found;
            end if;

            if Table.Found then
               Textrender.Fonts.CFF.Parse (F, Table.Offset, Version_2);

               if F.CFF.Present then
                  F.Outline_Kind := (if Version_2 then CFF2_Outlines else CFF_Outlines);
               end if;
            end if;
         end;
      end if;

      if F.Outline_Kind = No_Outlines
        and then not Has_Colour_Bitmaps (F)
        and then not Has_Coverage_Bitmaps (F)
      then
         --  Nothing to draw with: no outlines and no bitmaps either.
         return False;
      end if;

      if F.Head_Table.Length < 54
        or else F.Hhea_Table.Length < 36
        or else F.Maxp_Table.Length < 6
      then
         return False;
      end if;

      --  unitsPerEm comes straight off the wire and Units_Per_Em_V is Positive,
      --  so assigning first turned a malformed font (unitsPerEm = 0) into a
      --  Constraint_Error and left the check below unreachable. Validate first.
      declare
         Units_Per_Em : constant Natural := U16 (F, F.Head_Table.Offset + 18);
      begin
         if Units_Per_Em = 0 then
            return False;
         end if;

         F.Units_Per_Em_V := Units_Per_Em;
      end;

      F.Index_To_Loc_Format_V := I16 (F, F.Head_Table.Offset + 50);

      --  Only glyf has a loca for the format to describe.
      if F.Outline_Kind not in CFF_Outlines | CFF2_Outlines
        and then F.Index_To_Loc_Format_V /= 0
        and then F.Index_To_Loc_Format_V /= 1
      then
         return False;
      end if;

      F.Ascent_V              := I16 (F, F.Hhea_Table.Offset + 4);
      F.Descent_V             := I16 (F, F.Hhea_Table.Offset + 6);
      F.Line_Gap_V            := I16 (F, F.Hhea_Table.Offset + 8);
      F.Number_Of_HMetrics_V  := U16 (F, F.Hhea_Table.Offset + 34);
      F.Num_Glyphs_V          := U16 (F, F.Maxp_Table.Offset + 4);

      if F.Num_Glyphs_V = 0
        or else F.Number_Of_HMetrics_V = 0
        or else F.Number_Of_HMetrics_V > F.Num_Glyphs_V
      then
         return False;
      end if;

      return True;
   end Parse_Tables;

   function Face_Count (Path : String) return Natural is
      use Ada.Streams;
      use Ada.Streams.Stream_IO;

      File   : File_Type;
      Header : Stream_Element_Array (1 .. 12);
      Last   : Stream_Element_Offset;

      function At_Byte (I : Natural) return Natural is (Natural (Header (Stream_Element_Offset (I + 1))));
      function Tag_Is (Tag : String) return Boolean is
        (for all I in 0 .. 3 => At_Byte (I) = Character'Pos (Tag (Tag'First + I)));
   begin
      if Path'Length = 0 or else not Ada.Directories.Exists (Path) then
         return 0;
      end if;

      Open (File => File, Mode => In_File, Name => Path);
      Read (File => File, Item => Header, Last => Last);
      Close (File);

      if Last < Header'Last then
         return 0;
      elsif Tag_Is ("ttcf") then
         --  A collection: its face count, as far as a Natural holds it.
         return (if At_Byte (8) >= 128 then 0
                 else At_Byte (8) * 16#1000000# + At_Byte (9) * 16#10000# + At_Byte (10) * 16#100# + At_Byte (11));
      elsif Tag_Is ("OTTO") or else Tag_Is ("true") or else Tag_Is ("typ1")
        or else (At_Byte (0) = 0 and then At_Byte (1) = 1 and then At_Byte (2) = 0 and then At_Byte (3) = 0)
      then
         return 1;
      end if;
      return 0;
   exception
      when others =>
         if Is_Open (File) then
            Close (File);
         end if;
         return 0;
   end Face_Count;

   --  Where Path's #N begins, or 0 when it has none or names a file that
   --  is there.
   function Face_Mark (Path : String) return Natural is
   begin
      if Path'Length = 0 or else Ada.Directories.Exists (Path) then
         return 0;
      end if;
      for Index in reverse Path'Range loop
         if Path (Index) = '#' then
            return (if Index < Path'Last and then Index > Path'First
                      and then Path'Last - Index <= 6
                      and then (for all C of Path (Index + 1 .. Path'Last) => C in '0' .. '9')
                      and then Ada.Directories.Exists (Path (Path'First .. Index - 1))
                    then Index else 0);
         elsif Path (Index) not in '0' .. '9' then
            return 0;
         end if;
      end loop;
      return 0;
   exception
      when others =>
         return 0;
   end Face_Mark;

   function Face_File (Path : String) return String is
      Mark : constant Natural := Face_Mark (Path);
   begin
      return (if Mark = 0 then Path else Path (Path'First .. Mark - 1));
   end Face_File;

   function Face_Index (Path : String) return Natural is
      Mark : constant Natural := Face_Mark (Path);
   begin
      return (if Mark = 0 then 0 else Natural'Value (Path (Mark + 1 .. Path'Last)));
   end Face_Index;

   function Face_Path (File : String; Face_Index : Natural) return String is
      Image : constant String := Natural'Image (Face_Index);
   begin
      return (if Face_Index = 0 then File else File & "#" & Image (Image'First + 1 .. Image'Last));
   end Face_Path;

   --  The face of a font whose bytes are in F.Data: a collection's face
   --  picked, the tables read. F is reset on failure.
   function Finish_Load (F : in out Font; Face_Index : Natural) return Load_Result is
   begin
      --  A .ttc collection begins with the tag "ttcf". The real font offset tables are
      --  listed after a 12-byte header, numFonts of them; Face_Index picks one.
      if Has_Bytes (F, 0, 16)
        and then Character'Val (F.Data (F.Data'First)) = 't'
        and then Character'Val (F.Data (F.Data'First + 1)) = 't'
        and then Character'Val (F.Data (F.Data'First + 2)) = 'c'
        and then Character'Val (F.Data (F.Data'First + 3)) = 'f'
      then
         if Face_Index > 0
           and then (Face_Index >= U32 (F, 8) or else not Has_Bytes (F, 12 + 4 * Face_Index, 4))
         then
            Reset (F);
            return Load_Failed;
         end if;

         F.Sfnt_Base := U32 (F, 12 + 4 * Face_Index);
      elsif Face_Index > 0 then
         --  A single font has only face 0.
         Reset (F);
         return Load_Failed;
      end if;

      if not Parse_Tables (F) then
         Reset (F);
         return Load_Failed;
      end if;

      F.Is_Loaded := True;
      Pair_Kerning.Index (F);
      Mark_Attachment.Index (F);
      Vertical_Forms.Find_Table (F);
      declare
         Default_Forms : Vertical_Index;
      begin
         Vertical_Forms.Index (F, Default_Language, Default_Forms);
         F.Vertical := Default_Forms;
      end;

      return Loaded;
   exception
      when others =>
         Reset (F);
         return Load_Failed;
   end Finish_Load;

   --  Copies Data into a fresh buffer of F.
   procedure Copy_In (F : in out Font; Data : Ada.Streams.Stream_Element_Array) is
      Size : constant Natural := Natural (Data'Length);
      pragma Compile_Time_Error
        (Ada.Streams.Stream_Element'Size /= Interfaces.Unsigned_8'Size, "a stream element is not a byte");
      --  The bytes are copied as one block: a stream element and an Unsigned_8 have the same representation.
      View : constant Font_Buffer (1 .. Size) with Import, Address => Data'Address;
   begin
      F.Data := new Font_Buffer (1 .. Size);
      F.Data.all := View;
   end Copy_In;

   function Load_From_Memory
     (F          : in out Font;
      Data       : Ada.Streams.Stream_Element_Array;
      Face_Index : Natural := 0) return Load_Result
   is
      use type Ada.Streams.Stream_Element_Offset;
   begin
      Reset (F);
      if Data'Length = 0 then
         return Invalid_Input;
      elsif Data'Length > Ada.Streams.Stream_Element_Offset (Natural'Last / 2) then
         return Load_Failed;
      end if;
      Copy_In (F, Data);
      return Finish_Load (F, Face_Index);
   exception
      when others =>
         Reset (F);
         return Load_Failed;
   end Load_From_Memory;

   function Load_CFF
     (F    : in out Font;
      Data : Ada.Streams.Stream_Element_Array) return Load_Result
   is
      use type Ada.Streams.Stream_Element_Offset;
   begin
      Reset (F);
      if Data'Length = 0 then
         return Invalid_Input;
      elsif Data'Length > Ada.Streams.Stream_Element_Offset (Natural'Last / 2) then
         return Load_Failed;
      end if;
      Copy_In (F, Data);
      Textrender.Fonts.CFF.Parse (F, 0, Version_2 => False);
      if not F.CFF.Present then
         Reset (F);
         return Load_Failed;
      end if;
      F.Bare_CFF := True;
      F.Outline_Kind := CFF_Outlines;
      F.Num_Glyphs_V := F.CFF.Char_Strings.Count;
      --  Units per em from the FontMatrix's x scale, when it is a plain one.
      declare
         Scale : constant Long_Float := abs F.CFF.Matrix.A;
         Units : constant Long_Float := (if Scale > 0.0 then 1.0 / Scale else 0.0);
      begin
         F.Units_Per_Em_V :=
           (if Units >= 16.0 and then Units <= 16_384.0 then Positive (Long_Float'Rounding (Units)) else 1_000);
      end;
      F.Is_Loaded := True;
      return Loaded;
   exception
      when others =>
         Reset (F);
         return Load_Failed;
   end Load_CFF;

   function Is_Bare_CFF (F : Font) return Boolean is (F.Is_Loaded and then F.Bare_CFF);

   function Load_Type1
     (F            : in out Font;
      Data         : Ada.Streams.Stream_Element_Array;
      Clear_Length : Natural := 0) return Load_Result
   is
      use type Ada.Streams.Stream_Element_Offset;
   begin
      Reset (F);
      if Data'Length = 0 then
         return Invalid_Input;
      elsif Data'Length > Ada.Streams.Stream_Element_Offset (Natural'Last / 4) then
         return Load_Failed;
      end if;
      Textrender.Fonts.Type1.Parse (F, Data, Clear_Length);
      if not F.T1.Present then
         Reset (F);
         return Load_Failed;
      end if;
      F.Outline_Kind := Type1_Outlines;
      declare
         Scale : constant Long_Float := abs F.T1.Matrix.A;
         Units : constant Long_Float := (if Scale > 0.0 then 1.0 / Scale else 0.0);
      begin
         F.Units_Per_Em_V :=
           (if Units >= 16.0 and then Units <= 16_384.0 then Positive (Long_Float'Rounding (Units)) else 1_000);
      end;
      F.Is_Loaded := True;
      return Loaded;
   exception
      when others =>
         Reset (F);
         return Load_Failed;
   end Load_Type1;

   function Is_Type1 (F : Font) return Boolean is (F.Is_Loaded and then F.T1.Present);

   function Font_Matrix (F : Font) return Outline_Matrix is
   begin
      if F.Is_Loaded and then F.Outline_Kind in CFF_Outlines | CFF2_Outlines then
         return F.CFF.Matrix;
      elsif Is_Type1 (F) then
         return F.T1.Matrix;
      end if;
      declare
         Scale : constant Long_Float := 1.0 / Long_Float (F.Units_Per_Em_V);
      begin
         return (Scale, 0.0, 0.0, Scale, 0.0, 0.0);
      end;
   end Font_Matrix;

   function Has_CFF (F : Font) return Boolean is
     (F.Is_Loaded and then F.Outline_Kind = CFF_Outlines and then F.CFF.Present);

   function Is_CID_Keyed (F : Font) return Boolean is (Has_CFF (F) and then F.CFF.CID_Keyed);

   function Glyph_Of_CID
     (F     : Font;
      CID   : Natural;
      Glyph : out Natural) return Boolean is
   begin
      Glyph := 0;
      return Is_CID_Keyed (F) and then Textrender.Fonts.CFF.Glyph_Of_Id (F, CID, Glyph);
   end Glyph_Of_CID;

   function CID_Of_Glyph
     (F     : Font;
      Glyph : Natural;
      CID   : out Natural) return Boolean is
   begin
      CID := 0;
      return Is_CID_Keyed (F) and then Textrender.Fonts.CFF.Id_Of_Glyph (F, Glyph, CID);
   end CID_Of_Glyph;

   function Glyph_Of_Name
     (F     : Font;
      Name  : String;
      Glyph : out Natural) return Boolean
   is
      SID : Natural;
   begin
      Glyph := 0;
      if Is_Type1 (F) then
         return Textrender.Fonts.Type1.Glyph_Of_Name (F, Name, Glyph);
      end if;
      return Has_CFF (F) and then not F.CFF.CID_Keyed
        and then Textrender.Fonts.CFF.SID_Of_String (F, Name, SID)
        and then Textrender.Fonts.CFF.Glyph_Of_Id (F, SID, Glyph);
   end Glyph_Of_Name;

   function Glyph_Name (F : Font; Glyph : Natural) return String is
      SID : Natural;
   begin
      if Is_Type1 (F) then
         return Textrender.Fonts.Type1.Glyph_Name (F, Glyph);
      elsif Has_CFF (F) and then not F.CFF.CID_Keyed and then Textrender.Fonts.CFF.Id_Of_Glyph (F, Glyph, SID) then
         return Textrender.Fonts.CFF.SID_String (F, SID);
      end if;
      return "";
   end Glyph_Name;

   function CFF_Encoding (F : Font) return Builtin_Encoding is
   begin
      if Is_Type1 (F) then
         return (if F.T1.Standard then Standard_Encoding else Custom_Encoding);
      elsif not Has_CFF (F) or else F.CFF.CID_Keyed then
         return No_Encoding;
      end if;
      case F.CFF.Encoding is
         when 0 => return Standard_Encoding;
         when 1 => return Expert_Encoding;
         when others => return Custom_Encoding;
      end case;
   end CFF_Encoding;

   function Glyph_Of_Code
     (F     : Font;
      Code  : Natural;
      Glyph : out Natural) return Boolean is
   begin
      Glyph := 0;
      if Is_Type1 (F) then
         return Textrender.Fonts.Type1.Glyph_Of_Code (F, Code, Glyph);
      end if;
      return Has_CFF (F) and then Textrender.Fonts.CFF.Glyph_Of_Code (F, Code, Glyph);
   end Glyph_Of_Code;

   function Load
     (F    : in out Font;
      Path : String) return Load_Result is
   begin
      return Load (F, Face_File (Path), Face_Index => Face_Index (Path));
   end Load;

   function Load
     (F          : in out Font;
      Path       : String;
      Face_Index : Natural) return Load_Result
   is
      use Ada.Streams;
      use Ada.Streams.Stream_IO;

      File : File_Type;
      Size : Natural;
      Last : Stream_Element_Offset;
   begin
      if Path'Length = 0 then
         return Invalid_Input;
      end if;

      Reset (F);

      if not Ada.Directories.Exists (Path) then
         return Load_Failed;
      end if;

      Size := Natural (Ada.Directories.Size (Path));

      if Size = 0 then
         return Load_Failed;
      end if;

      F.Data := new Font_Buffer (1 .. Size);

      Open
        (File => File,
         Mode => In_File,
         Name => Path);

      --  In fixed-size chunks, not one array the size of the whole file. That array was
      --  on the stack, so a large font -- a CJK collection is tens of megabytes -- did not
      --  fail to load, it overflowed the stack and took the program with it.
      declare
         subtype Chunk_Elements is Stream_Element_Array (1 .. 65_536);
         subtype Chunk_Bytes is Font_Buffer (1 .. 65_536);
         --  The same 8-bit values, a chunk at a time rather than a byte at a time.
         function To_Bytes is new Ada.Unchecked_Conversion (Chunk_Elements, Chunk_Bytes);
         Chunk : Chunk_Elements;
         Into  : Natural := 0;
      begin
         loop
            Read (File => File, Item => Chunk, Last => Last);
            exit when Last < Chunk'First;

            --  A file that grew since its size was taken does not fit the buffer: a failed load.
            if Natural (Last) > Size - Into then
               Close (File);
               Reset (F);
               return Load_Failed;
            end if;
            declare
               Bytes : constant Chunk_Bytes := To_Bytes (Chunk);
            begin
               F.Data (Into + 1 .. Into + Natural (Last)) := Bytes (1 .. Natural (Last));
            end;
            Into := Into + Natural (Last);

            exit when Last < Chunk'Last;
         end loop;

         Close (File);

         if Into /= Size then
            Reset (F);
            return Load_Failed;
         end if;
      end;

      return Finish_Load (F, Face_Index);

   exception
      when others =>
         if Is_Open (File) then
            Close (File);
         end if;

         Reset (F);
         return Load_Failed;
   end Load;

   function Load_Mapped
     (F    : in out Font;
      Path : String) return Load_Result
   is
      use type System.Address;
   begin
      Reset (F);
      if Path'Length = 0 then
         return Invalid_Input;
      end if;
      F.Mapping := new Font_Mapping;
      File_Maps.Open (F.Mapping.Map, Face_File (Path));
      if F.Mapping.Map.Elements = System.Null_Address then
         --  A missing file is refused there; one the host cannot map is read.
         Reset (F);
         return Load (F, Path);
      end if;
      View_Mapped (F.Data, F.Mapping, F.Mapping.Map.Elements, F.Mapping.Map.Size);
      return Finish_Load (F, Face_Index (Path));
   exception
      when others =>
         Reset (F);
         return Load_Failed;
   end Load_Mapped;

end Textrender.Fonts;
