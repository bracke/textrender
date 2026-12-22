with AUnit;
with AUnit.Test_Cases;

package Textrender.BitmapTests is

   type Textrender_Bitmap_Case is new AUnit.Test_Cases.Test_Case with null record;

   overriding
   function Name
     (T : Textrender_Bitmap_Case) return AUnit.Message_String;

   overriding
   procedure Register_Tests
     (T : in out Textrender_Bitmap_Case);

end Textrender.BitmapTests;
