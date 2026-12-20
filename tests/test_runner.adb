------------------------------------------------------------------------------
-- AUnit test runner for the Ada chess engine.
------------------------------------------------------------------------------

with AUnit.Run;
with AUnit.Reporter.Text;
with AUnit.Test_Suites;  use AUnit.Test_Suites;
with AUnit.Test_Caller;
with Chess_Tests;

procedure Test_Runner is

   package Caller is new AUnit.Test_Caller (Chess_Tests.Test);

   function Suite return Access_Test_Suite is
      Ret : constant Access_Test_Suite := new Test_Suite;
   begin
      Ret.Add_Test (Caller.Create ("Square_Color", Chess_Tests.Test_Square_Color'Access));
      Ret.Add_Test (Caller.Create ("Flip_Color", Chess_Tests.Test_Flip_Color'Access));
      Ret.Add_Test (Caller.Create ("Square_Index", Chess_Tests.Test_Square_Index'Access));
      Ret.Add_Test (Caller.Create ("Char_Piece", Chess_Tests.Test_Char_Piece'Access));
      Ret.Add_Test (Caller.Create ("Perft_Startpos", Chess_Tests.Test_Perft_Startpos'Access));
      Ret.Add_Test (Caller.Create ("Perft_Kiwipete", Chess_Tests.Test_Perft_Kiwipete'Access));
      Ret.Add_Test (Caller.Create ("Perft_Pos3", Chess_Tests.Test_Perft_Pos3'Access));
      Ret.Add_Test (Caller.Create ("Perft_Pos4", Chess_Tests.Test_Perft_Pos4'Access));
      Ret.Add_Test (Caller.Create ("FEN_Parse", Chess_Tests.Test_FEN_Parse'Access));
      Ret.Add_Test (Caller.Create ("FEN_Roundtrip", Chess_Tests.Test_FEN_Roundtrip'Access));
      Ret.Add_Test (Caller.Create ("SAN", Chess_Tests.Test_SAN'Access));
      Ret.Add_Test (Caller.Create ("Eval", Chess_Tests.Test_Eval'Access));
      Ret.Add_Test (Caller.Create ("Zobrist", Chess_Tests.Test_Zobrist'Access));
      Ret.Add_Test (Caller.Create ("Search", Chess_Tests.Test_Search'Access));
      Ret.Add_Test (Caller.Create ("Draws", Chess_Tests.Test_Draws'Access));
      Ret.Add_Test (Caller.Create ("PGN", Chess_Tests.Test_PGN'Access));
      Ret.Add_Test (Caller.Create ("Polyglot", Chess_Tests.Test_Polyglot'Access));
      return Ret;
   end Suite;

   procedure Runner is new AUnit.Run.Test_Runner (Suite);
   Reporter : AUnit.Reporter.Text.Text_Reporter;

begin
   Runner (Reporter);
end Test_Runner;
