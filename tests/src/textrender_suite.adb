with AUnit.Test_Cases;
with Textrender.BasicTests;
with Textrender.EmbeddingTests;
with Textrender.OutlineTests;
with Textrender.Type1Tests;
with Textrender.BitmapTests;
with Textrender.KerningTests;
with Textrender.MathTests;

package body Textrender_Suite is

   function Suite return Access_Test_Suite is
      type Test_Case_Access is access all AUnit.Test_Cases.Test_Case'Class;
      Ret : constant Access_Test_Suite := new Test_Suite;
   begin
      Ret.Add_Test (Test_Case_Access'(new Textrender.BasicTests.Textrender_Basic_Case));
      Ret.Add_Test (Test_Case_Access'(new Textrender.OutlineTests.Textrender_Outline_Case));
      Ret.Add_Test (Test_Case_Access'(new Textrender.EmbeddingTests.Textrender_Embedding_Case));
      Ret.Add_Test (Test_Case_Access'(new Textrender.Type1Tests.Textrender_Type1_Case));
      Ret.Add_Test (Test_Case_Access'(new Textrender.BitmapTests.Textrender_Bitmap_Case));
      Ret.Add_Test (Test_Case_Access'(new Textrender.KerningTests.Textrender_Kerning_Case));
      Ret.Add_Test (Test_Case_Access'(new Textrender.MathTests.Textrender_Math_Case));

      return Ret;
   end Suite;

end Textrender_Suite;