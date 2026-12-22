package body Textrender.Fonts.CFF_Standard_Strings is

   --  The strings in id order, each followed by one space.
   Table : constant String :=
      ".notdef space exclam quotedbl numbersign dollar percent ampersand quoteright parenleft "
        & "parenright asterisk plus comma hyphen period slash zero one two three four five six seven "
        & "eight nine colon semicolon less equal greater question at A B C D E F G H I J K L M N O P Q "
        & "R S T U V W X Y Z bracketleft backslash bracketright asciicircum underscore quoteleft a b c "
        & "d e f g h i j k l m n o p q r s t u v w x y z braceleft bar braceright asciitilde "
        & "exclamdown cent sterling fraction yen florin section currency quotesingle quotedblleft "
        & "guillemotleft guilsinglleft guilsinglright fi fl endash dagger daggerdbl periodcentered "
        & "paragraph bullet quotesinglbase quotedblbase quotedblright guillemotright ellipsis "
        & "perthousand questiondown grave acute circumflex tilde macron breve dotaccent dieresis ring "
        & "cedilla hungarumlaut ogonek caron emdash AE ordfeminine Lslash Oslash OE ordmasculine ae "
        & "dotlessi lslash oslash oe germandbls onesuperior logicalnot mu trademark Eth onehalf "
        & "plusminus Thorn onequarter divide brokenbar degree thorn threequarters twosuperior "
        & "registered minus eth multiply threesuperior copyright Aacute Acircumflex Adieresis Agrave "
        & "Aring Atilde Ccedilla Eacute Ecircumflex Edieresis Egrave Iacute Icircumflex Idieresis "
        & "Igrave Ntilde Oacute Ocircumflex Odieresis Ograve Otilde Scaron Uacute Ucircumflex "
        & "Udieresis Ugrave Yacute Ydieresis Zcaron aacute acircumflex adieresis agrave aring atilde "
        & "ccedilla eacute ecircumflex edieresis egrave iacute icircumflex idieresis igrave ntilde "
        & "oacute ocircumflex odieresis ograve otilde scaron uacute ucircumflex udieresis ugrave "
        & "yacute ydieresis zcaron exclamsmall Hungarumlautsmall dollaroldstyle dollarsuperior "
        & "ampersandsmall Acutesmall parenleftsuperior parenrightsuperior twodotenleader "
        & "onedotenleader zerooldstyle oneoldstyle twooldstyle threeoldstyle fouroldstyle fiveoldstyle "
        & "sixoldstyle sevenoldstyle eightoldstyle nineoldstyle commasuperior threequartersemdash "
        & "periodsuperior questionsmall asuperior bsuperior centsuperior dsuperior esuperior isuperior "
        & "lsuperior msuperior nsuperior osuperior rsuperior ssuperior tsuperior ff ffi ffl "
        & "parenleftinferior parenrightinferior Circumflexsmall hyphensuperior Gravesmall Asmall "
        & "Bsmall Csmall Dsmall Esmall Fsmall Gsmall Hsmall Ismall Jsmall Ksmall Lsmall Msmall Nsmall "
        & "Osmall Psmall Qsmall Rsmall Ssmall Tsmall Usmall Vsmall Wsmall Xsmall Ysmall Zsmall "
        & "colonmonetary onefitted rupiah Tildesmall exclamdownsmall centoldstyle Lslashsmall "
        & "Scaronsmall Zcaronsmall Dieresissmall Brevesmall Caronsmall Dotaccentsmall Macronsmall "
        & "figuredash hypheninferior Ogoneksmall Ringsmall Cedillasmall questiondownsmall oneeighth "
        & "threeeighths fiveeighths seveneighths onethird twothirds zerosuperior foursuperior "
        & "fivesuperior sixsuperior sevensuperior eightsuperior ninesuperior zeroinferior oneinferior "
        & "twoinferior threeinferior fourinferior fiveinferior sixinferior seveninferior eightinferior "
        & "nineinferior centinferior dollarinferior periodinferior commainferior Agravesmall "
        & "Aacutesmall Acircumflexsmall Atildesmall Adieresissmall Aringsmall AEsmall Ccedillasmall "
        & "Egravesmall Eacutesmall Ecircumflexsmall Edieresissmall Igravesmall Iacutesmall "
        & "Icircumflexsmall Idieresissmall Ethsmall Ntildesmall Ogravesmall Oacutesmall "
        & "Ocircumflexsmall Otildesmall Odieresissmall OEsmall Oslashsmall Ugravesmall Uacutesmall "
        & "Ucircumflexsmall Udieresissmall Yacutesmall Thornsmall Ydieresissmall 001.000 001.001 "
        & "001.002 001.003 Black Bold Book Light Medium Regular Roman Semibold"
      & " ";

   type Start_Array is array (0 .. Count) of Positive;

   --  Where each string starts in Table; Starts (Count) is past the last.
   function Find_Starts return Start_Array is
      Result : Start_Array := [others => Table'First];
      Next   : Natural := 0;
   begin
      for I in Table'Range loop
         if I = Table'First or else Table (I - 1) = ' ' then
            if Next > Count then
               raise Program_Error with "too many CFF standard strings";
            end if;
            Result (Next) := I;
            Next := Next + 1;
         end if;
      end loop;
      if Next /= Count then
         raise Program_Error with "CFF standard strings miscounted";
      end if;
      Result (Count) := Table'Last + 1;
      return Result;
   end Find_Starts;

   Starts : constant Start_Array := Find_Starts;

   function Standard_String (SID : Natural) return String is
     (if SID >= Count then "" else Table (Starts (SID) .. Starts (SID + 1) - 2));

   function Standard_SID (Name : String) return Integer is
   begin
      for SID in 0 .. Count - 1 loop
         if Standard_String (SID) = Name then
            return SID;
         end if;
      end loop;
      return -1;
   end Standard_SID;

end Textrender.Fonts.CFF_Standard_Strings;
