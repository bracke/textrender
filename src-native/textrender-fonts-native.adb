with Interfaces.C;
with System;

package body Textrender.Fonts.Native is
   function Available return Boolean is (True);

   subtype Uint is Interfaces.C.unsigned;
   function Hinted
     (Bytes : System.Address; Length, Index, Glyph, Size : Uint; Items : out System.Address)
      return Uint with Import, Convention => C, External_Name => "textrender_hinted";
   procedure Release (Items : System.Address)
     with Import, Convention => C, External_Name => "textrender_release";

   type Command is record
      Kind, X, Y, AX, AY, BX, BY : Interfaces.C.double;
   end record with Convention => C;
   type Commands is array (Positive range <>) of Command with Convention => C;

   function Outline
     (F : Font; Glyph : Natural; Size : Positive;
      Emit : not null access procedure (S : Outline_Segment)) return Boolean
   is
      Items : System.Address := System.Null_Address;
      Count : Natural;
   begin
      if F.Data = null or else Outlines (F) /= TrueType_Outlines then
         return False;
      end if;
      Count := Natural (Hinted (F.Data (1)'Address, Uint (F.Data'Length), Uint (F.Collection_Index),
                                Uint (Glyph), Uint (Size), Items));
      if Count = 0 then
         return False;
      end if;
      declare
         Path : Commands (1 .. Count) with Import, Address => Items;
      begin
         for C of Path loop
            Emit ((Kind      => Segment_Kind'Val (Integer (C.Kind)),
                   To        => (Long_Float (C.X), Long_Float (C.Y)),
                   Control_1 => (Long_Float (C.AX), Long_Float (C.AY)),
                   Control_2 => (Long_Float (C.BX), Long_Float (C.BY))));
         end loop;
      end;
      Release (Items);
      return True;
   exception
      when others =>
         Release (Items);
         raise;
   end Outline;
end Textrender.Fonts.Native;
