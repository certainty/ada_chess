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

   function Square_Color (Square: Square_Type) return Color_Type is
   begin
      if (File_Type'Pos(Square.File) + Integer(Square.Rank) - 1) mod 2 = 0 then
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

   function Flip_Color (C: Color_Type) return Color_Type is
   begin
      if C = Light then
         return Dark;
      else
         return Light;
      end if;
   end Flip_Color;
end Chess;
