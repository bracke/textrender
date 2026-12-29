with Textrender.Fonts;
with Textrender.Atlases;

private package Textrender.Quality is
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
      M       : out Glyph_Metric) return Status_Code;
end Textrender.Quality;
