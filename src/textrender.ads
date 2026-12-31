------------------------------------------------------------------------------
--  Textrender
--
--  Overview
--  --------
--  Textrender is a minimal TrueType and OpenType glyph rasterization library
--  designed for grid-based, monospaced text editors.
--
--  The library converts Unicode codepoints into alpha-masked glyph bitmaps
--  stored in a single atlas. It also provides the metrics required to place
--  those glyphs correctly within a fixed grid.
--
--  Design Goals
--  ------------
--  - Deterministic and simple rendering pipeline
--  - Minimal feature set tailored to editor use
--  - No hidden layout or shaping logic
--  - Stable and predictable metrics for grid placement
--
--  Textrender intentionally avoids general-purpose text layout concerns and
--  instead focuses on reliable glyph rendering and placement.
--
--  Rendering Model
--  ---------------
--  The rendering pipeline is:
--
--     Codepoint → Glyph → Rasterization → Atlas → Placement
--
--  - Glyphs are rasterized on first use and cached in the atlas
--  - The atlas stores 8-bit alpha coverage values
--  - Metrics are returned separately from bitmap data
--  - The caller is responsible for drawing and layout
--
--  Placement is baseline-based:
--
--     Baseline_Y = Cell_Y + Baseline_In_Cell (R)
--     Glyph_X    = Cell_X + Bearing_X
--     Glyph_Y    = Baseline_Y - Bearing_Y
--
--  Scope
--  -----
--  Textrender supports:
--  - TrueType outlines (glyf/loca)
--  - CFF and CFF2 outlines (OpenType .otf): Type 2 charstrings with
--    subroutines, CID-keyed fonts, seac accents, and a CFF2 variable font
--    at its default instance; the default renderer ignores hints
--  - Every face of a .ttc/.otc collection (Textrender.Fonts.Load with a
--    face index, Face_Count)
--  - A glyph's outline as path segments in font units
--    (Textrender.Fonts.Glyph_Outline), for callers drawing it themselves
--  - Unicode mapping via cmap
--  - Composite glyphs with transforms
--  - Grayscale anti-aliasing
--  - Embedded bitmap strikes (EBLC/EBDT, or bloc/bdat): monochrome and
--    2/4/8-bit grey glyphs, for bitmap-only fonts too
--    (Textrender.Fonts.Coverage_Bitmap_For, Read_Coverage)
--
--  Emoji Support
--  -------------
--  Textrender supports monochrome emoji and symbol glyphs when they are
--  provided as standard TrueType outlines (glyf table).
--
--  Colour glyphs of CBDT/CBLC and sbix are located (Colour_Bitmap_For)
--  and drawn only through a caller-supplied PNG decoder (Set_Image_Decoder).
--
--  Textrender does not support:
--    - Color emoji formats beyond that (COLR/CPAL is read for layered
--      outlines only; SVG not at all)
--    - Emoji sequences within Get_Glyph (Get_Colour_Sequence joins them)
--    - Variation selectors
--    - Multi-codepoint grapheme clusters
--
--  Pair kerning is read (Kerning, Textrender.Fonts.Kerning): GPOS pair
--  adjustments under the 'kern' feature, or a legacy kern table. Applying it
--  is the caller's layout decision.
--
--  Vertical forms are read (Textrender.Fonts.Vertical_Glyph): GSUB single
--  substitutions under 'vrt2', then 'vert' for a glyph vrt2 leaves alone,
--  for callers setting text in vertical lines; of the default language
--  systems, or of an OpenType
--  language system ("JAN ", "ZHS ", "ZHT ", "ZHH ", "KOR "...) the caller names.
--
--  Textrender does not support:
--  - Shaping (GSUB beyond the single substitutions of vertical forms), or
--    GPOS positioning beyond pair kerning, mark and cursive attachment
--  - Variable font instances other than the default
--  - Complex text layout
--
--  Unsupported emoji are rendered via the normal fallback glyph mechanism.
--  These features are intentionally out of scope.
--
--  Usage Model
--  -----------
--  Typical usage:
--
--     R : Renderer;
--     Load_Font (R, ...);
--     for each codepoint:
--        Get_Glyph (R, ...);
--        Place_Glyph_In_Cell (R, ...);
--        draw from atlas
--
--  All text decoding (e.g. UTF-8) and layout decisions are handled by the
--  caller.
--
--  A Renderer holds a primary font face plus an optional ordered chain of
--  fallback fonts (see Add_Fallback_Font), all sharing one atlas. Per-glyph
--  fallback picks, per codepoint, the first font in the chain that has it.
--  Hold multiple Renderer values to mix regular, bold, italic, etc.
--
--  Thread Safety
--  -------------
--  Textrender is not thread-safe. A single Renderer must not be touched from
--  multiple threads concurrently.
--
------------------------------------------------------------------------------
private with Ada.Finalization;

