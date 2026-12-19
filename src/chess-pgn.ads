------------------------------------------------------------------------------
-- PGN (Portable Game Notation) parsing and replay.
-- Ported from Haskell Chess/PGN.hs.
--
-- Parses a single game into its header tags, the SAN move strings of
-- the main line, and the game result. Comments ({ ... } and ;...),
-- NAGs ($1, ...) and recursive annotation variations are skipped.
-- SAN_To_Move resolves a SAN string against the legal moves of a
-- position and Replay_PGN replays a whole game from the start
-- position.
--
-- Fixed-size buffers only (no heap allocation), SPARK_Mode => On.
------------------------------------------------------------------------------

with Chess;
with Chess.Engine;

package Chess.PGN
   with SPARK_Mode => On
is
   use Chess.Engine;

   -- Maximum sizes for fixed buffers (no heap allocation).
   Max_Headers    : constant := 20;
   Max_Header_Len : constant := 64;
   Max_Moves      : constant := 512;
   Max_SAN_Len    : constant := 8;
   Max_Result_Len : constant := 8;

   type Header_Entry is record
      Name  : String (1 .. Max_Header_Len);
      Value : String (1 .. Max_Header_Len);
      Name_Len  : Natural;
      Value_Len : Natural;
   end record;

   type Header_Array is array (Natural range 1 .. Max_Headers) of Header_Entry;

   type SAN_Array is array (Natural range 1 .. Max_Moves) of String (1 .. Max_SAN_Len);

   -- A parsed PGN game.
   type PGN_Game is record
      Headers      : Header_Array;
      Header_Count : Natural;
      Moves        : SAN_Array;
      Move_Count   : Natural;
      Result       : String (1 .. Max_Result_Len);
      Result_Len   : Natural;
      Valid        : Boolean;
   end record;

   -- Parse a PGN string. Returns True on success.
   procedure Parse_PGN
     (Input   : String;
      Game    : out PGN_Game;
      Success : out Boolean);

   -- Resolve a SAN string to a legal move in the given position.
   -- Returns False if the SAN cannot be resolved.
   procedure SAN_To_Move
     (Pos     : Position_Type;
      SAN     : String;
      M       : out Move_Type;
      Success : out Boolean);

   -- Replay a parsed game from the start position.
   -- Returns the final position. Returns False if any move cannot be resolved.
   procedure Replay_PGN
     (Game    : PGN_Game;
      Pos     : out Position_Type;
      Success : out Boolean);

end Chess.PGN;
