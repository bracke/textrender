with Ada.Directories;
with Ada.Streams.Stream_IO;

package body Textrender.Font_Faces is

   use Ada.Streams;
   use Ada.Strings.Unbounded;

   --  Bounds on what a hostile file can make this read.
   Max_Tables     : constant := 512;
   Max_Name_Bytes : constant := 1_048_576;
   Max_Faces      : constant := 4_096;

   type Bytes is array (Natural range <>) of Natural range 0 .. 255;

   function Describe
     (Path       : String;
      Face_Index : Natural := 0)
      return Face_Description
   is
      use Ada.Streams.Stream_IO;

      File   : File_Type;
      Size   : Natural := 0;
      Result : Face_Description;

      --  Count bytes at Offset, or an empty array when they are not all in
      --  the file.
      function Read_At (Offset, Count : Natural) return Bytes is
      begin
         if Count = 0 or else Offset > Size or else Count > Size - Offset then
            return [1 .. 0 => 0];
         end if;
         declare
            Raw  : Stream_Element_Array (1 .. Stream_Element_Offset (Count));
            Last : Stream_Element_Offset;
            Got  : Bytes (0 .. Count - 1);
         begin
            Set_Index (File, Positive_Count (Offset + 1));
            Read (File, Raw, Last);
            if Last /= Raw'Last then
               return [1 .. 0 => 0];
            end if;
            for I in Got'Range loop
               Got (I) := Natural (Raw (Stream_Element_Offset (I + 1)));
            end loop;
            return Got;
         end;
      end Read_At;

      function U16 (B : Bytes; At_Index : Natural) return Natural is
        (B (B'First + At_Index) * 256 + B (B'First + At_Index + 1));

      --  A 32-bit value that fits a Natural; larger ones (offsets past
      --  2 GiB) come back as Natural'Last, which no read accepts.
      function U32 (B : Bytes; At_Index : Natural) return Natural is
        (if B (B'First + At_Index) >= 128 then Natural'Last
         else B (B'First + At_Index) * 16#1000000# + B (B'First + At_Index + 1) * 16#10000#
              + B (B'First + At_Index + 2) * 16#100# + B (B'First + At_Index + 3));

      --  The code point as UTF-8.
      procedure Append_UTF8 (Text : in out Unbounded_String; Code : Natural) is
         function C (Value : Natural) return Character is (Character'Val (Value));
      begin
         if Code < 16#80# then
            Append (Text, C (Code));
         elsif Code < 16#800# then
            Append (Text, C (16#C0# + Code / 64));
            Append (Text, C (16#80# + Code mod 64));
         elsif Code < 16#10000# then
            Append (Text, C (16#E0# + Code / 4096));
            Append (Text, C (16#80# + (Code / 64) mod 64));
            Append (Text, C (16#80# + Code mod 64));
         else
            Append (Text, C (16#F0# + Code / 262_144));
            Append (Text, C (16#80# + (Code / 4096) mod 64));
            Append (Text, C (16#80# + (Code / 64) mod 64));
            Append (Text, C (16#80# + Code mod 64));
         end if;
      end Append_UTF8;

      --  A name record's bytes as UTF-8: UTF-16BE for the Unicode and
      --  Windows platforms, one byte a character for Macintosh Roman (whose
      --  upper half is not Latin-1, so it is left out).
      function Decoded (Raw : Bytes; Wide : Boolean) return Unbounded_String is
         Text  : Unbounded_String;
         Index : Natural := Raw'First;
      begin
         if not Wide then
            for B of Raw loop
               if B in 16#20# .. 16#7E# then
                  Append (Text, Character'Val (B));
               end if;
            end loop;
            return Text;
         end if;
         while Index + 1 <= Raw'Last loop
            declare
               Unit : constant Natural := Raw (Index) * 256 + Raw (Index + 1);
            begin
               Index := Index + 2;
               if Unit in 16#D800# .. 16#DBFF# and then Index + 1 <= Raw'Last then
                  declare
                     Low : constant Natural := Raw (Index) * 256 + Raw (Index + 1);
                  begin
                     if Low in 16#DC00# .. 16#DFFF# then
                        Index := Index + 2;
                        Append_UTF8 (Text, 16#10000# + (Unit - 16#D800#) * 1024 + (Low - 16#DC00#));
                     end if;
                  end;
               elsif Unit in 16#D800# .. 16#DFFF# or else Unit < 16#20# then
                  null;
               else
                  Append_UTF8 (Text, Unit);
               end if;
            end;
         end loop;
         return Text;
      end Decoded;

      Face_Offset : Natural := 0;
      use type Ada.Directories.File_Size;
   begin
      if Path'Length = 0 or else not Ada.Directories.Exists (Path) then
         return Result;
      end if;
      declare
         File_Size : constant Ada.Directories.File_Size := Ada.Directories.Size (Path);
      begin
         Size := (if File_Size > Ada.Directories.File_Size (Natural'Last) then Natural'Last
                  else Natural (File_Size));
      end;
      Open (File, In_File, Path);

      --  A collection's face: its offset table is where the header says.
      declare
         Header : constant Bytes := Read_At (0, 12);
      begin
         if Header'Length /= 12 then
            Close (File);
            return Result;
         end if;
         if Header (0) = Character'Pos ('t') and then Header (1) = Character'Pos ('t')
           and then Header (2) = Character'Pos ('c') and then Header (3) = Character'Pos ('f')
         then
            declare
               Count : constant Natural := Natural'Min (U32 (Header, 8), Max_Faces);
               Entry_Bytes : constant Bytes :=
                 (if Face_Index < Count then Read_At (12 + 4 * Face_Index, 4) else [1 .. 0 => 0]);
            begin
               if Entry_Bytes'Length /= 4 then
                  Close (File);
                  return Result;
               end if;
               Face_Offset := U32 (Entry_Bytes, 0);
            end;
         elsif Face_Index /= 0 then
            Close (File);
            return Result;
         end if;
      end;

      declare
         Offsets   : constant Bytes := Read_At (Face_Offset, 12);
         Tables    : constant Natural :=
           (if Offsets'Length = 12 then Natural'Min (U16 (Offsets, 4), Max_Tables) else 0);
         Directory : constant Bytes := Read_At (Face_Offset + 12, 16 * Tables);
         Name_At, Name_Length, Post_At, Post_Length, OS2_At, OS2_Length : Natural := 0;

         --  The best record seen for each name: its score and its text.
         type Name_Slot is (Family_Name, Style_Name, Full, Typographic_Family, Typographic_Style);
         Best_Score : array (Name_Slot) of Natural := [others => 0];
         Best_Text  : array (Name_Slot) of Unbounded_String;
      begin
         if Tables = 0 or else Directory'Length /= 16 * Tables then
            Close (File);
            return Result;
         end if;
         for T in 0 .. Tables - 1 loop
            declare
               Base : constant Natural := 16 * T;
               function Is_Tag (Tag : String) return Boolean is
                 (for all I in 0 .. 3 => Directory (Base + I) = Character'Pos (Tag (Tag'First + I)));
            begin
               if Is_Tag ("name") then
                  Name_At := U32 (Directory, Base + 8);
                  Name_Length := U32 (Directory, Base + 12);
               elsif Is_Tag ("post") then
                  Post_At := U32 (Directory, Base + 8);
                  Post_Length := U32 (Directory, Base + 12);
               elsif Is_Tag ("OS/2") then
                  OS2_At := U32 (Directory, Base + 8);
                  OS2_Length := U32 (Directory, Base + 12);
               end if;
            end;
         end loop;

         if Name_Length >= 6 then
            declare
               Name : constant Bytes := Read_At (Name_At, Natural'Min (Name_Length, Max_Name_Bytes));
            begin
               if Name'Length >= 6 then
                  declare
                     Count   : constant Natural := U16 (Name, 2);
                     Storage : constant Natural := U16 (Name, 4);
                  begin
                     for R in 0 .. Count - 1 loop
                        exit when 6 + 12 * R + 12 > Name'Length;
                        declare
                           Base     : constant Natural := 6 + 12 * R;
                           Platform : constant Natural := U16 (Name, Base);
                           Encoding : constant Natural := U16 (Name, Base + 2);
                           Language : constant Natural := U16 (Name, Base + 4);
                           Id       : constant Natural := U16 (Name, Base + 6);
                           Bytes_Of : constant Natural := U16 (Name, Base + 8);
                           Start    : constant Natural := Storage + U16 (Name, Base + 10);
                           Score    : constant Natural :=
                             (if Platform = 3 and then Encoding in 1 | 10 then
                                (if Language = 16#409# then 4 else 3)
                              elsif Platform = 0 then 2
                              elsif Platform = 1 and then Encoding = 0 then 1
                              else 0);
                           Slot     : Name_Slot;
                           Known    : Boolean := True;
                        begin
                           case Id is
                              when 1 => Slot := Family_Name;
                              when 2 => Slot := Style_Name;
                              when 4 => Slot := Full;
                              when 16 => Slot := Typographic_Family;
                              when 17 => Slot := Typographic_Style;
                              when others => Known := False;
                           end case;
                           if Known and then Score > Best_Score (Slot) and then Bytes_Of > 0
                             and then Start <= Name'Length and then Bytes_Of <= Name'Length - Start
                           then
                              declare
                                 Text : constant Unbounded_String :=
                                   Decoded (Name (Name'First + Start .. Name'First + Start + Bytes_Of - 1),
                                            Wide => Platform /= 1);
                              begin
                                 if Length (Text) > 0 then
                                    Best_Score (Slot) := Score;
                                    Best_Text (Slot) := Text;
                                 end if;
                              end;
                           end if;
                        end;
                     end loop;
                  end;
               end if;
            end;
         end if;

         Result.Family :=
           (if Best_Score (Typographic_Family) > 0 then Best_Text (Typographic_Family) else Best_Text (Family_Name));
         Result.Style :=
           (if Best_Score (Typographic_Style) > 0 then Best_Text (Typographic_Style) else Best_Text (Style_Name));
         Result.Full_Name := Best_Text (Full);
         if Length (Result.Full_Name) = 0 then
            Result.Full_Name := Result.Family;
            if Length (Result.Style) > 0 then
               Append (Result.Full_Name, " " & To_String (Result.Style));
            end if;
         end if;

         if Post_Length >= 16 then
            declare
               Post : constant Bytes := Read_At (Post_At, 16);
            begin
               Result.Fixed_Pitch := Post'Length = 16 and then U32 (Post, 12) /= 0;
            end;
         end if;
         --  PANOSE: Latin text (family type 2) with proportion 9, monospaced.
         if not Result.Fixed_Pitch and then OS2_Length >= 42 then
            declare
               Panose : constant Bytes := Read_At (OS2_At + 32, 4);
            begin
               Result.Fixed_Pitch := Panose'Length = 4 and then Panose (0) = 2 and then Panose (3) = 9;
            end;
         end if;
         Result.Valid := Length (Result.Family) > 0;
      end;
      Close (File);
      return Result;
   exception
      when others =>
         if Is_Open (File) then
            Close (File);
         end if;
         return (others => <>);
   end Describe;

end Textrender.Font_Faces;
