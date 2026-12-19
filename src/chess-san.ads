------------------------------------------------------------------------------
-- Standard Algebraic Notation (SAN) for chess moves.
-- Ported from Haskell Chess/SAN.hs.
--
-- Converts moves to SAN strings (e.g. "e4", "Nbd7+", "O-O-O+#", "exd8=Q")
-- and squares to algebraic names (e.g. "e4", "a1").
------------------------------------------------------------------------------

with Chess;
with Chess.Engine;

package Chess.SAN
   with SPARK_Mode => On
is
   use Chess.Engine;

   -- Convert a square to its algebraic name (e.g. "e4", "a1").
   -- Returns a 2-character string.
   function Square_To_String (Sq : Square_Type) return String;

   -- Convert a move to SAN. Takes the position BEFORE the move.
   -- Returns a fixed-size string (max ~8 chars, e.g. "O-O-O+#", "Nbd7+", "exd5").
   -- Buffer should be at least 8 characters; unused trailing chars are spaces.
   procedure Move_To_SAN
     (Pos    : Position_Type;
      M      : Move_Type;
      Result : out String);

end Chess.SAN;
