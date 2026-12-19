------------------------------------------------------------------------------
-- Core chess types: players, files, ranks, colors, pieces, squares, moves.
-- Ported from Haskell Chess.hs, adapted for Ada with mutation and SPARK.
------------------------------------------------------------------------------

package Chess
   with SPARK_Mode => On
is

   ---------------------------------------------------------------------------
   -- Players and colors
   ---------------------------------------------------------------------------

   type Player_Type is (Player_A, Player_B);

   type Color_Type is (Light, Dark);

   -- Which color corresponds to which player.
   function Player_Color (Player : Player_Type) return Color_Type is
     (case Player is
         when Player_A => Light,
         when Player_B => Dark);

   function Flip_Color (C : Color_Type) return Color_Type is
     (case C is when Light => Dark, when Dark => Light);

   function Flip_Player (P : Player_Type) return Player_Type is
     (case P is when Player_A => Player_B, when Player_B => Player_A);

   ---------------------------------------------------------------------------
   -- Board coordinates
   ---------------------------------------------------------------------------

   type File_Type is (A, B, C, D, E, F, G, H);
   type Rank_Type is range 1 .. 8;

   type Square_Type is record
      File : File_Type;
      Rank : Rank_Type;
   end record
      with Dynamic_Predicate =>
        (case Square_Type.File is
            when A | B | C | D | E | F | G | H => True);

   -- Square index: a1 = 0, b1 = 1, ..., h8 = 63.
   function Square_Index (S : Square_Type) return Natural is
     ((Natural (S.Rank) - 1) * 8 + File_Type'Pos (S.File));

   function Index_To_Square (Idx : Natural) return Square_Type is
     (File => File_Type'Val (Idx mod 8),
      Rank => Rank_Type (Idx / 8 + 1))
      with Pre => Idx <= 63;

   -- A1 is a dark square. Files A-H map to 0-7, ranks 1-8.
   function Square_Color (S : Square_Type) return Color_Type is
     (if (File_Type'Pos (S.File) + Natural (S.Rank) - 1) mod 2 = 0
      then Dark
      else Light);

   -- Offset a square by (df, dr). Sets Valid to False if off the board.
   procedure Offset_Square
     (S      : Square_Type;
      DF     : Integer;
      DR     : Integer;
      Result : out Square_Type;
      Valid  : out Boolean)
      with Pre => DF in -7 .. 7 and DR in -7 .. 7,
           Post => (if Valid then
                      Square_Index (Result) <= 63
                    else
                      Result = S);

   ---------------------------------------------------------------------------
   -- Pieces
   ---------------------------------------------------------------------------

   type Kind_Type is (King, Queen, Bishop, Knight, Rook, Pawn);

   type Piece_Type is record
      Color : Color_Type;
      Kind  : Kind_Type;
   end record;

   function WHT (Kind : Kind_Type) return Piece_Type is
     (Color => Light, Kind => Kind);

   function BLK (Kind : Kind_Type) return Piece_Type is
     (Color => Dark, Kind => Kind);

   -- Character <-> piece mapping (FEN/SAN notation).
   -- Uppercase = Light, lowercase = Dark. PNBRQK / pnbrqk.
   procedure Char_To_Piece
     (C       : Character;
      Piece   : out Piece_Type;
      Success : out Boolean);

   function Piece_To_Char (Piece : Piece_Type) return Character;

   -- File to character ('a'..'h').
   function File_Char (F : File_Type) return Character is
     (Character'Val (Character'Pos ('a') + File_Type'Pos (F)));

   -- Character to file ('a'..'h' or 'A'..'H'). Sets Success accordingly.
   procedure Char_To_File
     (C       : Character;
      F       : out File_Type;
      Success : out Boolean);

   ---------------------------------------------------------------------------
   -- Moves
   ---------------------------------------------------------------------------

   -- Promotion choices. No_Promotion means a normal move.
   -- Haskell uses Maybe PieceKind; we use an explicit enum for SPARK.
   type Promotion_Type is
     (No_Promotion, Promote_To_Queen, Promote_To_Rook,
      Promote_To_Bishop, Promote_To_Knight);

   function Promotion_Kind (P : Promotion_Type) return Kind_Type is
     (case P is
         when No_Promotion      => Pawn,  -- unused sentinel
         when Promote_To_Queen  => Queen,
         when Promote_To_Rook   => Rook,
         when Promote_To_Bishop => Bishop,
         when Promote_To_Knight => Knight);

   type Move_Type is record
      Source    : Square_Type;
      Target    : Square_Type;
      Promotion : Promotion_Type := No_Promotion;
   end record;

   -- Smart constructor for a normal (non-promotion) move.
   function Mk_Move (From, To : Square_Type) return Move_Type is
     (Source => From, Target => To, Promotion => No_Promotion);

   ---------------------------------------------------------------------------
   -- Castling rights
   ---------------------------------------------------------------------------

   type Castling_Rights_Type is record
      Light_Kingside  : Boolean;
      Light_Queenside : Boolean;
      Dark_Kingside   : Boolean;
      Dark_Queenside  : Boolean;
   end record;

   Full_Castling_Rights : constant Castling_Rights_Type :=
     (Light_Kingside => True, Light_Queenside => True,
      Dark_Kingside  => True, Dark_Queenside  => True);

   No_Castling_Rights : constant Castling_Rights_Type :=
     (Light_Kingside => False, Light_Queenside => False,
      Dark_Kingside  => False, Dark_Queenside  => False);

   ---------------------------------------------------------------------------
   -- Game result
   ---------------------------------------------------------------------------

   type Game_Result_Type is
     (Ongoing,
      Checkmate_Light_Wins,
      Checkmate_Dark_Wins,
      Stalemate,
      Draw_50_Move,
      Draw_Repetition,
      Draw_Insufficient_Material);

   ---------------------------------------------------------------------------
   -- Legacy board representation (kept for UI compatibility)
   -- The engine uses bitboards internally; this array view is provided
   -- for rendering and debugging.
   ---------------------------------------------------------------------------

   type Square_Ref (Is_Occupied : Boolean := False) is record
      case Is_Occupied is
         when True =>
            Piece : Piece_Type;
         when False =>
            null;
      end case;
   end record;

   function Hash_Piece (Piece : Piece_Type) return Natural is
     (Color_Type'Pos (Piece.Color) * 6 + Kind_Type'Pos (Piece.Kind));

   function Equal_Pieces (L, R : Piece_Type) return Boolean is
     (L.Color = R.Color and L.Kind = R.Kind);

end Chess;
