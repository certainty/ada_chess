------------------------------------------------------------------------------
-- Headless self-play benchmark.
--
-- Plays N games between the internal engine and a UCI opponent (e.g.
-- Stockfish at a fixed Elo), alternating colors each game. Reports
-- win/draw/loss statistics and a score percentage.
--
-- Used to measure strength changes objectively instead of relying on
-- single-game anecdotes (which are unreliable with randomized book
-- openings).
--
-- Usage:
--   ada_chess --benchmark 20 --bench-depth 5 --bench-time 1000 \
--             --bench-opponent /usr/bin/stockfish --bench-elo 2000
------------------------------------------------------------------------------

package Chess.Benchmark is

   type Benchmark_Result is record
      Wins   : Natural := 0;  -- internal engine wins
      Losses : Natural := 0;  -- opponent wins
      Draws  : Natural := 0;
   end record;

   -- Run a benchmark match. Games are played with alternating colors
   -- (game 1: internal engine is Light, game 2: Dark, etc.).
   --
   -- Games:       number of games to play
   -- Depth:       max search depth for the internal engine
   -- Time_MS:     time budget per move for the internal engine
   -- Book_Path:   Polyglot book for the internal engine ("" = no book)
   -- Book_Random: weighted-random book selection
   -- Opp_Path:    UCI engine binary path ("" = self-play, both sides
   --              use the internal engine)
   -- Opp_Elo:     UCI_Elo cap for the opponent (0 = full strength)
   -- Opp_Depth:   depth limit passed to the opponent's "go" command
   -- Opp_Time_MS: time limit passed to the opponent's "go" command
   -- Result:      win/draw/loss counts from the internal engine's
   --              perspective
   procedure Run
     (Games       : Positive;
      Depth       : Positive;
      Time_MS     : Positive;
      Book_Path   : String := "";
      Book_Random : Boolean := True;
      Opp_Path    : String := "";
      Opp_Elo     : Natural := 0;
      Opp_Depth   : Natural := 10;
      Opp_Time_MS : Natural := 1000;
      Threads     : Positive := 1;
      Result      : out Benchmark_Result);

   -- Print a result summary to stdout.
   procedure Print_Result
     (Res       : Benchmark_Result;
      Games     : Positive;
      Opp_Name  : String := "opponent");

end Chess.Benchmark;
