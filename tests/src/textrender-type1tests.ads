with AUnit;
with AUnit.Test_Cases;

package Textrender.Type1Tests is

   type Textrender_Type1_Case is new AUnit.Test_Cases.Test_Case with null record;

   overriding
   function Name
     (T : Textrender_Type1_Case) return AUnit.Message_String;

   overriding
   procedure Register_Tests
     (T : in out Textrender_Type1_Case);

end Textrender.Type1Tests;
