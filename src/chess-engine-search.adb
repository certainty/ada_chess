------------------------------------------------------------------------------
-- Search engine body: direct-mapped transposition table, MVV-LVA move
-- ordering, quiescence search, fail-hard negamax with alpha-beta and TT,
-- root search, and PV extraction. Ported from Haskell Chess.Engine.
--
-- SPARK_Mode is Off in the body because the search is recursively
-- defined (termination cannot be proven); the spec remains SPARK_Mode On.
------------------------------------------------------------------------------

with Ada.Real_Time;
with Chess.Engine.Eval;
with Chess.Engine.Zobrist;

package body Chess.Engine.Search
   with SPARK_Mode => Off
is
   use Interfaces;

   -- Sentinel move for "no move" (never played; guarded by Has_Move).
   Null_Move : constant Move_Type :=
     (Source    => (File => Chess.A, Rank => 1),
      Target    => (File => Chess.A, Rank => 1),
      Promotion => No_Promotion);

   Infinity : constant Integer := 1_000_000;

   ---------------------------------------------------------------------------
   -- Transposition table (direct-mapped)
   ---------------------------------------------------------------------------

   function Slot_Index (Key : Unsigned_64) return Natural is
     (Natural (Key mod Unsigned_64 (Max_TT_Entries)));

   procedure Init_TT (TT : out TT_Type) is
   begin
      TT.Entries := [others =>
        (Key       => 0,
         Depth     => 0,
         Score     => 0,
         Flag      => TT_Exact,
         Best_Move => Null_Move,
         Has_Move  => False)];
      TT.Valid := [others => False];
      TT.Killers := [others => [others => Null_Move]];
      TT.History := [others => [others => 0]];
   end Init_TT;

   procedure TT_Probe
     (TT    : TT_Type;
      Key   : Unsigned_64;
      E : out TT_Entry;
      Found : out Boolean)
   is
      Idx : constant Natural := Slot_Index (Key);
   begin
      if TT.Valid (Idx) and then TT.Entries (Idx).Key = Key then
         E := TT.Entries (Idx);
         Found := True;
      else
         E := (Key       => Key,
                   Depth     => 0,
                   Score     => 0,
                   Flag      => TT_Exact,
                   Best_Move => Null_Move,
                   Has_Move  => False);
         Found := False;
      end if;
   end TT_Probe;

   -- Store with depth-preferred replacement for the same key; a
   -- different key mapping to the same slot simply overwrites it.
   procedure TT_Store (TT : in out TT_Type; E : TT_Entry) is
      Idx : constant Natural := Slot_Index (E.Key);
   begin
      if TT.Valid (Idx)
        and then TT.Entries (Idx).Key = E.Key
        and then TT.Entries (Idx).Depth > E.Depth
      then
         -- A shallow re-search never clobbers deeper analysis.
         return;
      end if;
      TT.Entries (Idx) := E;
      TT.Valid (Idx) := True;
   end TT_Store;

   ---------------------------------------------------------------------------
   -- Move ordering (MVV-LVA + killers + history)
   ---------------------------------------------------------------------------

   -- Score a move for ordering purposes (higher = search first).
   -- Captures: victim value * 10 - attacker value. Promotions get a
   -- large bonus. En passant gets +500. Killer moves get +8000/+7000.
   -- Quiet moves get their history heuristic score.
   function Move_Order_Score
     (Pos  : Position_Type;
      M    : Move_Type;
      TT   : TT_Type;
      Ply  : Natural) return Integer
   is
      Piece       : Piece_Type;
      Found       : Boolean;
      Attacker_Val : Integer := 0;
      Victim_Val   : Integer := 0;
      Score        : Integer := 0;
   begin
      Get_Square (Pos, M.Source, Piece, Found);
      if Found then
         Attacker_Val := Chess.Engine.Eval.Piece_Value (Piece.Kind);
      end if;
      Get_Square (Pos, M.Target, Piece, Found);
      if Found then
         Victim_Val := Chess.Engine.Eval.Piece_Value (Piece.Kind);
      end if;

      if Victim_Val > 0 then
         Score := Victim_Val * 10 - Attacker_Val;
      end if;

      if M.Promotion /= No_Promotion then
         Score := Score + 80_000
           + Chess.Engine.Eval.Piece_Value (Promotion_Kind (M.Promotion));
      end if;

      -- En passant capture: target square is empty but it is a capture.
      if Pos.En_Passant_Valid
        and then M.Target = Pos.En_Passant_Target
      then
         Get_Square (Pos, M.Source, Piece, Found);
         if Found and then Piece.Kind = Pawn then
            Score := Score + 500;
         end if;
      end if;

      -- Killer move bonus (quiet moves that caused beta cutoffs).
      -- Only applies to non-capture moves.
      if Victim_Val = 0
        and then M.Promotion = No_Promotion
        and then Ply < Max_Ply
      then
         if M = TT.Killers (Ply, 1) then
            Score := Score + 8_000;
         elsif M = TT.Killers (Ply, 2) then
            Score := Score + 7_000;
         else
            -- History heuristic for other quiet moves.
            Score := Score + Integer
              (TT.History (Square_Index (M.Source),
                           Square_Index (M.Target)));
         end if;
      end if;

      return Score;
   end Move_Order_Score;

   -- Insertion sort of Moves (0 .. Count - 1) by descending
   -- Move_Order_Score. Stable, in place, no heap.
   procedure Order_Moves
     (Pos   : Position_Type;
      TT    : TT_Type;
      Ply   : Natural;
      Moves : in out Move_Array;
      Count : Natural)
   is
   begin
      if Count < 2 then
         return;
      end if;
      for I in 1 .. Count - 1 loop
         declare
            Key       : constant Move_Type := Moves (I);
            Key_Score : constant Integer := Move_Order_Score (Pos, Key, TT, Ply);
            J         : Natural := I;
         begin
            while J > 0
              and then Move_Order_Score (Pos, Moves (J - 1), TT, Ply) < Key_Score
            loop
               Moves (J) := Moves (J - 1);
               J := J - 1;
            end loop;
            Moves (J) := Key;
         end;
      end loop;
   end Order_Moves;

   -- Order moves with a transposition-table hint: sort by MVV-LVA plus
   -- killer/history, then move the TT best move to the front if it is
   -- among the legal moves (a TT move that is not legal, e.g. after a
   -- hash collision, is ignored).
   procedure Order_Moves_TT
     (Pos     : Position_Type;
      TT      : TT_Type;
      Ply     : Natural;
      TT_Move : Move_Type;
      Moves   : in out Move_Array;
      Count   : Natural)
   is
   begin
      Order_Moves (Pos, TT, Ply, Moves, Count);
      if Count = 0 then
         return;
      end if;
      for I in 0 .. Count - 1 loop
         if Moves (I) = TT_Move then
            if I > 0 then
               declare
                  M : constant Move_Type := Moves (I);
               begin
                  for J in reverse 0 .. I - 1 loop
                     Moves (J + 1) := Moves (J);
                  end loop;
                  Moves (0) := M;
               end;
            end if;
            return;
         end if;
      end loop;
   end Order_Moves_TT;

   -- Whether a move is a capture (including en passant).
   function Is_Capture (Pos : Position_Type; M : Move_Type) return Boolean is
     (Is_Occupied (Pos, M.Target)
      or else (Pos.En_Passant_Valid
               and then M.Target = Pos.En_Passant_Target));

   ---------------------------------------------------------------------------
   -- Mate scores
   ---------------------------------------------------------------------------

   -- Mate scores depend on the remaining depth, so they are never stored
   -- in the transposition table.
   function Is_Mate_Score (S : Integer) return Boolean is
     (S >= Mate_Score - 1000 or else S <= -(Mate_Score - 1000));

   ---------------------------------------------------------------------------
   -- Quiescence search
   ---------------------------------------------------------------------------

   -- At leaf nodes, keep searching captures until the position is
   -- "quiet". Capped at Max_Q_Depth plies. Fail-hard: the result is
   -- clamped to the (Alpha, Beta) window.
   function Quiesce
     (TT     : TT_Type;
      Pos    : Position_Type;
      QDepth : Natural;
      Alpha  : Integer;
      Beta   : Integer) return Integer
   is
      Stand_Pat : Integer;
      Moves     : Move_Array;
      Count     : Natural;
      N_Capt    : Natural := 0;
      A         : Integer;
      S         : Integer;
      Next_Pos  : Position_Type;
   begin
      if QDepth = 0 then
         return Chess.Engine.Eval.Evaluate (Pos);
      end if;

      Stand_Pat := Chess.Engine.Eval.Evaluate (Pos);
      if Stand_Pat >= Beta then
         return Beta;
      end if;

      -- Collect captures only, then order them by MVV-LVA.
      Legal_Moves (Pos, Moves, Count);
      if Count > 0 then
         for I in 0 .. Count - 1 loop
            if Is_Capture (Pos, Moves (I)) then
               Moves (N_Capt) := Moves (I);
               N_Capt := N_Capt + 1;
            end if;
         end loop;
      end if;
      Order_Moves (Pos, TT, 0, Moves, N_Capt);

      A := Integer'Max (Alpha, Stand_Pat);
      if N_Capt > 0 then
         for I in 0 .. N_Capt - 1 loop
            Next_Pos := Pos;
            Apply_Move (Next_Pos, Moves (I));
            S := -Quiesce (TT, Next_Pos, QDepth - 1, -Beta, -A);
            if S >= Beta then
               return Beta;
            end if;
            if S > A then
               A := S;
            end if;
         end loop;
      end if;
      return A;
   end Quiesce;

   ---------------------------------------------------------------------------
   -- Negamax with alpha-beta pruning and transposition table
   ---------------------------------------------------------------------------

   -- Null move reduction: depth reduction for null move pruning.
   Null_Move_R : constant := 2;

   -- Minimum depth for null move pruning to apply.
   Null_Move_Min_Depth : constant := 3;

   -- Whether the side to move has non-pawn material (required for
   -- null move pruning -- Avoids zugzwang false positives in endgames).
   function Has_Non_Pawn_Material
     (Pos   : Position_Type;
      Color : Color_Type) return Boolean
   is
      B : constant Bitboards_Type := Boards_For (Pos, Color);
   begin
      return B.Knights /= 0 or else B.Bishops /= 0
        or else B.Rooks /= 0 or else B.Queens /= 0;
   end Has_Non_Pawn_Material;

   -- Fail-hard: the returned score is clamped to the (Alpha, Beta)
   -- window. Mate scores and terminal nodes (mate / stalemate) are not
   -- stored in the TT.
   procedure Negamax
     (TT    : in out TT_Type;
      Pos   : Position_Type;
      Ply   : Natural;
      Depth : Natural;
      Alpha : Integer;
      Beta  : Integer;
      Score : out Integer)
   is
      Key      : Unsigned_64;
      E    : TT_Entry;
      Found    : Boolean;
      Moves    : Move_Array;
      Count    : Natural;
      Next_Pos : Position_Type;
      S        : Integer;
      A        : Integer;
      Best_Mv  : Move_Type;
      Has_Best : Boolean;
      Flag     : TT_Flag;
   begin
      if Depth = 0 then
         Score := Quiesce (TT, Pos, Max_Q_Depth, Alpha, Beta);
         return;
      end if;

      Key := Chess.Engine.Zobrist.Hash (Pos);
      TT_Probe (TT, Key, E, Found);

      -- TT cutoff: only entries searched at sufficient depth can cut.
      if Found and then E.Depth >= Depth then
         case E.Flag is
            when TT_Exact =>
               Score := E.Score;
               return;
            when TT_Lower_Bound =>
               if E.Score >= Beta then
                  Score := E.Score;
                  return;
               end if;
            when TT_Upper_Bound =>
               if E.Score <= Alpha then
                  Score := E.Score;
                  return;
               end if;
         end case;
      end if;

      Legal_Moves (Pos, Moves, Count);

      if Count = 0 then
         -- Terminal node: checkmate or stalemate. Not stored in the TT.
         if Is_In_Check (Pos, Player_Color (Pos.Side_To_Move)) then
            -- Checkmated: prefer faster mates (deeper remaining depth
            -- at the mated node means the mate was found sooner).
            Score := -Mate_Score - Integer (Depth);
         else
            Score := 0;
         end if;
         return;
      end if;

      -- Null move pruning: when not in check, at sufficient depth, and
      -- with non-pawn material, try passing the turn. If the reduced-
      -- depth search still fails high, the position is strong enough
      -- that we can prune without searching moves.
      if Depth >= Null_Move_Min_Depth
        and then not Is_In_Check (Pos, Player_Color (Pos.Side_To_Move))
        and then Has_Non_Pawn_Material
          (Pos, Player_Color (Pos.Side_To_Move))
      then
         declare
            Null_Pos   : Position_Type := Pos;
            Null_Score : Integer;
         begin
            -- Apply null move: flip side, clear en passant.
            Null_Pos.Side_To_Move := Flip_Player (Null_Pos.Side_To_Move);
            Null_Pos.En_Passant_Valid := False;
            Negamax
              (TT, Null_Pos, Ply + 1,
               Depth - 1 - Null_Move_R,
               -Beta, -Beta + 1, Null_Score);
            Null_Score := -Null_Score;
            if Null_Score >= Beta then
               Score := Beta;
               return;
            end if;
         end;
      end if;

      -- Even an entry too shallow for a cutoff still provides its best
      -- move for move ordering.
      if Found and then E.Has_Move then
         Order_Moves_TT (Pos, TT, Ply, E.Best_Move, Moves, Count);
      else
         Order_Moves (Pos, TT, Ply, Moves, Count);
      end if;

      A := Alpha;
      Best_Mv := Null_Move;
      Has_Best := False;

      for I in 0 .. Count - 1 loop
         Next_Pos := Pos;
         Apply_Move (Next_Pos, Moves (I));

         -- Principal Variation Search + Late Move Reduction.
         --
         -- First move (the PV move): full window, full depth.
         -- Later moves: null window (A, A+1) first -- in a well-ordered
         -- list most fail low and the narrow window prunes heavily.
         -- Only moves that beat alpha get re-searched:
         --   LMR path:  reduced depth → full depth null window → full window
         --   Normal path: full depth null window → full window
         declare
            Is_Quiet : constant Boolean :=
              not Is_Capture (Pos, Moves (I))
              and then Moves (I).Promotion = No_Promotion;
            Do_LMR   : constant Boolean :=
              Is_Quiet
              and then I >= 3
              and then Depth >= 3
              and then not Is_In_Check (Pos, Player_Color (Pos.Side_To_Move));
         begin
            if I = 0 then
               -- PV move: full window, full depth.
               Negamax (TT, Next_Pos, Ply + 1, Depth - 1, -Beta, -A, S);
               S := -S;
            elsif Do_LMR then
               -- LMR: reduced depth, null window.
               Negamax
                 (TT, Next_Pos, Ply + 1, Depth - 2,
                  -A - 1, -A, S);
               S := -S;
               if S > A then
                  -- Beat alpha at reduced depth: full depth, null window.
                  Negamax
                    (TT, Next_Pos, Ply + 1, Depth - 1,
                     -A - 1, -A, S);
                  S := -S;
                  if S > A and then S < Beta then
                     -- Still promising: full window for the exact score.
                     Negamax
                       (TT, Next_Pos, Ply + 1, Depth - 1,
                        -Beta, -A, S);
                     S := -S;
                  end if;
               end if;
            else
               -- PVS: full depth, null window first.
               Negamax (TT, Next_Pos, Ply + 1, Depth - 1, -A - 1, -A, S);
               S := -S;
               if S > A and then S < Beta then
                  -- Failed high but not a beta cutoff: full window.
                  Negamax (TT, Next_Pos, Ply + 1, Depth - 1, -Beta, -A, S);
                  S := -S;
               end if;
            end if;
         end;

         if S >= Beta then
            -- Beta cutoff (fail-hard): the refutation move is stored.
            -- For quiet moves, record as killer and update history.
            if not Is_Capture (Pos, Moves (I))
              and then Moves (I).Promotion = No_Promotion
            then
               if Ply < Max_Ply then
                  -- Shift killers: second becomes first, new becomes first.
                  if TT.Killers (Ply, 1) /= Moves (I) then
                     TT.Killers (Ply, 2) := TT.Killers (Ply, 1);
                     TT.Killers (Ply, 1) := Moves (I);
                  end if;
               end if;
               declare
                  From_Idx : constant Natural := Square_Index (Moves (I).Source);
                  To_Idx   : constant Natural := Square_Index (Moves (I).Target);
               begin
                  -- History heuristic: increment with depth-squared bonus.
                  TT.History (From_Idx, To_Idx) :=
                    TT.History (From_Idx, To_Idx) + Depth * Depth;
               end;
            end if;
            A := Beta;
            Best_Mv := Moves (I);
            Has_Best := True;
            exit;
         end if;
         if S > A then
            A := S;
            Best_Mv := Moves (I);
            Has_Best := True;
         end if;
      end loop;

      Score := A;

      if not Is_Mate_Score (Score) then
         if Score <= Alpha then
            Flag := TT_Upper_Bound;
         elsif Score >= Beta then
            Flag := TT_Lower_Bound;
         else
            Flag := TT_Exact;
         end if;
         TT_Store
           (TT,
            (Key       => Key,
             Depth     => Depth,
             Score     => Score,
             Flag      => Flag,
             Best_Move => Best_Mv,
             Has_Move  => Has_Best));
      end if;
   end Negamax;

   ---------------------------------------------------------------------------
   -- Root search
   ---------------------------------------------------------------------------

   -- Find the best move at the given depth. A probe hit with an exact
   -- score at sufficient depth returns the stored best move immediately;
   -- otherwise all root moves are searched (the first with a full
   -- window, the rest with the best score so far as the lower bound)
   -- and the result is stored as an exact entry.
   procedure Best_Move
     (TT      : in out TT_Type;
      Pos     : Position_Type;
      Depth   : Natural;
      M       : out Move_Type;
      Success : out Boolean;
      Score   : out Integer)
   is
      Key       : Unsigned_64;
      E     : TT_Entry;
      Found     : Boolean;
      Moves     : Move_Array;
      Count     : Natural;
      Next_Pos  : Position_Type;
      S         : Integer;
      Best_Mv   : Move_Type;
      Best_Score : Integer;
      A         : Integer;
      Child_Depth : Natural;
   begin
      Child_Depth := (if Depth = 0 then 0 else Depth - 1);
      Key := Chess.Engine.Zobrist.Hash (Pos);
      TT_Probe (TT, Key, E, Found);

      if Found
        and then E.Depth >= Depth
        and then E.Flag = TT_Exact
        and then E.Has_Move
        and then Is_Legal_Move (Pos, E.Best_Move)
      then
         M := E.Best_Move;
         Success := True;
         Score := E.Score;
         return;
      end if;

      Legal_Moves (Pos, Moves, Count);

      if Count = 0 then
         M := Null_Move;
         Success := False;
         Score := 0;
         return;
      end if;

      if Found and then E.Has_Move then
         Order_Moves_TT (Pos, TT, 0, E.Best_Move, Moves, Count);
      else
         Order_Moves (Pos, TT, 0, Moves, Count);
      end if;

      -- First move: full window.
      Next_Pos := Pos;
      Apply_Move (Next_Pos, Moves (0));
      Negamax (TT, Next_Pos, 1, Child_Depth, -Infinity, Infinity, S);
      Best_Score := -S;
      Best_Mv := Moves (0);
      A := Best_Score;

      -- Remaining moves: searched with the best score so far as alpha.
      if Count > 1 then
         for I in 1 .. Count - 1 loop
            Next_Pos := Pos;
            Apply_Move (Next_Pos, Moves (I));
            Negamax (TT, Next_Pos, 1, Child_Depth, -Infinity, -A, S);
            S := -S;
            if S > Best_Score then
               Best_Score := S;
               Best_Mv := Moves (I);
            end if;
            if S > A then
               A := S;
            end if;
         end loop;
      end if;

      -- The root window is open, so the best score is exact.
      if not Is_Mate_Score (Best_Score) then
         TT_Store
           (TT,
            (Key       => Key,
             Depth     => Depth,
             Score     => Best_Score,
             Flag      => TT_Exact,
             Best_Move => Best_Mv,
             Has_Move  => True));
      end if;

      M := Best_Mv;
      Success := True;
      Score := Best_Score;
   end Best_Move;

   ---------------------------------------------------------------------------
   -- Principal variation extraction
   ---------------------------------------------------------------------------

   -- Walk from the root position, following the stored best move at each
   -- node. Stops when no TT entry is found, the best move is illegal
   -- (hash collision guard), or the maximum length is reached.
   procedure Extract_PV
     (TT      : TT_Type;
      Pos     : Position_Type;
      Max_Len : Natural;
      PV      : out Move_Array;
      PV_Len  : out Natural)
   is
      P       : Position_Type := Pos;
      Next    : Position_Type;
      Key     : Unsigned_64;
      E   : TT_Entry;
      Found   : Boolean;
      N       : Natural := Max_Len;
      Count   : Natural := 0;
   begin
      PV := [others => Null_Move];
      while N > 0 and then Count < Max_Moves loop
         Key := Chess.Engine.Zobrist.Hash (P);
         TT_Probe (TT, Key, E, Found);
         if not Found
           or else not E.Has_Move
           or else not Is_Legal_Move (P, E.Best_Move)
         then
            exit;
         end if;
         PV (Count) := E.Best_Move;
         Count := Count + 1;
         Next := P;
         Apply_Move (Next, E.Best_Move);
         P := Next;
         N := N - 1;
      end loop;
      PV_Len := Count;
   end Extract_PV;

   ---------------------------------------------------------------------------
   -- Iterative deepening with time budget
   ---------------------------------------------------------------------------

   -- Searches depth 1, 2, 3... up to Max_Depth, stopping when the time
   -- budget is exhausted. Returns the best move from the last fully
   -- completed depth. A 10ms safety margin keeps us under the budget.
   -- Ported from Haskell bestMoveTimedWithTT.
   procedure Best_Move_Iterative
     (TT            : in out TT_Type;
      Pos           : Position_Type;
      Max_Depth     : Natural;
      Budget_MS     : Natural;
      M             : out Move_Type;
      Success       : out Boolean;
      Depth_Reached : out Natural;
      Score         : out Integer)
   is
      use type Ada.Real_Time.Time;
      use type Ada.Real_Time.Time_Span;

      Start_Time : constant Ada.Real_Time.Time := Ada.Real_Time.Clock;
      Safety_Margin_MS : constant := 10;
      Effective_Budget_MS : constant Natural :=
        (if Budget_MS > Safety_Margin_MS
         then Budget_MS - Safety_Margin_MS
         else Budget_MS);

      Best_So_Far : Move_Type;
      Found_Any   : Boolean := False;
      Last_Depth  : Natural := 0;
      Last_Score  : Integer := 0;

      function Elapsed_MS return Natural is
        (Natural (Ada.Real_Time.To_Duration
          (Ada.Real_Time.Clock - Start_Time) * 1000.0));
   begin
      M := Null_Move;
      Success := False;
      Depth_Reached := 0;
      Score := 0;

      for D in 1 .. Max_Depth loop
         if Found_Any and then Elapsed_MS >= Effective_Budget_MS then
            exit;
         end if;

         declare
            Iter_M     : Move_Type;
            Iter_OK    : Boolean;
            Iter_Score : Integer;
         begin
            Best_Move (TT, Pos, D, Iter_M, Iter_OK, Iter_Score);
            if Iter_OK then
               Best_So_Far := Iter_M;
               Found_Any := True;
               Last_Depth := D;
               Last_Score := Iter_Score;
            else
               exit;
            end if;
         end;
      end loop;

      if Found_Any then
         M := Best_So_Far;
         Success := True;
         Depth_Reached := Last_Depth;
         Score := Last_Score;
      end if;
   end Best_Move_Iterative;

   ---------------------------------------------------------------------------
   -- Parallel root search
   ---------------------------------------------------------------------------

   type Natural_Array is array (Natural range <>) of Natural;

   -- Protected collector for thread results.
   protected type Result_Collector (Expected : Positive) is
      procedure Submit
        (M     : Move_Type;
         Score : Integer;
         Depth : Natural;
         OK    : Boolean);
      entry Wait_All;
      procedure Get_Best
        (M     : out Move_Type;
         Score : out Integer;
         Depth : out Natural;
         OK    : out Boolean);
   private
      Received   : Natural := 0;
      Best_Score : Integer := -Infinity;
      Best_Mv    : Move_Type := Null_Move;
      Best_Depth : Natural := 0;
      Best_OK    : Boolean := False;
   end Result_Collector;

   protected body Result_Collector is
      procedure Submit
        (M     : Move_Type;
         Score : Integer;
         Depth : Natural;
         OK    : Boolean)
      is
      begin
         Received := Received + 1;
         if OK and then (not Best_OK or else Score > Best_Score) then
            Best_Score := Score;
            Best_Mv    := M;
            Best_Depth := Depth;
            Best_OK    := True;
         end if;
      end Submit;

      entry Wait_All when Received >= Expected is
      begin
         null;
      end Wait_All;

      procedure Get_Best
        (M     : out Move_Type;
         Score : out Integer;
         Depth : out Natural;
         OK    : out Boolean)
      is
      begin
         M     := Best_Mv;
         Score := Best_Score;
         Depth := Best_Depth;
         OK    := Best_OK;
      end Get_Best;
   end Result_Collector;

   -- Shared data passed to worker tasks via access types (task
   -- discriminants must be discrete or access types).
   type Position_Access is access constant Position_Type;
   type Move_Array_Access is access all Move_Array;
   type Natural_Array_Access is access all Natural_Array;
   procedure Free_Indices is new Ada.Unchecked_Deallocation
     (Natural_Array, Natural_Array_Access);

   -- One worker task: searches its assigned subset of root moves.
   task type Search_Worker
     (Collector    : not null access Result_Collector;
      Pos          : Position_Access;
      All_Moves    : Move_Array_Access;
      Move_Indices : Natural_Array_Access;
      Num_Moves    : Natural;
      Max_Depth    : Natural;
      Budget_MS    : Natural)
   is
   end Search_Worker;

   task body Search_Worker is
      TT_Access : TT_Access_Type := new TT_Type;
      Best_Mv   : Move_Type := Null_Move;
      Best_Scr  : Integer := -Infinity;
      Best_Dep  : Natural := 0;
      Found     : Boolean := False;

      use type Ada.Real_Time.Time;
      use type Ada.Real_Time.Time_Span;
      Start_Time : constant Ada.Real_Time.Time := Ada.Real_Time.Clock;
      Safety_Margin_MS : constant := 10;
      Effective_Budget_MS : constant Natural :=
        (if Budget_MS > Safety_Margin_MS
         then Budget_MS - Safety_Margin_MS
         else Budget_MS);

      function Elapsed_MS return Natural is
        (Natural (Ada.Real_Time.To_Duration
          (Ada.Real_Time.Clock - Start_Time) * 1000.0));
   begin
      Init_TT (TT_Access.all);

      for D in 1 .. Max_Depth loop
         exit when Found and then Elapsed_MS >= Effective_Budget_MS;
         exit when Num_Moves = 0;

         declare
            Iter_Best_Mv  : Move_Type := Null_Move;
            Iter_Best_Scr : Integer := -Infinity;
            Iter_Found    : Boolean := False;
            Next_Pos      : Position_Type;
            S             : Integer;
            A             : Integer := -Infinity;
            Child_Depth   : constant Natural := (if D = 0 then 0 else D - 1);
         begin
            for I in 1 .. Num_Moves loop
               Next_Pos := Pos.all;
               Apply_Move (Next_Pos, All_Moves.all (Move_Indices.all (I)));

               if I = 1 then
                  Negamax (TT_Access.all, Next_Pos, 1, Child_Depth,
                           -Infinity, Infinity, S);
                  S := -S;
               else
                  Negamax (TT_Access.all, Next_Pos, 1, Child_Depth,
                           -A - 1, -A, S);
                  S := -S;
                  if S > A then
                     Negamax (TT_Access.all, Next_Pos, 1, Child_Depth,
                              -Infinity, -A, S);
                     S := -S;
                  end if;
               end if;

               if S > Iter_Best_Scr then
                  Iter_Best_Scr := S;
                  Iter_Best_Mv  := All_Moves.all (Move_Indices.all (I));
                  Iter_Found    := True;
               end if;
               if S > A then
                  A := S;
               end if;
            end loop;

            if Iter_Found then
               Best_Mv  := Iter_Best_Mv;
               Best_Scr := Iter_Best_Scr;
               Best_Dep := D;
               Found    := True;
            else
               exit;
            end if;
         end;
      end loop;

      Collector.Submit (Best_Mv, Best_Scr, Best_Dep, Found);
      Free_TT (TT_Access);
   exception
      when others =>
         -- Never leave the collector hanging: submit failure.
         Collector.Submit (Null_Move, -Infinity, 0, False);
         Free_TT (TT_Access);
   end Search_Worker;

   type Worker_Access is access Search_Worker;
   procedure Free_Worker is new Ada.Unchecked_Deallocation
     (Search_Worker, Worker_Access);

   procedure Best_Move_Parallel
     (Pos           : Position_Type;
      Max_Depth     : Natural;
      Budget_MS     : Natural;
      Num_Threads   : Positive;
      M             : out Move_Type;
      Success       : out Boolean;
      Depth_Reached : out Natural;
      Score         : out Integer)
   is
      Moves     : aliased Move_Array;
      Count     : Natural;
      Key       : Unsigned_64;
      E         : TT_Entry;
      Found_TT  : Boolean;
   begin
      M := Null_Move;
      Success := False;
      Depth_Reached := 0;
      Score := 0;

      if Num_Threads = 1 then
         declare
            TT_Access : TT_Access_Type := new TT_Type;
         begin
            Init_TT (TT_Access.all);
            Best_Move_Iterative
              (TT_Access.all, Pos, Max_Depth, Budget_MS,
               M, Success, Depth_Reached, Score);
            Free_TT (TT_Access);
         end;
         return;
      end if;

      Legal_Moves (Pos, Moves, Count);
      if Count = 0 then
         return;
      end if;

      -- Order root moves using a temporary TT for TT-move priority.
      declare
         Temp_TT : TT_Access_Type := new TT_Type;
      begin
         Init_TT (Temp_TT.all);
         Key := Chess.Engine.Zobrist.Hash (Pos);
         TT_Probe (Temp_TT.all, Key, E, Found_TT);
         if Found_TT and then E.Has_Move then
            Order_Moves_TT (Pos, Temp_TT.all, 0, E.Best_Move, Moves, Count);
         else
            Order_Moves (Pos, Temp_TT.all, 0, Moves, Count);
         end if;
         Free_TT (Temp_TT);
      end;

      declare
         Num_Workers : constant Positive := Positive'Min (Num_Threads, Count);
         Collector   : aliased Result_Collector (Num_Workers);
         Workers     : array (0 .. Num_Workers - 1) of Worker_Access;
         Indices_Arr : array (0 .. Num_Workers - 1) of Natural_Array_Access;
         Pos_Copy    : aliased Position_Type := Pos;
         Pos_Access  : constant Position_Access := Pos_Copy'Unchecked_Access;
         Moves_Access : constant Move_Array_Access := Moves'Unchecked_Access;
      begin
         for W in Workers'Range loop
            declare
               My_Cap     : constant Natural :=
                 (Count + Num_Workers - 1 - W) / Num_Workers;
               My_Indices : constant Natural_Array_Access :=
                 new Natural_Array (1 .. My_Cap);
               My_Count   : Natural := 0;
            begin
               for I in 0 .. Count - 1 loop
                  if I mod Num_Workers = W then
                     My_Count := My_Count + 1;
                     My_Indices.all (My_Count) := I;
                  end if;
               end loop;

               Indices_Arr (W) := My_Indices;
               Workers (W) := new Search_Worker
                 (Collector => Collector'Unchecked_Access,
                  Pos          => Pos_Access,
                  All_Moves    => Moves_Access,
                  Move_Indices => My_Indices,
                  Num_Moves    => My_Count,
                  Max_Depth    => Max_Depth,
                  Budget_MS    => Budget_MS);
            end;
         end loop;

         Collector.Wait_All;
         Collector.Get_Best (M, Score, Depth_Reached, Success);

         -- Wait for worker tasks to fully terminate, then free their
         -- task objects (stacks) and indices arrays.  Without this,
         -- each move leaks N task stacks.
         for W in Workers'Range loop
            while not Workers (W).all'Terminated loop
               delay 0.001;
            end loop;
            Free_Worker (Workers (W));
            Free_Indices (Indices_Arr (W));
         end loop;
      end;
   end Best_Move_Parallel;

end Chess.Engine.Search;
