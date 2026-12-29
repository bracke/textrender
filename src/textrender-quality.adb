with Ada.Unchecked_Deallocation;
with Ada.Containers.Vectors;
with Ada.Numerics.Long_Elementary_Functions;
with Textrender.Fonts.Native;

package body Textrender.Quality is
   use Fonts;
   use Ada.Numerics.Long_Elementary_Functions;
   subtype Real is Long_Float;
   subtype Point is Outline_Point;

   type Edge is record
      Top, Bottom : Point;
      Sign : Integer;
   end record;
   package Edges is new Ada.Containers.Vectors (Positive, Edge);
   function Earlier (A, B : Edge) return Boolean is (A.Top.Y < B.Top.Y);
   package By_Height is new Edges.Generic_Sorting (Earlier);

   type Crossing is record
      X, Last : Real;
      Sign : Integer;
   end record;
   package Crossings is new Ada.Containers.Vectors (Positive, Crossing);
   function Left (A, B : Crossing) return Boolean is
     (A.X < B.X or else (A.X = B.X and then A.Last < B.Last));
   package By_X is new Crossings.Generic_Sorting (Left);
   function Mid_Left (A, B : Crossing) return Boolean is (A.X + A.Last < B.X + B.Last);
   package By_Middle is new Crossings.Generic_Sorting (Mid_Left);

   type Coverage is array (Integer range <>) of Real;
   type Tile_Access is access Coverage;
   procedure Free is new Ada.Unchecked_Deallocation (Coverage, Tile_Access);

   --  Integral of clamp (x, 0, 1) along a straight edge across one band,
   --  normalized by band height. This is the area to its left in a column.
   function Area (A, B : Real) return Real is
      Lo : constant Real := Real'Min (A, B);
      Hi : constant Real := Real'Max (A, B);
      L : constant Real := Real'Max (Lo, 0.0);
      H : constant Real := Real'Min (Hi, 1.0);
   begin
      if Hi <= 0.0 then
         return 0.0;
      elsif Lo >= 1.0 then
         return 1.0;
      elsif Lo >= 0.0 and then Hi <= 1.0 then
         return (Lo + Hi) * 0.5;
      end if;
      return ((H - L) * (H + L) * 0.5 + Hi - H) / (Hi - Lo);
   end Area;

   function Draw
     (F       : Fonts.Font;
      G       : Fonts.Glyph_Info;
      Size    : Positive;
      Slant   : Float;
      Options : Rendering_Options;
      Atlas   : in out Atlases.Atlas;
      Reserve : not null access function (W, H : Positive; X, Y : out Natural) return Boolean;
      Mask    : not null access function return access Alpha_Buffer;
      Padding : Natural;
      M       : out Glyph_Metric) return Status_Code
   is
      Scale : constant Real := Real (Size) / Real (Units_Per_Em (F));
      Channels : constant Positive := (if Options.Stripes = Grayscale then 1 else 3);
      Strength : constant Real := Real'Min (1.0, Real'Max (0.0, (24.0 - Real (Size)) / 10.0));
      Spread : constant Real := Real (Options.Darkening) * Strength;
      Path, Active : Edges.Vector;
      --  Straight stroke candidates in a common coordinate system, where
      --  the first coordinate is across the stroke and the second along it.
      Vertical, Horizontal : Edges.Vector;
      Cuts : Crossings.Vector;
      Budget : Natural := 200_000;
      Status : Outline_Status;
      Pen, Start : Point;
      X_Min, Y_Min : Real := Real'Last;
      X_Max, Y_Max : Real := Real'First;
      Origin, Top : Integer;
      W, H : Positive;
      Next : Positive := 1;
      Limit : exception;
      --  Bound subdivision, intersection and span work even on hostile paths.
      Work : Natural := 0;
      procedure Charge (Amount : Natural) is
      begin
         if Amount > 64_000_000 - Work then
            raise Limit;
         end if;
         Work := Work + Amount;
      end Charge;

      Native_Path : Boolean := False;
      Lower, Upper : Real := 0.0;

      function Height_Of (C : Character) return Real is
         Info : Glyph_Info;
      begin
         if Lookup_Glyph (F, Character'Pos (C), Info) = Glyph_Found then
            return Real (Info.Bounds.Y_Max) * Scale;
         end if;
         return 0.0;
      end Height_Of;

      --  Interpolate displacements between the baseline, x-height and cap
      --  height. A gentle periodic correction attracts intermediate stroke
      --  edges to grid lines without collapsing nearby points onto one line.
      function Fit (Y : Real) return Real is
         Z : Real := Y;
      begin
         if Options.Hinting = Unhinted or else Strength = 0.0 or else Native_Path then
            return Y;
         end if;
         if Lower >= 2.0 and then Upper >= Lower + 1.0 then
            if Y > Upper then
               Z := Y + (Real'Rounding (Upper) - Upper);
            elsif Y > Lower then
               Z := Real'Rounding (Lower) + (Y - Lower) *
                 (Real'Rounding (Upper) - Real'Rounding (Lower)) / (Upper - Lower);
            elsif Y > 0.0 then
               Z := Y * Real'Rounding (Lower) / Lower;
            end if;
         end if;
         --  Reduce small overshoots of round letters at the three zones.
         --  Keep a nonzero slope so tiny features survive grid fitting.
         declare
            Zone : constant Real := Real'Rounding (Z);
         begin
            if (Zone = 0.0 or else Zone = Real'Rounding (Lower) or else Zone = Real'Rounding (Upper))
              and then abs (Z - Zone) <= 0.25
            then
               Z := Zone + 0.25 * (Z - Zone);
            else
               Z := Z - 0.085 * Sin (2.0 * Ada.Numerics.Pi * Z);
            end if;
         end;
         return Y + Strength * (Z - Y);
      end Fit;

      function Map (P : Point) return Point is
         Factor : constant Real := (if Native_Path then 1.0 else Scale);
         Y : constant Real := Fit (P.Y * Factor);
         Offset : constant Real :=
           (if Native_Path then 0.0 else (Real (G.Left_Side_Bearing) - Real (G.Bounds.X_Min)) * Scale);
      begin
         return (P.X * Factor + Offset + Real (Slant) * Y, -Y);
      end Map;

      procedure Line (A, B : Point) is
      begin
         if A.Y = B.Y then
            if abs (A.X - B.X) >= 1.5 and then Horizontal.Last_Index < 128 then
               Horizontal.Append
                 (Edge'((A.Y, Real'Min (A.X, B.X)), (A.Y, Real'Max (A.X, B.X)), (if B.X > A.X then 1 else -1)));
            end if;
            return;
         end if;
         if Path.Last_Index >= 400_000 then
            raise Limit;
         end if;
         X_Min := Real'Min (X_Min, Real'Min (A.X, B.X));
         X_Max := Real'Max (X_Max, Real'Max (A.X, B.X));
         Y_Min := Real'Min (Y_Min, Real'Min (A.Y, B.Y));
         Y_Max := Real'Max (Y_Max, Real'Max (A.Y, B.Y));
         if A.Y < B.Y then
            Path.Append (Edge'(A, B, 1));
         else
            Path.Append (Edge'(B, A, -1));
         end if;
         if A.X = B.X and then abs (A.Y - B.Y) >= 1.5 and then Vertical.Last_Index < 128 then
            Vertical.Append (Path.Last_Element);
         end if;
      end Line;

      function Mid (A, B : Point) return Point is
        ((A.X + B.X) * 0.5, (A.Y + B.Y) * 0.5);

      --  Bound the deviation from a chord using second differences in
      --  device pixels. De Casteljau subdivision quarters the bound.
      function Bend (A, B, C : Point) return Real is
        (Real'Max (abs (A.X - 2.0 * B.X + C.X), abs (A.Y - 2.0 * B.Y + C.Y)));

      procedure Curve (A, B, C, D : Point; Depth : Natural := 0) is
      begin
         Charge (1);
         if Depth = 12 or else Real'Max (Bend (A, B, C), Bend (B, C, D)) <= 0.015625 then
            Line (A, D);
         else
            declare
               AB : constant Point := Mid (A, B);
               BC : constant Point := Mid (B, C);
               CD : constant Point := Mid (C, D);
               P : constant Point := Mid (AB, BC);
               Q : constant Point := Mid (BC, CD);
               Center : constant Point := Mid (P, Q);
            begin
               Curve (A, AB, P, Center, Depth + 1);
               Curve (Center, Q, CD, D, Depth + 1);
            end;
         end if;
      end Curve;

      function Elevated (A, B : Point) return Point is
        ((A.X + 2.0 * B.X) / 3.0, (A.Y + 2.0 * B.Y) / 3.0);

      procedure Emit (S : Outline_Segment) is
         Dest : constant Point := Map (S.To);
      begin
         case S.Kind is
            when Move_To =>
               Line (Pen, Start);
               Start := Dest;
            when Line_To => Line (Pen, Dest);
            when Quadratic_To =>
               declare
                  C : constant Point := Map (S.Control_1);
               begin
                  Curve (Pen, Elevated (Pen, C), Elevated (Dest, C), Dest);
               end;
            when Cubic_To => Curve (Pen, Map (S.Control_1), Map (S.Control_2), Dest);
            when Close_Path =>
               Line (Pen, Start);
               Pen := Start;
               return;
         end case;
         Pen := Dest;
      end Emit;

      --  Match opposing edges enclosing ink. Fit the two sides together,
      --  interpolating the displacement across counters to keep joins intact.
      procedure Fit_Stems (Candidates : Edges.Vector; Across_X : Boolean) is
         type Anchor is record
            Lo, Hi, Target_Lo, Target_Hi : Real;
         end record;
         Anchors : array (1 .. 32) of Anchor;
         Count : Natural := 0;

         function Filled (X, Y : Real) return Boolean is
            Winding : Integer := 0;
         begin
            Charge (Path.Last_Index);
            for E of Path loop
               if E.Top.Y <= Y and then Y < E.Bottom.Y
                 and then E.Top.X + (E.Bottom.X - E.Top.X) *
                   ((Y - E.Top.Y) / (E.Bottom.Y - E.Top.Y)) < X
               then
                  Winding := Winding + E.Sign;
               end if;
            end loop;
            return Winding /= 0;
         end Filled;

         procedure Add (Lo, Hi : Real) is
            I : Positive := 1;
            Centre : constant Real := (Lo + Hi) * 0.5;
            Shift : constant Real := Real'Floor (Centre) + 0.5 - Centre;
            --  Pull narrow strokes toward a common width, retaining some
            --  of the original weight, especially above one pixel.
            Adjust : constant Real := (Hi - Lo - 1.0) * 0.30;
            L : constant Real := Lo + Strength * (Shift + Adjust);
            H : constant Real := Hi + Strength * (Shift - Adjust);
         begin
            while I <= Count and then Anchors (I).Lo < Lo loop
               I := I + 1;
            end loop;
            --  Reject ambiguous pairs and protect the space between stems.
            if (I <= Count and then (Anchors (I).Lo <= Hi or else Anchors (I).Target_Lo - H < 0.6))
              or else (I > 1 and then (Anchors (I - 1).Hi >= Lo or else L - Anchors (I - 1).Target_Hi < 0.6))
            then
               return;
            end if;
            for J in reverse I .. Count loop
               Anchors (J + 1) := Anchors (J);
            end loop;
            Anchors (I) := (Lo, Hi, L, H);
            Count := Count + 1;
         end Add;

         function Fitted (X : Real) return Real is
         begin
            for I in 1 .. Count loop
               declare
                  A : constant Anchor := Anchors (I);
               begin
                  if X < A.Lo then
                     if I = 1 then
                        return X + (A.Target_Lo - A.Lo);
                     end if;
                     declare
                        P : constant Anchor := Anchors (I - 1);
                        T : constant Real := (X - P.Hi) / (A.Lo - P.Hi);
                     begin
                        return P.Target_Hi + T * (A.Target_Lo - P.Target_Hi);
                     end;
                  elsif X <= A.Hi then
                     return A.Target_Lo + (X - A.Lo) / (A.Hi - A.Lo) * (A.Target_Hi - A.Target_Lo);
                  end if;
               end;
            end loop;
            return X + (Anchors (Count).Target_Hi - Anchors (Count).Hi);
         end Fitted;
      begin
         if Path.Last_Index > 512 or else Candidates.Last_Index >= 128 then
            return;
         end if;
         for A of Candidates loop
            for B of Candidates loop
               if A.Sign /= B.Sign and then B.Top.X - A.Top.X in 0.65 .. 1.55 then
                  declare
                     L : constant Real := Real'Max (A.Top.Y, B.Top.Y);
                     H : constant Real := Real'Min (A.Bottom.Y, B.Bottom.Y);
                     X : constant Real := (A.Top.X + B.Top.X) * 0.5;
                     Y : constant Real := (L + H) * 0.5;
                  begin
                     if H - L >= 1.5 and then (if Across_X then Filled (X, Y) else Filled (X => Y, Y => X)) then
                        Add (A.Top.X, B.Top.X);
                        if Count = Anchors'Length then
                           return;
                        end if;
                     end if;
                  end;
               end if;
            end loop;
         end loop;
         if Count = 0 then
            return;
         end if;
         for E of Path loop
            if Across_X then
               E.Top.X := Fitted (E.Top.X);
               E.Bottom.X := Fitted (E.Bottom.X);
            else
               E.Top.Y := Fitted (E.Top.Y);
               E.Bottom.Y := Fitted (E.Bottom.Y);
            end if;
         end loop;
         if Across_X then
            X_Min := Fitted (X_Min);
            X_Max := Fitted (X_Max);
         else
            Y_Min := Fitted (Y_Min);
            Y_Max := Fitted (Y_Max);
         end if;
      end Fit_Stems;

      function Column (E : Edge; Y : Real) return Real is
        (((E.Top.X - Real (Origin)) + (E.Bottom.X - E.Top.X) *
          ((Y - E.Top.Y) / (E.Bottom.Y - E.Top.Y))) * Real (Channels));

      --  Between consecutive vertices and intersections the nonzero-winding
      --  spans are trapezoids. Integrate their two boundaries independently.
      procedure Band (Y, Bottom : Real; Row : in out Coverage; Depth : Natural := 0) is
         Reorder : Boolean := False;
         Winding : Integer := 0;
         First : Crossing := (0.0, 0.0, 0);
      begin
         Charge (Active.Last_Index * 4);
         Cuts.Clear;
         for E of Active loop
            Cuts.Append (Crossing'(Column (E, Y), Column (E, Bottom), E.Sign));
         end loop;
         By_X.Sort (Cuts);
         for I in 2 .. Cuts.Last_Index loop
            declare
               A : constant Crossing := Cuts.Element (I - 1);
               B : constant Crossing := Cuts.Element (I);
               Delta_X : constant Real := A.Last - B.Last;
            begin
               Reorder := Reorder or else Delta_X > 0.0;
               if Delta_X > 1.0E-9 and then B.X - A.X > 1.0E-9 and then Depth < 32 then
                  declare
                     Split : constant Real := Y + (Bottom - Y) * ((B.X - A.X) / (B.X - A.X + Delta_X));
                  begin
                     if Split > Y and then Split < Bottom then
                        Band (Y, Split, Row, Depth + 1);
                        Band (Split, Bottom, Row, Depth + 1);
                        return;
                     end if;
                  end;
               end if;
            end;
         end loop;
         --  At a split, roundoff can leave coincident edges in the old
         --  order at the top. Use their interior order for the integral.
         if Reorder then
            By_Middle.Sort (Cuts);
         end if;
         for Last of Cuts loop
            if Winding = 0 then
               First := Last;
            end if;
            Winding := Winding + Last.Sign;
            if Winding = 0 then
               declare
                  Lo : constant Integer := Integer (Real'Floor (Real'Min (First.X, First.Last)));
                  Hi : constant Integer := Integer (Real'Ceiling (Real'Max (Last.X, Last.Last)));
               begin
                  Charge (Natural'Max (0, Hi - Lo));
                  for I in Lo .. Hi - 1 loop
                     Row (Row'First + I) := Row (Row'First + I) + (Bottom - Y) *
                       (Area (Last.X - Real (I), Last.Last - Real (I))
                        - Area (First.X - Real (I), First.Last - Real (I)));
                  end loop;
               end;
            end if;
         end loop;
      end Band;

      procedure Scan (Y : Integer; Row : out Coverage) is
         At_Y : Real := Real (Y);
         Stop : Real;
      begin
         Row := [others => 0.0];
         while At_Y < Real (Y + 1) loop
            Stop := Real (Y + 1);
            while Next <= Path.Last_Index and then Path.Element (Next).Top.Y <= At_Y loop
               Active.Append (Path.Element (Next));
               Next := Next + 1;
            end loop;
            if Next <= Path.Last_Index then
               Stop := Real'Min (Stop, Path.Element (Next).Top.Y);
            end if;
            for I in reverse 1 .. Active.Last_Index loop
               if Active.Element (I).Bottom.Y <= At_Y then
                  Active.Swap (I, Active.Last_Index);
                  Active.Delete_Last;
               else
                  Stop := Real'Min (Stop, Active.Element (I).Bottom.Y);
               end if;
            end loop;
            Band (At_Y, Stop, Row);
            At_Y := Stop;
         end loop;
      end Scan;

      Tile : Tile_Access;
      Stride : Positive;

      function Encode (Value : Real) return Alpha is
         V : constant Real := Real'Max (0.0, Real'Min (1.0, Value));
      begin
         if V = 0.0 or else V = 1.0 or else Options.Gamma = 1.0 then
            return Alpha (255.0 * V);
         end if;
         return Alpha (255.0 * V ** (1.0 / Real (Options.Gamma)));
      end Encode;

      --  Partial dilation using neighbours one pixel away. Always read
      --  unmodified coverage so a pass cannot propagate along a stroke.
      function Ink (I : Integer) return Real is
         C : constant Real := Tile (I);
         X : constant Real := Real'Max (Tile (I - Channels), Tile (I + Channels));
         Y : constant Real := Real'Max (Tile (I - Stride), Tile (I + Stride));
      begin
         return C + Spread * (Real'Max (C, Real'Max (X, Y)) - C);
      end Ink;

      --  The five-tap filter has equal weight on each stripe phase.
      function Filter (I : Integer) return Alpha is
        (Encode ((Ink (I - 2) + 2.0 * Ink (I - 1) + 3.0 * Ink (I)
                  + 2.0 * Ink (I + 1) + Ink (I + 2)) / 9.0));

      procedure Store is
         LCD : constant access Alpha_Buffer := Mask.all;
         Index : Integer;
         Base : Natural;
         Gray : Real;
      begin
         for Y in 0 .. H - 1 loop
            for X in 0 .. W - 1 loop
               Index := Y * Stride + X * Channels;
               Gray := Ink (Index);
               if Channels = 3 then
                  Gray := (Gray + Ink (Index + 1) + Ink (Index + 2)) / 3.0;
                  Base := 3 * ((M.Y + Y) * Atlases.Width (Atlas) + M.X + X);
                  for C in 0 .. 2 loop
                     LCD (Base + C) := Filter (Index + (if Options.Stripes = RGB then C else 2 - C));
                  end loop;
               end if;
               Atlases.Write_Pixel (Atlas, M.X + X, M.Y + Y, Encode (Gray));
            end loop;
         end loop;
      end Store;

      Margin : constant Natural := (if Channels = 3 then 2 elsif Spread > 0.0 then 1 else 0);
   begin
      M := (X | Y | W | H => 0, Advance_X => Float (Real (G.Advance_X) * Scale), others => 0.0);
      if Options.Hinting = Native_Hint and then Native.Available then
         Native_Path := True;
         Native_Path := Native.Outline (F, G.Glyph_Index, Size, Emit'Access);
      end if;
      if not Native_Path then
         if Options.Hinting /= Unhinted and then Strength > 0.0 then
            Lower := Height_Of ('x');
            Upper := Height_Of ('H');
         end if;
         Glyph_Outline (F, G.Glyph_Index, Budget, Emit'Access, Status);
         if Status /= Outline_Complete then
            return Rasterize_Failed;
         end if;
      end if;
      Line (Pen, Start);
      if Path.Is_Empty then
         return Success;
      end if;
      if Strength > 0.0 and then Slant = 0.0 and then Channels = 1
        and then Options.Hinting /= Unhinted and then not Native_Path
      then
         Fit_Stems (Horizontal, Across_X => False);
         Fit_Stems (Vertical, Across_X => True);
      end if;
      Origin := Integer (Real'Floor (X_Min)) - Margin;
      Top := Integer (Real'Floor (Y_Min)) - Margin;
      W := Integer (Real'Ceiling (X_Max)) + Margin - Origin;
      H := Integer (Real'Ceiling (Y_Max)) + Margin - Top;
      if W > Atlases.Width (Atlas) or else W > 16_000_000 / Channels / H then
         return Atlas_Full;
      end if;
      By_Height.Sort (Path);
      --  A zero guard on both sides isolates neighbouring rows during
      --  dilation and LCD filtering (three stripes plus two filter taps).
      Stride := W * Channels + 10;
      if Stride > 16_000_000 / H then
         return Atlas_Full;
      end if;
      Tile := new Coverage'(-Stride - 2 .. (H + 1) * Stride + 1 => 0.0);
      for Y in 0 .. H - 1 loop
         Scan (Top + Y, Tile (Y * Stride .. Y * Stride + W * Channels - 1));
      end loop;
      if not Reserve (W, H, M.X, M.Y) then
         Free (Tile);
         return Atlas_Full;
      end if;
      M.X := M.X + Padding;
      M.Y := M.Y + Padding;
      M.W := W;
      M.H := H;
      M.Bearing_X := Float (Origin);
      M.Bearing_Y := Float (-Top);
      M.U0 := Float (M.X) / Float (Atlases.Width (Atlas));
      M.V0 := Float (M.Y) / Float (Atlases.Height (Atlas));
      M.U1 := Float (M.X + W) / Float (Atlases.Width (Atlas));
      M.V1 := Float (M.Y + H) / Float (Atlases.Height (Atlas));
      Store;
      Free (Tile);
      return Success;
   exception
      when Limit | Constraint_Error =>
         Free (Tile);
         return Rasterize_Failed;
      when others =>
         Free (Tile);
         raise;
   end Draw;
end Textrender.Quality;
