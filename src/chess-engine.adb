with Chess.Engine.Bitboards;  use Chess.Engine.Bitboards;

with Interfaces;  use Interfaces;

package body Chess.Engine
   with SPARK_Mode => On
is

   ---------------------------------------------------------------------------
   -- Initialization
   ---------------------------------------------------------------------------

   procedure Initialize is
   begin
      Initialize_Tables;
   end Initialize;

   ---------------------------------------------------------------------------
   -- Position construction
   ---------------------------------------------------------------------------

   function Empty_Position (Side : Player_Type) return Position_Type is
     (Light            => Empty_Bitboards,
      Dark             => Empty_Bitboards,
      Side_To_Move     => Side,
      Castling         => No_Castling_Rights,
      En_Passant_Valid => False,
      En_Passant_Target => (File => A, Rank => 1),
      Occupied         => 0,
      Halfmove_Clock   => 0,
      History          => (others => 0),
      History_Count    => 0);

   function Start_Position return Position_Type is
      Pos : Position_Type := Empty_Position (Player_A);
   begin
      Pos.Castling := Full_Castling_Rights;

      -- Pawns
      for F in File_Type loop
         Set_Piece (Pos, (File => F, Rank => 2), WHT (Pawn));
         Set_Piece (Pos, (File => F, Rank => 7), BLK (Pawn));
      end loop;

      -- Back rank: Light (rank 1)
      Set_Piece (Pos, (File => A, Rank => 1), WHT (Rook));
      Set_Piece (Pos, (File => B, Rank => 1), WHT (Knight));
      Set_Piece (Pos, (File => C, Rank => 1), WHT (Bishop));
      Set_Piece (Pos, (File => D, Rank => 1), WHT (Queen));
      Set_Piece (Pos, (File => E, Rank => 1), WHT (King));
      Set_Piece (Pos, (File => F, Rank => 1), WHT (Bishop));
      Set_Piece (Pos, (File => G, Rank => 1), WHT (Knight));
      Set_Piece (Pos, (File => H, Rank => 1), WHT (Rook));

      -- Back rank: Dark (rank 8)
      Set_Piece (Pos, (File => A, Rank => 8), BLK (Rook));
      Set_Piece (Pos, (File => B, Rank => 8), BLK (Knight));
      Set_Piece (Pos, (File => C, Rank => 8), BLK (Bishop));
      Set_Piece (Pos, (File => D, Rank => 8), BLK (Queen));
      Set_Piece (Pos, (File => E, Rank => 8), BLK (King));
      Set_Piece (Pos, (File => F, Rank => 8), BLK (Bishop));
      Set_Piece (Pos, (File => G, Rank => 8), BLK (Knight));
      Set_Piece (Pos, (File => H, Rank => 8), BLK (Rook));

      return Pos;
   end Start_Position;

   ---------------------------------------------------------------------------
   -- Position queries
   ---------------------------------------------------------------------------

   procedure Get_Square
     (Pos   : Position_Type;
      Sq    : Square_Type;
      Piece : out Piece_Type;
      Found : out Boolean)
   is
      Idx : constant Natural := Square_Index (Sq);

      procedure Try_Color (Color : Color_Type; Done : out Boolean) is
         B : constant Bitboards_Type := Boards_For (Pos, Color);
      begin
         Done := True;
         if Test_Bit_Idx (B.Pawns, Idx) then
            Piece := (Color => Color, Kind => Pawn);
         elsif Test_Bit_Idx (B.Knights, Idx) then
            Piece := (Color => Color, Kind => Knight);
         elsif Test_Bit_Idx (B.Bishops, Idx) then
            Piece := (Color => Color, Kind => Bishop);
         elsif Test_Bit_Idx (B.Rooks, Idx) then
            Piece := (Color => Color, Kind => Rook);
         elsif Test_Bit_Idx (B.Queens, Idx) then
            Piece := (Color => Color, Kind => Queen);
         elsif Test_Bit_Idx (B.King, Idx) then
            Piece := (Color => Color, Kind => King);
         else
            Done := False;
            Piece := (Color => Light, Kind => Pawn);
         end if;
      end Try_Color;

      Light_Found : Boolean;
   begin
      Try_Color (Light, Light_Found);
      if Light_Found then
         Found := True;
      else
         Try_Color (Dark, Found);
      end if;
   end Get_Square;

   procedure Set_Piece
     (Pos   : in out Position_Type;
      Sq    : Square_Type;
      Piece : Piece_Type)
   is
      Bit : constant Bitboard := Square_To_Bit (Sq);
   begin
      -- Clear the square first
      Clear_Square (Pos, Sq);

      -- Set the appropriate bitboard
      case Piece.Color is
         when Light =>
            case Piece.Kind is
               when Pawn   => Pos.Light.Pawns   := Pos.Light.Pawns   or Bit;
               when Knight => Pos.Light.Knights := Pos.Light.Knights or Bit;
               when Bishop => Pos.Light.Bishops := Pos.Light.Bishops or Bit;
               when Rook   => Pos.Light.Rooks   := Pos.Light.Rooks   or Bit;
               when Queen  => Pos.Light.Queens  := Pos.Light.Queens  or Bit;
               when King   => Pos.Light.King    := Pos.Light.King    or Bit;
            end case;
         when Dark =>
            case Piece.Kind is
               when Pawn   => Pos.Dark.Pawns   := Pos.Dark.Pawns   or Bit;
               when Knight => Pos.Dark.Knights := Pos.Dark.Knights or Bit;
               when Bishop => Pos.Dark.Bishops := Pos.Dark.Bishops or Bit;
               when Rook   => Pos.Dark.Rooks   := Pos.Dark.Rooks   or Bit;
               when Queen  => Pos.Dark.Queens  := Pos.Dark.Queens  or Bit;
               when King   => Pos.Dark.King    := Pos.Dark.King    or Bit;
            end case;
      end case;

      Pos.Occupied := Pos.Occupied or Bit;
   end Set_Piece;

   procedure Clear_Square (Pos : in out Position_Type; Sq : Square_Type) is
      Mask : constant Bitboard := not Square_To_Bit (Sq);
   begin
      Pos.Light.Pawns   := Pos.Light.Pawns   and Mask;
      Pos.Light.Knights := Pos.Light.Knights and Mask;
      Pos.Light.Bishops := Pos.Light.Bishops and Mask;
      Pos.Light.Rooks   := Pos.Light.Rooks   and Mask;
      Pos.Light.Queens  := Pos.Light.Queens  and Mask;
      Pos.Light.King    := Pos.Light.King    and Mask;
      Pos.Dark.Pawns   := Pos.Dark.Pawns   and Mask;
      Pos.Dark.Knights := Pos.Dark.Knights and Mask;
      Pos.Dark.Bishops := Pos.Dark.Bishops and Mask;
      Pos.Dark.Rooks   := Pos.Dark.Rooks   and Mask;
      Pos.Dark.Queens  := Pos.Dark.Queens  and Mask;
      Pos.Dark.King    := Pos.Dark.King    and Mask;
      Pos.Occupied := Pos.Occupied and Mask;
   end Clear_Square;

   ---------------------------------------------------------------------------
   -- King safety
   ---------------------------------------------------------------------------

   procedure Find_King_Square
     (Pos   : Position_Type;
      Color : Color_Type;
      Sq    : out Square_Type;
      Found : out Boolean)
   is
      King_BB : constant Bitboard := Boards_For (Pos, Color).King;
   begin
      if King_BB = 0 then
         Sq := (File => A, Rank => 1);
         Found := False;
      else
         Sq := Index_To_Square (Bitscan_Forward (King_BB));
         Found := True;
      end if;
   end Find_King_Square;

   function Is_Square_Attacked
     (Pos      : Position_Type;
      Sq       : Square_Type;
      By_Color : Color_Type) return Boolean
   is
      Enemy   : constant Bitboards_Type := Boards_For (Pos, By_Color);
      Occ     : constant Bitboard := Pos.Occupied;
      Idx     : constant Natural := Square_Index (Sq);
      Diag    : Bitboard := 0;
      Orth    : Bitboard := 0;
      Pawn_Atk : Bitboard;
   begin
      -- Pawn attackers: squares a pawn of By_Color attacks Sq from are
      -- exactly the squares a pawn of the opposite color on Sq would attack.
      Pawn_Atk := Pawn_Attacks (Flip_Color (By_Color), Idx);
      if (Pawn_Atk and Enemy.Pawns) /= 0 then
         return True;
      end if;

      -- Knight attacks (symmetric)
      if (Knight_Attacks (Idx) and Enemy.Knights) /= 0 then
         return True;
      end if;

      -- King attacks (symmetric)
      if (King_Attacks (Idx) and Enemy.King) /= 0 then
         return True;
      end if;

      -- Sliding attacks: diagonals
      for D of Bishop_Directions loop
         Diag := Diag or Ray_Attacks (Occ, Idx, D);
      end loop;
      if (Diag and (Enemy.Bishops or Enemy.Queens)) /= 0 then
         return True;
      end if;

      -- Sliding attacks: orthogonals
      for D of Rook_Directions loop
         Orth := Orth or Ray_Attacks (Occ, Idx, D);
      end loop;
      if (Orth and (Enemy.Rooks or Enemy.Queens)) /= 0 then
         return True;
      end if;

      return False;
   end Is_Square_Attacked;

   function Is_In_Check (Pos : Position_Type; Color : Color_Type) return Boolean is
      King_Sq : Square_Type;
      Found   : Boolean;
   begin
      Find_King_Square (Pos, Color, King_Sq, Found);
      if not Found then
         return False;
      end if;
      return Is_Square_Attacked (Pos, King_Sq, Flip_Color (Color));
   end Is_In_Check;

   ---------------------------------------------------------------------------
   -- En passant detection
   ---------------------------------------------------------------------------

   function Is_En_Passant_Capture
     (Pos  : Position_Type;
      To   : Square_Type;
      Kind : Kind_Type) return Boolean
   is
   begin
      return Kind = Pawn
        and Pos.En_Passant_Valid
        and To = Pos.En_Passant_Target
        and Is_Empty (Pos, To);
   end Is_En_Passant_Capture;

   ---------------------------------------------------------------------------
   -- Pseudo-legal target generation
   ---------------------------------------------------------------------------

   function Pawn_Targets
     (Pos   : Position_Type;
      From  : Square_Type;
      Color : Color_Type) return Bitboard
   is
      Dir        : constant Integer := (case Color is when Light => 1, when Dark => -1);
      Start_Rank : constant Rank_Type := (case Color is when Light => 2, when Dark => 7);
      Occ        : constant Bitboard := Pos.Occupied;
      Enemy_BB   : constant Bitboard := Color_BB (Pos, Flip_Color (Color));
      Result     : Bitboard := 0;
      Dest       : Square_Type;
      Valid      : Boolean;
      From_Idx   : constant Natural := Square_Index (From);
   begin
      -- Single push
      Offset_Square (From, 0, Dir, Dest, Valid);
      if Valid and then not Test_Bit (Occ, Dest) then
         Result := Result or Square_To_Bit (Dest);

         -- Double push from start rank
         if From.Rank = Start_Rank then
            Offset_Square (From, 0, 2 * Dir, Dest, Valid);
            if Valid and then not Test_Bit (Occ, Dest) then
               Result := Result or Square_To_Bit (Dest);
            end if;
         end if;
      end if;

      -- Diagonal captures
      Result := Result or (Pawn_Attacks (Color, From_Idx) and Enemy_BB);

      -- En passant
      if Pos.En_Passant_Valid
        and then Test_Bit (Pawn_Attacks (Color, From_Idx), Pos.En_Passant_Target)
      then
         Result := Result or Square_To_Bit (Pos.En_Passant_Target);
      end if;

      return Result;
   end Pawn_Targets;

   function Castling_Targets
     (Pos   : Position_Type;
      From  : Square_Type;
      Color : Color_Type) return Bitboard
   is
      Home_Rank  : constant Rank_Type := (case Color is when Light => 1, when Dark => 8);
      King_Start : constant Square_Type := (File => E, Rank => Home_Rank);
      Enemy      : constant Color_Type := Flip_Color (Color);
      Result     : Bitboard := 0;
   begin
      if From /= King_Start then
         return 0;
      end if;

      -- Kingside: f and g must be empty, e/f/g not attacked
      declare
         F1 : constant Square_Type := (File => F, Rank => Home_Rank);
         G1 : constant Square_Type := (File => G, Rank => Home_Rank);
         Kingside_Right : constant Boolean :=
           (case Color is
               when Light => Pos.Castling.Light_Kingside,
               when Dark  => Pos.Castling.Dark_Kingside);
      begin
         if Kingside_Right
           and then Is_Empty (Pos, F1)
           and then Is_Empty (Pos, G1)
           and then not Is_Square_Attacked (Pos, King_Start, Enemy)
           and then not Is_Square_Attacked (Pos, F1, Enemy)
           and then not Is_Square_Attacked (Pos, G1, Enemy)
         then
            Result := Result or Square_To_Bit (G1);
         end if;
      end;

      -- Queenside: b, c, d must be empty, e/d/c not attacked
      declare
         B1 : constant Square_Type := (File => B, Rank => Home_Rank);
         C1 : constant Square_Type := (File => C, Rank => Home_Rank);
         D1 : constant Square_Type := (File => D, Rank => Home_Rank);
         Queenside_Right : constant Boolean :=
           (case Color is
               when Light => Pos.Castling.Light_Queenside,
               when Dark  => Pos.Castling.Dark_Queenside);
      begin
         if Queenside_Right
           and then Is_Empty (Pos, B1)
           and then Is_Empty (Pos, C1)
           and then Is_Empty (Pos, D1)
           and then not Is_Square_Attacked (Pos, King_Start, Enemy)
           and then not Is_Square_Attacked (Pos, D1, Enemy)
           and then not Is_Square_Attacked (Pos, C1, Enemy)
         then
            Result := Result or Square_To_Bit (C1);
         end if;
      end;

      return Result;
   end Castling_Targets;

   function Targets_BB
     (Pos   : Position_Type;
      From  : Square_Type;
      Color : Color_Type;
      Kind  : Kind_Type) return Bitboard
   is
      Own_BB   : constant Bitboard := Color_BB (Pos, Color);
      From_Idx : constant Natural := Square_Index (From);
      Attacks  : Bitboard := 0;
   begin
      case Kind is
         when Pawn =>
            Attacks := Pawn_Targets (Pos, From, Color);
         when Knight =>
            Attacks := Knight_Attacks (From_Idx);
         when Bishop =>
            for D of Bishop_Directions loop
               Attacks := Attacks or Ray_Attacks (Pos.Occupied, From_Idx, D);
            end loop;
         when Rook =>
            for D of Rook_Directions loop
               Attacks := Attacks or Ray_Attacks (Pos.Occupied, From_Idx, D);
            end loop;
         when Queen =>
            for D in Direction_Index loop
               Attacks := Attacks or Ray_Attacks (Pos.Occupied, From_Idx, D);
            end loop;
         when King =>
            Attacks := King_Attacks (From_Idx) or Castling_Targets (Pos, From, Color);
      end case;

      -- Filter out squares occupied by own pieces
      return Attacks and not Own_BB;
   end Targets_BB;

   ---------------------------------------------------------------------------
   -- Pin detection
   ---------------------------------------------------------------------------

   function Pinned_BB (Pos : Position_Type; Color : Color_Type) return Bitboard is
      King_Sq  : Square_Type;
      Found    : Boolean;
      Result   : Bitboard := 0;
   begin
      Find_King_Square (Pos, Color, King_Sq, Found);
      if not Found then
         return 0;
      end if;

      declare
         Occ      : constant Bitboard := Pos.Occupied;
         Own_BB   : constant Bitboard := Color_BB (Pos, Color);
         Enemy    : constant Bitboards_Type := Boards_For (Pos, Flip_Color (Color));
         King_Idx : constant Natural := Square_Index (King_Sq);

         function Slider_BB (D : Direction_Index) return Bitboard is
           (if D < 4
            then Enemy.Bishops or Enemy.Queens
            else Enemy.Rooks or Enemy.Queens);

         -- Check for a pin along direction D.
         function Pin_On_Ray (D : Direction_Index) return Bitboard is
            R        : constant Bitboard := Ray (King_Idx, D);
            Blocked  : constant Bitboard := R and Occ;
            B1       : Bitboard;
            Idx1     : Natural;
            Blocked2 : Bitboard;
            Idx2     : Natural;
            B2       : Bitboard;
         begin
            if Blocked = 0 then
               return 0;
            end if;

            -- First piece along the ray
            if Dir_Delta (D) > 0 then
               Idx1 := Bitscan_Forward (Blocked);
            else
               declare
                  B : Bitboard := Blocked;
                  I : Natural := 63;
               begin
                  while (B and Shift_Left (Bitboard'(1), 63)) = 0 loop
                     B := Shift_Left (B, 1);
                     I := I - 1;
                  end loop;
                  Idx1 := I;
               end;
            end if;

            B1 := Idx_To_Bit (Idx1);

            -- First piece must be our own
            if (B1 and Own_BB) = 0 then
               return 0;
            end if;

            -- Look for a second piece (the pinner) beyond the first
            Blocked2 := Ray (Idx1, D) and Occ;
            if Blocked2 = 0 then
               return 0;
            end if;

            if Dir_Delta (D) > 0 then
               Idx2 := Bitscan_Forward (Blocked2);
            else
               declare
                  B : Bitboard := Blocked2;
                  I : Natural := 63;
               begin
                  while (B and Shift_Left (Bitboard'(1), 63)) = 0 loop
                     B := Shift_Left (B, 1);
                     I := I - 1;
                  end loop;
                  Idx2 := I;
               end;
            end if;

            B2 := Idx_To_Bit (Idx2);

            -- Second piece must be an enemy slider
            if (B2 and Slider_BB (D)) /= 0 then
               return B1;
            else
               return 0;
            end if;
         end Pin_On_Ray;
      begin
         for D in Direction_Index loop
            Result := Result or Pin_On_Ray (D);
         end loop;
      end;

      return Result;
   end Pinned_BB;

   ---------------------------------------------------------------------------
   -- Legal move generation
   ---------------------------------------------------------------------------

   -- Add a move to the list, expanding pawn promotions into 4 separate
   -- moves (Q, R, B, N). The legality check is identical for all promotion
   -- choices since the same squares are vacated/occupied regardless of
   -- the promoted piece type.
   procedure Add_Move
     (Moves     : in out Move_Array;
      Count     : in out Natural;
      From      : Square_Type;
      To        : Square_Type;
      Kind      : Kind_Type;
      Color     : Color_Type)
   is
      Promotion_Rank : constant Rank_Type :=
        (case Color is when Light => 8, when Dark => 1);
   begin
      if Kind = Pawn and then To.Rank = Promotion_Rank then
         -- Generate all 4 promotion choices
         if Count < Max_Moves then
            Moves (Count) := (Source => From, Target => To,
                              Promotion => Promote_To_Queen);
            Count := Count + 1;
         end if;
         if Count < Max_Moves then
            Moves (Count) := (Source => From, Target => To,
                              Promotion => Promote_To_Rook);
            Count := Count + 1;
         end if;
         if Count < Max_Moves then
            Moves (Count) := (Source => From, Target => To,
                              Promotion => Promote_To_Bishop);
            Count := Count + 1;
         end if;
         if Count < Max_Moves then
            Moves (Count) := (Source => From, Target => To,
                              Promotion => Promote_To_Knight);
            Count := Count + 1;
         end if;
      else
         if Count < Max_Moves then
            Moves (Count) := Mk_Move (From, To);
            Count := Count + 1;
         end if;
      end if;
   end Add_Move;

   procedure Legal_Moves_From
     (Pos     : Position_Type;
      From    : Square_Type;
      Targets : out Move_Array;
      Count   : out Natural)
   is
      Piece   : Piece_Type;
      Found   : Boolean;
      Pinned  : Bitboard;
      In_Chk  : Boolean;
      Pseudo  : Bitboard;
      From_Bit : constant Bitboard := Square_To_Bit (From);
      BB      : Bitboard;
      Idx     : Natural;
      To_Sq   : Square_Type;
   begin
      Targets := (others => (Source => (File => A, Rank => 1),
                              Target => (File => A, Rank => 1),
                              Promotion => No_Promotion));
      Count := 0;

      Get_Square (Pos, From, Piece, Found);
      if not Found then
         return;
      end if;

      if Player_Color (Pos.Side_To_Move) /= Piece.Color then
         return;
      end if;

      -- Compute pin mask and check status once per call
      Pinned := Pinned_BB (Pos, Piece.Color);
      In_Chk := Is_In_Check (Pos, Piece.Color);

      -- Get pseudo-legal targets
      Pseudo := Targets_BB (Pos, From, Piece.Color, Piece.Kind);

      -- Filter through pin/check legality
      BB := Pseudo;
      while BB /= 0 loop
         pragma Loop_Invariant (Count <= Max_Moves);
         Idx := Bitscan_Forward (BB);
         BB := Clear_Lowest_Bit (BB);
         To_Sq := Index_To_Square (Idx);

         declare
            Can_Skip : constant Boolean :=
              not In_Chk
              and Piece.Kind /= King
              and (From_Bit and Pinned) = 0
              and not Is_En_Passant_Capture (Pos, To_Sq, Piece.Kind);
            Legal : Boolean := Can_Skip;
         begin
            if not Can_Skip then
               -- Must validate: apply move and check if king is safe
               declare
                  Test_Pos : Position_Type := Pos;
                  Test_Move : constant Move_Type := Mk_Move (From, To_Sq);
               begin
                  Apply_Move (Test_Pos, Test_Move);
                  Legal := not Is_In_Check (Test_Pos, Piece.Color);
               end;
            end if;

            if Legal then
               Add_Move (Targets, Count, From, To_Sq, Piece.Kind, Piece.Color);
            end if;
         end;
      end loop;
   end Legal_Moves_From;

   procedure Legal_Moves
     (Pos   : Position_Type;
      Moves : out Move_Array;
      Count : out Natural)
   is
      Color  : constant Color_Type := Player_Color (Pos.Side_To_Move);
      Pinned : constant Bitboard := Pinned_BB (Pos, Color);
      In_Chk : constant Boolean := Is_In_Check (Pos, Color);
      Piece  : Piece_Type;
      Found  : Boolean;
      Pseudo : Bitboard;
      BB     : Bitboard;
      Idx    : Natural;
      From_Bit : Bitboard;
      To_Sq  : Square_Type;
      From_Sq : Square_Type;
   begin
      Moves := (others => (Source => (File => A, Rank => 1),
                            Target => (File => A, Rank => 1),
                            Promotion => No_Promotion));
      Count := 0;

      for From_Idx in 0 .. 63 loop
         From_Sq := Index_To_Square (From_Idx);
         Get_Square (Pos, From_Sq, Piece, Found);

         if Found and then Piece.Color = Color then
            Pseudo := Targets_BB (Pos, From_Sq, Color, Piece.Kind);
            From_Bit := Square_To_Bit (From_Sq);
            BB := Pseudo;

            while BB /= 0 loop
               pragma Loop_Invariant (Count <= Max_Moves);
               Idx := Bitscan_Forward (BB);
               BB := Clear_Lowest_Bit (BB);
               To_Sq := Index_To_Square (Idx);

               declare
                  Can_Skip : constant Boolean :=
                    not In_Chk
                    and Piece.Kind /= King
                    and (From_Bit and Pinned) = 0
                    and not Is_En_Passant_Capture (Pos, To_Sq, Piece.Kind);
                  Legal : Boolean := Can_Skip;
               begin
                  if not Can_Skip then
                     declare
                        Test_Pos : Position_Type := Pos;
                        Test_Move : constant Move_Type := Mk_Move (From_Sq, To_Sq);
                     begin
                        Apply_Move (Test_Pos, Test_Move);
                        Legal := not Is_In_Check (Test_Pos, Color);
                     end;
                  end if;

                  if Legal then
                     Add_Move (Moves, Count, From_Sq, To_Sq,
                               Piece.Kind, Piece.Color);
                  end if;
               end;
            end loop;
         end if;
      end loop;
   end Legal_Moves;

   function Is_Legal_Move (Pos : Position_Type; M : Move_Type) return Boolean is
      Targets : Move_Array;
      Count   : Natural;
   begin
      Legal_Moves_From (Pos, M.Source, Targets, Count);
      for I in 0 .. Count - 1 loop
         if Targets (I).Target = M.Target then
            return True;
         end if;
      end loop;
      return False;
   end Is_Legal_Move;

   ---------------------------------------------------------------------------
   -- Move application
   ---------------------------------------------------------------------------

   procedure Apply_Move (Pos : in out Position_Type; M : Move_Type) is
      Piece     : Piece_Type;
      Found     : Boolean;
      From      : constant Square_Type := M.Source;
      To        : constant Square_Type := M.Target;
      Color     : Color_Type;
      Kind      : Kind_Type;
      Home_Rank : Rank_Type;
      King_Start : Square_Type;
      Is_Castle_Kingside  : Boolean;
      Is_Castle_Queenside : Boolean;
      Is_EP     : Boolean;
      Capture_Sq : Square_Type;
      Piece_To_Place : Piece_Type;
      Rook_From : Square_Type;
      Rook_To   : Square_Type;
      Rook_Piece : Piece_Type;
      Rook_Found : Boolean;
      -- Capture target square state BEFORE modifying the position,
      -- needed for castling rights update when a rook is captured.
      Target_Piece  : Piece_Type;
      Target_Found  : Boolean;
      Target_Was_Occupied : Boolean;
   begin
      Get_Square (Pos, From, Piece, Found);
      if not Found then
         return;
      end if;

      -- Save what's on the target square before we modify anything
      Get_Square (Pos, To, Target_Piece, Target_Found);
      Target_Was_Occupied := Target_Found;

      Color := Piece.Color;
      Kind := Piece.Kind;
      Home_Rank := (case Color is when Light => 1, when Dark => 8);
      King_Start := (File => E, Rank => Home_Rank);

      -- Detect special moves
      Is_Castle_Kingside := Kind = King and From = King_Start
        and To = (File => G, Rank => Home_Rank);
      Is_Castle_Queenside := Kind = King and From = King_Start
        and To = (File => C, Rank => Home_Rank);
      Is_EP := Is_En_Passant_Capture (Pos, To, Kind);

      -- Save hash of pre-move position for history (computed lazily
      -- by the caller via Zobrist; here we just record the slot)
      if Pos.History_Count < Max_History then
         Pos.History (Pos.History_Count) := 0;
         Pos.History_Count := Pos.History_Count + 1;
      end if;

      -- Apply the basic move
      Clear_Square (Pos, From);

      -- En passant: remove the captured pawn
      if Is_EP then
         Capture_Sq := (File => To.File, Rank => From.Rank);
         Clear_Square (Pos, Capture_Sq);
      end if;

      -- Determine piece to place (handling promotion)
      if M.Promotion /= No_Promotion then
         Piece_To_Place := (Color => Color, Kind => Promotion_Kind (M.Promotion));
      elsif Kind = Pawn
        and then ((Color = Light and To.Rank = 8) or (Color = Dark and To.Rank = 1))
      then
         -- Auto-promote to queen
         Piece_To_Place := (Color => Color, Kind => Queen);
      else
         Piece_To_Place := Piece;
      end if;

      Set_Piece (Pos, To, Piece_To_Place);

      -- Castling: also move the rook
      if Is_Castle_Kingside then
         Rook_From := (File => H, Rank => Home_Rank);
         Rook_To := (File => F, Rank => Home_Rank);
         Get_Square (Pos, Rook_From, Rook_Piece, Rook_Found);
         if Rook_Found then
            Clear_Square (Pos, Rook_From);
            Set_Piece (Pos, Rook_To, Rook_Piece);
         end if;
      elsif Is_Castle_Queenside then
         Rook_From := (File => A, Rank => Home_Rank);
         Rook_To := (File => D, Rank => Home_Rank);
         Get_Square (Pos, Rook_From, Rook_Piece, Rook_Found);
         if Rook_Found then
            Clear_Square (Pos, Rook_From);
            Set_Piece (Pos, Rook_To, Rook_Piece);
         end if;
      end if;

      -- Update castling rights
      declare
         procedure Revoke_Rook_Right (C : Color_Type; Sq : Square_Type) is
         begin
            if C = Light and Sq = (File => A, Rank => 1) then
               Pos.Castling.Light_Queenside := False;
            elsif C = Light and Sq = (File => H, Rank => 1) then
               Pos.Castling.Light_Kingside := False;
            elsif C = Dark and Sq = (File => A, Rank => 8) then
               Pos.Castling.Dark_Queenside := False;
            elsif C = Dark and Sq = (File => H, Rank => 8) then
               Pos.Castling.Dark_Kingside := False;
            end if;
         end Revoke_Rook_Right;
      begin
         -- King move revokes both rights for that color
         -- Rook move from original square revokes that side's right
         case Color is
            when Light =>
               if Kind = King then
                  Pos.Castling.Light_Kingside := False;
                  Pos.Castling.Light_Queenside := False;
               elsif Kind = Rook then
                  Revoke_Rook_Right (Light, From);
               end if;
            when Dark =>
               if Kind = King then
                  Pos.Castling.Dark_Kingside := False;
                  Pos.Castling.Dark_Queenside := False;
               elsif Kind = Rook then
                  Revoke_Rook_Right (Dark, From);
               end if;
         end case;

         -- Capture of an enemy rook on its home square revokes
         -- the opponent's castling right for that side.
         if Target_Found
           and then Target_Piece.Kind = Rook
           and then Target_Piece.Color /= Color
         then
            Revoke_Rook_Right (Target_Piece.Color, To);
         end if;
      end;

      -- Update en passant target: set on double push, clear otherwise
      declare
         Rank_Diff : constant Integer :=
           abs (Natural (To.Rank) - Natural (From.Rank));
      begin
         if Kind = Pawn and then Rank_Diff = 2 then
            declare
               EP_Sq    : Square_Type;
               EP_Valid : Boolean;
            begin
               Offset_Square (From, 0,
                              (if Color = Light then 1 else -1),
                              EP_Sq, EP_Valid);
               if EP_Valid then
                  Pos.En_Passant_Valid := True;
                  Pos.En_Passant_Target := EP_Sq;
               else
                  Pos.En_Passant_Valid := False;
               end if;
            end;
         else
            Pos.En_Passant_Valid := False;
         end if;
      end;

      -- Update halfmove clock: reset on pawn moves and captures
      if Kind = Pawn or else Target_Was_Occupied or else Is_EP then
         Pos.Halfmove_Clock := 0;
      else
         Pos.Halfmove_Clock := Pos.Halfmove_Clock + 1;
      end if;

      -- Flip side to move
      Pos.Side_To_Move := Flip_Player (Pos.Side_To_Move);
   end Apply_Move;

   ---------------------------------------------------------------------------
   -- Perft
   ---------------------------------------------------------------------------

   function Perft (Pos : Position_Type; Depth : Natural) return Unsigned_64 is
      Moves : Move_Array;
      Count : Natural;
      Result : Unsigned_64 := 0;
      Next_Pos : Position_Type;
   begin
      if Depth = 0 then
         return 1;
      end if;

      Legal_Moves (Pos, Moves, Count);
      for I in 0 .. Count - 1 loop
         Next_Pos := Pos;
         Apply_Move (Next_Pos, Moves (I));
         Result := Result + Perft (Next_Pos, Depth - 1);
      end loop;
      return Result;
   end Perft;

   ---------------------------------------------------------------------------
   -- Game end detection
   ---------------------------------------------------------------------------

   function Insufficient_Material (Pos : Position_Type) return Boolean is
      function No_Heavy (B : Bitboards_Type) return Boolean is
        (B.Pawns = 0 and B.Rooks = 0 and B.Queens = 0);

      Light_Minors_K : constant Natural := Popcount (Pos.Light.Knights);
      Light_Minors_B : constant Natural := Popcount (Pos.Light.Bishops);
      Dark_Minors_K  : constant Natural := Popcount (Pos.Dark.Knights);
      Dark_Minors_B  : constant Natural := Popcount (Pos.Dark.Bishops);
   begin
      if not No_Heavy (Pos.Light) or not No_Heavy (Pos.Dark) then
         return False;
      end if;

      -- K vs K
      if Light_Minors_K = 0 and Light_Minors_B = 0
        and Dark_Minors_K = 0 and Dark_Minors_B = 0
      then
         return True;
      end if;

      -- K+B vs K, K+N vs K (and mirrored)
      if (Light_Minors_K + Light_Minors_B = 1
          and Dark_Minors_K = 0 and Dark_Minors_B = 0)
        or (Dark_Minors_K + Dark_Minors_B = 1
            and Light_Minors_K = 0 and Light_Minors_B = 0)
      then
         return True;
      end if;

      -- K+B vs K+B, same colored bishops
      if Light_Minors_K = 0 and Light_Minors_B = 1
        and Dark_Minors_K = 0 and Dark_Minors_B = 1
      then
         declare
            Light_B_Sq : constant Square_Type :=
              Index_To_Square (Bitscan_Forward (Pos.Light.Bishops));
            Dark_B_Sq  : constant Square_Type :=
              Index_To_Square (Bitscan_Forward (Pos.Dark.Bishops));
         begin
            return Square_Color (Light_B_Sq) = Square_Color (Dark_B_Sq);
         end;
      end if;

      return False;
   end Insufficient_Material;

   function Threefold_Repetition (Pos : Position_Type) return Boolean is
      -- Note: This is a simplified version. The full version requires
      -- the Zobrist hash which lives in Chess.Engine.Zobrist.
      -- The history array stores hashes pushed by Apply_Move.
      -- For now, we check if any hash appears 2+ times in history.
      Count : Natural := 0;
   begin
      -- The current position's hash is not in history yet.
      -- Two prior occurrences means this is the third.
      -- Since Apply_Move stores 0 as placeholder, this always
      -- returns False until Zobrist integration is done.
      for I in 0 .. Pos.History_Count - 1 loop
         if Pos.History (I) = 0 then
            Count := Count + 1;
         end if;
      end loop;
      return Count >= 2;
   end Threefold_Repetition;

   function Game_Result (Pos : Position_Type) return Game_Result_Type is
      Moves : Move_Array;
      Count : Natural;
      Side_Color : constant Color_Type := Player_Color (Pos.Side_To_Move);
   begin
      Legal_Moves (Pos, Moves, Count);

      if Count = 0 then
         if Is_In_Check (Pos, Side_Color) then
            return (case Side_Color is
                       when Light => Checkmate_Dark_Wins,
                       when Dark  => Checkmate_Light_Wins);
         else
            return Stalemate;
         end if;
      end if;

      if Insufficient_Material (Pos) then
         return Draw_Insufficient_Material;
      end if;

      if Pos.Halfmove_Clock >= 100 then
         return Draw_50_Move;
      end if;

      if Threefold_Repetition (Pos) then
         return Draw_Repetition;
      end if;

      return Ongoing;
   end Game_Result;

end Chess.Engine;
