with Ada.Containers.Indefinite_Ordered_Maps;
with Ada.Containers.Vectors;
with Textrender.Fonts.CFF;
with Textrender.Fonts.CFF_Standard_Strings;

package body Textrender.Fonts.Type1 is

   use type Ada.Streams.Stream_Element_Offset;
   use type Interfaces.Unsigned_8;
   use type Ada.Containers.Count_Type;

   subtype Real is Long_Float;
   subtype Octet is Interfaces.Unsigned_8;

   package Byte_Vectors is new Ada.Containers.Vectors (Natural, Octet);
   subtype Byte_Vector is Byte_Vectors.Vector;

   --  Bytes are read through these, which answer 0 past the end.
   function At_Byte (B : Byte_Vector; I : Natural) return Natural is
     (if I < Natural (B.Length) then Natural (B.Element (I)) else 0);

   ---------------------------------------------------------------------------
   --  Tokens
   ---------------------------------------------------------------------------

   type Token_Kind is (End_Of_Data, Literal, Word, Open_Array, Close_Array, Other);

   --  A token of B: a literal name's text excludes its slash; Start is where
   --  the token begins, slash included.
   type Token is record
      Kind        : Token_Kind := End_Of_Data;
      Start       : Natural := 0;
      First, Last : Natural := 0;   --  the text is B (First .. Last - 1)
   end record;

   function Is_White (C : Natural) return Boolean is (C in 0 | 9 | 10 | 12 | 13 | 32);

   function Is_Delimiter (C : Natural) return Boolean is
     (C in Character'Pos ('(') | Character'Pos (')') | Character'Pos ('<') | Character'Pos ('>')
         | Character'Pos ('[') | Character'Pos (']') | Character'Pos ('{') | Character'Pos ('}')
         | Character'Pos ('/') | Character'Pos ('%'));

   --  The next token at or after Pos; Pos moves past it. Strings, hex
   --  strings, dictionary brackets and procedure braces are Other.
   procedure Next (B : Byte_Vector; Pos : in out Natural; T : out Token) is
      Size : constant Natural := Natural (B.Length);

      function C (I : Natural) return Natural is (At_Byte (B, I));
   begin
      T := (others => <>);
      loop
         while Pos < Size and then Is_White (C (Pos)) loop
            Pos := Pos + 1;
         end loop;
         exit when Pos >= Size or else C (Pos) /= Character'Pos ('%');
         while Pos < Size and then C (Pos) not in 10 | 13 loop
            Pos := Pos + 1;
         end loop;
      end loop;
      if Pos >= Size then
         T := (End_Of_Data, Size, Size, Size);
         return;
      end if;
      T.Start := Pos;
      case C (Pos) is
         when Character'Pos ('(') =>
            declare
               Depth : Natural := 1;
            begin
               Pos := Pos + 1;
               while Pos < Size and then Depth > 0 loop
                  if C (Pos) = Character'Pos ('\') then
                     Pos := Pos + 1;
                  elsif C (Pos) = Character'Pos ('(') then
                     Depth := Depth + 1;
                  elsif C (Pos) = Character'Pos (')') then
                     Depth := Depth - 1;
                  end if;
                  Pos := Pos + 1;
               end loop;
            end;
            T.Kind := Other;
         when Character'Pos ('<') =>
            if C (Pos + 1) = Character'Pos ('<') then
               Pos := Pos + 2;
            else
               while Pos < Size and then C (Pos) /= Character'Pos ('>') loop
                  Pos := Pos + 1;
               end loop;
               Pos := Pos + 1;
            end if;
            T.Kind := Other;
         when Character'Pos ('>') =>
            Pos := Pos + (if C (Pos + 1) = Character'Pos ('>') then 2 else 1);
            T.Kind := Other;
         when Character'Pos ('[') | Character'Pos ('{') =>
            Pos := Pos + 1;
            T.Kind := Open_Array;
         when Character'Pos (']') | Character'Pos ('}') =>
            Pos := Pos + 1;
            T.Kind := Close_Array;
         when Character'Pos (')') =>
            Pos := Pos + 1;
            T.Kind := Other;
         when others =>
            if C (Pos) = Character'Pos ('/') then
               Pos := Pos + 1;
               if C (Pos) = Character'Pos ('/') then
                  Pos := Pos + 1;   --  an immediately evaluated name, read as a literal
               end if;
               T.Kind := Literal;
            else
               T.Kind := Word;
            end if;
            T.First := Pos;
            while Pos < Size and then not Is_White (C (Pos)) and then not Is_Delimiter (C (Pos)) loop
               Pos := Pos + 1;
            end loop;
            T.Last := Pos;
      end case;
      Pos := Natural'Min (Pos, Size);
   end Next;

   function Text (B : Byte_Vector; T : Token) return String is
      Result : String (1 .. T.Last - T.First);
   begin
      for I in Result'Range loop
         Result (I) := Character'Val (At_Byte (B, T.First + I - 1));
      end loop;
      return Result;
   end Text;

   function Matches (B : Byte_Vector; T : Token; Kind : Token_Kind; Name : String) return Boolean is
     (T.Kind = Kind and then T.Last - T.First = Name'Length and then Text (B, T) = Name);

   --  A PostScript number: an optional sign, digits with an optional point,
   --  an optional exponent. Radix numbers are not read.
   function To_Number (B : Byte_Vector; T : Token; Value : out Real) return Boolean is
      S        : constant String := (if T.Kind = Word then Text (B, T) else "");
      I        : Natural := S'First;
      Negative : Boolean := False;
      Digits_Seen : Boolean := False;
      Mantissa : Real := 0.0;
      Scale    : Integer := 0;
   begin
      Value := 0.0;
      if S'Length = 0 or else S'Length > 40 then
         return False;
      end if;
      if S (I) in '+' | '-' then
         Negative := S (I) = '-';
         I := I + 1;
      end if;
      while I <= S'Last and then S (I) in '0' .. '9' loop
         Mantissa := Mantissa * 10.0 + Real (Character'Pos (S (I)) - Character'Pos ('0'));
         Digits_Seen := True;
         I := I + 1;
      end loop;
      if I <= S'Last and then S (I) = '.' then
         I := I + 1;
         while I <= S'Last and then S (I) in '0' .. '9' loop
            Mantissa := Mantissa * 10.0 + Real (Character'Pos (S (I)) - Character'Pos ('0'));
            Scale := Scale - 1;
            Digits_Seen := True;
            I := I + 1;
         end loop;
      end if;
      if not Digits_Seen then
         return False;
      end if;
      if I <= S'Last and then S (I) in 'e' | 'E' then
         declare
            Exp_Negative : Boolean := False;
            Exponent     : Natural := 0;
            Any          : Boolean := False;
         begin
            I := I + 1;
            if I <= S'Last and then S (I) in '+' | '-' then
               Exp_Negative := S (I) = '-';
               I := I + 1;
            end if;
            while I <= S'Last and then S (I) in '0' .. '9' loop
               Exponent := Natural'Min (Exponent * 10 + Character'Pos (S (I)) - Character'Pos ('0'), 1_000);
               Any := True;
               I := I + 1;
            end loop;
            if not Any then
               return False;
            end if;
            Scale := Scale + (if Exp_Negative then -Exponent else Exponent);
         end;
      end if;
      if I <= S'Last or else Scale not in -60 .. 30 then
         return False;
      end if;
      Value := Mantissa * 10.0 ** Scale;
      if Negative then
         Value := -Value;
      end if;
      return abs Value <= 1.0E30;
   end To_Number;

   function To_Integer (B : Byte_Vector; T : Token; Low, High : Integer; Value : out Integer) return Boolean is
      V : Real;
   begin
      Value := 0;
      if not To_Number (B, T, V) or else V /= Real'Floor (V) or else V < Real (Low) or else V > Real (High) then
         return False;
      end if;
      Value := Integer (V);
      return True;
   end To_Integer;

   ---------------------------------------------------------------------------
   --  Loading
   ---------------------------------------------------------------------------

   type Span is record
      First, Length : Natural := 0;
   end record;

   package Span_Vectors is new Ada.Containers.Vectors (Natural, Span);

   --  A glyph being read: its name and charstring in the rebuilt buffer.
   type Glyph_Entry is record
      Name, Program : Span;
   end record;

   package Glyph_Vectors is new Ada.Containers.Vectors (Natural, Glyph_Entry);
   package Name_Maps is new Ada.Containers.Indefinite_Ordered_Maps (String, Natural);

   Notdef_Program : constant array (1 .. 4) of Octet := [139, 139, 13, 14];   --  0 0 hsbw endchar

   function Is_Hex (C : Natural) return Boolean is
     (C in Character'Pos ('0') .. Character'Pos ('9') | Character'Pos ('a') .. Character'Pos ('f')
         | Character'Pos ('A') .. Character'Pos ('F'));

   function Hex_Value (C : Natural) return Natural is
     (if C <= Character'Pos ('9') then C - Character'Pos ('0')
      elsif C <= Character'Pos ('F') then C - Character'Pos ('A') + 10
      else C - Character'Pos ('a') + 10);

   procedure Put_U32 (Into : in out Byte_Vector; Value : Natural) is
   begin
      Into.Append (Octet (Value / 16#100_0000#));
      Into.Append (Octet (Value / 16#1_0000# mod 256));
      Into.Append (Octet (Value / 16#100# mod 256));
      Into.Append (Octet (Value mod 256));
   end Put_U32;

   procedure Parse (F : in out Font; Data : Ada.Streams.Stream_Element_Array; Clear_Length : Natural) is
      Clear  : Byte_Vector;   --  the clear text
      Cipher : Byte_Vector;   --  the encrypted part, binary
      Plain  : Byte_Vector;   --  the encrypted part, decrypted
      Output : Byte_Vector;   --  the rebuilt font
      Glyphs : Glyph_Vectors.Vector;
      Subrs  : Span_Vectors.Vector;
      Codes  : array (0 .. 255) of Span := [others => (0, 0)];   --  custom encoding names, in Clear
      Standard : Boolean := True;
      Matrix : Outline_Matrix := (0.001, 0.0, 0.0, 0.001, 0.0, 0.0);
      Len_IV : Integer := 4;
      Failed : Boolean := False;

      function D (I : Ada.Streams.Stream_Element_Offset) return Natural is (Natural (Data (I)));

      --  The first "eexec" at or after From, or Data'Last + 1.
      function Find_Eexec (From, To : Ada.Streams.Stream_Element_Offset) return Ada.Streams.Stream_Element_Offset is
         Word : constant String := "eexec";
      begin
         for I in From .. To - Word'Length + 1 loop
            if (for all K in Word'Range =>
                  D (I + Ada.Streams.Stream_Element_Offset (K - 1)) = Character'Pos (Word (K)))
            then
               return I + Word'Length;
            end if;
         end loop;
         return Data'Last + 1;
      end Find_Eexec;

      --  A PFB file: segments of clear text (1), binary (2) and the end (3).
      procedure Split_PFB is
         Pos : Ada.Streams.Stream_Element_Offset := Data'First;
      begin
         while Pos + 5 <= Data'Last loop
            exit when D (Pos) /= 16#80# or else D (Pos + 1) = 3;
            declare
               Kind   : constant Natural := D (Pos + 1);
               Length : constant Long_Long_Integer :=
                 Long_Long_Integer (D (Pos + 2)) + Long_Long_Integer (D (Pos + 3)) * 256
                 + Long_Long_Integer (D (Pos + 4)) * 65_536 + Long_Long_Integer (D (Pos + 5)) * 16_777_216;
            begin
               Pos := Pos + 6;
               if Kind not in 1 | 2 or else Length > Long_Long_Integer (Data'Last - Pos + 1) then
                  Failed := True;
                  return;
               end if;
               for I in Pos .. Pos + Ada.Streams.Stream_Element_Offset (Length) - 1 loop
                  if Kind = 2 then
                     Cipher.Append (Octet (Data (I)));
                  elsif Cipher.Is_Empty then
                     Clear.Append (Octet (Data (I)));   --  clear text after the binary part is the trailer
                  end if;
               end loop;
               Pos := Pos + Ada.Streams.Stream_Element_Offset (Length);
            end;
         end loop;
      end Split_PFB;

      --  A PFA or a PDF stream: the clear text through "eexec", then the
      --  encrypted part, binary or hexadecimal, after white space.
      procedure Split_Text is
         Split : Ada.Streams.Stream_Element_Offset;
      begin
         if Clear_Length > 0 and then Clear_Length < Data'Length
           and then Find_Eexec (Data'First, Data'First + Ada.Streams.Stream_Element_Offset (Clear_Length) - 1)
                    <= Data'Last
         then
            Split := Data'First + Ada.Streams.Stream_Element_Offset (Clear_Length);
         else
            Split := Find_Eexec (Data'First, Data'Last);
         end if;
         if Split > Data'Last then
            Failed := True;
            return;
         end if;
         for I in Data'First .. Split - 1 loop
            Clear.Append (Octet (Data (I)));
         end loop;
         while Split <= Data'Last and then Is_White (D (Split)) loop
            Split := Split + 1;
         end loop;
         if Split + 3 <= Data'Last and then (for all K in Split .. Split + 3 => Is_Hex (D (K))) then
            declare
               High : Integer := -1;
            begin
               for I in Split .. Data'Last loop
                  exit when not Is_Hex (D (I)) and then not Is_White (D (I));
                  if Is_Hex (D (I)) then
                     if High < 0 then
                        High := Hex_Value (D (I));
                     else
                        Cipher.Append (Octet (High * 16 + Hex_Value (D (I))));
                        High := -1;
                     end if;
                  end if;
               end loop;
            end;
         else
            for I in Split .. Data'Last loop
               Cipher.Append (Octet (Data (I)));
            end loop;
         end if;
      end Split_Text;

      --  eexec decryption (key 55665); the first four plain bytes are dropped.
      procedure Decrypt is
         R : Natural := 55_665;
      begin
         for I in 0 .. Natural (Cipher.Length) - 1 loop
            declare
               C : constant Natural := Natural (Cipher.Element (I));
            begin
               if I >= 4 then
                  Plain.Append (Octet (C) xor Octet (R / 256));
               end if;
               R := Natural ((Long_Long_Integer (C + R) * 52_845 + 22_719) mod 65_536);
            end;
         end loop;
      end Decrypt;

      --  /FontMatrix and /Encoding of the clear text.
      procedure Read_Clear is
         Pos : Natural := 0;
         T   : Token;
      begin
         loop
            Next (Clear, Pos, T);
            exit when T.Kind = End_Of_Data;
            if Matches (Clear, T, Literal, "FontMatrix") then
               Next (Clear, Pos, T);
               if T.Kind /= Open_Array then
                  Failed := True;
                  return;
               end if;
               declare
                  V : array (1 .. 6) of Real;
               begin
                  for K in V'Range loop
                     Next (Clear, Pos, T);
                     if not To_Number (Clear, T, V (K)) or else abs V (K) > 1.0E6 then
                        Failed := True;
                        return;
                     end if;
                  end loop;
                  Next (Clear, Pos, T);
                  if T.Kind /= Close_Array or else V (1) * V (4) - V (2) * V (3) = 0.0 then
                     Failed := True;
                     return;
                  end if;
                  Matrix := (V (1), V (2), V (3), V (4), V (5), V (6));
               end;
            elsif Matches (Clear, T, Literal, "Encoding") then
               Next (Clear, Pos, T);
               if Matches (Clear, T, Word, "StandardEncoding") then
                  Standard := True;
               else
                  Standard := False;
                  --  ... dup code /name put ... readonly def
                  loop
                     exit when T.Kind = End_Of_Data or else Matches (Clear, T, Word, "def")
                       or else Matches (Clear, T, Word, "readonly");
                     if Matches (Clear, T, Word, "dup") then
                        declare
                           Code : Integer;
                           Name : Token;
                        begin
                           Next (Clear, Pos, T);
                           if To_Integer (Clear, T, 0, 255, Code) then
                              Next (Clear, Pos, Name);
                              Next (Clear, Pos, T);
                              if Name.Kind = Literal and then Matches (Clear, T, Word, "put") then
                                 Codes (Code) := (Name.First, Name.Last - Name.First);
                              end if;
                           end if;
                        end;
                     end if;
                     Next (Clear, Pos, T);
                  end loop;
               end if;
            end if;
         end loop;
      end Read_Clear;

      --  Copies a charstring of Plain at First into Output, decrypted (key
      --  4330, lenIV bytes dropped).
      procedure Add_Program (First, Length : Natural; Result : out Span) is
         R : Natural := 4_330;
      begin
         Result.First := Natural (Output.Length);
         for K in 0 .. Length - 1 loop
            declare
               C : constant Natural := At_Byte (Plain, First + K);
            begin
               if Len_IV < 0 then
                  Output.Append (Octet (C));
               else
                  if K >= Len_IV then
                     Output.Append (Octet (C) xor Octet (R / 256));
                  end if;
                  R := Natural ((Long_Long_Integer (C + R) * 52_845 + 22_719) mod 65_536);
               end if;
            end;
         end loop;
         Result.Length := Natural (Output.Length) - Result.First;
      end Add_Program;

      --  len RD <len bytes>: the bytes start one byte after RD.
      procedure Read_Program (Pos : in out Natural; Result : out Span) is
         T      : Token;
         Length : Integer;
      begin
         Result := (0, 0);
         Next (Plain, Pos, T);
         if not To_Integer (Plain, T, 0, Natural (Plain.Length), Length) then
            Failed := True;
            return;
         end if;
         Next (Plain, Pos, T);
         if T.Kind /= Word or else Pos + 1 + Length > Natural (Plain.Length) then
            Failed := True;
            return;
         end if;
         Add_Program (Pos + 1, Length, Result);
         Pos := Pos + 1 + Length;
      end Read_Program;

      --  /lenIV, /Subrs and /CharStrings of the private part.
      procedure Read_Private is
         Pos : Natural := 0;
         T   : Token;
      begin
         loop
            Next (Plain, Pos, T);
            exit when T.Kind = End_Of_Data or else Failed;
            if Matches (Plain, T, Literal, "lenIV") then
               Next (Plain, Pos, T);
               if not To_Integer (Plain, T, -1, 64, Len_IV) then
                  Failed := True;
               end if;
            elsif Matches (Plain, T, Literal, "Subrs") then
               declare
                  Count, Index : Integer;
                  Read         : Natural := 0;
                  Program      : Span;
               begin
                  Next (Plain, Pos, T);
                  if not To_Integer (Plain, T, 0, Max_Glyphs, Count) then
                     Failed := True;
                     return;
                  end if;
                  Subrs.Set_Length (Ada.Containers.Count_Type (Count));
                  for I in 0 .. Count - 1 loop
                     Subrs (I) := (0, 0);
                  end loop;
                  while Read < Count and then not Failed loop
                     declare
                        Before : constant Natural := Pos;
                     begin
                        Next (Plain, Pos, T);
                        if Matches (Plain, T, Word, "dup") then
                           Next (Plain, Pos, T);
                           if not To_Integer (Plain, T, 0, Count - 1, Index) then
                              Failed := True;
                              return;
                           end if;
                           Read_Program (Pos, Program);
                           Subrs (Index) := Program;
                           Read := Read + 1;
                        elsif T.Kind in End_Of_Data | Literal then
                           Pos := Before;   --  fewer entries than declared: the next key
                           exit;
                        end if;
                     end;
                  end loop;
               end;
            elsif Matches (Plain, T, Literal, "CharStrings") then
               declare
                  Program : Span;
                  Name    : Token;
               begin
                  loop
                     Next (Plain, Pos, Name);
                     exit when Name.Kind = End_Of_Data or else Matches (Plain, Name, Word, "end") or else Failed;
                     if Name.Kind = Literal then
                        declare
                           Name_At : constant Natural := Natural (Output.Length);
                        begin
                           for I in Name.First .. Name.Last - 1 loop
                              Output.Append (Plain.Element (I));
                           end loop;
                           Read_Program (Pos, Program);
                           if Natural (Glyphs.Length) >= Max_Glyphs then
                              Failed := True;
                           end if;
                           Glyphs.Append (Glyph_Entry'((Name_At, Name.Last - Name.First), Program));
                        end;
                     end if;
                  end loop;
               end;
               exit;   --  nothing after the charstrings is needed
            end if;
         end loop;
      end Read_Private;

      function Name_Of (G : Glyph_Entry) return String is
         Result : String (1 .. G.Name.Length);
      begin
         for I in Result'Range loop
            Result (I) := Character'Val (At_Byte (Output, G.Name.First + I - 1));
         end loop;
         return Result;
      end Name_Of;

      Names : Name_Maps.Map;
   begin
      if Data'Length >= 6 and then D (Data'First) = 16#80# then
         Split_PFB;
      else
         Split_Text;
      end if;
      if Failed or else Cipher.Length < 4 then
         return;
      end if;
      Decrypt;
      Cipher.Clear;
      Read_Clear;
      if Failed then
         return;
      end if;
      Read_Private;
      if Failed or else Glyphs.Is_Empty then
         return;
      end if;
      --  .notdef is glyph 0: moved there, or an empty one made.
      declare
         Notdef : Natural := Natural'Last;
      begin
         for I in 0 .. Natural (Glyphs.Length) - 1 loop
            if Name_Of (Glyphs (I)) = ".notdef" then
               Notdef := I;
               exit;
            end if;
         end loop;
         if Notdef = Natural'Last then
            declare
               G : Glyph_Entry;
            begin
               G.Name.First := Natural (Output.Length);
               for Ch of String'(".notdef") loop
                  Output.Append (Octet (Character'Pos (Ch)));
               end loop;
               G.Name.Length := 7;
               G.Program.First := Natural (Output.Length);
               for B of Notdef_Program loop
                  Output.Append (B);
               end loop;
               G.Program.Length := Notdef_Program'Length;
               Glyphs.Prepend (G);
            end;
         elsif Notdef /= 0 then
            Glyphs.Swap (0, Notdef);
         end if;
      end;
      for I in 0 .. Natural (Glyphs.Length) - 1 loop
         declare
            N : constant String := Name_Of (Glyphs (I));
         begin
            if not Names.Contains (N) then
               Names.Insert (N, I);   --  the first glyph of a name is the one found
            end if;
         end;
      end loop;
      --  The tables.
      F.T1.Glyphs_At := Natural (Output.Length);
      for G of Glyphs loop
         Put_U32 (Output, G.Name.First);
         Put_U32 (Output, G.Name.Length);
         Put_U32 (Output, G.Program.First);
         Put_U32 (Output, G.Program.Length);
      end loop;
      F.T1.Subrs_At := Natural (Output.Length);
      F.T1.Subr_Count := Natural (Subrs.Length);
      for S of Subrs loop
         Put_U32 (Output, S.First);
         Put_U32 (Output, S.Length);
      end loop;
      F.T1.Encoding_At := Natural (Output.Length);
      for Code in 0 .. 255 loop
         declare
            Name : constant String :=
              (if Standard then CFF_Standard_Strings.Standard_String (CFF.SID_Of (Code))
               else Text (Clear, (Literal, 0, Codes (Code).First, Codes (Code).First + Codes (Code).Length)));
            G    : constant Natural := (if Name'Length > 0 and then Names.Contains (Name) then Names (Name) else 0);
         begin
            Output.Append (Octet (G / 256));
            Output.Append (Octet (G mod 256));
         end;
      end loop;
      F.Data := new Font_Buffer (1 .. Natural (Output.Length));
      for I in 0 .. Natural (Output.Length) - 1 loop
         F.Data (I + 1) := Output (I);
      end loop;
      F.T1.Standard := Standard;
      F.T1.Matrix := Matrix;
      F.T1.Present := True;
      F.Num_Glyphs_V := Natural (Glyphs.Length);
   end Parse;

   ---------------------------------------------------------------------------
   --  Tables
   ---------------------------------------------------------------------------

   function Field (F : Font; Glyph, K : Natural) return Natural is
     (Safe_U32 (F, F.T1.Glyphs_At + 16 * Glyph + 4 * K));

   function Glyph_Name (F : Font; Glyph : Natural) return String is
   begin
      if not F.T1.Present or else Glyph >= F.Num_Glyphs_V then
         return "";
      end if;
      declare
         First  : constant Natural := Field (F, Glyph, 0);
         Result : String (1 .. Natural'Min (Field (F, Glyph, 1), 256));
      begin
         for I in Result'Range loop
            Result (I) := Character'Val (Safe_U8 (F, First + I - 1));
         end loop;
         return Result;
      end;
   end Glyph_Name;

   function Glyph_Of_Name (F : Font; Name : String; Glyph : out Natural) return Boolean is
   begin
      Glyph := 0;
      if not F.T1.Present or else Name'Length = 0 then
         return False;
      end if;
      for G in 0 .. F.Num_Glyphs_V - 1 loop
         if Field (F, G, 1) = Name'Length and then Glyph_Name (F, G) = Name then
            Glyph := G;
            return True;
         end if;
      end loop;
      return False;
   end Glyph_Of_Name;

   function Glyph_Of_Code (F : Font; Code : Natural; Glyph : out Natural) return Boolean is
   begin
      Glyph := 0;
      if not F.T1.Present or else Code > 255 then
         return False;
      end if;
      Glyph := Safe_U16 (F, F.T1.Encoding_At + 2 * Code);
      if Glyph >= F.Num_Glyphs_V then
         Glyph := 0;
      end if;
      return Glyph /= 0;
   end Glyph_Of_Code;

   ---------------------------------------------------------------------------
   --  Charstrings
   ---------------------------------------------------------------------------

   --  Values are kept to this, so no arithmetic of a hostile charstring
   --  overflows.
   Limit : constant Real := 1.0E30;

   function Clamp (V : Real) return Real is (Real'Max (-Limit, Real'Min (Limit, V)));

   function Translation (X, Y : Real) return Outline_Matrix is (1.0, 0.0, 0.0, 1.0, X, Y);

   --  The integer nearest V, bounded.
   function To_Int (V : Real) return Integer is (Integer (Real'Max (-1.0E6, Real'Min (1.0E6, V))));

   Max_Stack : constant := 24;

   type Value_Array is array (0 .. Max_Stack - 1) of Real;
   type Point_Array is array (0 .. 6) of Outline_Point;

   procedure Outline
     (F      : Font;
      Glyph  : Natural;
      M      : Outline_Matrix;
      Emit   : not null access procedure (Segment : Outline_Segment);
      Budget : in out Natural;
      Status : in out Outline_Status;
      Bounds : Charstring_Bounds := Default_Charstring_Bounds)
   is
      --  Operators run by the whole glyph, seac components included.
      Ops : Natural := 0;

      --  The first reason the outline is not whole is the one kept.
      procedure Fail (Reason : Outline_Status) is
      begin
         if Status = Outline_Complete then
            Status := Reason;
         end if;
      end Fail;

      --  One glyph's charstring through matrix T; Accented when it is a
      --  seac component, which may not be one again.
      procedure Draw (G : Natural; T : Outline_Matrix; Accented : Boolean) is
         Stack      : Value_Array := [others => 0.0];
         Top        : Natural := 0;
         Results    : Value_Array := [others => 0.0];   --  what OtherSubrs leave for pop
         Results_Top : Natural := 0;
         X, Y       : Real := 0.0;
         Open       : Boolean := False;
         Done       : Boolean := False;
         Ended      : Boolean := False;
         Flexing    : Boolean := False;
         Flex       : Point_Array := [others => (0.0, 0.0)];
         Flex_Count : Natural := 0;
         Flex_Start : Outline_Point := (0.0, 0.0);

         procedure Malformed is
         begin
            Fail (Outline_Malformed);
            Done := True;
         end Malformed;

         procedure Push (V : Real) is
         begin
            if Top >= Max_Stack then
               Malformed;
            else
               Stack (Top) := Clamp (V);
               Top := Top + 1;
            end if;
         end Push;

         function Pop return Real is
         begin
            if Top = 0 then
               Malformed;
               return 0.0;
            end if;
            Top := Top - 1;
            return Stack (Top);
         end Pop;

         procedure Push_Result (V : Real) is
         begin
            if Results_Top >= Max_Stack then
               Malformed;
            else
               Results (Results_Top) := V;
               Results_Top := Results_Top + 1;
            end if;
         end Push_Result;

         --  Whether the stack holds at least N arguments; Malformed if not.
         function Has (N : Natural) return Boolean is
         begin
            if Top < N then
               Malformed;
               return False;
            end if;
            return True;
         end Has;

         function Spend (Points : Natural) return Boolean is
         begin
            if Budget < Points then
               Budget := 0;
               Fail (Outline_Budget_Exhausted);
               Done := True;
               return False;
            end if;
            Budget := Budget - Points;
            return True;
         end Spend;

         procedure Close is
         begin
            if Open then
               Emit ((Kind => Close_Path, others => <>));
               Open := False;
            end if;
         end Close;

         procedure Move (DX, DY : Real) is
         begin
            X := Clamp (X + DX);
            Y := Clamp (Y + DY);
            if Flexing then
               return;   --  a flex point, recorded by OtherSubr 2
            end if;
            Close;
            if Spend (1) then
               Emit ((Kind => Move_To, To => Apply (T, (X, Y)), others => <>));
               Open := True;
            end if;
         end Move;

         --  A contour begins at the current point when a segment is drawn
         --  without a moveto.
         procedure Start (From : Outline_Point) is
         begin
            if not Open and then Spend (1) then
               Emit ((Kind => Move_To, To => Apply (T, From), others => <>));
               Open := True;
            end if;
         end Start;

         procedure Line (DX, DY : Real) is
         begin
            Start ((X, Y));
            X := Clamp (X + DX);
            Y := Clamp (Y + DY);
            if Spend (1) then
               Emit ((Kind => Line_To, To => Apply (T, (X, Y)), others => <>));
            end if;
         end Line;

         procedure Curve_To (P1, P2, P3 : Outline_Point) is
         begin
            if Spend (3) then
               Emit ((Kind      => Cubic_To,
                      Control_1 => Apply (T, P1),
                      Control_2 => Apply (T, P2),
                      To        => Apply (T, P3)));
            end if;
         end Curve_To;

         procedure Curve (DX1, DY1, DX2, DY2, DX3, DY3 : Real) is
            X1, Y1, X2, Y2 : Real;
         begin
            Start ((X, Y));
            X1 := Clamp (X + DX1);
            Y1 := Clamp (Y + DY1);
            X2 := Clamp (X1 + DX2);
            Y2 := Clamp (Y1 + DY2);
            X := Clamp (X2 + DX3);
            Y := Clamp (Y2 + DY3);
            Curve_To ((X1, Y1), (X2, Y2), (X, Y));
         end Curve;

         function S (I : Natural) return Real is (if I < Top then Stack (I) else 0.0);

         --  The glyph StandardEncoding's code names, for seac.
         function Standard_Glyph (Code : Real) return Natural is
            G : Natural;
         begin
            if Code < 0.0 or else Code > 255.0 then
               return 0;
            end if;
            return
              (if Glyph_Of_Name (F, CFF_Standard_Strings.Standard_String (CFF.SID_Of (To_Int (Code))), G)
               then G else 0);
         end Standard_Glyph;

         --  callothersubr: the standard OtherSubrs natively, any other one
         --  leaving its arguments for pop.
         procedure Other_Subr (Number : Integer; Args : Value_Array; Count : Natural) is
         begin
            case Number is
               when 1 =>
                  Flexing := True;
                  Flex_Count := 0;
                  Flex_Start := (X, Y);
               when 2 =>
                  if not Flexing or else Flex_Count > 6 then
                     Malformed;
                     return;
                  end if;
                  Flex (Flex_Count) := (X, Y);
                  Flex_Count := Flex_Count + 1;
               when 0 =>
                  --  flexheight x y: two curves through the six points after
                  --  the reference point; pop pop setcurrentpoint gives x y.
                  if not Flexing or else Flex_Count /= 7 or else Count /= 3 then
                     Malformed;
                     return;
                  end if;
                  Flexing := False;
                  Start (Flex_Start);
                  Curve_To (Flex (1), Flex (2), Flex (3));
                  Curve_To (Flex (4), Flex (5), Flex (6));
                  X := Flex (6).X;
                  Y := Flex (6).Y;
                  Push_Result (Args (2));
                  Push_Result (Args (1));
               when 3 =>
                  --  Hint replacement: no hints are applied, so subroutine 3.
                  Push_Result (3.0);
               when others =>
                  for K in 0 .. Count - 1 loop
                     Push_Result (Args (K));
                  end loop;
            end case;
         end Other_Subr;

         procedure Run (First, Last : Natural; Depth : Natural) is
            Pos : Natural := First;
         begin
            while Pos < Last and then not Done loop
               declare
                  B0 : constant Natural := Safe_U8 (F, Pos);
               begin
                  if B0 >= 32 then
                     if B0 <= 246 then
                        Push (Real (B0 - 139));
                        Pos := Pos + 1;
                     elsif B0 <= 250 then
                        Push (Real ((B0 - 247) * 256 + Safe_U8 (F, Pos + 1) + 108));
                        Pos := Pos + 2;
                     elsif B0 <= 254 then
                        Push (Real (-((B0 - 251) * 256) - Safe_U8 (F, Pos + 1) - 108));
                        Pos := Pos + 2;
                     else
                        declare
                           V : Long_Long_Integer := 0;
                        begin
                           for K in 1 .. 4 loop
                              V := V * 256 + Long_Long_Integer (Safe_U8 (F, Pos + K));
                           end loop;
                           if V >= 2 ** 31 then
                              V := V - 2 ** 32;
                           end if;
                           Push (Real (V));
                        end;
                        Pos := Pos + 5;
                     end if;
                  else
                     Pos := Pos + 1;
                     Ops := Ops + 1;
                     if Ops > Bounds.Max_Operators then
                        Fail (Outline_Limit_Exceeded);
                        Done := True;
                        return;
                     end if;
                     case B0 is
                        when 1 | 3 =>
                           Top := 0;   --  hstem, vstem
                        when 4 =>
                           if Has (1) then
                              Move (0.0, S (0));
                           end if;
                           Top := 0;
                        when 5 =>
                           if Has (2) then
                              Line (S (0), S (1));
                           end if;
                           Top := 0;
                        when 6 =>
                           if Has (1) then
                              Line (S (0), 0.0);
                           end if;
                           Top := 0;
                        when 7 =>
                           if Has (1) then
                              Line (0.0, S (0));
                           end if;
                           Top := 0;
                        when 8 =>
                           if Has (6) then
                              Curve (S (0), S (1), S (2), S (3), S (4), S (5));
                           end if;
                           Top := 0;
                        when 9 =>
                           Close;   --  the current point stays where it is
                           Top := 0;
                        when 10 =>
                           declare
                              N : constant Integer := To_Int (Pop);
                           begin
                              if Done then
                                 return;
                              elsif Depth >= Bounds.Max_Nesting then
                                 Fail (Outline_Limit_Exceeded);
                                 Done := True;
                                 return;
                              elsif N < 0 or else N >= F.T1.Subr_Count then
                                 Malformed;
                                 return;
                              end if;
                              declare
                                 At_Subr : constant Natural := F.T1.Subrs_At + 8 * N;
                                 Start_At : constant Natural := Safe_U32 (F, At_Subr);
                              begin
                                 Run (Start_At, Start_At + Safe_U32 (F, At_Subr + 4), Depth + 1);
                              end;
                           end;
                        when 11 =>
                           return;
                        when 13 =>
                           if Has (2) then
                              X := S (0);   --  hsbw: the side bearing point; the width is the caller's
                              Y := 0.0;
                           end if;
                           Top := 0;
                        when 14 =>
                           Close;
                           Ended := True;
                           Done := True;
                        when 21 =>
                           if Has (2) then
                              Move (S (0), S (1));
                           end if;
                           Top := 0;
                        when 22 =>
                           if Has (1) then
                              Move (S (0), 0.0);
                           end if;
                           Top := 0;
                        when 30 =>
                           if Has (4) then
                              Curve (0.0, S (0), S (1), S (2), S (3), 0.0);
                           end if;
                           Top := 0;
                        when 31 =>
                           if Has (4) then
                              Curve (S (0), 0.0, S (1), S (2), 0.0, S (3));
                           end if;
                           Top := 0;
                        when 12 =>
                           declare
                              E : constant Natural := Safe_U8 (F, Pos);
                           begin
                              Pos := Pos + 1;
                              case E is
                                 when 0 | 1 | 2 =>
                                    Top := 0;   --  dotsection, vstem3, hstem3
                                 when 6 =>
                                    --  seac: asb adx ady bchar achar.
                                    if not Has (5) then
                                       return;
                                    elsif Accented then
                                       Malformed;   --  seac inside a seac component
                                       return;
                                    end if;
                                    declare
                                       Base_G   : constant Natural := Standard_Glyph (S (3));
                                       Accent_G : constant Natural := Standard_Glyph (S (4));
                                       AX       : constant Real := S (1) - S (0);
                                       AY       : constant Real := S (2);
                                    begin
                                       Close;
                                       Done := True;
                                       Ended := True;
                                       if Base_G = 0 or else Accent_G = 0 then
                                          Fail (Outline_Malformed);   --  a component the font does not have
                                       end if;
                                       if Base_G > 0 then
                                          Draw (Base_G, T, True);
                                       end if;
                                       if Accent_G > 0 and then Status = Outline_Complete then
                                          Draw (Accent_G, T * Translation (AX, AY), True);
                                       end if;
                                    end;
                                 when 7 =>
                                    if Has (4) then
                                       X := S (0);   --  sbw
                                       Y := S (1);
                                    end if;
                                    Top := 0;
                                 when 12 =>
                                    declare
                                       B : constant Real := Pop;
                                       A : constant Real := Pop;
                                    begin
                                       if not Done and then B = 0.0 then
                                          Malformed;
                                       elsif not Done then
                                          Push (A / B);
                                       end if;
                                    end;
                                 when 16 =>
                                    declare
                                       Number : constant Integer := To_Int (Pop);
                                       Count  : constant Integer := To_Int (Pop);
                                       Args   : Value_Array := [others => 0.0];
                                    begin
                                       if Done then
                                          return;
                                       elsif Count < 0 or else Count > Top then
                                          Malformed;
                                          return;
                                       end if;
                                       for K in 0 .. Count - 1 loop
                                          Args (K) := Stack (Top - Count + K);
                                       end loop;
                                       Top := Top - Count;
                                       Other_Subr (Number, Args, Count);
                                    end;
                                 when 17 =>
                                    if Results_Top = 0 then
                                       Malformed;
                                    else
                                       Results_Top := Results_Top - 1;
                                       Push (Results (Results_Top));
                                    end if;
                                 when 33 =>
                                    if Has (2) then
                                       X := S (0);   --  setcurrentpoint
                                       Y := S (1);
                                    end if;
                                    Top := 0;
                                 when others =>
                                    Malformed;
                              end case;
                           end;
                        when others =>
                           Malformed;
                     end case;
                  end if;
               end;
            end loop;
         end Run;
      begin
         if G >= F.Num_Glyphs_V then
            Fail (Outline_No_Such_Glyph);
            return;
         end if;
         declare
            First : constant Natural := Field (F, G, 2);
         begin
            Run (First, First + Field (F, G, 3), 0);
         end;
         if not Ended then
            Close;
            Fail (Outline_Malformed);   --  no endchar
         end if;
      end Draw;
   begin
      if not F.T1.Present then
         Fail (Outline_No_Such_Glyph);
         return;
      end if;
      Draw (Glyph, M, False);
   end Outline;

end Textrender.Fonts.Type1;
