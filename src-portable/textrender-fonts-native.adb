package body Textrender.Fonts.Native is
   function Available return Boolean is (False);

   function Outline
     (F : Font; Glyph : Natural; Size : Positive;
      Emit : not null access procedure (S : Outline_Segment)) return Boolean
   is
      pragma Unreferenced (F, Glyph, Size, Emit);
   begin
      return False;
   end Outline;
end Textrender.Fonts.Native;
