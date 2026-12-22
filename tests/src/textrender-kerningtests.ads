with AUnit.Test_Cases;

package Textrender.KerningTests is

   type Textrender_Kerning_Case is new AUnit.Test_Cases.Test_Case with null record;

   overriding
   function Name
     (T : Textrender_Kerning_Case) return AUnit.Message_String;

   overriding
   procedure Register_Tests
     (T : in out Textrender_Kerning_Case);

end Textrender.KerningTests;
