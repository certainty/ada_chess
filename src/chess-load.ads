------------------------------------------------------------------------------
-- Loading a playable position from a PGN file.
-- Ported from Haskell Chess/Load.hs.
--
-- Replay_To_Ply replays a parsed game from the start position up to a
-- requested ply (or the final position) and returns the position
-- together with the SAN move history. Load_PGN_Position is the file
-- I/O wrapper that reads and parses the file first.
------------------------------------------------------------------------------

with Chess;
with Chess.Engine;
with Chess.PGN;
with Chess.SAN;

package Chess.Load
   with SPARK_Mode => On
is
   use Chess.Engine;

   Max_Label_Len : constant := 128;

   -- A position loaded from a PGN game, ready to play from.
   type Loaded_Position is record
      Pos          : Position_Type;
      Move_History : Chess.PGN.SAN_Array;
      History_Len  : Natural;
      Ply          : Natural;
      Game_Label   : String (1 .. Max_Label_Len);
      Label_Len    : Natural;
      Valid        : Boolean;
   end record;

   -- Human-readable label for a parsed game: the Event header when
   -- present, otherwise "White vs Black" when both player headers are
   -- present, otherwise a generic fallback.
   procedure Game_Label
     (Game      : Chess.PGN.PGN_Game;
      Label     : out String;
      Label_Len : out Natural);

   -- Replay a parsed game from Start_Position up to the requested ply.
   -- Target_Ply = 0 means the start position; Target_Ply >= Move_Count
   -- means the final position. Returns False on unresolvable SAN.
   procedure Replay_To_Ply
     (Game       : Chess.PGN.PGN_Game;
      Target_Ply : Natural;
      Result     : out Loaded_Position;
      Success    : out Boolean);

end Chess.Load;
