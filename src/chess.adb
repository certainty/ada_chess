package body Chess is
   function WHT (Kind : Kind_Type) return Piece_Type is
   begin
      return (Color => White, Kind => kind);
   end WHT;

   function BLK (Kind : Kind_Type) return Piece_Type is
   begin
      return (Color => Black, Kind => kind);
   end BLK;

   function To_Square (File : File_Type; Rank : Rank_Type) return Square_Type
   is
   begin
      return (File => File, Rank => Rank);
   end To_Square;

   function Get_File (Square : Square_Type) return File_Type is
   begin
      return Square.File;
   end Get_File;

   function Get_Rank (Square : Square_Type) return Rank_Type is
   begin
      return Square.Rank;
   end Get_Rank;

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
end Chess;
