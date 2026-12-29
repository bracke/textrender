package Textrender.Fonts.Native is
   function Available return Boolean;

   --  Emit a hinted path in pixel coordinates. False emits nothing.
   function Outline
     (F : Font; Glyph : Natural; Size : Positive;
      Emit : not null access procedure (S : Outline_Segment)) return Boolean;
end Textrender.Fonts.Native;
