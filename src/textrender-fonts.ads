with Ada.Streams;
with Interfaces;

package Textrender.Fonts is

   subtype Codepoint is Natural range 0 .. 16#10FFFF#;

   type Font is private;

   type Load_Result is
     (Loaded,
      Load_Failed,
      Invalid_Input);

   type Glyph_Lookup_Result is
     (Glyph_Found,
      Glyph_Used_Fallback,
      Glyph_Not_Found);

   type Glyph_Bounds is record
      X_Min : Integer := 0;
      Y_Min : Integer := 0;
      X_Max : Integer := 0;
      Y_Max : Integer := 0;
   end record;

   type Glyph_Info is record
      Glyph_Index       : Natural := 0;
      Bounds            : Glyph_Bounds;
      Advance_X         : Natural := 0;
      Left_Side_Bearing : Integer := 0;
      Is_Empty          : Boolean := True;
      Used_Fallback     : Boolean := False;
   end record;

   procedure Reset (F : in out Font);

   function Load
     (F    : in out Font;
      Path : String) return Load_Result;

   function Loaded (F : Font) return Boolean;

   function Units_Per_Em (F : Font) return Positive;

   function Ascent (F : Font) return Integer;
   function Descent (F : Font) return Integer;
   function Line_Gap (F : Font) return Integer;

   function Lookup_Glyph
     (F : Font;
      C : Codepoint;
      G : out Glyph_Info) return Glyph_Lookup_Result;

   function Lookup_Glyph_By_Index
     (F           : Font;
      Glyph_Index : Natural;
      G           : out Glyph_Info) return Glyph_Lookup_Result;

   function Has_Glyph
     (F : Font;
      C : Codepoint) return Boolean;

   function Num_Glyphs (F : Font) return Natural;

   --  The glyph index this font's character map gives a codepoint, reading no
   --  outline at all.
   --
   --  Lookup_Glyph cannot answer for a colour font: it reads the glyph's bounds
   --  from glyf to fill in the metrics, and a bitmap-only font has no glyf, so
   --  every codepoint came back Glyph_Not_Found however well the character map
   --  mapped it. This is the character map on its own.
   --
   --  @return True when the font maps C, with Glyph_Index set.
   function Glyph_Index_Of
     (F           : Font;
      C           : Codepoint;
      Glyph_Index : out Natural)
      return Boolean;

   --  A colour glyph as the font stores it: an encoded image, and where to put
   --  it. The image is NOT decoded here. Textrender rasterizes outlines; a
   --  colour glyph is a picture the font happens to carry, and decoding pictures
   --  is a different job with a different dependency -- so the bytes and the
   --  metrics come out and the caller supplies the decoder.
   --
   --  Both formats this reads store PNG: CBDT (Google, Noto Color Emoji) and
   --  sbix (Apple Color Emoji). sbix also allows JPEG ("jpg ") and TIFF
   --  ("tiff") pictures, which only a caller that asks for them (Any_Format of
   --  Colour_Bitmap_For) is given, so that a caller decoding PNG alone is never
   --  handed another format. COLR/CPAL is not one of them -- that is layered
   --  outlines rather than an image, and would go through the rasterizer.
   type Colour_Image_Format is (No_Colour_Image, Png_Colour_Image, Jpeg_Colour_Image, Tiff_Colour_Image);

   --  Which table a colour bitmap came from, which says what its bearings
   --  mean (see Colour_Bitmap).
   type Colour_Bitmap_Source is (Cbdt_Source, Sbix_Source);

   type Colour_Bitmap is record
      Format : Colour_Image_Format := No_Colour_Image;

      --  CBDT: Bearing_X is the image's left edge and Bearing_Y its top edge,
      --  up from the baseline. sbix: they are the image's bottom-left corner
      --  (originOffsetX, originOffsetY), y up from the baseline.
      Source : Colour_Bitmap_Source := Cbdt_Source;

      --  Where the encoded image sits in the font's own bytes.
      Data_Offset : Natural := 0;
      Data_Length : Natural := 0;

      --  The strike this came from, and the image's size in its pixels. Emoji
      --  strikes are large -- Noto's is 109 ppem with 136x128 bitmaps -- so a
      --  caller drawing at text size is downscaling substantially and should
      --  filter rather than drop pixels.
      Ppem   : Positive := 1;
      Width  : Natural := 0;
      Height : Natural := 0;

      --  Placement in the strike's pixels, as the font gives it: bearing from
      --  the pen position, and how far the pen then moves.
      Bearing_X : Integer := 0;
      Bearing_Y : Integer := 0;
      Advance   : Natural := 0;
   end record;

   --  Does this font carry colour bitmaps at all?
   function Has_Colour_Bitmaps (F : Font) return Boolean;

   --  A single layer of a layered colour glyph: which glyph to draw, and the
   --  colour to draw it in.
   type Colour_Layer is record
      Glyph_Index : Natural := 0;
      Red         : Natural := 0;
      Green       : Natural := 0;
      Blue        : Natural := 0;
      Alpha       : Natural := 255;
   end record;

   --  Does this font build its colour glyphs out of layers rather than pictures?
   --
   --  This is COLR/CPAL, which is what Segoe UI Emoji and Twemoji use: a glyph
   --  is a stack of ordinary outlines, each drawn in a colour from a palette.
   --  Nothing here needs decoding -- the layers are outlines this crate already
   --  rasterizes -- so unlike the picture formats it works with no decoder
   --  installed.
   function Has_Colour_Layers (F : Font) return Boolean;

   --  How many layers this glyph is built from; zero when it has none, which is
   --  normal, since only the emoji in such a font are layered.
   function Colour_Layer_Count
     (F           : Font;
      Glyph_Index : Natural)
      return Natural;

   --  One layer of a layered glyph, counted from zero.
   function Colour_Layer_At
     (F           : Font;
      Glyph_Index : Natural;
      Layer       : Natural)
      return Colour_Layer;

   --  COLR version 1: a paint graph rather than a flat layer list.
   --
   --  Version 0 is a run of (glyph, palette colour) pairs. Version 1 replaces
   --  that with a tree of paint nodes -- layers, transforms, and fills that may
   --  be gradients -- and a version 1 font's version 0 section is usually EMPTY,
   --  so reading only v0 draws nothing at all rather than something plainer.
   --
   --  Walking that tree is this crate's job; what comes out is a flat list of
   --  "draw this glyph, through this transform, with this fill", which is all a
   --  rasterizer needs.

   type Gradient_Kind is (Solid_Fill, Linear_Gradient, Radial_Gradient, Sweep_Gradient);

   type Colour_Stop is record
      Position : Float   := 0.0;
      Red      : Natural := 0;
      Green    : Natural := 0;
      Blue     : Natural := 0;
      Alpha    : Natural := 255;
   end record;

   Max_Colour_Stops : constant := 16;
   type Colour_Stop_Array is array (1 .. Max_Colour_Stops) of Colour_Stop;

   type Paint_Fill is record
      Kind : Gradient_Kind := Solid_Fill;

      --  Solid_Fill only.
      Red   : Natural := 0;
      Green : Natural := 0;
      Blue  : Natural := 0;
      Alpha : Natural := 255;

      --  Gradients. Points are in font units, before the draw's transform.
      Stops      : Colour_Stop_Array;
      Stop_Count : Natural := 0;
      X0, Y0     : Float := 0.0;
      X1, Y1     : Float := 0.0;
      X2, Y2     : Float := 0.0;
      Radius_0   : Float := 0.0;
      Radius_1   : Float := 0.0;

      --  Sweep_Gradient: the angles, in degrees counter-clockwise from the
      --  x axis, that the colour line's 0 and 1 fall on around (X0, Y0).
      Start_Angle : Float := 0.0;
      End_Angle   : Float := 0.0;
   end record;

   --  One glyph to draw, with the transform in force where it appeared.
   type Colour_Draw is record
      Glyph_Index : Natural := 0;
      XX          : Float := 1.0;
      XY          : Float := 0.0;
      YX          : Float := 0.0;
      YY          : Float := 1.0;
      DX          : Float := 0.0;
      DY          : Float := 0.0;
      Fill        : Paint_Fill;
   end record;

   Max_Colour_Draws : constant := 128;
   type Colour_Draw_Array is array (1 .. Max_Colour_Draws) of Colour_Draw;

   --  Does this font use the version 1 paint graph?
   function Has_Colour_Paints (F : Font) return Boolean;

   --  Has this particular glyph got a version 1 paint tree?
   function Has_Paint_Graph
     (F           : Font;
      Glyph_Index : Natural)
      return Boolean;

   --  Flatten this glyph's paint graph into drawing operations, in paint order.
   --
   --  False when the glyph has no version 1 paint. Count is clamped to
   --  Max_Colour_Draws; a glyph needing more is drawn as far as it goes, which
   --  is better than not at all.
   function Colour_Draws_For
     (F           : Font;
      Glyph_Index : Natural;
      Draws       : out Colour_Draw_Array;
      Count       : out Natural)
      return Boolean;

   --  Has this font got no outlines -- only colour or coverage bitmaps?
   --
   --  Noto Color Emoji is exactly this: no glyf, no loca, nothing to rasterize.
   --  So is a bitmap-only TrueType font of EBLC/EBDT strikes.
   --  Such a font loads, and every outline query answers empty rather than
   --  raising, so a caller can hold it in a fallback chain and ask it only for
   --  the codepoints it actually has.
   function Is_Bitmap_Only (F : Font) return Boolean;

   --  The colour glyph for this glyph index, at the strike best matching
   --  Pixel_Size: the smallest strike at least that big, or the largest strike
   --  when every one of them is smaller. Format is No_Colour_Image when this
   --  glyph has no bitmap -- which is normal, since strike coverage is sparse.
   --  Any_Format also offers sbix's JPEG and TIFF pictures; without it only PNG
   --  is offered, as before. A picture's size is read from its header (PNG's
   --  IHDR, the JPEG frame header, the first TIFF image directory); one whose
   --  size cannot be read, or is not 1 .. 16_384 on each side, is not offered.
   function Colour_Bitmap_For
     (F           : Font;
      Glyph_Index : Natural;
      Pixel_Size  : Positive;
      Any_Format  : Boolean := False)
      return Colour_Bitmap;

   --  Coverage bitmaps
   --  ----------------
   --  The embedded bitmaps of EBLC/EBDT (or Apple's bloc/bdat, the same
   --  format): strikes of one-bit monochrome or 2-, 4- or 8-bit grey glyphs,
   --  as bitmap-only TrueType fonts carry them. A font with such strikes and no
   --  outlines loads (Is_Bitmap_Only). Index formats 1 to 5 and image formats
   --  1, 2, 5, 6 and 7 are read, and composites (8, 9) of those; a composite
   --  inside a composite answers "no bitmap".

   --  A coverage glyph's size and placement in its strike.
   --  @field Found Whether the glyph has a bitmap in the chosen strike.
   --  @field Ppem The strike's pixels per em, vertically.
   --  @field Ppem_X The strike's pixels per em, horizontally.
   --  @field Bit_Depth 1, 2, 4 or 8.
   --  @field Width Columns, at most 255.
   --  @field Height Rows, at most 255.
   --  @field Bearing_X Left edge from the pen position, in strike pixels.
   --  @field Bearing_Y Top edge up from the baseline, in strike pixels.
   --  @field Advance How far the pen moves, in strike pixels.
   --  @field Strike The strike, for Read_Coverage.
   type Coverage_Bitmap is record
      Found     : Boolean := False;
      Ppem      : Positive := 1;
      Ppem_X    : Positive := 1;
      Bit_Depth : Positive := 1;
      Width     : Natural := 0;
      Height    : Natural := 0;
      Bearing_X : Integer := 0;
      Bearing_Y : Integer := 0;
      Advance   : Natural := 0;
      Strike    : Natural := 0;
   end record;

   --  Coverage, 0 (none) to 255 (full), row by row from the top.
   type Coverage_Buffer is array (Natural range <>) of Textrender.Alpha;

   --  @param F A loaded font.
   --  @return Whether F has EBLC/EBDT (or bloc/bdat) strikes.
   function Has_Coverage_Bitmaps (F : Font) return Boolean;

   --  The coverage bitmap of a glyph from the strike, among those holding
   --  it, best matching Pixel_Size: the smallest at least that big, or the
   --  largest when all are smaller. Found is False when no strike holds it.
   --
   --  @param F A loaded font.
   --  @param Glyph_Index The glyph.
   --  @param Pixel_Size The size wanted, in pixels per em.
   --  @return Its size and placement.
   function Coverage_Bitmap_For
     (F           : Font;
      Glyph_Index : Natural;
      Pixel_Size  : Positive)
      return Coverage_Bitmap;

   --  Decode a glyph's coverage bitmap.
   --
   --  @param F The font Bitmap came from.
   --  @param Glyph_Index The glyph Bitmap was asked for.
   --  @param Bitmap Coverage_Bitmap_For's answer, with Found True.
   --  @param Pixels Width * Height values, rows from the top.
   --  @return False when the bitmap data is malformed or truncated.
   function Read_Coverage
     (F           : Font;
      Glyph_Index : Natural;
      Bitmap      : Coverage_Bitmap;
      Pixels      : out Coverage_Buffer)
      return Boolean
   with Pre => Bitmap.Found and then Pixels'Length = Bitmap.Width * Bitmap.Height;

   function Glyph_Data_Range
     (F           : Font;
      Glyph_Index : Natural;
      First       : out Natural;
      Last        : out Natural) return Boolean;

   function Has_Bytes
     (F      : Font;
      Offset : Natural;
      Count  : Natural) return Boolean;

   function Byte_At
     (F      : Font;
      Offset : Natural) return Natural;

   function U16
     (F      : Font;
      Offset : Natural) return Natural;

   function I16
     (F      : Font;
      Offset : Natural) return Integer;

   --  Faces
   --  -----
   --  A .ttc or .otc collection holds several faces in one file. Load (F, Path)
   --  opens the first; these open any of them.

   --  How many faces a font file holds: the collection's count for a .ttc or
   --  .otc, 1 for a single font, 0 when the file cannot be read or is not a
   --  font. The faces are not opened, so one counted may still fail to load.
   --
   --  @param Path The font file.
   --  @return The number of faces.
   function Face_Count (Path : String) return Natural;

   --  A font path may name one face of a collection as File#N, N counted
   --  from 0 ("NotoSansCJK-Regular.ttc#5"): Load (F, Path) opens that face.
   --  A path naming a file that exists is the file itself, whatever its name.

   --  The file a font path names.
   --
   --  @param Path A font path, perhaps ending in #N.
   --  @return Path without its #N when it has one and the file is there.
   function Face_File (Path : String) return String;

   --  The face a font path names.
   --
   --  @param Path A font path, perhaps ending in #N.
   --  @return N when Path ends in #N and Face_File is not Path; else 0.
   function Face_Index (Path : String) return Natural;

   --  A path naming one face of a collection.
   --
   --  @param File The collection file.
   --  @param Face_Index The face, counted from 0.
   --  @return File for face 0, else File#Face_Index.
   function Face_Path (File : String; Face_Index : Natural) return String;

   --  Load face Face_Index of a font file, counted from 0: a collection's
   --  faces in its order; a single font has only face 0.
   --
   --  @param F The font, reset first.
   --  @param Path The font file.
   --  @param Face_Index Which face.
   --  @return Loaded, Load_Failed (also when the file has no such face), or
   --  Invalid_Input for an empty path.
   function Load
     (F          : in out Font;
      Path       : String;
      Face_Index : Natural) return Load_Result;

   --  Load a font file without copying it: the host maps it into memory, so
   --  only what is drawn from is read, programs with the same font open share
   --  it, and the memory is the host's to take back. For a font installed on
   --  the host, which is replaced whole; not for a file that may be cut short
   --  or written over while the font is in use, as reading past a mapped
   --  file's new end stops the program. Where the host cannot map it, the
   --  file is read as Load reads it.
   --
   --  @param F The font, reset first.
   --  @param Path A font path, perhaps ending in #N (Face_File).
   --  @return As Load.
   function Load_Mapped
     (F    : in out Font;
      Path : String) return Load_Result;

   --  Outlines
   --  --------
   --  A face draws with TrueType quadratic outlines (glyf) or, in an OpenType
   --  font with PostScript outlines, CFF or CFF2 Type 2 charstrings: cubic
   --  curves, subroutines, CID-keyed font dicts with FDSelect, seac accents,
   --  and a CFF2 variable font's blends at its default instance. A font read
   --  by Load_Type1 draws with Type 1 charstrings. Hints are ignored. A
   --  colour bitmap font may have none.
   type Outline_Format is
     (No_Outlines,
      TrueType_Outlines,
      CFF_Outlines,
      CFF2_Outlines,
      Type1_Outlines);

   --  Which outlines a loaded font draws with.
   --
   --  @param F The font.
   --  @return The format; No_Outlines when F is not loaded or has bitmaps only.
   function Outlines (F : Font) return Outline_Format;

   --  A glyph's advance width as hmtx gives it, in font units, reading
   --  nothing else (Lookup_Glyph takes a composite glyph's from the component
   --  it names with USE_MY_METRICS).
   --
   --  @param F The font.
   --  @param Glyph_Index The glyph.
   --  @return The advance; 0 when F is not loaded or has no such glyph.
   function Advance_Width
     (F           : Font;
      Glyph_Index : Natural) return Natural;

   --  Kerning
   --  -------
   --  The horizontal adjustment between two glyphs set side by side. It comes
   --  from the GPOS 'kern' and 'dist' features of every script's default language system:
   --  pair adjustments in PairPos formats 1 and 2, also behind Extension
   --  lookups, summed over the feature's lookups, the first subtable covering
   --  the first glyph deciding within each. Only the first glyph's XAdvance is
   --  read. A font without GPOS kerning falls back to its legacy kern table:
   --  horizontal format 0 pairs. Device tables, language systems other than
   --  the default, and contextual or chained positioning are not read.

   --  @param F The font.
   --  @return Whether F has kerning this crate reads.
   function Has_Kerning (F : Font) return Boolean;

   --  @param F The font.
   --  @param Left The first glyph's index.
   --  @param Right The index of the glyph that follows it.
   --  @return What to add to Left's advance, in font units; 0 for none.
   function Kerning
     (F     : Font;
      Left  : Natural;
      Right : Natural) return Integer;

   --  Ligatures
   --  ---------

   --  Glyph indices in the order they are written.
   type Glyph_List is array (Positive range <>) of Natural;

   --  The one glyph a font's ligature substitutions (GSUB type 4, also behind
   --  Extension lookups) make of a whole sequence, as every script's default
   --  language system names them. Lookup flags are not read, and a sequence
   --  the font joins in steps is not joined.
   --
   --  @param Glyphs The sequence, two glyphs at least.
   --  @param Feature The feature: "ccmp" joins an emoji font's flags, skin tones and families.
   --  @return The ligature's glyph; 0 when F has none for exactly Glyphs.
   function Ligature
     (F       : Font;
      Glyphs  : Glyph_List;
      Feature : String := "ccmp") return Natural
   with Pre => Feature'Length = 4;

   --  Mark attachment
   --  ---------------
   --  Where a combining mark goes on the glyph before it, from the GPOS
   --  'mark', 'abvm' and 'blwm' features (mark-to-base, mark-to-ligature) and
   --  the 'mkmk' feature (mark-to-mark) of every script's default language system, format 1
   --  subtables, also behind Extension lookups. Anchor formats 1 to 3 are
   --  read for their coordinates only; device tables and contour points are
   --  not applied. GDEF mark classes and lookup flags are not read.

   --  @return Whether F has mark attachment this crate reads.
   function Has_Mark_Attachment (F : Font) return Boolean;

   --  Where Mark's origin goes relative to Base's origin, in font units, y up.
   --
   --  @param Base The glyph attached to: a base, a ligature, or a mark for Mark_To_Mark.
   --  @param Component For Mark_To_Ligature, which component, from 0; past the last means the last.
   --  @param Found Whether F attaches Mark to Base; DX and DY are 0 when not.
   procedure Mark_Offset
     (F         : Font;
      Base      : Natural;
      Mark      : Natural;
      Kind      : Mark_Attachment_Kind;
      Found     : out Boolean;
      DX, DY    : out Integer;
      Component : Natural := Natural'Last);

   --  Cursive attachment
   --  ------------------
   --  How two glyphs of a cursive script join, from the GPOS 'curs' feature
   --  of every script's default language system: format 1 subtables, also
   --  behind Extension lookups, anchor formats 1 to 3 for their coordinates.
   --  GDEF classes and lookup flags other than RightToLeft are not read.

   --  The exit anchor of Exit_Glyph and the entry anchor of Entry_Glyph, the
   --  glyph after it in logical order, in font units, from the first
   --  subtable that has both. Right_To_Left is the lookup's flag: when set
   --  the first glyph moves to meet the second, else the second the first.
   --
   --  @param Found Whether F joins the two; the rest is 0 or False when not.
   procedure Cursive
     (F                : Font;
      Exit_Glyph       : Natural;
      Entry_Glyph      : Natural;
      Found            : out Boolean;
      Exit_X, Exit_Y   : out Integer;
      Entry_X, Entry_Y : out Integer;
      Right_To_Left    : out Boolean);

   --  Vertical forms
   --  --------------
   --  The glyph a font draws in vertical writing in place of a horizontal
   --  one (rotated or repositioned punctuation, brackets and the prolonged
   --  sound mark of CJK fonts), from GSUB single substitutions under the
   --  'vrt2' feature, else under 'vert'.
   --
   --  Without a language (Default_Language) the features come from the DFLT
   --  script's default language system, or when it names neither, from every
   --  script's default language system: CJK fonts such as Noto Sans CJK name
   --  'vert' only under hani and kana, and each regional face of a collection
   --  makes its own region the default. With a language, the language system
   --  records of that tag come first: the DFLT script's, or when it names
   --  neither feature there, every script's ('vrt2' before 'vert' at each
   --  step); only when no record of the tag names either feature are the
   --  default language systems read as above. A language system's required
   --  feature counts when it is 'vrt2' or 'vert'. Lookup type 1 (formats 1
   --  and 2), also behind Extension lookups, applied in lookup list order,
   --  the first subtable covering the glyph deciding within each lookup.
   --  Other lookup types, GDEF and lookup flags are not read. Malformed data
   --  (a record of offset 0, an offset or index outside the table) means no
   --  substitution from that record. The default language's forms are read
   --  once when the font loads, a language's when Prepare_Vertical_Forms
   --  names it; another language's are read at each call.

   --  An OpenType language system tag: four characters, padded with spaces,
   --  such as "JAN ", "ZHS ", "ZHT ", "ZHH " or "KOR ".
   subtype Language_Tag is String (1 .. 4);

   --  No language: the default language systems only.
   Default_Language : constant Language_Tag := "dflt";

   --  @param F The font.
   --  @param Language The language whose forms are asked for.
   --  @return Whether F has vertical substitutions this crate reads for Language.
   function Has_Vertical_Forms (F : Font; Language : Language_Tag := Default_Language) return Boolean;

   --  @param F The font.
   --  @param Glyph A glyph's index.
   --  @param Language The language whose forms are asked for.
   --  @return The index of the glyph's vertical form; Glyph itself when F has none for it.
   function Vertical_Glyph
     (F        : Font;
      Glyph    : Natural;
      Language : Language_Tag := Default_Language) return Natural;

   --  Reads Language's vertical forms once, for the calls naming it that
   --  follow (one language besides the default is kept; preparing another
   --  replaces it). Nothing for a font not loaded.
   --
   --  @param F The font.
   --  @param Language The language.
   procedure Prepare_Vertical_Forms (F : in out Font; Language : Language_Tag);

   --  Where one of the face's tables starts in the font's bytes, for a caller
   --  reading a table this crate does not (GSUB, GPOS, GDEF, kern, name...)
   --  through Byte_At, U16 and I16 after Has_Bytes. A table whose directory
   --  entry runs past the end of the file is still given, as far as the file
   --  goes.
   --
   --  @param F The font.
   --  @param Tag The table's four-character tag, such as "GSUB".
   --  @return Its offset in the file; 0 when the face has no such table.
   function Table_Offset
     (F   : Font;
      Tag : String) return Natural;

   --  How many bytes of one of the face's tables are in the file.
   --
   --  @param F The font.
   --  @param Tag The table's four-character tag.
   --  @return Its length, cut at the end of the file; 0 when it has none.
   function Table_Length
     (F   : Font;
      Tag : String) return Natural;

   --  A point of an outline.
   type Outline_Point is record
      X : Long_Float := 0.0;
      Y : Long_Float := 0.0;
   end record;

   --  An affine map applied to an outline's points as they are read:
   --  X' = A X + C Y + E, Y' = B X + D Y + F. The identity gives font units,
   --  y up.
   type Outline_Matrix is record
      A, B, C, D, E, F : Long_Float;
   end record;

   Outline_Identity : constant Outline_Matrix := (1.0, 0.0, 0.0, 1.0, 0.0, 0.0);

   type Segment_Kind is
     (Move_To,
      Line_To,
      Quadratic_To,
      Cubic_To,
      Close_Path);

   --  One step of an outline. Move_To starts a contour at To; Line_To draws a
   --  line to To; Quadratic_To a quadratic Bezier through Control_1 to To;
   --  Cubic_To a cubic through Control_1 and Control_2 to To; Close_Path closes
   --  the contour back to where it started. Each step starts where the last
   --  ended.
   type Outline_Segment is record
      Kind      : Segment_Kind := Close_Path;
      Control_1 : Outline_Point;
      Control_2 : Outline_Point;
      To        : Outline_Point;
   end record;

   --  The most charstring operators one CFF glyph runs, subroutines and seac
   --  components included; a glyph past it is drawn as far as it got.
   Max_Charstring_Operators : constant := 50_000;

   --  How deep CFF subroutine calls nest (the Type 2 charstring limit).
   Max_Subroutine_Nesting : constant := 10;

   --  The deepest nesting a caller may allow: each level is a call frame.
   Max_Allowed_Nesting : constant := 64;

   --  Bounds on running one CFF glyph's charstrings.
   --
   --  @field Max_Operators Operators the glyph may run, its subroutines and
   --  seac components included.
   --  @field Max_Nesting How deep subroutine calls may nest (0: no calls).
   type Charstring_Bounds is record
      Max_Operators : Positive := Max_Charstring_Operators;
      Max_Nesting   : Natural range 0 .. Max_Allowed_Nesting := Max_Subroutine_Nesting;
   end record;

   Default_Charstring_Bounds : constant Charstring_Bounds := (others => <>);

   --  A glyph's outline, step by step, through Transform.
   --
   --  TrueType glyphs come out as lines and quadratics, every contour closed,
   --  a composite's components placed and transformed (nested at most eight
   --  deep, 64 components each); CFF and CFF2 glyphs as lines and cubics.
   --
   --  Every read is bounded, so a hostile or truncated font draws less, or
   --  nothing, rather than failing: CFF subroutines nest at most
   --  Max_Subroutine_Nesting deep, the argument stack holds what the format
   --  allows (48, or 513 for CFF2), a glyph runs at most
   --  Max_Charstring_Operators operators, and the points come from Budget.
   --  A TrueType simple glyph costs its point count, and is skipped whole when
   --  Budget cannot pay for it; a CFF point costs 1 (3 a cubic), and the glyph
   --  stops where Budget runs out.
   --
   --  @param F The font.
   --  @param Glyph_Index The glyph.
   --  @param Budget Points that may still be read; what was read is taken off.
   --  @param Emit Called with each step, in order.
   --  @param Transform Applied to every point as it is read, before
   --  TrueType's implied on-curve points are worked out; the identity gives
   --  font units.
   procedure Glyph_Outline
     (F           : Font;
      Glyph_Index : Natural;
      Budget      : in out Natural;
      Emit        : not null access procedure (Segment : Outline_Segment);
      Transform   : Outline_Matrix := Outline_Identity);

   --  Whether a glyph's outline came out whole.
   --
   --  @value Outline_Complete Every step of the glyph was emitted (an empty
   --  glyph, such as a space, is complete with no steps).
   --  @value Outline_No_Such_Glyph The font has no outlines, is not loaded, or
   --  has no glyph with this index; nothing was emitted.
   --  @value Outline_Budget_Exhausted The points budget ran out; what was
   --  emitted is only part of the glyph (a TrueType simple glyph emits nothing).
   --  @value Outline_Limit_Exceeded A structural bound was reached: charstring
   --  operators, subroutine nesting, composite depth or component count.
   --  @value Outline_Malformed The glyph's data is invalid or truncated: stack
   --  underflow or overflow, a missing subroutine or seac component, decreasing
   --  contour end points, data past the glyph's end, or an unreadable record.
   type Outline_Status is
     (Outline_Complete,
      Outline_No_Such_Glyph,
      Outline_Budget_Exhausted,
      Outline_Limit_Exceeded,
      Outline_Malformed);

   --  A glyph's outline as Glyph_Outline gives it, with whether it came out
   --  whole: a caller that must not show part of a glyph as if it were all of
   --  it checks Status. The first reason met is the one reported. An exception
   --  raised by Emit stops the outline and is propagated to the caller; no
   --  other exception leaves this procedure.
   --
   --  @param F The font.
   --  @param Glyph_Index The glyph.
   --  @param Budget Points that may still be read; what was read is taken off.
   --  @param Emit Called with each step, in order.
   --  @param Status Outline_Complete, or why the outline is not whole.
   --  @param Transform Applied to every point as it is read.
   procedure Glyph_Outline
     (F           : Font;
      Glyph_Index : Natural;
      Budget      : in out Natural;
      Emit        : not null access procedure (Segment : Outline_Segment);
      Status      : out Outline_Status;
      Transform   : Outline_Matrix := Outline_Identity);

   --  As Glyph_Outline with Status, with the caller's bounds on CFF and CFF2
   --  charstrings in place of Max_Charstring_Operators and
   --  Max_Subroutine_Nesting; a glyph past them stops with
   --  Outline_Limit_Exceeded. TrueType glyphs ignore Bounds.
   --
   --  @param F The font.
   --  @param Glyph_Index The glyph.
   --  @param Budget Points that may still be read; what was read is taken off.
   --  @param Emit Called with each step, in order.
   --  @param Status Outline_Complete, or why the outline is not whole.
   --  @param Bounds Operators of the whole glyph and subroutine nesting.
   --  @param Transform Applied to every point as it is read.
   procedure Glyph_Outline
     (F           : Font;
      Glyph_Index : Natural;
      Budget      : in out Natural;
      Emit        : not null access procedure (Segment : Outline_Segment);
      Status      : out Outline_Status;
      Bounds      : Charstring_Bounds;
      Transform   : Outline_Matrix := Outline_Identity);

   --  Fonts in memory
   --  ---------------
   --  A caller holding a font's bytes, such as one embedded in a document,
   --  loads it without a file. The bytes are copied; the caller's array may go
   --  away afterwards.

   --  Load face Face_Index of a TrueType, OpenType or collection font held in
   --  memory, exactly as Load reads it from a file.
   --
   --  @param F The font, reset first.
   --  @param Data The font file's bytes.
   --  @param Face_Index Which face of a collection, counted from 0.
   --  @return Loaded, Load_Failed, or Invalid_Input for empty Data.
   function Load_From_Memory
     (F          : in out Font;
      Data       : Ada.Streams.Stream_Element_Array;
      Face_Index : Natural := 0) return Load_Result;

   --  Load a bare CFF font -- a Compact Font Format table on its own, not in
   --  an OpenType wrapper, as a PDF embeds one (FontFile3 /Type1C or
   --  /CIDFontType0C). The first font of its Name INDEX is used, name-keyed or
   --  CID-keyed. Such a font has outlines and a charset but no character map
   --  and no horizontal metrics: Lookup_Glyph finds nothing and Advance_Width
   --  is 0, so the caller places glyphs by its own widths; Units_Per_Em is
   --  taken from the FontMatrix (1000 by default), Ascent, Descent and
   --  Line_Gap are 0.
   --
   --  @param F The font, reset first.
   --  @param Data The CFF bytes (major version 1).
   --  @return Loaded, Load_Failed, or Invalid_Input for empty Data.
   function Load_CFF
     (F    : in out Font;
      Data : Ada.Streams.Stream_Element_Array) return Load_Result;

   --  @param F The font.
   --  @return Whether F was loaded by Load_CFF.
   function Is_Bare_CFF (F : Font) return Boolean;

   --  Load a Type 1 font program: a PFB file, a PFA file, or the clear and
   --  encrypted parts of a PDF FontFile stream. The eexec part may be binary
   --  or hexadecimal. Only fixed tokens are read (/FontMatrix and /Encoding in
   --  the clear text, /lenIV, /Subrs and /CharStrings in the private part);
   --  no PostScript is run. Glyphs are the charstrings in the order of the
   --  font, .notdef moved to glyph 0 (an empty one made when the font has
   --  none). Like a bare CFF font it has no character map and no metrics:
   --  Lookup_Glyph finds nothing, Advance_Width is 0, Ascent, Descent and
   --  Line_Gap are 0; Units_Per_Em comes from the FontMatrix (1000 by
   --  default). Glyph_Of_Name, Glyph_Name, CFF_Encoding and Glyph_Of_Code
   --  read its charstring names and built-in encoding.
   --
   --  Outlines run its Type 1 charstrings (Outline_Format Type1_Outlines):
   --  every path and arithmetic operator, subroutines, seac accents, and the
   --  standard OtherSubrs natively -- flex as its two curves, hint
   --  replacement as subroutine 3; any other OtherSubr just returns its
   --  arguments. Hints are ignored. Charstring_Bounds bound the operators
   --  and subroutine nesting as for CFF.
   --
   --  @param F The font, reset first.
   --  @param Data The font program.
   --  @param Clear_Length Where the encrypted part starts (a PDF stream's
   --  /Length1), or 0 to find it after the eexec token. A Clear_Length whose
   --  clear text holds no eexec is ignored.
   --  @return Loaded, Load_Failed, or Invalid_Input for empty Data.
   function Load_Type1
     (F            : in out Font;
      Data         : Ada.Streams.Stream_Element_Array;
      Clear_Length : Natural := 0) return Load_Result;

   --  @param F The font.
   --  @return Whether F was loaded by Load_Type1.
   function Is_Type1 (F : Font) return Boolean;

   --  The map from glyph space (the units of Glyph_Outline's identity
   --  transform) to text space, where one unit is the em: a CFF or Type 1
   --  font's FontMatrix (by default a 0.001 scale), else a scale of
   --  1/Units_Per_Em.
   --
   --  @param F A loaded font.
   --  @return The matrix.
   function Font_Matrix (F : Font) return Outline_Matrix;

   --  CFF charsets and encodings
   --  --------------------------
   --  A CFF font, bare or in an OpenType font, names its glyphs through its
   --  charset: by glyph name (string id) in a name-keyed font, by CID in a
   --  CID-keyed one. These read that mapping; for a font without CFF outlines
   --  they find nothing. The predefined Expert and ExpertSubset charsets and
   --  the predefined Expert encoding are not mapped (lookups through them find
   --  nothing); ISOAdobe and StandardEncoding are.

   --  @param F The font.
   --  @return Whether its CFF outlines are CID-keyed (a ROS operator).
   function Is_CID_Keyed (F : Font) return Boolean;

   --  The glyph of a CID in a CID-keyed CFF font.
   --
   --  @param F The font.
   --  @param CID The character identifier.
   --  @param Glyph The glyph index when found; 0 otherwise.
   --  @return Whether the charset maps CID (CID 0 is glyph 0).
   function Glyph_Of_CID
     (F     : Font;
      CID   : Natural;
      Glyph : out Natural) return Boolean;

   --  The CID a CID-keyed CFF font's charset gives a glyph.
   --
   --  @param F The font.
   --  @param Glyph The glyph index.
   --  @param CID Its CID when found; 0 otherwise.
   --  @return Whether the charset names Glyph (glyph 0 is CID 0).
   function CID_Of_Glyph
     (F     : Font;
      Glyph : Natural;
      CID   : out Natural) return Boolean;

   --  The glyph a glyph name names in a name-keyed CFF font.
   --
   --  @param F The font.
   --  @param Name A glyph name, such as "Aacute".
   --  @param Glyph The glyph index when found; 0 otherwise.
   --  @return Whether the charset has the name (".notdef" is glyph 0).
   function Glyph_Of_Name
     (F     : Font;
      Name  : String;
      Glyph : out Natural) return Boolean;

   --  A glyph's name in a name-keyed CFF font.
   --
   --  @param F The font.
   --  @param Glyph The glyph index.
   --  @return Its name; "" when the font has none for it.
   function Glyph_Name (F : Font; Glyph : Natural) return String;

   --  Which built-in encoding a name-keyed CFF font has.
   --
   --  @value No_Encoding The font has no CFF outlines, or is CID-keyed.
   --  @value Standard_Encoding The predefined StandardEncoding.
   --  @value Expert_Encoding The predefined ExpertEncoding (not mapped).
   --  @value Custom_Encoding An encoding of the font's own.
   type Builtin_Encoding is (No_Encoding, Standard_Encoding, Expert_Encoding, Custom_Encoding);

   --  @param F The font.
   --  @return Its CFF built-in encoding.
   function CFF_Encoding (F : Font) return Builtin_Encoding;

   --  The glyph a one-byte character code selects through the CFF font's
   --  built-in encoding (supplements included).
   --
   --  @param F The font.
   --  @param Code The code, 0 .. 255.
   --  @param Glyph The glyph index when found; 0 otherwise.
   --  @return Whether the encoding maps Code to a glyph of the font.
   function Glyph_Of_Code
     (F     : Font;
      Code  : Natural;
      Glyph : out Natural) return Boolean;

