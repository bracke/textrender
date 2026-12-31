with Ada.Command_Line;
with Ada.Strings.Unbounded;
with Project_Tools.Files;

--  Rebuild the three-face OpenType fixture. Each face owns all its tables.
procedure Make_Collection is
   use Ada.Strings.Unbounded;
   use Project_Tools.Files;
   Fonts : constant String := "fixtures/fonts/";
   Header_Size : constant := 12 + 3 * 4;
   Offsets, Headers, Tables : Ada.Strings.Unbounded.Unbounded_String;

   function Read_Number (Data : String; At_Byte, Count : Natural) return Natural is
      Result : Natural := 0;
   begin
      for I in At_Byte .. At_Byte + Count - 1 loop
         Result := Result * 256 + Character'Pos (Data (Data'First + I));
      end loop;
      return Result;
   end Read_Number;

   function Word (Value : Natural) return String is
      Result : String (1 .. 4);
      N : Natural := Value;
   begin
      for I in reverse Result'Range loop
         Result (I) := Character'Val (N mod 256);
         N := N / 256;
      end loop;
      return Result;
   end Word;

   function Directory_Size (Font : String) return Natural is
     (12 + 16 * Read_Number (Font, 4, 2));

   CFF2 : constant String := Read_Raw_File (Fonts & "ImagelibCFF2Test.otf");
   Seac : constant String := Read_Raw_File (Fonts & "ImagelibSeacTest.otf");
   CID  : constant String := Read_Raw_File (Fonts & "ImagelibCIDTest.otf");
   Table_Base : constant Natural :=
     Header_Size + Directory_Size (CFF2) + Directory_Size (Seac) + Directory_Size (CID);

   procedure Add_Face (Font : String) is
   begin
      Append (Offsets, Word (Header_Size + Length (Headers)));
      Append (Headers, Font (Font'First .. Font'First + 11));
      for I in 1 .. Read_Number (Font, 4, 2) loop
         declare
            Pos : constant Natural := 12 + 16 * (I - 1);
            Start : constant Natural := Read_Number (Font, Pos + 8, 4);
            Size : constant Natural := Read_Number (Font, Pos + 12, 4);
         begin
            Append (Headers, Font (Font'First + Pos .. Font'First + Pos + 7));
            Append (Headers, Word (Table_Base + Length (Tables)) & Word (Size));
            Append (Tables, Font (Font'First + Start .. Font'First + Start + Size - 1));
            while Length (Tables) mod 4 /= 0 loop
               Append (Tables, ASCII.NUL);
            end loop;
         end;
      end loop;
   end Add_Face;
begin
   Add_Face (CFF2);
   Add_Face (Seac);
   Add_Face (CID);
   Write_Raw_File
     ((if Ada.Command_Line.Argument_Count = 0 then Fonts & "ImagelibCollection.otc" else Ada.Command_Line.Argument (1)),
      "ttcf" & Word (65_536) & Word (3) & To_String (Offsets) & To_String (Headers) & To_String (Tables));
end Make_Collection;
