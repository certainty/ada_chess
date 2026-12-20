------------------------------------------------------------------------------
-- Search engine: transposition table, quiescence search, negamax with
-- alpha-beta pruning, root search, and principal variation extraction.
-- Ported from Haskell Chess.Engine (TT, quiesce, negamaxTT, bestMove,
-- rootSearch, extractPV).
--
-- The Haskell TT uses a persistent Data.Map; here it is a fixed-size,
-- direct-mapped table (index = key mod Max_TT_Entries) with no heap
-- allocation. Collisions simply overwrite the previous occupant, with
-- depth-preferred replacement when the same key is stored again.
------------------------------------------------------------------------------

with Interfaces;
with Ada.Unchecked_Deallocation;

package Chess.Engine.Search
   with SPARK_Mode => On
is
   type TT_Flag is (TT_Exact, TT_Lower_Bound, TT_Upper_Bound);

   type TT_Entry is record
      Key       : Interfaces.Unsigned_64;
      Depth     : Natural;
      Score     : Integer;
      Flag      : TT_Flag;
      Best_Move : Move_Type;
      Has_Move  : Boolean;
   end record;

   -- Fixed-size transposition table (no heap). Direct-mapped by hash.
   Max_TT_Entries : constant := 2 ** 18;  -- 256K entries (~8 MB each)

   -- Maximum search ply for killer move storage.
   Max_Ply : constant := 128;

   type TT_Entry_Array is array (Natural range 0 .. Max_TT_Entries - 1) of TT_Entry;

   -- Valid bitmask: which slots have been written
   type TT_Valid_Array is array (Natural range 0 .. Max_TT_Entries - 1) of Boolean;

   -- Two killer moves per ply: quiet moves that caused beta cutoffs.
   type Killer_Array is
     array (Natural range 0 .. Max_Ply - 1, Natural range 1 .. 2) of Move_Type;

   -- History heuristic: 64x64 table indexed by (from-square, to-square).
   -- Incremented when a quiet move causes a beta cutoff.
   type History_Array is
     array (Natural range 0 .. 63, Natural range 0 .. 63) of Natural;

   type TT_Type is record
      Entries : TT_Entry_Array;
      Valid   : TT_Valid_Array;
      Killers : Killer_Array;
      History : History_Array;
   end record;

   type TT_Access_Type is access TT_Type;
   procedure Free_TT is new Ada.Unchecked_Deallocation
     (TT_Type, TT_Access_Type);

   procedure Init_TT (TT : out TT_Type);

   procedure TT_Probe
     (TT      : TT_Type;
      Key     : Interfaces.Unsigned_64;
      E       : out TT_Entry;
      Found   : out Boolean);

   procedure TT_Store (TT : in out TT_Type; E : TT_Entry);

   -- Quiescence search: resolve tactical positions at leaf nodes.
   function Quiesce
     (TT      : TT_Type;
      Pos     : Position_Type;
      QDepth  : Natural;
      Alpha   : Integer;
      Beta    : Integer) return Integer;

   -- Negamax with alpha-beta pruning and transposition table.
   -- Ply is the distance from the root (0 at root), used for killer moves.
   procedure Negamax
     (TT      : in out TT_Type;
      Pos     : Position_Type;
      Ply     : Natural;
      Depth   : Natural;
      Alpha   : Integer;
      Beta    : Integer;
      Score   : out Integer);

   -- Find the best move at the given depth. Returns False if no legal moves.
   -- Score is the root evaluation in centipawns from the perspective of
   -- the side to move (positive means the side to move is ahead); mate
   -- scores are near +/- Mate_Score. Score is 0 when no move exists.
   procedure Best_Move
     (TT      : in out TT_Type;
      Pos     : Position_Type;
      Depth   : Natural;
      M       : out Move_Type;
      Success : out Boolean;
      Score   : out Integer);

   -- Iterative deepening with a time budget. Searches depth 1, 2, 3...
   -- up to Max_Depth, stopping when the time budget (in milliseconds)
   -- is exhausted. Returns the best move from the last fully completed
   -- depth. Depth_Reached reports the deepest completed iteration and
   -- Score its root evaluation (centipawns, side-to-move perspective).
   -- Uses Ada.Real_Time internally; not SPARK-proven.
   procedure Best_Move_Iterative
     (TT            : in out TT_Type;
      Pos           : Position_Type;
      Max_Depth     : Natural;
      Budget_MS     : Natural;
      M             : out Move_Type;
      Success       : out Boolean;
      Depth_Reached : out Natural;
      Score         : out Integer)
     with SPARK_Mode => Off;

   -- Parallel root search: splits root moves among Num_Threads tasks,
   -- each searching its subset independently with its own TT. Returns
   -- the best move found across all threads. With Num_Threads = 1,
   -- equivalent to Best_Move_Iterative.
   --
   -- Root moves are ordered best-first before splitting, so lower-
   -- indexed threads get the most promising moves. Each thread runs
   -- iterative deepening on its subset with full alpha-beta internally.
   -- No state is shared between threads (each has its own TT).
   procedure Best_Move_Parallel
     (Pos           : Position_Type;
      Max_Depth     : Natural;
      Budget_MS     : Natural;
      Num_Threads   : Positive;
      M             : out Move_Type;
      Success       : out Boolean;
      Depth_Reached : out Natural;
      Score         : out Integer)
     with SPARK_Mode => Off;

   -- Extract the principal variation from the TT.
   -- Max_PV_Len is the maximum number of moves to extract.
   procedure Extract_PV
     (TT         : TT_Type;
      Pos        : Position_Type;
      Max_Len    : Natural;
      PV         : out Move_Array;
      PV_Len     : out Natural);

   Mate_Score : constant Integer := 100_000;
   Max_Q_Depth : constant Natural := 4;

end Chess.Engine.Search;
