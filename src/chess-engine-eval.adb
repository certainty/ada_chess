------------------------------------------------------------------------------
-- Evaluation function: material, piece-square tables, mobility, king
-- safety, pawn structure, bishop pair, and rook file bonuses.
-- Ported from Haskell Chess.Engine (evaluate and its helpers).
--
-- Piece-square tables are from the Simplified Evaluation Function by
-- Tomasz Michniewski. All scores are in centipawns. Pure functions only.
------------------------------------------------------------------------------

with Chess.Engine.Bitboards;  use Chess.Engine.Bitboards;

package body Chess.Engine.Eval
   with SPARK_Mode => On
is

   ---------------------------------------------------------------------------
   -- Evaluation term weights (centipawns)
   ---------------------------------------------------------------------------

   Mobility_Weight            : constant Integer := 3;
   King_Shield_Pawn_Bonus     : constant Integer := 10;
   King_Open_File_Penalty     : constant Integer := 16;
   King_Semi_Open_File_Penalty : constant Integer := 8;
   Castled_King_Bonus         : constant Integer := 30;
   Doubled_Pawn_Penalty       : constant Integer := 12;
   Isolated_Pawn_Penalty      : constant Integer := 12;
   Backward_Pawn_Penalty      : constant Integer := 10;
   Bishop_Pair_Bonus          : constant Integer := 40;
   Rook_Open_File_Bonus       : constant Integer := 15;
   Rook_Semi_Open_File_Bonus  : constant Integer := 8;

   -- Game phase for tapered evaluation: 0 = pure endgame (bare kings),
   -- Max_Phase = starting position. Computed from non-pawn material:
   -- knight/bishop = 1, rook = 2, queen = 4 (standard values).
   Max_Phase : constant Natural := 24;

   function Game_Phase (Pos : Position_Type) return Natural is
      L : constant Bitboards_Type := Pos.Light;
      D : constant Bitboards_Type := Pos.Dark;
      P : Natural := 0;
   begin
      P := P + Popcount (L.Knights) + Popcount (D.Knights);
      P := P + Popcount (L.Bishops) + Popcount (D.Bishops);
      P := P + 2 * (Popcount (L.Rooks) + Popcount (D.Rooks));
      P := P + 4 * (Popcount (L.Queens) + Popcount (D.Queens));
      return Natural'Min (P, Max_Phase);
   end Game_Phase;

   -- Interpolate between a middlegame and endgame value by phase.
   function Taper (MG, EG : Integer; Phase : Natural) return Integer is
     ((MG * Integer (Phase) + EG * Integer (Max_Phase - Phase))
      / Integer (Max_Phase));

   ---------------------------------------------------------------------------
   -- Piece-square tables (Simplified Evaluation Function, T. Michniewski).
   -- Values are from Light's perspective, with rank 8 at index 0 and
   -- rank 1 at index 56. Dark pieces use the vertically mirrored square.
   ---------------------------------------------------------------------------

   type PST_Array is array (Natural range 0 .. 63) of Integer;

   Pst_Pawn : constant PST_Array :=
     [ 0,  0,  0,  0,  0,  0,  0,  0,
      50, 50, 50, 50, 50, 50, 50, 50,
      10, 10, 20, 30, 30, 20, 10, 10,
       5,  5, 10, 25, 25, 10,  5,  5,
       0,  0,  0, 20, 20,  0,  0,  0,
       5, -5,-10,  0,  0,-10, -5,  5,
       5, 10, 10,-20,-20, 10, 10,  5,
       0,  0,  0,  0,  0,  0,  0,  0];

   Pst_Knight : constant PST_Array :=
     [-50,-40,-30,-30,-30,-30,-40,-50,
      -40,-20,  0,  0,  0,  0,-20,-40,
      -30,  0, 10, 15, 15, 10,  0,-30,
      -30,  5, 15, 20, 20, 15,  5,-30,
      -30,  0, 15, 20, 20, 15,  0,-30,
      -30,  5, 10, 15, 15, 10,  5,-30,
      -40,-20,  0,  5,  5,  0,-20,-40,
      -50,-40,-30,-30,-30,-30,-40,-50];

   Pst_Bishop : constant PST_Array :=
     [-20,-10,-10,-10,-10,-10,-10,-20,
      -10,  0,  0,  0,  0,  0,  0,-10,
      -10,  0,  5, 10, 10,  5,  0,-10,
      -10,  5,  5, 10, 10,  5,  5,-10,
      -10,  0, 10, 10, 10, 10,  0,-10,
      -10, 10, 10, 10, 10, 10, 10,-10,
      -10,  5,  0,  0,  0,  0,  5,-10,
      -20,-10,-10,-10,-10,-10,-10,-20];

   Pst_Rook : constant PST_Array :=
     [ 0,  0,  0,  0,  0,  0,  0,  0,
       5, 10, 10, 10, 10, 10, 10,  5,
      -5,  0,  0,  0,  0,  0,  0, -5,
      -5,  0,  0,  0,  0,  0,  0, -5,
      -5,  0,  0,  0,  0,  0,  0, -5,
      -5,  0,  0,  0,  0,  0,  0, -5,
      -5,  0,  0,  0,  0,  0,  0, -5,
       0,  0,  0,  5,  5,  0,  0,  0];

   Pst_Queen : constant PST_Array :=
     [-20,-10,-10, -5, -5,-10,-10,-20,
      -10,  0,  0,  0,  0,  0,  0,-10,
      -10,  0,  5,  5,  5,  5,  0,-10,
       -5,  0,  5,  5,  5,  5,  0, -5,
        0,  0,  5,  5,  5,  5,  0, -5,
      -10,  5,  5,  5,  5,  5,  0,-10,
      -10,  0,  5,  0,  0,  0,  0,-10,
      -20,-10,-10, -5, -5,-10,-10,-20];

   Pst_King_Mid : constant PST_Array :=
     [-30,-40,-40,-50,-50,-40,-40,-30,
      -30,-40,-40,-50,-50,-40,-40,-30,
      -30,-40,-40,-50,-50,-40,-40,-30,
      -30,-40,-40,-50,-50,-40,-40,-30,
      -20,-30,-30,-40,-40,-30,-30,-20,
      -10,-20,-20,-20,-20,-20,-20,-10,
       20, 20,  0,  0,  0,  0, 20, 20,
       20, 30, 10,  0,  0, 10, 30, 20];

   Pst_King_End : constant PST_Array :=
     [-50,-40,-30,-20,-20,-30,-40,-50,
      -30,-20,-10,  0,  0,-10,-20,-30,
      -30,-10, 20, 30, 30, 20,-10,-30,
      -30,-10, 30, 40, 40, 30,-10,-30,
      -30,-10, 30, 40, 40, 30,-10,-30,
      -30,-10, 20, 30, 30, 20,-10,-30,
      -30,-30,  0,  0,  0,  0,-30,-30,
      -50,-30,-30,-30,-30,-30,-30,-50];

   -- Passed pawn bonus by relative rank (0-based from the pawn's own
   -- perspective: 0 = home rank, 6 = one step from promotion).
   type Bonus_Table is array (Natural range 0 .. 7) of Integer;

   Passed_Pawn_Bonus_Table : constant Bonus_Table :=
     [0, 5, 10, 20, 40, 80, 100, 0];

   -- King squares that count as "castled" for the positional bonus:
   -- C1 and G1 for Light, C8 and G8 for Dark.
   Castled_Mask_Light : constant Bitboard :=
     Square_To_Bit ((File => C, Rank => 1))
     or Square_To_Bit ((File => G, Rank => 1));
   Castled_Mask_Dark  : constant Bitboard :=
     Square_To_Bit ((File => C, Rank => 8))
     or Square_To_Bit ((File => G, Rank => 8));

   ---------------------------------------------------------------------------
   -- Helpers
   ---------------------------------------------------------------------------

   -- PST index for a square, from the perspective of the given color.
   -- Light uses (8-rank)*8 + file; Dark uses the vertical mirror.
   function Pst_Index (Color : Color_Type; S : Square_Type) return Natural is
      F : constant Natural := File_Type'Pos (S.File);
      R : constant Natural := Natural (S.Rank);
   begin
      case Color is
         when Light => return (8 - R) * 8 + F;
         when Dark  => return (R - 1) * 8 + F;
      end case;
   end Pst_Index;

   -- Look up the PST value for a piece on a square. The king
   -- interpolates between the middlegame and endgame tables by phase.
   function Pst_Value
     (Phase : Natural;
      Color : Color_Type;
      Kind  : Kind_Type;
      S     : Square_Type) return Integer
   is
      Idx : constant Natural := Pst_Index (Color, S);
   begin
      case Kind is
         when Pawn   => return Pst_Pawn (Idx);
         when Knight => return Pst_Knight (Idx);
         when Bishop => return Pst_Bishop (Idx);
         when Rook   => return Pst_Rook (Idx);
         when Queen  => return Pst_Queen (Idx);
         when King   =>
            return Taper (Pst_King_Mid (Idx), Pst_King_End (Idx), Phase);
      end case;
   end Pst_Value;

   -- Total non-pawn material for one side (used for endgame detection).
   function Non_Pawn_Material (B : Bitboards_Type) return Integer is
     (Piece_Value (Knight) * Popcount (B.Knights)
      + Piece_Value (Bishop) * Popcount (B.Bishops)
      + Piece_Value (Rook) * Popcount (B.Rooks)
      + Piece_Value (Queen) * Popcount (B.Queens));

   -- Files of a square: its own file plus the two adjacent files.
   function File_Neighborhood (F : Natural) return Bitboard is
     (File_Mask (F) or Adjacent_Files_Mask (F))
      with Pre => F <= 7;

   -- Pseudo-legal move count of a single pawn on square index I:
   -- single push, double push from the start rank, diagonal captures.
   function Pawn_Move_Count
     (Occ   : Bitboard;
      Enemy : Bitboard;
      Color : Color_Type;
      I     : Natural) return Integer
   is
      Dir        : constant Integer :=
        (case Color is when Light => 1, when Dark => -1);
      Start_Rank : constant Natural :=
        (case Color is when Light => 1, when Dark => 6);
      R          : constant Natural := I / 8;
      One_Step   : constant Integer := Integer (I) + 8 * Dir;
      Two_Step   : constant Integer := Integer (I) + 16 * Dir;
      Push1      : Integer := 0;
      Push2      : Integer := 0;
   begin
      if One_Step >= 0 and One_Step < 64 then
         if not Test_Bit_Idx (Occ, Natural (One_Step)) then
            Push1 := 1;
         end if;
      end if;
      if R = Start_Rank and Push1 = 1 then
         -- On the start rank with a free one-step, the two-step
         -- target is always on the board.
         if not Test_Bit_Idx (Occ, Natural (Two_Step)) then
            Push2 := 1;
         end if;
      end if;
      return Push1 + Push2 + Popcount (Pawn_Attacks (Color, I) and Enemy);
   end Pawn_Move_Count;

   -- Sum of PST values over all pieces of one color.
   function Pst_Score
     (Phase : Natural;
      Color : Color_Type;
      B     : Bitboards_Type) return Integer
   is
      type Kind_Boards is record
         Kind : Kind_Type;
         BB   : Bitboard;
      end record;

      Pieces : constant array (Natural range 0 .. 5) of Kind_Boards :=
        [0 => (Kind => Pawn,   BB => B.Pawns),
         1 => (Kind => Knight, BB => B.Knights),
         2 => (Kind => Bishop, BB => B.Bishops),
         3 => (Kind => Rook,   BB => B.Rooks),
         4 => (Kind => Queen,  BB => B.Queens),
         5 => (Kind => King,   BB => B.King)];

      Total : Integer := 0;
      BB    : Bitboard;
      Idx   : Natural;
   begin
      for P in Pieces'Range loop
         BB := Pieces (P).BB;
         while BB /= 0 loop
            Idx := Bitscan_Forward (BB);
            Total := Total
              + Pst_Value
                  (Phase, Color, Pieces (P).Kind, Index_To_Square (Idx));
            BB := Clear_Lowest_Bit (BB);
         end loop;
      end loop;
      return Total;
   end Pst_Score;

   -- Per-pawn terms: isolated penalty, passed pawn bonus, backward
   -- pawn penalty. Doubled pawns are handled separately per file.
   function Pawn_Terms
     (Own_Pawns   : Bitboard;
      Enemy_Pawns : Bitboard;
      Color       : Color_Type;
      I           : Natural;
      Phase       : Natural) return Integer
   is
      F         : constant Natural := I mod 8;
      R         : constant Natural := I / 8;
      Adj       : constant Bitboard := Adjacent_Files_Mask (F);
      Isolated  : constant Boolean := (Own_Pawns and Adj) = 0;
      Dir       : constant Integer :=
        (case Color is when Light => 1, when Dark => -1);
      Result    : Integer := 0;
      Front_Idx : Integer;
      Behind_Or_Level : Bitboard;
      Ahead          : Bitboard;
      Front_Attacked : Boolean;
   begin
      if Isolated then
         Result := Result - Isolated_Pawn_Penalty;
      end if;

      -- Passed pawn: no enemy pawns on this or the adjacent files
      -- on any rank ahead of the pawn.
      -- Passed pawn bonus tapers: half value in the middlegame,
      -- full value in the endgame where passed pawns decide games.
      declare
         PP_Scale : constant Integer :=
           Integer (Max_Phase + (Max_Phase - Phase));
      begin
         if Color = Light then
            if (Enemy_Pawns
                  and (File_Neighborhood (F) and not Ranks_Up_To_Mask (R))) = 0
            then
               Result := Result +
                 Passed_Pawn_Bonus_Table (R) * PP_Scale
                 / (2 * Integer (Max_Phase));
            end if;
         else
            if (Enemy_Pawns
                  and (File_Neighborhood (F) and not Ranks_From_Mask (R))) = 0
            then
               Result := Result +
                 Passed_Pawn_Bonus_Table (7 - R) * PP_Scale
                 / (2 * Integer (Max_Phase));
            end if;
         end if;
      end;

      -- A pawn is backward when no friendly pawn on an adjacent file is
      -- level with or behind it, at least one friendly pawn on an
      -- adjacent file is ahead of it, and the square directly in front
      -- is attacked by an enemy pawn. Isolated pawns are already
      -- penalized and never count as backward.
      if not Isolated then
         if Color = Light then
            Behind_Or_Level := Adj and Ranks_Up_To_Mask (R);
            Ahead           := Adj and not Ranks_Up_To_Mask (R);
         else
            Behind_Or_Level := Adj and Ranks_From_Mask (R);
            Ahead           := Adj and not Ranks_From_Mask (R);
         end if;

         Front_Idx := Integer (I) + 8 * Dir;
         Front_Attacked := False;
         if Front_Idx >= 0 and Front_Idx < 64 then
            Front_Attacked :=
              (Pawn_Attacks (Color, Natural (Front_Idx)) and Enemy_Pawns) /= 0;
         end if;

         if (Own_Pawns and Behind_Or_Level) = 0
           and (Own_Pawns and Ahead) /= 0
           and Front_Attacked
         then
            Result := Result - Backward_Pawn_Penalty;
         end if;
      end if;

      return Result;
   end Pawn_Terms;

   ---------------------------------------------------------------------------
   -- Public functions
   ---------------------------------------------------------------------------

   function Piece_Value (Kind : Kind_Type) return Integer is
     (case Kind is
         when Pawn   => 100,
         when Knight => 300,
         when Bishop => 300,
         when Rook   => 500,
         when Queen  => 900,
         when King   => 0);

   -- Mobility score for one color: a bonus per pseudo-legal move, i.e.
   -- per target square not occupied by a friendly piece. Pawns count
   -- forward pushes and diagonal captures; the king counts normal steps
   -- only (castling is rewarded by the king-safety term).
   function Mobility_Score (Pos : Position_Type; Color : Color_Type) return Integer is
      B     : constant Bitboards_Type := Boards_For (Pos, Color);
      Free  : constant Bitboard := not All_Boards (B);
      Occ   : constant Bitboard := Pos.Occupied;
      Enemy : constant Bitboard := Color_BB (Pos, Flip_Color (Color));
      Total : Integer := 0;
      BB    : Bitboard;
      Idx   : Natural;
   begin
      -- Knights and king: step attacks.
      BB := B.Knights;
      while BB /= 0 loop
         Idx := Bitscan_Forward (BB);
         Total := Total + Popcount (Knight_Attacks (Idx) and Free);
         BB := Clear_Lowest_Bit (BB);
      end loop;

      BB := B.King;
      while BB /= 0 loop
         Idx := Bitscan_Forward (BB);
         Total := Total + Popcount (King_Attacks (Idx) and Free);
         BB := Clear_Lowest_Bit (BB);
      end loop;

      -- Bishops, rooks, queens: sliding attacks.
      BB := B.Bishops;
      while BB /= 0 loop
         Idx := Bitscan_Forward (BB);
         Total := Total
           + Popcount (Slider_Attacks (Occ, Idx, Bishop_Directions) and Free);
         BB := Clear_Lowest_Bit (BB);
      end loop;

      BB := B.Rooks;
      while BB /= 0 loop
         Idx := Bitscan_Forward (BB);
         Total := Total
           + Popcount (Slider_Attacks (Occ, Idx, Rook_Directions) and Free);
         BB := Clear_Lowest_Bit (BB);
      end loop;

      BB := B.Queens;
      while BB /= 0 loop
         Idx := Bitscan_Forward (BB);
         Total := Total
           + Popcount (Slider_Attacks (Occ, Idx, All_Directions) and Free);
         BB := Clear_Lowest_Bit (BB);
      end loop;

      -- Pawns: pushes and captures.
      BB := B.Pawns;
      while BB /= 0 loop
         Idx := Bitscan_Forward (BB);
         Total := Total + Pawn_Move_Count (Occ, Enemy, Color, Idx);
         BB := Clear_Lowest_Bit (BB);
      end loop;

      return Mobility_Weight * Total;
   end Mobility_Score;

   -- King safety score for one color: pawn shield bonus, penalty for
   -- open/semi-open files on and next to the king's file, and a bonus
   -- for a castled king.
   function King_Safety_Score
     (Pos   : Position_Type;
      Color : Color_Type;
      Phase : Natural) return Integer is
      King_Sq : Square_Type;
      Found   : Boolean;
   begin
      Find_King_Square (Pos, Color, King_Sq, Found);
      if not Found then
         return 0;
      end if;

      declare
         B            : constant Bitboards_Type := Boards_For (Pos, Color);
         Idx          : constant Natural := Square_Index (King_Sq);
         F            : constant Natural := Idx mod 8;
         R            : constant Natural := Idx / 8;
         Own_Pawns    : constant Bitboard := B.Pawns;
         All_Pawns    : constant Bitboard :=
           Own_Pawns or Boards_For (Pos, Flip_Color (Color)).Pawns;
         Shield       : Bitboard := 0;
         File_Penalty : Integer := 0;
         Castled      : Integer := 0;
         FM           : Bitboard;
         Fp           : Integer;
      begin
         -- Pawn shield: own pawns one rank in front of the king, on the
         -- king's file and the two adjacent files.
         if Color = Light then
            if R < 7 then
               Shield := File_Neighborhood (F) and Rank_Mask (R + 1);
            end if;
         else
            if R > 0 then
               Shield := File_Neighborhood (F) and Rank_Mask (R - 1);
            end if;
         end if;

         -- Open / semi-open file penalties on and next to the king's file.
         for Df in -1 .. 1 loop
            Fp := Integer (F) + Df;
            if Fp >= 0 and Fp <= 7 then
               FM := File_Mask (Natural (Fp));
               if (All_Pawns and FM) = 0 then
                  File_Penalty := File_Penalty - King_Open_File_Penalty;
               elsif (Own_Pawns and FM) = 0 then
                  File_Penalty := File_Penalty - King_Semi_Open_File_Penalty;
               end if;
            end if;
         end loop;

         -- Castled bonus.
         if Color = Light then
            if (B.King and Castled_Mask_Light) /= 0 then
               Castled := Castled_King_Bonus;
            end if;
         else
            if (B.King and Castled_Mask_Dark) /= 0 then
               Castled := Castled_King_Bonus;
            end if;
         end if;

         -- King safety matters in the middlegame and fades in the
         -- endgame where king activity is what counts (handled by
         -- the tapered king PST).
         return (King_Shield_Pawn_Bonus * Popcount (Own_Pawns and Shield)
           + File_Penalty
           + Castled) * Integer (Phase) / Integer (Max_Phase);
      end;
   end King_Safety_Score;

   -- Pawn structure score for one color: penalties for doubled, isolated
   -- and backward pawns, plus a rank-increasing bonus for passed pawns.
   function Pawn_Structure_Score
     (Pos   : Position_Type;
      Color : Color_Type;
      Phase : Natural) return Integer is
      Own_Pawns   : constant Bitboard := Boards_For (Pos, Color).Pawns;
      Enemy_Pawns : constant Bitboard :=
        Boards_For (Pos, Flip_Color (Color)).Pawns;
      Total : Integer := 0;
      BB    : Bitboard;
      Idx   : Natural;
      C     : Natural;
   begin
      -- Doubled pawns: one penalty per extra pawn on the same file.
      for F in Natural range 0 .. 7 loop
         C := Popcount (Own_Pawns and File_Mask (F));
         if C > 1 then
            Total := Total - (C - 1) * Doubled_Pawn_Penalty;
         end if;
      end loop;

      -- Per-pawn terms: isolated, passed, backward.
      BB := Own_Pawns;
      while BB /= 0 loop
         Idx := Bitscan_Forward (BB);
         Total := Total + Pawn_Terms (Own_Pawns, Enemy_Pawns, Color, Idx, Phase);
         BB := Clear_Lowest_Bit (BB);
      end loop;

      return Total;
   end Pawn_Structure_Score;

   -- Bonus for having two or more bishops (the "bishop pair").
   function Bishop_Pair_Score (Pos : Position_Type; Color : Color_Type) return Integer is
     (if Popcount (Boards_For (Pos, Color).Bishops) >= 2
      then Bishop_Pair_Bonus
      else 0);

   -- Bonus for rooks on open files (no pawns of either color) and
   -- semi-open files (no friendly pawns).
   function Rook_File_Score (Pos : Position_Type; Color : Color_Type) return Integer is
      Boards    : constant Bitboards_Type := Boards_For (Pos, Color);
      Own_Pawns : constant Bitboard := Boards.Pawns;
      All_Pawns : constant Bitboard :=
        Own_Pawns or Boards_For (Pos, Flip_Color (Color)).Pawns;
      Total : Integer := 0;
      BB    : Bitboard := Boards.Rooks;
      Idx   : Natural;
      FM    : Bitboard;
   begin
      while BB /= 0 loop
         Idx := Bitscan_Forward (BB);
         FM := File_Mask (Idx mod 8);
         if (All_Pawns and FM) = 0 then
            Total := Total + Rook_Open_File_Bonus;
         elsif (Own_Pawns and FM) = 0 then
            Total := Total + Rook_Semi_Open_File_Bonus;
         end if;
         BB := Clear_Lowest_Bit (BB);
      end loop;
      return Total;
   end Rook_File_Score;

   ---------------------------------------------------------------------------
   -- Mate approach heuristic
   --
   -- When one side has decisive material (at least a rook) and the
   -- other side has no non-pawn material (bare king + maybe pawns),
   -- the game is theoretically won but the mate may lie beyond the
   -- search horizon.  Without guidance the engine maximizes material
   -- eval (e.g. promotes a third queen in KQQ vs K) instead of
   -- steering toward mate.  This term creates a gradient toward
   -- checkmate:
   --   1. Reward smaller Chebyshev distance between the kings
   --      (the winning king must approach to deliver mate).
   --   2. Reward the losing king being pushed toward the edge.
   --   3. Reward the losing king being pushed toward a corner.
   -- The maximum bonus (~140 cp) is far below a queen, so it never
   -- overrides material considerations in unclear positions, and
   -- actual mate scores (~100_000) always dominate it.
   ---------------------------------------------------------------------------

   Mate_Approach_King_Dist_Weight  : constant Integer := 10;
   Mate_Approach_Edge_Weight       : constant Integer := 15;
   Mate_Approach_Corner_Weight     : constant Integer := 5;
   Mate_Approach_Min_Material      : constant Integer := 500;  -- a rook

   function Mate_Approach_Score (Pos : Position_Type) return Integer is
      Light_NPM : constant Integer := Non_Pawn_Material (Pos.Light);
      Dark_NPM  : constant Integer := Non_Pawn_Material (Pos.Dark);

      Winner_Is_Light : Boolean;
      Winner_King     : Bitboard;
      Loser_King      : Bitboard;
      WK_Idx, LK_Idx  : Natural;
      WK_F, WK_R      : Natural;
      LK_F, LK_R      : Natural;
      King_Dist       : Natural;
      Edge_Dist       : Natural;
      Corner_Dist     : Natural;
      Score           : Integer := 0;
   begin
      -- Both kings must be present (always true in legal positions).
      if Pos.Light.King = 0 or else Pos.Dark.King = 0 then
         return 0;
      end if;

      -- Trigger: one side has at least a rook of non-pawn material,
      -- the other has less than a rook (cannot prevent the mate).
      if Light_NPM >= Mate_Approach_Min_Material
        and then Dark_NPM < Mate_Approach_Min_Material
      then
         Winner_Is_Light := True;
      elsif Dark_NPM >= Mate_Approach_Min_Material
        and then Light_NPM < Mate_Approach_Min_Material
      then
         Winner_Is_Light := False;
      else
         return 0;
      end if;

      if Winner_Is_Light then
         Winner_King := Pos.Light.King;
         Loser_King  := Pos.Dark.King;
      else
         Winner_King := Pos.Dark.King;
         Loser_King  := Pos.Light.King;
      end if;

      WK_Idx := Bitscan_Forward (Winner_King);
      LK_Idx := Bitscan_Forward (Loser_King);

      WK_F := WK_Idx mod 8;
      WK_R := WK_Idx / 8;
      LK_F := LK_Idx mod 8;
      LK_R := LK_Idx / 8;

      -- Chebyshev distance between the kings (1..7 in practice).
      King_Dist := Natural'Max
        (abs (Integer (WK_F) - Integer (LK_F)),
         abs (Integer (WK_R) - Integer (LK_R)));

      -- Loser king's distance from the nearest board edge
      -- (0 = on the edge, 3 = central square).
      Edge_Dist := Natural'Min
        (Natural'Min (LK_F, 7 - LK_F),
         Natural'Min (LK_R, 7 - LK_R));

      -- Loser king's Manhattan distance from the nearest corner
      -- (0 = in a corner, 6 = central square).
      Corner_Dist := Natural'Min (LK_F, 7 - LK_F)
        + Natural'Min (LK_R, 7 - LK_R);

      -- Closer kings = closer to mate.
      Score := Score
        + (7 - Natural'Min (King_Dist, 7)) * Mate_Approach_King_Dist_Weight;
      -- Loser king on the edge = closer to mate.
      Score := Score + (3 - Edge_Dist) * Mate_Approach_Edge_Weight;
      -- Loser king near a corner = closer to mate.
      Score := Score + (6 - Corner_Dist) * Mate_Approach_Corner_Weight;

      -- Return from the side-to-move perspective.
      if Player_Color (Pos.Side_To_Move) = Light then
         return (if Winner_Is_Light then Score else -Score);
      else
         return (if Winner_Is_Light then -Score else Score);
      end if;
   end Mate_Approach_Score;

   -- Evaluation from the perspective of the side to move. Combines
   -- material, piece-square tables, mobility, king safety, pawn
   -- structure, the bishop pair, rook file bonuses, and the mate
   -- approach heuristic for decisively won endgames.
   -- Positive means the side to move is ahead.
   function Evaluate (Pos : Position_Type) return Integer is
      Phase : constant Natural := Game_Phase (Pos);

      function Side_Score (Color : Color_Type) return Integer is
         B   : constant Bitboards_Type := Boards_For (Pos, Color);
         Mat : constant Integer :=
           Piece_Value (Pawn)   * Popcount (B.Pawns)
           + Piece_Value (Knight) * Popcount (B.Knights)
           + Piece_Value (Bishop) * Popcount (B.Bishops)
           + Piece_Value (Rook)   * Popcount (B.Rooks)
           + Piece_Value (Queen)  * Popcount (B.Queens);
      begin
         return Mat
           + Pst_Score (Phase, Color, B)
           + Mobility_Score (Pos, Color)
           + King_Safety_Score (Pos, Color, Phase)
           + Pawn_Structure_Score (Pos, Color, Phase)
           + Bishop_Pair_Score (Pos, Color)
           + Rook_File_Score (Pos, Color);
      end Side_Score;

      Light_Score : constant Integer := Side_Score (Light);
      Dark_Score  : constant Integer := Side_Score (Dark);
   begin
      case Player_Color (Pos.Side_To_Move) is
         when Light =>
            return Light_Score - Dark_Score + Mate_Approach_Score (Pos);
         when Dark  =>
            return Dark_Score - Light_Score + Mate_Approach_Score (Pos);
      end case;
   end Evaluate;

end Chess.Engine.Eval;
