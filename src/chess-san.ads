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

   -- Maximum SAN string length (e.g. "O-O-O+#" = 7, "Raxd1+" = 6).
   Max_SAN_Len : constant := 8;

   -- Resolve a SAN string to a legal move in the given position.
   -- Primary strategy: exact match against Move_To_SAN rendering of each
   -- legal move. Lenient fallback handles underpromotions (=R, =B, =N)
   -- and en passant captures.
   procedure SAN_To_Move
     (Pos     : Position_Type;
      SAN     : String;
      M       : out Move_Type;
      Success : out Boolean);

end Chess.SAN;
