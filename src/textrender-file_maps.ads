with System;

--  Files mapped into memory by the host, read-only. The body differs by host: src-posix/ for Linux and macOS,
--  src-windows/ for Windows (textrender.gpr).
private package Textrender.File_Maps is

   --  A mapped file, or none while Elements is Null_Address.
   --  @field Elements The address of the file's first byte.
   --  @field Size Its bytes.
   --  @field Handle What the host's body needs to end the mapping.
   type File_Map is record
      Elements : System.Address := System.Null_Address;
      Size     : Natural := 0;
      Handle   : System.Address := System.Null_Address;
   end record;

   --  Map a whole file. The mapping keeps no file open.
   --
   --  @param Map The mapping; none when the file is absent, empty, over Natural'Last / 2 bytes, or cannot be
   --    mapped.
   --  @param Path The file.
   procedure Open (Map : out File_Map; Path : String);

   --  End a mapping, if there is one.
   --
   --  @param Map The mapping; none afterwards.
   procedure Close (Map : in out File_Map);

end Textrender.File_Maps;
