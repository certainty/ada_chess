with Ada.Containers.Hashed_Maps;

package Chess is
   type Player_Type is (Player_A, Player_B);

   type File_Type is (A, B, C, D, E, F, G, H);
   type Rank_Type is new Positive range 1 .. 8;
   type Color_Type is (White, Black);
   type Kind_Type is (King, Queen, Bishop, Knight, Rook, Pawn);

   type Piece_Type is record
      Color : Color_Type;
      Kind  : Kind_Type;
   end record;

   type Square_Type is private;
   type Position_Type is private;

   type Square_Ref is record
      Is_Occupied : Boolean := False;
      Piece       : Piece_Type;
   end record;

   type Move_Type is record
      Source: Square_Type;
      Target: Square_Type;
   end record;

   function To_Square (File : File_Type; Rank : Rank_Type) return Square_Type;

   function Get_File (Square : Square_Type) return File_Type;
   function Get_Rank (Square : Square_Type) return Rank_Type;

   function BLK (Kind : Kind_Type) return Piece_Type;
   function WHT (Kind : Kind_Type) return Piece_Type;

   function Hash_Piece (Piece: Piece_Type) return Ada.Containers.Hash_Type;
   function Equal_Pieces (Lhs: Piece_Type; Rhs: Piece_Type) return Boolean;

   -- function Start_Position return Position_Type;
   -- function Is_Empty (Position: Position_Type; S: Square_Type) return Boolean;
   -- function Get_Square_Ref (Position: Position_Type; S: Square_Type) return Square_Ref;

   -- procedure Set_Piece (Position:  Position_Type; Square: Square_Type; Piece: Piece_Type);
   -- procedure Clear (Position: Position_Type; Square: Square_Type);

private

   type Square_Type is record
      File : File_Type;
      Rank : Rank_Type;
   end record;

   type Square_Index is new Integer range 0 .. 63;

   type Board_Type is array (Square_Index) of Square_Ref;

   -- function Square_To_Index (Square: Square_Type) return Square_Index;

   type Position_Type is record
      Board        : Board_Type;
      Side_To_Move : Player_Type;
   end record;
end Chess;
