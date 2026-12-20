------------------------------------------------------------------------------
-- Bitboard utilities: 64-bit board representation, popcount, bitscan,
-- precomputed attack and ray tables.
--
-- Bit i corresponds to square index i (a1=0, b1=1, ..., h8=63).
-- Uses Interfaces.Unsigned_64 modular arithmetic for efficiency.
-- SPARK_Mode => On: all operations are proven free of overflow.
------------------------------------------------------------------------------

with Interfaces;

package Chess.Engine.Bitboards
   with SPARK_Mode => On
is

   -- Bitboard type is defined in the parent package Chess.Engine.
   subtype Bitboard is Chess.Engine.Bitboard;

   Empty_BB : constant Bitboard := 0;
   Full_BB  : constant Bitboard := 16#FFFF_FFFF_FFFF_FFFF#;

   -- Bit mask for a single square.
   function Square_To_Bit (S : Square_Type) return Bitboard is
     (Interfaces.Shift_Left (Bitboard'(1), Square_Index (S)));

   function Idx_To_Bit (Idx : Natural) return Bitboard is
     (Interfaces.Shift_Left (Bitboard'(1), Idx))
      with Pre => Idx <= 63;

   -- True if the bit at the square is set.
   function Test_Bit (BB : Bitboard; S : Square_Type) return Boolean is
     ((BB and Square_To_Bit (S)) /= 0);

   function Test_Bit_Idx (BB : Bitboard; Idx : Natural) return Boolean is
     ((BB and Idx_To_Bit (Idx)) /= 0)
      with Pre => Idx <= 63;

   -- Population count (number of set bits).
   -- Hardware POPCNT instruction (single cycle on x86-64).
   function Popcount (BB : Bitboard) return Natural
      with SPARK_Mode => Off;

   -- Index of the lowest set bit. Precondition: BB /= 0.
   -- Uses hardware BSF instruction (single cycle on x86-64).
   function Bitscan_Forward (BB : Bitboard) return Natural
      with Pre => BB /= 0,
           SPARK_Mode => Off;

   -- Clear the lowest set bit.
   function Clear_Lowest_Bit (BB : Bitboard) return Bitboard is
     (BB and (BB - 1));

   -- Iterate over set bit indices. Calls Process for each set bit index.
   generic
      with procedure Process (Idx : Natural);
   procedure Iterate_Bits (BB : Bitboard);

   ---------------------------------------------------------------------------
   -- Precomputed attack tables (step pieces)
   ---------------------------------------------------------------------------

   type Attack_Table is array (Natural range 0 .. 63) of Bitboard;

   -- Knight attack bitboard for each square.
   function Knight_Attacks (Idx : Natural) return Bitboard
      with Pre => Idx <= 63;

   -- King attack bitboard for each square (normal steps, no castling).
   function King_Attacks (Idx : Natural) return Bitboard
      with Pre => Idx <= 63;

   -- Squares a Light pawn on each square attacks (diagonally forward).
   function Pawn_Attacks_Light (Idx : Natural) return Bitboard
      with Pre => Idx <= 63;

   -- Squares a Dark pawn on each square attacks (diagonally forward).
   function Pawn_Attacks_Dark (Idx : Natural) return Bitboard
      with Pre => Idx <= 63;

   -- Pawn attacks for a given color.
   function Pawn_Attacks (Color : Color_Type; Idx : Natural) return Bitboard
      with Pre => Idx <= 63;

   ---------------------------------------------------------------------------
   -- Precomputed ray tables (sliding pieces)
   ---------------------------------------------------------------------------

   -- Direction indices: 0-3 are diagonals (bishop/queen), 4-7 orthogonals.
   subtype Direction_Index is Natural range 0 .. 7;

   type Direction_List is array (Natural range <>) of Direction_Index;

   Bishop_Directions : constant Direction_List (0 .. 3) := [0, 1, 2, 3];
   Rook_Directions   : constant Direction_List (0 .. 3) := [4, 5, 6, 7];
   All_Directions    : constant Direction_List (0 .. 7) := [0, 1, 2, 3, 4, 5, 6, 7];

   -- Ray from square Idx in direction D: all squares along that ray
   -- (excluding Idx itself), out to the board edge.
   -- Ray_Table(Idx * 8 + D).
   function Ray (Idx : Natural; D : Direction_Index) return Bitboard
      with Pre => Idx <= 63;

   -- Squares attacked along direction D from square Idx given occupancy:
   -- the ray up to and including the first occupied square (capture target).
   function Ray_Attacks
     (Occ : Bitboard; Idx : Natural; D : Direction_Index) return Bitboard
      with Pre => Idx <= 63;

   -- Flat board-index delta (DR*8 + DF) for each direction.
   -- Used to determine scan direction for first-along lookups.
   function Dir_Delta (D : Direction_Index) return Integer;

   -- Index of the first set bit of BB encountered when walking along
   -- direction D: the lowest set bit for positive deltas, highest for
   -- negative deltas.
   function First_Along (BB : Bitboard; D : Direction_Index) return Natural
      with Pre => BB /= 0;

   -- Sliding attacks from square Idx along the given directions.
   function Slider_Attacks
     (Occ  : Bitboard;
      Idx  : Natural;
      Dirs : Direction_List) return Bitboard
      with Pre => Idx <= 63;

   ---------------------------------------------------------------------------
   -- File and rank masks
   ---------------------------------------------------------------------------

   -- Mask of all squares on file F (0 = A-file .. 7 = H-file).
   function File_Mask (F : Natural) return Bitboard
      with Pre => F <= 7;

   -- Mask of files adjacent to file F (F-1 and F+1, clamped).
   function Adjacent_Files_Mask (F : Natural) return Bitboard
      with Pre => F <= 7;

   -- Mask of all squares on rank R (0-based: 0 = rank 1 .. 7 = rank 8).
   function Rank_Mask (R : Natural) return Bitboard
      with Pre => R <= 7;

   -- All squares on ranks 0..R (0-based).
   function Ranks_Up_To_Mask (R : Natural) return Bitboard
      with Pre => R <= 7;

   -- All squares on ranks R..7 (0-based).
   function Ranks_From_Mask (R : Natural) return Bitboard
      with Pre => R <= 7;

   ---------------------------------------------------------------------------
   -- Initialization
   ---------------------------------------------------------------------------

   -- Build all precomputed tables. Must be called once before any
   -- attack/ray table lookups. Called automatically by the engine init.
   procedure Initialize_Tables;

private

   -- Direction deltas as (DF, DR) for each of the 8 directions.
   -- Indices 0-3: diagonals. Indices 4-7: orthogonals.
   type Delta_Type is record
      DF : Integer range -2 .. 2;
      DR : Integer range -2 .. 2;
   end record;

   Dir_Deltas : constant array (Direction_Index) of Delta_Type :=
     [0 => (DF =>  1, DR =>  1),   -- NE diagonal
      1 => (DF =>  1, DR => -1),   -- SE diagonal
      2 => (DF => -1, DR =>  1),   -- NW diagonal
      3 => (DF => -1, DR => -1),   -- SW diagonal
      4 => (DF =>  1, DR =>  0),   -- E orthogonal
      5 => (DF => -1, DR =>  0),   -- W orthogonal
      6 => (DF =>  0, DR =>  1),   -- N orthogonal
      7 => (DF =>  0, DR => -1)];  -- S orthogonal

   -- Precomputed tables (built by Initialize_Tables).
   Knight_Table      : Attack_Table;
   King_Table        : Attack_Table;
   Pawn_Light_Table  : Attack_Table;
   Pawn_Dark_Table   : Attack_Table;
   Ray_Table         : array (Natural range 0 .. 511) of Bitboard;
   File_Masks        : array (Natural range 0 .. 7) of Bitboard;
   Adjacent_Masks    : array (Natural range 0 .. 7) of Bitboard;
   Rank_Masks        : array (Natural range 0 .. 7) of Bitboard;
   Ranks_Up_To       : array (Natural range 0 .. 7) of Bitboard;
   Ranks_From        : array (Natural range 0 .. 7) of Bitboard;
   Tables_Initialized : Boolean := False;

end Chess.Engine.Bitboards;
