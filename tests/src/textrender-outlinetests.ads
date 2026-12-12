with AUnit.Test_Cases;

--  CFF and CFF2 outlines, collection faces and Glyph_Outline, over the test
--  fonts in fixtures/fonts (see the NOTICE there).
package Textrender.OutlineTests is

   type Textrender_Outline_Case is new AUnit.Test_Cases.Test_Case with null record;

   overriding
   function Name
     (T : Textrender_Outline_Case) return AUnit.Message_String;

   overriding
   procedure Register_Tests
     (T : in out Textrender_Outline_Case);

end Textrender.OutlineTests;
