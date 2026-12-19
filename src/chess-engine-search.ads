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
with Chess;
with Chess.Engine;

package Chess.Engine.Search
   with SPARK_Mode => On
is
   use type Interfaces.Unsigned_64;
   use Chess.Engine;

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
   Max_TT_Entries : constant := 2 ** 16;  -- 65536 entries

   type TT_Entry_Array is array (Natural range 0 .. Max_TT_Entries - 1) of TT_Entry;

   -- Valid bitmask: which slots have been written
   type TT_Valid_Array is array (Natural range 0 .. Max_TT_Entries - 1) of Boolean;

   type TT_Type is record
      Entries : TT_Entry_Array;
      Valid   : TT_Valid_Array;
   end record;

   procedure Init_TT (TT : out TT_Type);

   procedure TT_Probe
     (TT      : TT_Type;
      Key     : Interfaces.Unsigned_64;
      E       : out TT_Entry;
      Found   : out Boolean);

   procedure TT_Store (TT : in out TT_Type; E : TT_Entry);

   -- Quiescence search: resolve tactical positions at leaf nodes.
   function Quiesce
     (Pos     : Position_Type;
      QDepth  : Natural;
      Alpha   : Integer;
      Beta    : Integer) return Integer;

   -- Negamax with alpha-beta pruning and transposition table.
   procedure Negamax
     (TT      : in out TT_Type;
      Pos     : Position_Type;
      Depth   : Natural;
      Alpha   : Integer;
      Beta    : Integer;
      Score   : out Integer);

   -- Find the best move at the given depth. Returns False if no legal moves.
   procedure Best_Move
     (TT      : in out TT_Type;
      Pos     : Position_Type;
      Depth   : Natural;
      M       : out Move_Type;
      Success : out Boolean);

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
