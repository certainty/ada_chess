package Board is
   subtype File_Type is Character range 'a' .. 'h';
   subtype Rank_Type is Character range '1' .. '8';

   type Piece_Type is (None, Pawn, Knight, Bishop, Rook, Queen, King);
   type Color_Type is (Black, White);
private

end Board;
