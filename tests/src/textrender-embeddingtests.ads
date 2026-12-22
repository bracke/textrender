with AUnit.Test_Cases;

--  Fonts held in memory: Load_From_Memory, bare CFF fonts (Load_CFF), CFF
--  charsets and encodings, and Glyph_Outline's completion status, over the
--  test fonts in fixtures/fonts (see the NOTICE there).
package Textrender.EmbeddingTests is

   type Textrender_Embedding_Case is new AUnit.Test_Cases.Test_Case with null record;

   overriding
   function Name
     (T : Textrender_Embedding_Case) return AUnit.Message_String;

   overriding
   procedure Register_Tests
     (T : in out Textrender_Embedding_Case);

end Textrender.EmbeddingTests;
