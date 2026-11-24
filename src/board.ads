package Board is
   subtype File_Type is Character range 'a' .. 'h';
   subtype Rank_Type is Character range '1' .. '8';

   type Piece_Type is (None, Pawn, Knight, Bishop, Rook, Queen, King);
   type Color_Type is (Black, White);

   type Piece is record
      Kind : Piece_Type;
      Color : Color_Type;
   end record;

   --  A board view is a simplified canonical representation of the board in the current position.
   --  It's not used for move generation or any other operation. It's purpose is to provide a convenient,
   --  simple to use representation that can be rendered.
   type View_Squares is array (File_Type, Rank_Type) of Piece;
   type View is record
      Squares : View_Squares;
   end record;

   procedure Print(V: View);
end Board;
