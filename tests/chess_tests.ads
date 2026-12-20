------------------------------------------------------------------------------
-- Chess engine test suite using AUnit.
-- Ports key tests from the Haskell test suite (test/*.hs) using hardcoded
-- expected values — no dependency on the Haskell implementation.
------------------------------------------------------------------------------

with AUnit;
with AUnit.Test_Fixtures;

package Chess_Tests is

   type Test is new AUnit.Test_Fixtures.Test_Fixture with null record;

   overriding procedure Set_Up (T : in out Test);

   procedure Test_Square_Color (T : in out Test);
   procedure Test_Flip_Color (T : in out Test);
   procedure Test_Square_Index (T : in out Test);
   procedure Test_Char_Piece (T : in out Test);
   procedure Test_Perft_Startpos (T : in out Test);
   procedure Test_Perft_Kiwipete (T : in out Test);
   procedure Test_Perft_Pos3 (T : in out Test);
   procedure Test_Perft_Pos4 (T : in out Test);
   procedure Test_FEN_Parse (T : in out Test);
   procedure Test_FEN_Roundtrip (T : in out Test);
   procedure Test_SAN (T : in out Test);
   procedure Test_Eval (T : in out Test);
   procedure Test_Zobrist (T : in out Test);
   procedure Test_Search (T : in out Test);
   procedure Test_Draws (T : in out Test);
   procedure Test_PGN (T : in out Test);
   procedure Test_Polyglot (T : in out Test);

end Chess_Tests;
