with AUnit.Test_Cases;

package Textrender.MathTests is

   type Textrender_Math_Case is new AUnit.Test_Cases.Test_Case with null record;

   overriding
   function Name
     (T : Textrender_Math_Case) return AUnit.Message_String;

   overriding
   procedure Register_Tests
     (T : in out Textrender_Math_Case);

end Textrender.MathTests;
