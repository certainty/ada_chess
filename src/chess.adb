package body Chess
   with SPARK_Mode => On
is

   procedure Offset_Square
     (S      : Square_Type;
      DF     : Integer;
      DR     : Integer;
      Result : out Square_Type;
      Valid  : out Boolean)
   is
      New_File_Idx : Integer := File_Type'Pos (S.File) + DF;
      New_Rank     : Integer := Natural (S.Rank) + DR;
   begin
      Result := S;
      Valid := False;
      if New_File_Idx >= 0 and New_File_Idx <= 7
        and New_Rank >= 1 and New_Rank <= 8
      then
         Result := (File => File_Type'Val (New_File_Idx),
                    Rank => Rank_Type (New_Rank));
         Valid := True;
      end if;
   end Offset_Square;

end Chess;
