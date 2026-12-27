with Ada.Unchecked_Conversion;
pragma Warnings (Off, "*is an internal GNAT unit*");
pragma Warnings (Off, "*use of this unit is non-portable*");
with System.Mmap;
pragma Warnings (On, "*use of this unit is non-portable*");
pragma Warnings (On, "*is an internal GNAT unit*");

--  By the runtime library's System.Mmap.
package body Textrender.File_Maps is

   use type System.Address;
   use type System.Mmap.File_Size;
   use type System.Mmap.Mapped_File;

   function To_Address is new Ada.Unchecked_Conversion (System.Mmap.Mapped_Region, System.Address);
   --  Only an address To_Address gave is converted back, so no object is seen under two types.
   pragma Warnings (Off, "possible aliasing problem*");
   pragma Warnings (Off, "use -fno-strict-aliasing*");
   pragma Warnings (Off, "or use *No_Strict_Aliasing*");
   function To_Region is new Ada.Unchecked_Conversion (System.Address, System.Mmap.Mapped_Region);
   pragma Warnings (On, "possible aliasing problem*");
   pragma Warnings (On, "use -fno-strict-aliasing*");
   pragma Warnings (On, "or use *No_Strict_Aliasing*");

   procedure Open (Map : out File_Map; Path : String) is
      File   : System.Mmap.Mapped_File := System.Mmap.Open_Read_No_Exception (Path);
      Size   : System.Mmap.File_Size;
      Region : System.Mmap.Mapped_Region;
   begin
      Map := (others => <>);
      if File = System.Mmap.Invalid_Mapped_File then
         return;
      end if;
      Size := System.Mmap.Length (File);
      if Size > 0 and then Size <= System.Mmap.File_Size (Natural'Last / 2) then
         Region := System.Mmap.Read (File);
         --  The region outlives its file.
         if System.Mmap.Last (Region) = Natural (Size) then
            Map := (Elements => System.Mmap.Data (Region).all'Address, Size => Natural (Size),
                    Handle   => To_Address (Region));
         else
            System.Mmap.Free (Region);
         end if;
      end if;
      System.Mmap.Close (File);
   end Open;

   procedure Close (Map : in out File_Map) is
      Region : System.Mmap.Mapped_Region;
   begin
      if Map.Handle /= System.Null_Address then
         Region := To_Region (Map.Handle);
         System.Mmap.Free (Region);
      end if;
      Map := (others => <>);
   end Close;

end Textrender.File_Maps;
