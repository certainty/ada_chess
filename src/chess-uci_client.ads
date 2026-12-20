------------------------------------------------------------------------------
-- UCI protocol client: drive an external chess engine (e.g. Stockfish)
-- as a subprocess. Used by the GUI to offer strong engine opponents.
--
-- The client spawns the engine binary, performs the UCI handshake
-- (uci -> uciok, isready -> readyok), and then for each move sends
-- "position fen ..." followed by "go" and parses the "bestmove" reply.
--
-- All I/O is blocking; call from a background task so the UI stays
-- responsive. The client is not task-safe: only one task may use a
-- given Client_Type at a time.
------------------------------------------------------------------------------

with Chess.Engine;
with GNAT.Expect;

package Chess.UCI_Client is

   use Chess.Engine;

   type Client_Type is limited private;

   -- Spawn the engine at Engine_Path and perform the UCI handshake.
   -- If Elo is greater than 0, the engine's strength is capped by
   -- sending "setoption name UCI_LimitStrength value true" and
   -- "setoption name UCI_Elo value N" after the handshake (supported
   -- by Stockfish and most modern engines; ignored by engines that
   -- do not implement these options).  Elo = 0 leaves the engine at
   -- full strength.
   -- On success Success is True and the client is ready for
   -- Get_Best_Move. On failure Success is False (the engine binary
   -- was not found, did not respond, or spoke an unexpected protocol).
   procedure Initialize
     (C           : in out Client_Type;
      Engine_Path : String;
      Elo         : Natural := 0;
      Success     : out Boolean);

   -- Tell the engine a new game is starting (sends ucinewgame +
   -- isready). Call this when the board is reset. Safe to call even
   -- if the client was never initialized (no-op).
   procedure New_Game (C : in out Client_Type);

   -- Ask the engine for the best move in the given position.
   -- Depth and Time_MS are passed to "go" as "depth N movetime M".
   -- On success Success is True and M holds the engine's choice.
   -- On failure (timeout, engine died, unparseable reply) Success
   -- is False.
   procedure Get_Best_Move
     (C        : in out Client_Type;
      Pos      : Position_Type;
      Depth    : Natural;
      Time_MS  : Natural;
      M        : out Move_Type;
      Success  : out Boolean);

   -- Send "quit" and close the pipes. Safe to call on an
   -- uninitialized client (no-op).
   procedure Shutdown (C : in out Client_Type);

   -- Whether the engine binary exists and is executable.
   function Is_Available (Engine_Path : String) return Boolean;

private

   type Client_Type is limited record
      Descriptor : GNAT.Expect.Process_Descriptor;
      Spawned    : Boolean := False;
   end record;

end Chess.UCI_Client;
