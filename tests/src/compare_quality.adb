with Ada.Command_Line;
with Ada.Text_IO;
with Textrender; use Textrender;

--  PGM proof sheet. All lettering, including captions, comes from the atlas.
procedure Compare_Quality is
   Width : constant := 896;
   Height : constant := 660;
   type Sheet is array (0 .. Height - 1, 0 .. Width - 1) of Alpha;
   Image : Sheet := [others => [others => 232]];
   Font : constant String := Ada.Command_Line.Argument (1);
   R : Renderer;
   Current_Size : Natural := 0;
   Current_Mode : Rendering_Mode := Classic;

   procedure Draw
     (Text : String; X, Y : Natural; Size : Positive; Mode : Rendering_Mode;
      Ink : Natural := 25; Zoom : Positive := 1)
   is
      M : Glyph_Metric;
      Pen : Integer := X;
   begin
      if Current_Size /= Size or else Current_Mode /= Mode then
         R.Set_Rendering_Options ((Mode => Mode, others => <>));
         if R.Load_Font (Font, Size, Positive (Float (Size) * 0.6), Size + 6, 1024, 512) /= Success then
            raise Program_Error;
         end if;
         Current_Size := Size;
         Current_Mode := Mode;
      end if;
      for C of Text loop
         if R.Get_Glyph (Character'Pos (C), M) /= Success then
            raise Program_Error;
         end if;
         declare
            P : constant Glyph_Placement := R.Place_Glyph_In_Cell (M, 0.0, 0.0);
         begin
            for J in 0 .. M.H - 1 loop
               for I in 0 .. M.W - 1 loop
                  declare
                     A : constant Natural := Natural (R.Atlas_Pixels ((M.Y + J) * R.Atlas_Width + M.X + I));
                     Left : constant Integer := Pen + (Integer (P.X) + I) * Zoom;
                     Top : constant Integer := Y + (Integer (P.Y) + J) * Zoom;
                  begin
                     if A > 0 then
                        for V in Top .. Top + Zoom - 1 loop
                           for U in Left .. Left + Zoom - 1 loop
                              declare
                                 Pixel : Alpha renames Image (V, U);
                              begin
                                 Pixel := Alpha ((Ink * A + Natural (Pixel) * (255 - A) + 127) / 255);
                              end;
                           end loop;
                        end loop;
                     end if;
                  end;
               end loop;
            end loop;
         end;
         Pen := Pen + R.Cell_Width * Zoom;
      end loop;
   end Draw;

   procedure Code (X, Y, Size, Ink : Natural; Mode : Rendering_Mode) is
      Line : constant Positive := Size + 6;
   begin
      Draw ("function Find (Id : Integer) return Boolean is", X, Y, Size, Mode, Ink);
      Draw ("begin", X, Y + Line, Size, Mode, Ink);
      Draw ("   return Id in 1 .. 100 and then Is_Open;", X, Y + 2 * Line, Size, Mode, Ink);
      Draw ("end Find;", X, Y + 3 * Line, Size, Mode, Ink);
   end Code;
begin
   for Mode in Rendering_Mode loop
      declare
         Left : constant Natural := 12 + Rendering_Mode'Pos (Mode) * 442;
         X : constant Natural := Left + 18;
      begin
         for J in 50 .. Height - 13 loop
            for I in Left .. Left + 429 loop
               Image (J, I) := (if J in 268 .. 389 then 27 else 255);
            end loop;
         end loop;
         Draw (Mode'Image, X, 12, 19, Classic);
         Draw ("12 px", X, 60, 13, Classic, 100);
         Code (X, 83, 12, 25, Mode);
         Draw ("14 px", X, 163, 13, Classic, 100);
         Code (X, 184, 14, 25, Mode);
         Draw ("14 px  /  dark", X, 276, 13, Classic, 170);
         Code (X, 300, 14, 235, Mode);
         Draw ("12 px  /  5x magnification", X, 404, 13, Classic, 100);
         Draw ("Find (Id)", X, 422, 12, Mode, Zoom => 5);
         Draw ("14 px  /  5x magnification", X, 519, 13, Classic, 100);
         Draw ("Il1 0O rn", X, 537, 14, Mode, Zoom => 5);
      end;
   end loop;
   Ada.Text_IO.Put_Line ("P2");
   Ada.Text_IO.Put_Line (Width'Image & Height'Image);
   Ada.Text_IO.Put_Line ("255");
   for J in Image'Range (1) loop
      for I in Image'Range (2) loop
         Ada.Text_IO.Put (Image (J, I)'Image);
         if I mod 16 = 15 then
            Ada.Text_IO.New_Line;
         end if;
      end loop;
   end loop;
end Compare_Quality;
