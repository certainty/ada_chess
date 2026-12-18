with Ada.Containers.Hashed_Maps;

package Chess is
   type Player_Type is (Player_A, Player_B);

   type File_Type is (A, B, C, D, E, F, G, H);
   type Rank_Type is new Positive range 1 .. 8;
   type Color_Type is (Light, Dark);
   type Kind_Type is (King, Queen, Bishop, Knight, Rook, Pawn);
   type Board_Index is range 0 .. 7;

   type Piece_Type is record
      Color : Color_Type;
      Kind  : Kind_Type;
   end record;

   type Square_Type is record
      File : File_Type;
      Rank : Rank_Type;
   end record;

   type Position_Type is private;

   type Square_Ref (Is_Occupied : Boolean := False) is record
      case Is_Occupied is
         when True =>
            Piece : Piece_Type;

         when False =>
            null;
      end case;
   end record;

   type Move_Type is record
      Source : Square_Type;
      Target : Square_Type;
   end record;

   function To_Square (File : File_Type; Rank : Rank_Type) return Square_Type;
   function Square_Color (Square : Square_Type) return Color_Type;

   -- FIXME: change to LHT, DRK
   function BLK (Kind : Kind_Type) return Piece_Type;
   function WHT (Kind : Kind_Type) return Piece_Type;

   function Hash_Piece (Piece : Piece_Type) return Ada.Containers.Hash_Type;
   function Equal_Pieces (Lhs : Piece_Type; Rhs : Piece_Type) return Boolean;
   function Flip_Color (C : Color_Type) return Color_Type;

   function File_Index (File : File_Type) return Board_Index;
   function Rank_Index (Rank : Rank_Type) return Board_Index;

   function Start_Position return Position_Type;
   function Is_Empty
     (Position : Position_Type; Square : Square_Type) return Boolean;
   function Is_Occupied
     (Position : Position_Type; Square : Square_Type) return Boolean;
   function Get_Square_Ref
     (Position : Position_Type; Square : Square_Type) return Square_Ref;
   procedure Set_Piece
     (Position : in out Position_Type;
      Square   : Square_Type;
      Piece    : Piece_Type);
   procedure Clear (Position : in out Position_Type; Square : Square_Type);

private

   type Square_Index is new Integer range 0 .. 63;
   type Board_Type is array (Square_Index) of Square_Ref;

   function Square_To_Square_Index (S : Square_Type) return Square_Index;

   type Position_Type is record
      Board        : Board_Type;
      Side_To_Move : Player_Type;
   end record;
end Chess;
