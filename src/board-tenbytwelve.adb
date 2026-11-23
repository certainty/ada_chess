package body Board.TenByTwelve is
   function Pack
     (Kind       : Piece_Type;
      Color      : Color_Type := Black;
      Has_Moved  : Boolean := False;
      Can_Castle : Boolean := False) return Square
   is
      Result : Square := Square (Piece_Type'Pos (Kind));
   begin
      if Kind = None then
         return Empty;
      end if;

      if Color = White then
         Result := Result or Color_Mask;
      end if;

      if Has_Moved then
         Result := Result or Moved_Mask;
      end if;

      if Can_Castle then
         Result := Result or Castle_Mask;
      end if;

      return Result;
   end Pack;

   function To_Index (File : File_Type; Rank : Rank_Type) return Square_Index
   is
   begin
      return
        Square_Index
          ((Character'Pos ('8') - Character'Pos (Rank))
           * 10
           + Character'Pos (File)
           - Character'Pos ('a')
           + 1);
   end To_Index;

end Board.TenByTwelve;
