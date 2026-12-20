------------------------------------------------------------------------------
-- Chess engine core: bitboard position, move generation, apply_move, perft.
-- Ported from Haskell Chess.Engine, adapted for Ada with mutation.
--
-- The Position type uses bitboards (one Unsigned_64 per piece kind per
-- color) for efficient move generation. Apply_Move is a mutating procedure
-- (in out parameter) — callers copy the position first when they need
-- to preserve the original (e.g. in search).
------------------------------------------------------------------------------

with Interfaces;

package Chess.Engine
   with SPARK_Mode => On
is

   use type Interfaces.Unsigned_64;

   ---------------------------------------------------------------------------
   -- Bitboard type: 64-bit board representation.
   -- Bit i corresponds to square index i (a1=0, b1=1, ..., h8=63).
   ---------------------------------------------------------------------------

   subtype Bitboard is Interfaces.Unsigned_64;

   ---------------------------------------------------------------------------
   -- Bitboards for one color: one Unsigned_64 per piece kind.
   ---------------------------------------------------------------------------

   type Bitboards_Type is record
      Pawns   : Bitboard;
      Knights : Bitboard;
      Bishops : Bitboard;
      Rooks   : Bitboard;
      Queens  : Bitboard;
      King    : Bitboard;
   end record;

   Empty_Bitboards : constant Bitboards_Type :=
     (Pawns => 0, Knights => 0, Bishops => 0, Rooks => 0, Queens => 0, King => 0);

   -- Combine all piece bitboards of one color into a single occupancy mask.
   function All_Boards (B : Bitboards_Type) return Bitboard is
     (B.Pawns or B.Knights or B.Bishops or B.Rooks or B.Queens or B.King);

   ---------------------------------------------------------------------------
   -- Position: full game state (board only, no move history).
   -- Repetition detection is handled externally via Repetition_Tracker.
   ---------------------------------------------------------------------------

   type Position_Type is record
      Light            : Bitboards_Type;
      Dark             : Bitboards_Type;
      Side_To_Move     : Player_Type;
      Castling         : Castling_Rights_Type;
      En_Passant_Valid : Boolean;
      En_Passant_Target : Square_Type;
      Occupied         : Bitboard;
      Halfmove_Clock   : Natural;
   end record;

   ---------------------------------------------------------------------------
   -- Repetition tracker: maintains Zobrist key history for threefold
   -- repetition detection. Kept separate from Position_Type so that
   -- copying a position during search does not copy the history stack.
   ---------------------------------------------------------------------------

   Max_Repetition_History : constant := 1024;

   type Repetition_Key_Array is
     array (Natural range 0 .. Max_Repetition_History - 1)
     of Interfaces.Unsigned_64;

   type Repetition_Tracker is record
      Keys  : Repetition_Key_Array;
      Count : Natural range 0 .. Max_Repetition_History;
   end record;

   procedure Reset_Tracker (Tracker : out Repetition_Tracker);

   procedure Push_Key
     (Tracker : in out Repetition_Tracker;
      Key     : Interfaces.Unsigned_64);

   -- Returns True if the given key appears at least twice already
   -- in the tracker (i.e. the current position would be the third).
   function Is_Threefold
     (Tracker : Repetition_Tracker;
      Key     : Interfaces.Unsigned_64) return Boolean;

   ---------------------------------------------------------------------------
   -- Position construction and queries
   ---------------------------------------------------------------------------

   -- Standard chess starting position. Light (Player_A) moves first.
   function Start_Position return Position_Type;

   -- Empty position with given side to move (for FEN loading).
   function Empty_Position (Side : Player_Type) return Position_Type;

   -- Look up what piece is on a square. Returns False if empty.
   procedure Get_Square
     (Pos    : Position_Type;
      Sq     : Square_Type;
      Piece  : out Piece_Type;
      Found  : out Boolean);

   -- Set a piece on a square, replacing whatever was there.
   procedure Set_Piece
     (Pos   : in out Position_Type;
      Sq    : Square_Type;
      Piece : Piece_Type);

   -- Remove any piece from a square.
   procedure Clear_Square (Pos : in out Position_Type; Sq : Square_Type);

   function Is_Empty (Pos : Position_Type; Sq : Square_Type) return Boolean is
     ((Pos.Occupied and Bitboard'(Interfaces.Shift_Left (Interfaces.Unsigned_64'(1), Square_Index (Sq)))) = 0);

   function Is_Occupied (Pos : Position_Type; Sq : Square_Type) return Boolean is
     ((Pos.Occupied and Bitboard'(Interfaces.Shift_Left (Interfaces.Unsigned_64'(1), Square_Index (Sq)))) /= 0);

   -- Bitboards for a specific color.
   function Boards_For (Pos : Position_Type; Color : Color_Type) return Bitboards_Type is
     (case Color is when Light => Pos.Light, when Dark => Pos.Dark);

   -- All squares occupied by one color.
   function Color_BB (Pos : Position_Type; Color : Color_Type) return Bitboard is
     (All_Boards (Boards_For (Pos, Color)));

   ---------------------------------------------------------------------------
   -- King safety
   ---------------------------------------------------------------------------

   -- Find the square of the king for the given color.
   procedure Find_King_Square
     (Pos   : Position_Type;
      Color : Color_Type;
      Sq    : out Square_Type;
      Found : out Boolean);

   -- Check if a square is attacked by any piece of the given color.
   function Is_Square_Attacked
     (Pos      : Position_Type;
      Sq       : Square_Type;
      By_Color : Color_Type) return Boolean;

   -- Check if the king of the given color is in check.
   function Is_In_Check (Pos : Position_Type; Color : Color_Type) return Boolean;

   ---------------------------------------------------------------------------
   -- Move generation
   ---------------------------------------------------------------------------

   -- Maximum number of legal moves in any chess position is 218.
   Max_Moves : constant := 256;

   type Move_Array is array (Natural range 0 .. Max_Moves - 1) of Move_Type;

   -- All legal target squares for the piece at the given source square.
   -- Returns 0 targets if the square is empty or wrong side.
   procedure Legal_Moves_From
     (Pos     : Position_Type;
      From    : Square_Type;
      Targets : out Move_Array;
      Count   : out Natural);

   -- All legal moves in the current position for the side to move.
   procedure Legal_Moves
     (Pos   : Position_Type;
      Moves : out Move_Array;
      Count : out Natural);

   -- Check if a move is legal in the given position.
   function Is_Legal_Move (Pos : Position_Type; M : Move_Type) return Boolean;

   ---------------------------------------------------------------------------
   -- Move application (mutating)
   ---------------------------------------------------------------------------

   -- Apply a move to the position, modifying it in place.
   -- Handles castling, en passant, promotion, castling rights,
   -- halfmove clock, and repetition history.
   -- Assumes the move has already been validated as legal.
   procedure Apply_Move (Pos : in out Position_Type; M : Move_Type);

   ---------------------------------------------------------------------------
   -- Performance testing
   ---------------------------------------------------------------------------

   -- Count leaf nodes at the given depth. Used to validate move
   -- generation correctness against known values.
   function Perft (Pos : Position_Type; Depth : Natural) return Interfaces.Unsigned_64;

   ---------------------------------------------------------------------------
   -- Game end detection
   ---------------------------------------------------------------------------

   -- Determine the game result from the current position.
   -- Does not detect threefold repetition; callers should check
   -- Repetition_Tracker.Is_Threefold separately.
   function Game_Result (Pos : Position_Type) return Game_Result_Type;

   -- Whether checkmate is impossible from this position.
   function Insufficient_Material (Pos : Position_Type) return Boolean;

   ---------------------------------------------------------------------------
   -- Initialization
   ---------------------------------------------------------------------------

   -- Initialize bitboard tables. Must be called before any engine operation.
   procedure Initialize;

private

   -- Compute the target squares bitboard for a piece (pseudo-legal,
   -- before pin/check filtering).
   function Targets_BB
     (Pos   : Position_Type;
      From  : Square_Type;
      Color : Color_Type;
      Kind  : Kind_Type) return Bitboard;

   -- Castling target squares for the king, if castling is legal.
   function Castling_Targets
     (Pos   : Position_Type;
      From  : Square_Type;
      Color : Color_Type) return Bitboard;

   -- Pawn target bitboard: forward pushes + diagonal captures + en passant.
   function Pawn_Targets
     (Pos   : Position_Type;
      From  : Square_Type;
      Color : Color_Type) return Bitboard;

   -- Bitboard of pieces of the given color that are absolutely pinned.
   function Pinned_BB (Pos : Position_Type; Color : Color_Type) return Bitboard;

   -- En passant capture detection.
   function Is_En_Passant_Capture
     (Pos  : Position_Type;
      To   : Square_Type;
      Kind : Kind_Type) return Boolean;

end Chess.Engine;
