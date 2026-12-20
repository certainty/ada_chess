------------------------------------------------------------------------------
-- Forsyth-Edwards Notation (FEN) parsing.
-- Ported from Haskell Chess/FEN.hs.
--
-- Parses the six FEN fields (piece placement, side to move, castling
-- rights, en passant target, halfmove clock, fullmove number) into an
-- engine Position. The halfmove clock is tracked (it drives the
-- fifty-move rule); the fullmove number is accepted but ignored.
-- Fields 5 and 6 may be omitted entirely, in which case the halfmove
-- clock defaults to 0. The repetition history cannot be represented in
-- FEN, so a parsed position starts with an empty history.
--
-- The en passant target is taken unconditionally, exactly as recorded
-- in the string.
------------------------------------------------------------------------------

with Chess.Engine;

package Chess.FEN
   with SPARK_Mode => Off  -- Position_To_FEN returns unconstrained String
is
   use Chess.Engine;

   -- Parse a FEN string into a Position.
   --
   -- On success Success is True and Pos holds the parsed position.
   -- On failure Success is False, Pos holds an empty position and
   -- Last_Error describes the first problem found: wrong field count,
   -- malformed piece placement, invalid side to move, castling rights,
   -- en passant square or halfmove clock, or a board without exactly
   -- one king per side.
   procedure Parse
     (Input   : String;
      Pos     : out Position_Type;
      Success : out Boolean);

   -- Message from the last failed Parse; empty after a success.
   function Last_Error return String;

   -- Render a Position as a FEN string. The fullmove number is not
   -- tracked by Position_Type and is always emitted as 1. The
   -- repetition history cannot be represented in FEN and is omitted.
   function Position_To_FEN (Pos : Position_Type) return String;

end Chess.FEN;