private

   type Font_Buffer is array (Positive range <>) of Interfaces.Unsigned_8;
   type Font_Buffer_Access is access all Font_Buffer;

   --  A mapped font file (Load_Mapped): Data reaches its bytes through the
   --  bounds kept here.
   type Font_Mapping;
   type Font_Mapping_Access is access Font_Mapping;

   type Table_Info is record
      Found  : Boolean := False;
      Offset : Natural := 0;
      Length : Natural := 0;
   end record;

   --  A GPOS pair-adjustment subtable the 'kern' or 'dist' feature selects, and the
   --  lookup it belongs to: a lookup's subtables are consecutive.
   Max_Kern_Subtables : constant := 128;
   type Kern_Subtable is record
      Lookup : Natural := 0;
      Offset : Natural := 0;
   end record;
   type Kern_Subtable_Array is array (1 .. Max_Kern_Subtables) of Kern_Subtable;

   --  A GPOS mark attachment subtable the 'mark', 'mkmk', 'abvm' or 'blwm' feature selects,
   --  the lookup it belongs to, and its lookup type (4, 5 or 6).
   Max_Mark_Subtables : constant := 256;
   type Mark_Subtable is record
      Lookup : Natural := 0;
      Offset : Natural := 0;
      Kind   : Natural := 0;
   end record;
   type Mark_Subtable_Array is array (1 .. Max_Mark_Subtables) of Mark_Subtable;

   --  A GPOS cursive attachment subtable (format 1) the 'curs' feature
   --  selects, and whether its lookup has the RightToLeft flag.
   Max_Cursive_Subtables : constant := 32;
   type Cursive_Subtable is record
      Offset        : Natural := 0;
      Right_To_Left : Boolean := False;
   end record;
   type Cursive_Subtable_Array is array (1 .. Max_Cursive_Subtables) of Cursive_Subtable;

   --  A GSUB single substitution subtable the 'vrt2' or 'vert' feature
   --  selects, and the lookup it belongs to; kept sorted by lookup.
   Max_Vertical_Subtables : constant := 64;
   type Vertical_Subtable is record
      Lookup : Natural := 0;
      Offset : Natural := 0;
   end record;
   type Vertical_Subtable_Array is array (1 .. Max_Vertical_Subtables) of Vertical_Subtable;

   --  The vertical substitution subtables of one language: the first
   --  Primary are vrt2's, the rest vert's, each part in lookup order.
   type Vertical_Index is record
      Subtables : Vertical_Subtable_Array;
      Count     : Natural := 0;
      Primary   : Natural := 0;
   end record;

   --  A CFF INDEX: its count, offset size, where its offsets start and where
   --  its data starts (one byte before the first item, as offsets count
   --  from 1).
   type Index_Info is record
      Count      : Natural := 0;
      Off_Size   : Natural := 0;
      Offsets_At : Natural := 0;
      Data_At    : Natural := 0;
   end record;

   Max_Font_Dicts : constant := 256;
   Max_Regions    : constant := 64;

   type Subrs_Array is array (0 .. Max_Font_Dicts - 1) of Index_Info;
   type Natural_Array is array (Natural range <>) of Natural;

   --  What a CFF or CFF2 table's outlines need, parsed when the font loads.
   type CFF_Info is record
      Present      : Boolean := False;
      Version_2    : Boolean := False;
      Char_Strings : Index_Info;
      Global_Subrs : Index_Info;
      --  The local subroutines of each font dict (a font that is not
      --  CID-keyed has one), and each one's default vsindex (CFF2).
      Local_Subrs  : Subrs_Array;
      VS_Index     : Natural_Array (0 .. Max_Font_Dicts - 1) := [others => 0];
      FD_Count     : Natural := 1;
      FD_Select    : Natural := 0;
      --  The charset's offset (0, 1, 2 for the predefined ones), for seac.
      Charset      : Natural := 0;
      --  The String INDEX (CFF only), for glyph names.
      Strings      : Index_Info;
      --  The encoding: 0 Standard, 1 Expert, else where a custom one starts.
      Encoding     : Natural := 0;
      --  Whether the top DICT has ROS: CID-keyed.
      CID_Keyed    : Boolean := False;
      --  The top DICT's FontMatrix.
      Matrix       : Outline_Matrix := (0.001, 0.0, 0.0, 0.001, 0.0, 0.0);
      --  CFF2: the regions of each item variation data, what a blend's
      --  deltas are counted by.
      Regions      : Natural_Array (0 .. Max_Regions - 1) := [others => 0];
      Region_Sets  : Natural := 0;
   end record;

   --  A Type 1 font, as Load_Type1 rebuilds it in the font's buffer: the
   --  decrypted charstrings, subroutines and glyph names, and tables of
   --  big-endian 32-bit offsets and lengths into them.
   --
   --  @field Present Whether the font is a Type 1 font.
   --  @field Glyphs_At Per glyph (0 is .notdef): name offset, name length,
   --  charstring offset, charstring length.
   --  @field Subrs_At Per subroutine: offset, length (both 0 when absent).
   --  @field Subr_Count How many subroutines the font declares.
   --  @field Encoding_At 256 16-bit glyph indices of the built-in encoding (0: none).
   --  @field Standard Whether the built-in encoding is StandardEncoding.
   --  @field Matrix The FontMatrix.
   type Type1_Info is record
      Present     : Boolean := False;
      Glyphs_At   : Natural := 0;
      Subrs_At    : Natural := 0;
      Subr_Count  : Natural := 0;
      Encoding_At : Natural := 0;
      Standard    : Boolean := True;
      Matrix      : Outline_Matrix := (0.001, 0.0, 0.0, 0.001, 0.0, 0.0);
   end record;

   type Font is record
      Is_Loaded : Boolean := False;

      --  Loaded by Load_CFF: no sfnt tables at all.
      Bare_CFF : Boolean := False;

      Data : Font_Buffer_Access := null;
      --  What Data views when the file is mapped; null when Data is a copy.
      Mapping : Font_Mapping_Access := null;

      --  Where the sfnt offset table starts. Zero for a plain .ttf/.otf; for a .ttc
      --  collection (which begins with a "ttcf" header and a list of face offsets) it is
      --  the offset of the first face. Everything that reads the table directory adds it.
      Sfnt_Base : Natural := 0;

      Head_Table : Table_Info;
      Hhea_Table : Table_Info;
      Maxp_Table : Table_Info;
      Hmtx_Table : Table_Info;
      Cmap_Table : Table_Info;
      Loca_Table : Table_Info;
      Glyf_Table : Table_Info;

      --  Colour bitmap strikes. CBLC indexes them and CBDT holds the images;
      --  sbix carries both in one table. A font may have neither, either, or --
      --  in the case of the emoji fonts -- these and no outlines at all.
      Cblc_Table : Table_Info;
      Cbdt_Table : Table_Info;
      Sbix_Table : Table_Info;
      Colr_Table : Table_Info;
      Cpal_Table : Table_Info;

      --  Coverage bitmap strikes: EBLC indexes them and EBDT holds the images
      --  (or bloc and bdat).
      Eblc_Table : Table_Info;
      Ebdt_Table : Table_Info;

      --  What the outlines are, and for CFF and CFF2 what drawing them needs.
      Outline_Kind : Outline_Format := No_Outlines;
      CFF          : CFF_Info;
      T1           : Type1_Info;

      Units_Per_Em_V        : Positive := 1;
      Index_To_Loc_Format_V : Integer := 0;
      Number_Of_HMetrics_V  : Natural := 0;
      Num_Glyphs_V          : Natural := 0;

      Ascent_V   : Integer := 0;
      Descent_V  : Integer := 0;
      Line_Gap_V : Integer := 0;

      --  Kerning, found when the font loads: GPOS subtables, or else the
      --  legacy kern table.
      Kern_Subtables : Kern_Subtable_Array;
      Kern_Count     : Natural := 0;
      Legacy_Kern    : Table_Info;

      --  Mark attachment, found when the font loads.
      Mark_Subtables : Mark_Subtable_Array;
      Mark_Count     : Natural := 0;
      Cursive_Subtables : Cursive_Subtable_Array;
      Cursive_Count     : Natural := 0;

      --  Vertical forms, found when the font loads, and the GSUB table they
      --  must lie in; and those of the language last prepared.
      Gsub_Table        : Table_Info;
      Vertical          : Vertical_Index;
      Prepared_Language : Language_Tag := Default_Language;
      Language_Vertical : Vertical_Index;
   end record;

   --  Reads that answer 0 beyond the end of the font rather than raise, for
   --  the outline readers, which a hostile or truncated font must not stop.
   function Safe_U8 (F : Font; Offset : Natural) return Natural is
     (if Has_Bytes (F, Offset, 1) then Natural (F.Data (Offset + 1)) else 0);

   function Safe_U16 (F : Font; Offset : Natural) return Natural is
     (if Has_Bytes (F, Offset, 2) then Natural (F.Data (Offset + 1)) * 256 + Natural (F.Data (Offset + 2)) else 0);

   function Safe_I16 (F : Font; Offset : Natural) return Integer is
     (if Safe_U16 (F, Offset) >= 32_768 then Safe_U16 (F, Offset) - 65_536 else Safe_U16 (F, Offset));

   --  0 also when the value does not fit a Natural.
   function Safe_U32 (F : Font; Offset : Natural) return Natural is
     (if Safe_U16 (F, Offset) >= 32_768 then 0 else Safe_U16 (F, Offset) * 65_536 + Safe_U16 (F, Offset + 2));

   --  The map applying R first, then L.
   function "*" (L, R : Outline_Matrix) return Outline_Matrix is
     (A => L.A * R.A + L.C * R.B,
      B => L.B * R.A + L.D * R.B,
      C => L.A * R.C + L.C * R.D,
      D => L.B * R.C + L.D * R.D,
      E => L.A * R.E + L.C * R.F + L.E,
      F => L.B * R.E + L.D * R.F + L.F);

   --  A point mapped.
   function Apply (M : Outline_Matrix; P : Outline_Point) return Outline_Point is
     ((M.A * P.X + M.C * P.Y + M.E, M.B * P.X + M.D * P.Y + M.F));

end Textrender.Fonts;
