------------------------------------------------------------------------------
-- UCI (Universal Chess Interface) protocol mode.
-- Ported from Haskell app/Chess/UCI.hs.
--
-- Runs the engine as a UCI server on stdin/stdout so external chess
-- GUIs (cutechess, Arena, BanksiaGUI) can drive it. Pass --uci on the
-- command line to activate this mode instead of the default behavior.
--
-- Supported commands: uci, isready, ucinewgame,
-- position (startpos | fen ...) [moves ...],
-- go (depth N | movetime N | infinite | wtime/btime ...), stop, quit.
-- Unknown commands (e.g. setoption) are ignored.
--
-- Unlike the Haskell original (which searches on a worker thread), the
-- Ada port searches synchronously: a go command blocks until bestmove
-- is printed. isready is therefore not answered during a search, which
-- is acceptable for a simple implementation. The transposition table
-- is kept across go commands within a game; only ucinewgame clears it.
------------------------------------------------------------------------------

with Chess;
with Chess.Engine;

package Chess.UCI
   with SPARK_Mode => Off  -- Uses text I/O, not SPARK-compatible
is
   use Chess.Engine;

   -- Render a move in UCI long algebraic notation (e.g. "e2e4", "e7e8q").
   -- Result must be at least 5 characters; unused characters are set to
   -- spaces and Len gives the actual length (4 or 5).
   procedure Move_To_UCI (M : Move_Type; Result : out String; Len : out Natural);

   -- Parse a move in UCI notation (e.g. "e2e4", "e7e8q").
   procedure UCI_To_Move
     (S       : String;
      M       : out Move_Type;
      Success : out Boolean);

   -- Run the UCI protocol loop on stdin/stdout until "quit" or EOF.
   -- This procedure does blocking I/O and is the main entry point for
   -- UCI mode.
   procedure Run_UCI;

end Chess.UCI;
