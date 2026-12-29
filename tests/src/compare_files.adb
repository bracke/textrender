with Ada.Command_Line;
with Ada.Text_IO;
with Ada.Numerics.Elementary_Functions; use Ada.Numerics.Elementary_Functions;
with Textrender; use Textrender;

--  Text-only proof of Files at display scale 1.0. Write a PPM to stdout.
procedure Compare_Files is
   type Colour is array (1 .. 3) of Natural range 0 .. 255;
   Main : constant Colour := [26, 28, 31];
   Toolbar : constant Colour := [18, 20, 23];
   Selected : constant Colour := [36, 54, 79];
   Text : constant Colour := [219, 222, 224];
   Muted : constant Colour := [148, 153, 158];
   Width : constant := 864;
   Height : constant := 568;
   type Sheet is array (0 .. Height - 1, 0 .. Width - 1) of Colour;
   type Sheet_Access is access Sheet;
   Image : constant Sheet_Access := new Sheet'[others => [others => Main]];
   R : Renderer;
   Font : constant String :=
     (if Ada.Command_Line.Argument_Count = 0 then "/usr/share/fonts/truetype/noto/NotoSansMono-Regular.ttf"
      else Ada.Command_Line.Argument (1));

   procedure Setup (Size : Positive; Mode : Rendering_Mode) is
      Line : constant Positive := Size * 5 / 4;
   begin
      R.Set_Rendering_Options ((Mode => Mode, others => <>));
      if R.Load_Font (Font, Size, Line / 2, Line, 1024, 1024) /= Success then
         raise Program_Error;
      end if;
   end Setup;

   procedure Fill (X, Y, W, H : Natural; Value : Colour) is
   begin
      for J in Y .. Y + H - 1 loop
         for I in X .. X + W - 1 loop
            Image (J, I) := Value;
         end loop;
      end loop;
   end Fill;

   --  Guikit converts its palette to linear light before blending into
   --  the sRGB swapchain. Here we start with the rounded palette bytes.
   function Linear (Byte : Natural) return Float is
      S : constant Float := Float (Byte) / 255.0;
   begin
      return (if S <= 0.04045 then S / 12.92 else ((S + 0.055) / 1.055) ** 2.4);
   end Linear;

   function Encoded (L : Float) return Natural is
     (Natural (255.0 * (if L <= 0.0031308 then L * 12.92 else 1.055 * L ** (1.0 / 2.4) - 0.055)));

   procedure Label (Value : String; X, Y : Natural; Ink : Colour := Text) is
      M : Glyph_Metric;
      Pen : Natural := X;
   begin
      for C of Value loop
         if R.Get_Glyph (Character'Pos (C), M) /= Success then
            raise Program_Error;
         end if;
         declare
            P : constant Glyph_Placement := R.Place_Glyph_In_Cell (M, Float (Pen), Float (Y));
            --  Match Guikit.Text.Build_Glyphs.Pixel_Snapped for positive positions.
            Left : constant Integer := Integer (P.X);
            Top : constant Integer := Integer (P.Y);
         begin
            for J in 0 .. M.H - 1 loop
               for I in 0 .. M.W - 1 loop
                  declare
                     A : constant Natural := Natural (R.Atlas_Pixels ((M.Y + J) * R.Atlas_Width + M.X + I));
                     Weight : constant Float := Float (A) / 255.0;
                     Pixel : Colour renames Image (Top + J, Left + I);
                  begin
                     for K in Pixel'Range loop
                        Pixel (K) := Encoded (Linear (Ink (K)) * Weight +
                                               Linear (Pixel (K)) * (1.0 - Weight));
                     end loop;
                  end;
               end loop;
            end loop;
         end;
         Pen := Pen + R.Cell_Width;
      end loop;
   end Label;

   procedure Panel (Mode : Rendering_Mode; Size, Y : Positive) is
      Base : constant Natural := Rendering_Mode'Pos (Mode) * (Width / 2);
      X : constant Natural := Base + 21;
      Gap : constant Positive := Size * 5 / 4 + 8;
      Zoom : constant Positive := (if Size = 13 then 4 else 3);
   begin
      Setup (13, Classic);
      Label ((if Size = 13 then "13 px    Saved settings    8 x 16 cells"
              else "16 px    App defaults     10 x 20 cells"), X, Y, Muted);
      Setup (Size, Mode);
      Fill (Base + 8, Y + 24 + Gap, 416, Gap, Selected);
      Label ("files-rendering-text.adb", X, Y + 28);
      Label ("files-application-windows.ads", X, Y + 28 + Gap);
      Label ("README.md", X, Y + 28 + 2 * Gap);
      Label ("Report_2026-12-29_001.pdf", X, Y + 28 + 3 * Gap);
      Setup (13, Classic);
      Label ((if Size = 13 then "4x" else "3x") & "  /  first row", X, Y + 29 + Gap * 4, Muted);
      for J in 0 .. Size * 5 / 4 - 1 loop
         for I in 0 .. 12 * (Size * 5 / 4 / 2) - 1 loop
            Fill (X + I * Zoom, Y + 51 + Gap * 4 + J * Zoom, Zoom, Zoom, Image (Y + 28 + J, X + I));
         end loop;
      end loop;
   end Panel;
begin
   Fill (0, 0, Width, 46, Toolbar);
   Fill (Width / 2 - 1, 0, 2, Height, Toolbar);
   Fill (0, 295, Width, 2, Toolbar);
   Setup (16, Classic);
   Label ("CLASSIC", 21, 12);
   Label ("ENHANCED", Width / 2 + 21, 12);
   for Mode in Rendering_Mode loop
      Panel (Mode, 13, 61);
      Panel (Mode, 16, 311);
   end loop;
   Ada.Text_IO.Put_Line ("P3");
   Ada.Text_IO.Put_Line (Width'Image & Height'Image);
   Ada.Text_IO.Put_Line ("255");
   for J in Image'Range (1) loop
      for I in Image'Range (2) loop
         for C of Image (J, I) loop
            Ada.Text_IO.Put (C'Image);
         end loop;
         if I mod 6 = 5 then
            Ada.Text_IO.New_Line;
         end if;
      end loop;
   end loop;
end Compare_Files;
