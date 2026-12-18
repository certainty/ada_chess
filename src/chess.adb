package body Chess is
   function WHT (Kind : Kind_Type) return Piece_Type is
   begin
      return (Color => Light, Kind => kind);
   end WHT;

   function BLK (Kind : Kind_Type) return Piece_Type is
   begin
      return (Color => Dark, Kind => kind);
   end BLK;

   function To_Square (File : File_Type; Rank : Rank_Type) return Square_Type
   is
   begin
      return (File => File, Rank => Rank);
   end To_Square;

   function Square_Color (Square : Square_Type) return Color_Type is
   begin
      if (File_Type'Pos (Square.File) + Integer (Square.Rank) - 1) mod 2 = 0
      then
         return Dark;
      else
         return Light;
      end if;
   end Square_Color;

   function Equal_Pieces (Lhs : Piece_Type; Rhs : Piece_Type) return Boolean is
   begin
      return Lhs.Color = Rhs.Color and Lhs.Kind = Rhs.Kind;
   end Equal_Pieces;

   Kinds_Count : constant := Kind_Type'Pos (Kind_Type'Last) + 1;

   function Hash_Piece (Piece : Piece_Type) return Ada.Containers.Hash_Type is
   begin
      return
        Ada.Containers.Hash_Type
          (Color_Type'Pos (Piece.Color)
           * Kinds_Count
           + Kind_Type'Pos (Piece.Kind));
   end Hash_Piece;

   function Flip_Color (C : Color_Type) return Color_Type is
   begin
      if C = Light then
         return Dark;
      else
         return Light;
      end if;
   end Flip_Color;

   function File_Index (File : File_Type) return Board_Index is
   begin
      return File_Type'Pos (File);
   end File_Index;

   function Rank_Index (Rank : Rank_Type) return Board_Index is
   begin
      return Rank_Type'Pos (Rank) - 1;
   end Rank_Index;

   function Square_To_Square_Index (S : Square_Type) return Square_Index is
   begin
      return
        Square_Index
          (Integer (Rank_Index (S.Rank)) * 8 + Integer (File_Index (S.File)));
   end Square_To_Square_Index;

   function Get_Square_Ref
     (Position : Position_Type; Square : Square_Type) return Square_Ref
   is
      Idx : Square_Index := Square_To_Square_Index (Square);
   begin
      return Position.Board (Idx);
   end Get_Square_Ref;

   function Is_Empty
     (Position : Position_Type; Square : Square_Type) return Boolean
   is
      Ref : Square_Ref := Get_Square_Ref (Position, Square);
   begin
      return not Ref.Is_Occupied;
   end Is_Empty;

   function Is_Occupied
     (Position : Position_Type; Square : Square_Type) return Boolean
   is
      Ref : Square_Ref := Get_Square_Ref (Position, Square);
   begin
      return Ref.Is_Occupied;
   end Is_Occupied;

   -- Sets a piece at given position. It does not check if the square is already occupied
   procedure Set_Piece
     (Position : in out Position_Type;
      Square   : Square_Type;
      Piece    : Piece_Type)
   is
      Idx : Square_Index := Square_To_Square_Index (Square);
   begin
      Position.Board (Idx) := (Is_Occupied => True, Piece => Piece);
   end Set_Piece;

   procedure Clear (Position : in out Position_Type; Square : Square_Type) is
      Idx : Square_Index := Square_To_Square_Index (Square);
   begin
      Position.Board (Idx) := (Is_Occupied => False);
   end Clear;

   function Start_Position return Position_Type is
      Position : Position_Type;
   begin
      Position.Side_To_Move := Player_A;

      -- let's set the pawns first
      for File in File_Type loop
       Set_Piece (Position, To_Square (File, 2), WHT (Pawn));
         Set_Piece (Position, To_Square (File, 7), BLK (Pawn));
      end loop;

      Set_Piece (Position, To_Square (A, 1), WHT (Rook));
      Set_Piece (Position, To_Square (H, 1), WHT (Rook));
      Set_Piece (Position, To_Square (A, 8), BLK (Rook));
      Set_Piece (Position, To_Square (H, 8), BLK (Rook));

      Set_Piece (Position, To_Square (B, 1), WHT (Knight));
      Set_Piece (Position, To_Square (G, 1), WHT (Knight));
      Set_Piece (Position, To_Square (B, 8), BLK (Knight));
      Set_Piece (Position, To_Square (G, 8), BLK (Knight));

      Set_Piece (Position, To_Square (C, 1), WHT (Bishop));
      Set_Piece (Position, To_Square (F, 1), WHT (Bishop));
      Set_Piece (Position, To_Square (C, 8), BLK (Bishop));
      Set_Piece (Position, To_Square (F, 8), BLK (Bishop));

      Set_Piece (Position, To_Square (D, 1), WHT (Queen));
      Set_Piece (Position, To_Square (E, 1), WHT (King));
      Set_Piece (Position, To_Square (D, 8), BLK (Queen));
      Set_Piece (Position, To_Square (E, 8), BLK (King));

      return Position;
   end Start_Position;
end Chess;
