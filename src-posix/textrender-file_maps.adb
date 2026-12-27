with Interfaces.C;
with System.Storage_Elements;

--  By the POSIX calls: System.Mmap is not in the runtime library of GNAT for macOS.
package body Textrender.File_Maps is

   package C renames Interfaces.C;
   use type C.int;
   use type C.long;
   use type System.Address;

   --  These values are the same on Linux and macOS.
   Read_Only     : constant C.int := 0;   --  O_RDONLY
   From_End      : constant C.int := 2;   --  SEEK_END
   Readable      : constant C.int := 1;   --  PROT_READ
   Private_Pages : constant C.int := 2;   --  MAP_PRIVATE

   --  What mmap returns when it fails: MAP_FAILED, all bits set.
   Map_Failed : constant System.Address :=
     System.Storage_Elements.To_Address (System.Storage_Elements.Integer_Address'Last);

   function C_Open (Path : C.char_array; Flags : C.int) return C.int
     with Import, Convention => C_Variadic_2, External_Name => "open";

   function C_Seek (File : C.int; Offset : C.long; From : C.int) return C.long
     with Import, Convention => C, External_Name => "lseek";

   function C_Map
     (Wanted     : System.Address;
      Length     : C.size_t;
      Protection : C.int;
      Flags      : C.int;
      File       : C.int;
      Offset     : C.long) return System.Address
     with Import, Convention => C, External_Name => "mmap";

   function C_Unmap (Start : System.Address; Length : C.size_t) return C.int
     with Import, Convention => C, External_Name => "munmap";

   function C_Close (File : C.int) return C.int
     with Import, Convention => C, External_Name => "close";

   procedure Open (Map : out File_Map; Path : String) is
      File   : constant C.int := C_Open (C.To_C (Path), Read_Only);
      Size   : C.long;
      Start  : System.Address;
      Unused : C.int;
   begin
      Map := (others => <>);
      if File < 0 then
         return;
      end if;
      Size := C_Seek (File, 0, From_End);
      if Size > 0 and then Size <= C.long (Natural'Last / 2) then
         Start := C_Map (System.Null_Address, C.size_t (Size), Readable, Private_Pages, File, 0);
         if Start /= Map_Failed then
            Map := (Elements => Start, Size => Natural (Size), Handle => System.Null_Address);
         end if;
      end if;
      Unused := C_Close (File);
   end Open;

   procedure Close (Map : in out File_Map) is
      Unused : C.int;
   begin
      if Map.Elements /= System.Null_Address then
         Unused := C_Unmap (Map.Elements, C.size_t (Map.Size));
      end if;
      Map := (others => <>);
   end Close;

end Textrender.File_Maps;
