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

      if Color = Black then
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

   function Kind_Of (P : Square) return Piece_Type
   is (Piece_Type'Val (Integer (P and Piece_Mask)));

   function Color_Of (P : Square) return Color_Type
   is (if (P and Color_Mask) /= 0 then Black else White);

   function Has_Moved (P : Square) return Boolean
   is ((P and Moved_Mask) /= 0);

   function Can_Castle (P : Square) return Boolean
   is ((P and Castle_Mask) /= 0);

   function Start_Position return Repr is
      Result : Repr;
   begin
      --  Pawns
      for file in File_Type loop
         Result (To_Index (file, '2')) := Pack (Kind => Pawn, Color => White);
         Result (To_Index (file, '7')) := Pack (Kind => Pawn, Color => Black);
      end loop;

      -- Pieces
      Result (To_Index ('a', '1')) := Pack(Kind => Rook, Color => White);
      Result (To_Index ('b', '1')) := Pack(Kind => Knight, Color => White);
      Result (To_Index ('c', '1')) := Pack(Kind => Bishop, Color => White);
      Result (To_Index ('d', '1')) := Pack(Kind => Queen, Color => White);
      Result (To_Index ('e', '1')) := Pack(Kind => King, Color => White);
      Result (To_Index ('f', '1')) := Pack(Kind => Bishop, Color => White);
      Result (To_Index ('g', '1')) := Pack(Kind => Knight, Color => White);
      Result (To_Index ('h', '1')) := Pack(Kind => Rook, Color => White);

      Result (To_Index ('a', '8')) := Pack(Kind => Rook, Color => Black);
      Result (To_Index ('b', '8')) := Pack(Kind => Knight, Color => Black);
      Result (To_Index ('c', '8')) := Pack(Kind => Bishop, Color => Black);
      Result (To_Index ('d', '8')) := Pack(Kind => Queen, Color => Black);
      Result (To_Index ('e', '8')) := Pack(Kind => King, Color => Black);
      Result (To_Index ('f', '8')) := Pack(Kind => Bishop, Color => Black);
      Result (To_Index ('g', '8')) := Pack(Kind => Knight, Color => Black);
      Result (To_Index ('h', '8')) := Pack(Kind => Rook, Color => Black);

      return Result;
   end Start_Position;

   function Project (B : Repr) return View is
      Squares : View_Squares;
      S       : Square;
      P       : Piece;
      V : View;
   begin
      for file in File_Type loop
         for rank in Rank_Type loop
            S := B (To_Index (file, rank));
            P.Kind := Kind_Of (S);
            P.Color := Color_Of (S);
            Squares (file, rank) := P;
         end loop;
      end loop;
      V.Squares := Squares;
      return V;
   end Project;

end Board.TenByTwelve;