package Textrender is

   --  Unicode scalar value accepted by Textrender.
   --
   --  Textrender does not decode UTF-8. The caller is responsible for decoding
   --  text into codepoints before calling Get_Glyph.
   subtype Codepoint is Natural range 0 .. 16#10FFFF#;

   --  Result of public Textrender operations.
   --
   --  Rasterize_Failed indicates that the glyph was found in the font and the
   --  atlas had space, but the rasterizer rejected the outline (for example, a
   --  malformed composite glyph). The returned metric is degenerate (W = H = 0)
   --  so callers can treat the glyph as non-drawable and fall back as needed.
   type Status_Code is
     (Success,
      Font_Not_Loaded,
      Font_Load_Failed,
      Glyph_Missing,
      Atlas_Full,
      Rasterize_Failed,
      Invalid_Input);

   --  How a combining mark attaches to the glyph before it: to a base, to a
   --  ligature's component, or to another mark (GPOS lookup types 4, 5, 6).
   type Mark_Attachment_Kind is (Mark_To_Base, Mark_To_Ligature, Mark_To_Mark);

   --  8-bit alpha value.
   --
   --  0 means fully transparent.
   --  255 means fully covered.
   type Alpha is mod 2 ** 8;

   --  Linear row-major alpha buffer.
   --
   --  The buffer length is Atlas_Width * Atlas_Height.
   type Alpha_Buffer is array (Natural range <>) of Alpha;

   --  Glyph atlas placement and baseline-relative metrics.
   type Glyph_Metric is record
      --  Pixel-space rectangle inside the atlas. Always integer-valued.
      X : Natural;
      Y : Natural;
      W : Natural;
      H : Natural;

      --  Normalized atlas coordinates in the range 0.0 .. 1.0.
      U0 : Float;
      V0 : Float;
      U1 : Float;
      V1 : Float;

      --  Horizontal advance in pixels.
      --
      --  In a grid editor, cursor movement should normally use Cell_Width
      --  rather than Advance_X. This value is still exposed for diagnostics
      --  and font-metric inspection.
      Advance_X : Float;

      --  Horizontal offset from the cell origin to the glyph bitmap.
      Bearing_X : Float;

      --  Vertical offset from baseline upward to glyph bitmap top.
      Bearing_Y : Float;
   end record;

   --  Pixel-space placement for drawing a glyph bitmap.
   type Glyph_Placement is record
      X : Float;
      Y : Float;
   end record;

   --  Selects how the loaded font is rendered.
   --
   --  Italic is implemented as a synthetic oblique — the glyph contours are
   --  skewed horizontally by ~12 degrees. It does not load a separate italic
   --  font file, so letterforms keep their upright design but lean to the
   --  right. For better-looking italics, load a real italic font face in a
   --  separate Renderer with Style => Regular.
   type Font_Style is (Regular, Italic);

   --  A Renderer owns a primary font face, an optional fallback font chain,
   --  its glyph atlas, and its glyph cache.
   --
   --  A default-initialized Renderer is empty. Call Load_Font to populate it.
   --  State is released automatically when the Renderer goes out of scope.
   type Renderer is tagged limited private;

   type Rendering_Mode is (Classic, Enhanced);
   type Hinting_Mode is (Unhinted, Auto_Hint);
   type Stripe_Order is (Grayscale, RGB, BGR);
   type Rendering_Options is record
      Mode      : Rendering_Mode := Classic;
      Hinting   : Hinting_Mode := Auto_Hint;
      Stripes   : Stripe_Order := Grayscale;
      Gamma     : Float range 0.5 .. 3.0 := 1.15;
      Darkening : Float range 0.0 .. 1.0 := 0.0;
   end record;

   --  Classic ignores all other fields. Enhanced applies coverage ** (1 / Gamma).
   --  Darkening weights the strongest adjacent coverage, fading to zero
   --  at 24 pixels.
   --  Options survive Load_Font and Reset. Changing them empties a loaded
   --  alpha atlas and invalidates cached metrics (see Atlas_Generation).
   procedure Set_Rendering_Options (R : in out Renderer; Options : Rendering_Options);

   --  Three interleaved coverage bytes per pixel in R,G,B order, or null
   --  outside enhanced LCD mode. Same coordinates and lifetime as Atlas_Pixels.
   function LCD_Pixels (R : Renderer) return access constant Alpha_Buffer;

   --  Load a TrueType or OpenType font and initialize the glyph atlas for R.
   --
   --  Path must refer to a supported font file: TrueType or CFF/CFF2
   --  outlines, or colour bitmaps; of a collection, the first face.
   --
   --  Pixel_Size controls rasterization scale.
   --
   --  Cell_Width and Cell_Height define the editor grid. They are caller-owned
   --  layout values and are not derived from the font.
   --
   --  Atlas_Width and Atlas_Height define the internal alpha atlas dimensions.
   --
   --  Loading a font resets previous font state, atlas contents, and glyph
   --  cache held by R. It also clears any fallback fonts previously appended
   --  with Add_Fallback_Font.
   --
   --  Mapped maps the file rather than copy it (Textrender.Fonts.Load_Mapped):
   --  for a font installed on the host, whose memory it can then share and
   --  take back, not for a file that may be cut short while in use.
   function Load_Font
     (R            : in out Renderer;
      Path         : String;
      Pixel_Size   : Positive;
      Cell_Width   : Positive;
      Cell_Height  : Positive;
      Atlas_Width  : Positive;
      Atlas_Height : Positive;
      Mapped       : Boolean := False) return Status_Code;

   --  Append a fallback font to R's ordered font chain.
   --
   --  A primary font must already be loaded with Load_Font; otherwise this
   --  returns Font_Not_Loaded. The fallback font is loaded from Path and
   --  appended after any previously added fallbacks. It shares R's single
   --  atlas, cache, pixel size, and grid — no new atlas is allocated.
   --
   --  Get_Glyph consults the chain in order (primary first, then fallbacks in
   --  the order added) and rasterizes a codepoint from the first font that
   --  directly maps it. This lets a single Renderer render, into one atlas, a
   --  monospace primary plus symbol/CJK fallbacks without the whole frame ever
   --  flipping to a proportional face.
   --
   --  Returns Font_Load_Failed if Path cannot be loaded as a font. Mapped is
   --  as for Load_Font.
   function Add_Fallback_Font
     (R      : in out Renderer;
      Path   : String;
      Mapped : Boolean := False) return Status_Code;

   --  Reset R's internal state.
   --
   --  This unloads the font, clears the atlas, clears the glyph cache, and
   --  restores default metric values.
   procedure Reset (R : in out Renderer);

   --  Font ascent in pixels for the font currently loaded in R.
   --
   --  The value is measured upward from the baseline.
   function Ascent (R : Renderer) return Float;

   --  Font descent in pixels for the font currently loaded in R.
   --
   --  The value is usually negative for TrueType fonts.
   function Descent (R : Renderer) return Float;

   --  Recommended line height in pixels for the font currently loaded in R.
   function Line_Height (R : Renderer) return Float;

   --  Where the baseline sits below a cell's top: the font's capitals (its
   --  OS/2 cap height, or its H) centred in the cell, so text sits level in
   --  its row whatever the font -- a font's ascent and descent differ too much
   --  from font to font to centre by. The baseline stays high enough for the
   --  descenders to end inside the cell, and low enough for the capitals to
   --  start inside it. Enhanced rounds the resulting baseline to a pixel.
   --
   --  @param R The renderer, with its font and cell height.
   --  @return The baseline's distance below the cell's top, in pixels.
   function Baseline_In_Cell (R : Renderer) return Float;

   --  Where the baseline sits below the top of a cell Cell_Height pixels
   --  tall, placed as Baseline_In_Cell (R) places it in the renderer's own
   --  cell: for a caller whose rows are not the renderer's cell height.
   --
   --  @param R The renderer, with its font.
   --  @param Cell_Height The cell's height, in pixels.
   --  @return The baseline's offset from the cell's top, in pixels.
   function Baseline_In_Cell (R : Renderer; Cell_Height : Float) return Float;

   --  The height of the font's capitals in pixels: its OS/2 cap height, or
   --  the top of its H, or seven tenths of its em.
   --
   --  @param R The renderer, with its font.
   --  @return The cap height, in pixels.
   function Cap_Height (R : Renderer) return Float;

   --  Fixed editor grid cell width in pixels.
   function Cell_Width (R : Renderer) return Positive;

   --  Fixed editor grid cell height in pixels.
   function Cell_Height (R : Renderer) return Positive;

   --  Return glyph metrics and atlas coordinates for codepoint C.
   --
   --  On first use, the glyph is rasterized into R's atlas and cached.
   --  Later calls for the same codepoint return the cached metric.
   --
   --  If C is missing, Textrender uses a fallback glyph and returns
   --  Glyph_Missing. The returned metric is still valid if a fallback glyph
   --  could be found.
   --
   --  Empty glyphs, such as space, return Success with W = H = 0.
   --
   --  The caller draws the atlas rectangle using X/Y/W/H or U0/V0/U1/V1,
   --  then places it using Bearing_X and Bearing_Y.
   function Get_Glyph
     (R     : in out Renderer;
      C     : Codepoint;
      M     : out Glyph_Metric;
      Style : Font_Style := Regular) return Status_Code;

   --  How far C's glyph is inked above and below the baseline, in pixels at
   --  the renderer's pixel size, from the font of the chain that draws it:
   --  the original outline bounds before hinting and filtering. Get_Glyph
   --  uses line extents in Classic and a cropped rectangle in Enhanced.
   --  Returns Glyph_Missing where no font maps C. A space has Up = Down = 0.
   function Glyph_Ink
     (R    : Renderer;
      C    : Codepoint;
      Up   : out Float;
      Down : out Float) return Status_Code;

   --  Return glyph metrics and atlas coordinates for a concrete font glyph
   --  index in one font of the chain: the primary font for Font_Index 0, the
   --  Nth fallback for N (see Font_Index_For and Font_Path).
   --
   --  This is intended for callers that already performed shaping and received
   --  glyph IDs from that font. It does not perform Unicode cmap lookup and it
   --  does not fall back to another font.
   function Get_Glyph_By_Index
     (R           : in out Renderer;
      Glyph_Index : Natural;
      M           : out Glyph_Metric;
      Font_Index  : Natural := 0;
      Style       : Font_Style := Regular) return Status_Code;

   --  Compute glyph bitmap placement for a grid cell.
   --
   --  Cell_X and Cell_Y are the top-left corner of the editor cell.
   --
   --  The returned X/Y position is the top-left position where the glyph bitmap
   --  should be drawn.
   function Place_Glyph_In_Cell
     (R      : Renderer;
      M      : Glyph_Metric;
      Cell_X : Float;
      Cell_Y : Float) return Glyph_Placement;

   --  Atlas width in pixels.
   function Atlas_Width (R : Renderer) return Positive;

   --  Atlas height in pixels.
   function Atlas_Height (R : Renderer) return Positive;

   --  Let R's atlas grow, doubling its height up to Max_Height rows, when a
   --  glyph no longer fits, rather than answer Atlas_Full. Glyphs already
   --  packed keep their pixels; the U and V a cached glyph reports are
   --  rescaled, but a caller that keeps its own copy of them must take them
   --  again (or work from the pixel rectangle) after the height changes.
   --  Off (0) unless asked for.
   procedure Set_Atlas_Growth (R : in out Renderer; Max_Height : Natural);

   --  Let R empty its atlas, rather than answer Atlas_Full, when a glyph does
   --  not fit and the atlas cannot grow any further: every glyph packed so far
   --  is forgotten and packed again when next asked for. A caller that keeps
   --  metrics across glyph requests must watch Atlas_Generation and take them
   --  again when it changes. Off unless asked for.
   procedure Set_Atlas_Eviction (R : in out Renderer; Enabled : Boolean);

   --  Counts evictions and rendering option changes on a loaded atlas. Wraps.
   function Atlas_Generation (R : Renderer) return Natural;

   --  Read-only access to R's atlas alpha buffer.
   --
   --  The buffer is row-major:
   --
   --     Index = Y * Atlas_Width + X
   --
   --  Reacquire after Load_Font, Reset, atlas growth or rendering option changes.
   function Atlas_Pixels (R : Renderer) return access constant Alpha_Buffer;

   --  Return True if Get_Glyph has modified R's atlas since the last clear.
   function Atlas_Dirty (R : Renderer) return Boolean;

   --  Mark R's atlas contents as synchronized with the renderer/GPU.
   procedure Clear_Atlas_Dirty (R : in out Renderer);

   --  Return True if R's font directly maps codepoint C.
   --
   --  This does not use fallback glyphs and does not rasterize the glyph.
   function Has_Glyph (R : Renderer; C : Codepoint) return Boolean;

   --  Return True if R can draw codepoint C with an outline: its font or one
   --  of its fallbacks with outlines maps it -- the fonts Get_Glyph would
   --  choose from. Does not rasterize the glyph.
   function Can_Draw (R : Renderer; C : Codepoint) return Boolean;

   --  Which font of R's chain Get_Glyph draws C with: 0 for the primary font,
   --  N for the Nth fallback added. When no font maps C it is the primary,
   --  whose missing glyph is drawn. This is the Font_Index Get_Glyph_By_Index
   --  and Kerning_By_Index take.
   function Font_Index_For (R : Renderer; C : Codepoint) return Natural;

   --  The file one font of R's chain was loaded from (0 for the primary, N
   --  for the Nth fallback), as given to Load_Font or Add_Fallback_Font; ""
   --  when there is no such font. For callers that shape text with the font
   --  Get_Glyph draws it with.
   function Font_Path (R : Renderer; Font_Index : Natural) return String;

   --  Pair kerning in pixels at R's pixel size: what to add to Left's advance
   --  when Right follows it, from the font Get_Glyph draws them with (see
   --  Textrender.Fonts.Kerning for the tables read). 0 when the two come from
   --  different fonts of the chain, when either is missing, or when that font
   --  has no kerning. Negative values bring the glyphs closer.
   function Kerning (R : Renderer; Left, Right : Codepoint) return Float;

   --  Pair kerning in pixels between two glyph indices of one font of R's
   --  chain: 0 for the primary, N for the Nth fallback. For callers that
   --  shaped the text into glyph indices already.
   function Kerning_By_Index
     (R           : Renderer;
      Left_Index  : Natural;
      Right_Index : Natural;
      Font_Index  : Natural := 0) return Float;

   --  The glyph index of C in the font of R's chain Font_Index_For names; 0
   --  when no font of the chain maps C. Pairs with Kerning_By_Index and
   --  Mark_Offset for callers mixing codepoints with shaped glyph indices.
   function Glyph_Index_For (R : Renderer; C : Codepoint) return Natural;

   --  Where a mark glyph's origin goes relative to the origin of the glyph it
   --  attaches to, in pixels at R's pixel size, from the GPOS mark features
   --  of one font of R's chain (0 for the primary, N for the Nth fallback;
   --  see Textrender.Fonts.Mark_Offset for the tables read). DY is positive
   --  upwards. Found is False, and DX and DY 0, when that font does not
   --  attach Mark_Index to Base_Index.
   procedure Mark_Offset
     (R           : Renderer;
      Base_Index  : Natural;
      Mark_Index  : Natural;
      Kind        : Mark_Attachment_Kind;
      Found       : out Boolean;
      DX, DY      : out Float;
      Font_Index  : Natural := 0;
      Component   : Natural := Natural'Last);

   --  How two glyph indices of one font of R's chain join in a cursive
   --  script, in pixels at R's pixel size, y up: Exit_Glyph's exit anchor
   --  and Entry_Glyph's entry anchor (see Textrender.Fonts.Cursive). Found is
   --  False, and the rest 0, when that font does not join them.
   procedure Cursive
     (R                : Renderer;
      Exit_Glyph       : Natural;
      Entry_Glyph      : Natural;
      Found            : out Boolean;
      Exit_X, Exit_Y   : out Float;
      Entry_X, Entry_Y : out Float;
      Right_To_Left    : out Boolean;
      Font_Index       : Natural := 0);

   --  Rasterize and cache every codepoint in the inclusive range First .. Last.
   --
   --  This is intended for warming common ranges (for example ASCII) at startup
   --  so the first frame does not pay per-glyph rasterization cost.
   --
   --  Returns Font_Not_Loaded if no font is currently loaded in R.
   --  Returns Atlas_Full if the atlas filled before the whole range was cached.
   --  Otherwise returns Success, even when individual codepoints used the
   --  fallback glyph.
   function Preload
     (R     : in out Renderer;
      First : Codepoint;
      Last  : Codepoint) return Status_Code;

   --  Colour glyphs
   --  -------------
   --  Some fonts carry glyphs as pictures rather than outlines: the emoji fonts
   --  do, and nothing else in a font file looks like that. Textrender reads where
   --  those pictures are (see Textrender.Fonts.Colour_Bitmap_For) but does not
   --  decode them -- they are PNG, decoding PNG needs an inflate implementation,
   --  and several applications link this crate without wanting one.
   --
   --  So the caller supplies the decoder. Without one, colour glyphs are simply
   --  unavailable and a codepoint falls back exactly as it does today.

   --  Bytes of an encoded image, as they sit in the font file.
   type Encoded_Image is array (Natural range <>) of Alpha;

   --  Decoded pixels, four bytes per pixel in R, G, B, A order.
   type Rgba_Buffer is array (Natural range <>) of Alpha;

   --  How big is the image in these bytes? Answer False if it cannot be read;
   --  this is asked before any buffer is allocated.
   type Image_Extent_Reader is access function
     (Data   : Encoded_Image;
      Width  : out Natural;
      Height : out Natural)
      return Boolean;

   --  Decode into Pixels, which is exactly Width * Height * 4 bytes as reported
   --  by the reader above. Answer False to leave the glyph unavailable.
   type Image_Decoder is access function
     (Data   : Encoded_Image;
      Width  : Natural;
      Height : Natural;
      Pixels : out Rgba_Buffer)
      return Boolean;

   --  Teach this renderer to decode the pictures inside fonts. Both are needed;
   --  passing null for either turns colour glyphs off again.
   procedure Set_Image_Decoder
     (R      : in out Renderer;
      Extent : Image_Extent_Reader;
      Decode : Image_Decoder);

   --  Is a colour glyph the one to draw for this codepoint -- a font in the chain
   --  has a picture for it, the primary font has no ordinary glyph for it (unless
   --  the primary is that colour font), and a decoder is installed to read it if
   --  it is a picture?
   function Has_Colour_Glyph (R : Renderer; C : Codepoint) return Boolean;

   --  How big a colour glyph's picture is, and where it sits on the line.
   type Colour_Glyph is record
      Width  : Natural := 0;
      Height : Natural := 0;

      --  Where the picture sits in the colour sheet, in pixels and as texture
      --  coordinates. Every consumer wanted both and worked one out from the
      --  other, so both are given.
      X  : Natural := 0;
      Y  : Natural := 0;
      U0 : Float := 0.0;
      V0 : Float := 0.0;
      U1 : Float := 0.0;
      V1 : Float := 0.0;

      --  How far the pen moves afterwards. An emoji is square where the cells
      --  are tall, so it occupies two of them.
      Advance_X : Float := 0.0;

      --  Distance up from the baseline to the top of the picture. An emoji has
      --  no baseline of its own, so this centres it in the line instead.
      Bearing_Y : Float := 0.0;
   end record;

   --  Decode a colour glyph and scale it to sit with the text.
   --
   --  Emoji strikes are large -- Noto's is 109 ppem with 136x128 bitmaps -- so
   --  fitting one to a text line is a reduction of six times or more, and this
   --  averages every source pixel a destination pixel covers rather than
   --  sampling one of them. Dropping pixels at that ratio turns a face into
   --  confetti.
   --
   --  The result is kept against the codepoint, so asking again costs nothing.
   function Get_Colour_Glyph
     (R : in out Renderer;
      C : Codepoint;
      G : out Colour_Glyph)
      return Status_Code;

   --  Codepoints in the order they are stored.
   type Codepoint_List is array (Positive range <>) of Codepoint;

   --  The one picture a colour font of R's chain makes of several codepoints:
   --  a flag of two regional indicators, an emoji with a skin tone, a family
   --  joined by U+200D. Packed and measured as Get_Colour_Glyph's is.
   --
   --  @param Codes The whole sequence; U+FE0F in it may be missing in the font.
   --  @param G Where the picture is, when Success.
   --  @return Glyph_Missing when no font joins them; else as Get_Colour_Glyph.
   function Get_Colour_Sequence
     (R     : in out Renderer;
      Codes : Codepoint_List;
      G     : out Colour_Glyph)
      return Status_Code;

   --  The sheet the colour glyphs are packed into: four bytes per pixel in
   --  R, G, B, A, row by row, Width * Height * 4 of them.
   --
   --  One sheet rather than a tile per glyph, because every backend that drew
   --  these ended up packing them itself -- and keeping its own map of which
   --  codepoint had been packed already, on top of the one kept here. Packing
   --  it once, where the tiles are decoded and already deduplicated, is a sheet
   --  a backend can upload as it stands.
   --
   --  Null until a colour glyph has been asked for.
   function Colour_Sheet_Width (R : Renderer) return Natural;
   function Colour_Sheet_Height (R : Renderer) return Natural;
   function Colour_Sheet_Pixels (R : Renderer) return access constant Rgba_Buffer;

   --  True when a glyph has been added since the sheet was last taken.
   function Colour_Sheet_Dirty (R : Renderer) return Boolean;

   --  Let R empty a full colour sheet, rather than leave a new picture out:
   --  every colour glyph packed so far is forgotten and packed again when next
   --  asked for. Safe for a caller that copies each picture out as it gets it;
   --  one that keeps sheet coordinates must watch Colour_Sheet_Generation and
   --  take them again when it changes. Off unless asked for.
   procedure Set_Colour_Sheet_Eviction (R : in out Renderer; Enabled : Boolean);

   --  How many times R's colour sheet has been emptied to make room; it wraps.
   function Colour_Sheet_Generation (R : Renderer) return Natural;
   procedure Clear_Colour_Sheet_Dirty (R : in out Renderer);

private

   Max_Composite_Depth : constant Natural := 4;

   type Renderer_State;
   type Renderer_State_Access is access Renderer_State;

   type Renderer is
     new Ada.Finalization.Limited_Controlled with record
        State : Renderer_State_Access := null;
     end record;

   overriding procedure Initialize (R : in out Renderer);
   overriding procedure Finalize   (R : in out Renderer);

end Textrender;
