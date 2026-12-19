------------------------------------------------------------------------------
-- Standard Algebraic Notation (SAN) for chess moves.
-- Ported from Haskell Chess/SAN.hs.
------------------------------------------------------------------------------

package body Chess.SAN
   with SPARK_Mode => On
is

   ---------------------------------------------------------------------------
   -- Square to algebraic name (e.g. "e4", "a1")
   ---------------------------------------------------------------------------

   function Square_To_String (Sq : Square_Type) return String is
   begin
      return (1 => Character'Val (Character'Pos ('a') + File_Type'Pos (Sq.File)),
              2 => Character'Val (Character'Pos ('0') + Natural (Sq.Rank)));
   end Square_To_String;

   ---------------------------------------------------------------------------
   -- Move to SAN
   ---------------------------------------------------------------------------

   procedure Move_To_SAN
     (Pos    : Position_Type;
      M      : Move_Type;
      Result : out String)
   is
      Piece   : Piece_Type;
      Found   : Boolean;
      Pos_Idx : Natural := 1;

      -- Check/checkmate detection
      New_Pos        : Position_Type;
      Opponent_Color : Color_Type;
      Gives_Check    : Boolean;
      All_Moves      : Move_Array;
      All_Count      : Natural;

      -- Disambiguation
      Alt_Piece   : Piece_Type;
      Alt_Found   : Boolean;
      Alt_Targets : Move_Array;
      Alt_Count   : Natural;
      Alt_Sq      : Square_Type;
      Has_Alt     : Boolean := False;
      Same_File   : Boolean := False;
      Same_Rank   : Boolean := False;

      -- Move classification
      Home_Rank   : Rank_Type;
      Is_Castle_K : Boolean;
      Is_Castle_Q : Boolean;
      Promo_Rank  : Rank_Type;
      Is_Promo    : Boolean;
      Is_Capture  : Boolean;

      From_Str : String (1 .. 2);
      To_Str   : String (1 .. 2);

      -- Append a single character to Result at the current position.
      procedure Append (C : Character) is
      begin
         if Pos_Idx <= Result'Length then
            Result (Result'First + Pos_Idx - 1) := C;
            Pos_Idx := Pos_Idx + 1;
         end if;
      end Append;

      -- Append a string to Result.
      procedure Append_Str (S : String) is
      begin
         for I in S'Range loop
            Append (S (I));
         end loop;
      end Append_Str;

   begin
      Result := (others => ' ');
      Pos_Idx := 1;

      Get_Square (Pos, M.Source, Piece, Found);
      if not Found then
         Append ('?');
         Append ('?');
         return;
      end if;

      -- Detect castling: king moves E->G (kingside) or E->C (queenside)
      -- on its home rank.
      Home_Rank := (case Piece.Color is when Light => 1, when Dark => 8);
      Is_Castle_K := Piece.Kind = King
        and then M.Source = (File => E, Rank => Home_Rank)
        and then M.Target = (File => G, Rank => Home_Rank);
      Is_Castle_Q := Piece.Kind = King
        and then M.Source = (File => E, Rank => Home_Rank)
        and then M.Target = (File => C, Rank => Home_Rank);

      -- Detect promotion: pawn reaches the last rank.
      Promo_Rank := (case Piece.Color is when Light => 8, when Dark => 1);
      Is_Promo := Piece.Kind = Pawn and then M.Target.Rank = Promo_Rank;

      -- Detect capture.
      Is_Capture := Is_Occupied (Pos, M.Target);

      From_Str := Square_To_String (M.Source);
      To_Str   := Square_To_String (M.Target);

      if Is_Castle_K then
         Append_Str ("O-O");
      elsif Is_Castle_Q then
         Append_Str ("O-O-O");
      else
         -- Piece letter (pawns have no letter)
         case Piece.Kind is
            when Pawn   => null;
            when Knight => Append ('N');
            when Bishop => Append ('B');
            when Rook   => Append ('R');
            when Queen  => Append ('Q');
            when King   => Append ('K');
         end case;

         -- Disambiguation for non-pawn pieces: when another piece of the
         -- same color and kind can also legally reach the target square,
         -- add file, rank, or both to distinguish them.
         if Piece.Kind /= Pawn then
            Has_Alt   := False;
            Same_File := False;
            Same_Rank := False;

            for I in 0 .. 63 loop
               Alt_Sq := Index_To_Square (I);
               if Alt_Sq /= M.Source then
                  Get_Square (Pos, Alt_Sq, Alt_Piece, Alt_Found);
                  if Alt_Found
                    and then Alt_Piece.Color = Piece.Color
                    and then Alt_Piece.Kind = Piece.Kind
                  then
                     Legal_Moves_From (Pos, Alt_Sq, Alt_Targets, Alt_Count);
                     for J in 1 .. Alt_Count loop
                        if Alt_Targets (J - 1).Target = M.Target then
                           Has_Alt := True;
                           if Alt_Sq.File = M.Source.File then
                              Same_File := True;
                           end if;
                           if Alt_Sq.Rank = M.Source.Rank then
                              Same_Rank := True;
                           end if;
                           exit;
                        end if;
                     end loop;
                  end if;
               end if;
            end loop;

            if Has_Alt then
               if not Same_File then
                  Append (From_Str (1));
               elsif not Same_Rank then
                  Append (From_Str (2));
               else
                  Append (From_Str (1));
                  Append (From_Str (2));
               end if;
            end if;
         end if;

         -- Pawn captures include the source file (e.g. "exd5").
         if Piece.Kind = Pawn and then Is_Capture then
            Append (From_Str (1));
         end if;

         -- Capture indicator.
         if Is_Capture then
            Append ('x');
         end if;

         -- Target square.
         Append (To_Str (1));
         Append (To_Str (2));

         -- Promotion suffix (always queen, matching the Haskell version).
         if Is_Promo then
            Append ('=');
            Append ('Q');
         end if;
      end if;

      -- Check/checkmate suffix: apply the move, then check if the opponent
      -- (now the side to move) is in check and has no legal moves.
      New_Pos := Pos;
      Apply_Move (New_Pos, M);
      Opponent_Color := Player_Color (New_Pos.Side_To_Move);
      Gives_Check := Is_In_Check (New_Pos, Opponent_Color);

      if Gives_Check then
         Legal_Moves (New_Pos, All_Moves, All_Count);
         if All_Count = 0 then
            Append ('#');
         else
            Append ('+');
         end if;
      end if;

   end Move_To_SAN;

   ---------------------------------------------------------------------------
   -- SAN resolution helpers (for SAN_To_Move)
   ---------------------------------------------------------------------------

   -- A SAN string split into its base and promotion suffix.
   type SAN_Parts is record
      Base     : String (1 .. Max_SAN_Len);
      Base_Len : Natural range 0 .. Max_SAN_Len;
      Promo    : Promotion_Type;
      Overflow : Boolean;
   end record;

   -- Split a SAN string into its base and promotion suffix, ignoring
   -- any trailing check/mate marker.
   procedure Split_Suffix (S : String; Parts : out SAN_Parts) is
      B   : String (1 .. Max_SAN_Len);
      Len : Natural;
   begin
      Parts := (Base     => (others => ' '),
                Base_Len => 0,
                Promo    => No_Promotion,
                Overflow => False);
      if S'Length = 0 then
         return;
      end if;
      if S'Length > Max_SAN_Len then
         Parts.Overflow := True;
         return;
      end if;

      B (1 .. S'Length) := S;
      Len := S'Length;

      -- Strip trailing check/mate markers.
      while Len > 0 and then (B (Len) = '+' or else B (Len) = '#') loop
         Len := Len - 1;
      end loop;

      -- Strip a promotion suffix (=Q, =R, =B, =N).
      if Len >= 2 and then B (Len - 1) = '=' then
         case B (Len) is
            when 'Q' =>
               Parts.Promo := Promote_To_Queen;
               Parts.Base_Len := Len - 2;
            when 'R' =>
               Parts.Promo := Promote_To_Rook;
               Parts.Base_Len := Len - 2;
            when 'B' =>
               Parts.Promo := Promote_To_Bishop;
               Parts.Base_Len := Len - 2;
            when 'N' =>
               Parts.Promo := Promote_To_Knight;
               Parts.Base_Len := Len - 2;
            when others =>
               null;
         end case;
      end if;

      if Parts.Promo = No_Promotion then
         Parts.Base_Len := Len;
      end if;

      if Parts.Base_Len > 0 then
         Parts.Base (1 .. Parts.Base_Len) := B (1 .. Parts.Base_Len);
      end if;
   end Split_Suffix;

   function Same_Base (A, B : SAN_Parts) return Boolean is
   begin
      if A.Overflow or else B.Overflow then
         return False;
      end if;
      if A.Base_Len /= B.Base_Len then
         return False;
      end if;
      if A.Base_Len = 0 then
         return True;
      end if;
      return A.Base (1 .. A.Base_Len) = B.Base (1 .. B.Base_Len);
   end Same_Base;

   function Base_Eq_Str (A : SAN_Parts; S : String) return Boolean is
   begin
      if A.Overflow then
         return False;
      end if;
      if A.Base_Len /= S'Length then
         return False;
      end if;
      if A.Base_Len = 0 then
         return True;
      end if;
      return A.Base (1 .. A.Base_Len) = S;
   end Base_Eq_Str;

   -- True if the space-padded buffer Buf, trimmed of trailing
   -- spaces, equals S exactly.
   function Trimmed_Equal (Buf : String; S : String) return Boolean is
      L : Natural := Buf'Length;
   begin
      while L > 0 and then Buf (Buf'First + L - 1) = ' ' loop
         L := L - 1;
      end loop;
      if L /= S'Length then
         return False;
      end if;
      if L = 0 then
         return True;
      end if;
      return Buf (Buf'First .. Buf'First + L - 1) = S;
   end Trimmed_Equal;

   -- The correct SAN base for an en passant capture, which
   -- Move_To_SAN renders as a quiet move because the target square
   -- is empty (e.g. "exd6").
   procedure En_Passant_Base
     (Pos   : Position_Type;
      M     : Move_Type;
      Base  : out String;
      Is_EP : out Boolean)
   is
      Piece  : Piece_Type;
      Found  : Boolean;
      From_S : String (1 .. 2);
      To_S   : String (1 .. 2);
   begin
      Base  := (others => ' ');
      Is_EP := False;

      Get_Square (Pos, M.Source, Piece, Found);
      if not Found or else Piece.Kind /= Pawn then
         return;
      end if;
      if not Pos.En_Passant_Valid
        or else M.Target /= Pos.En_Passant_Target
        or else not Is_Empty (Pos, M.Target)
        or else M.Source.File = M.Target.File
      then
         return;
      end if;

      From_S := Square_To_String (M.Source);
      To_S   := Square_To_String (M.Target);
      Base (Base'First)     := From_S (1);
      Base (Base'First + 1) := 'x';
      Base (Base'First + 2) := To_S (1);
      Base (Base'First + 3) := To_S (2);
      Is_EP := True;
   end En_Passant_Base;

   ---------------------------------------------------------------------------
   -- SAN_To_Move: resolve a SAN string to a legal move
   ---------------------------------------------------------------------------

   procedure SAN_To_Move
     (Pos     : Position_Type;
      SAN     : String;
      M       : out Move_Type;
      Success : out Boolean)
   is
      Moves     : Move_Array;
      Count     : Natural;
      San_Buf   : String (1 .. Max_SAN_Len);
      Gen_Len   : Natural;
      In_Parts  : SAN_Parts;
      Gen_Parts : SAN_Parts;
      EP_Buf    : String (1 .. 4);
      EP        : Boolean;
      Idx       : Natural;
   begin
      M := Mk_Move ((File => A, Rank => 1), (File => A, Rank => 1));
      Success := False;

      Legal_Moves (Pos, Moves, Count);

      -- Primary strategy: exact match against Move_To_SAN rendering.
      Idx := 0;
      while Idx < Count loop
         Move_To_SAN (Pos, Moves (Idx), San_Buf);
         if Trimmed_Equal (San_Buf, SAN) then
            M := Moves (Idx);
            Success := True;
            return;
         end if;
         Idx := Idx + 1;
      end loop;

      -- Lenient fallback: underpromotions and en passant captures.
      Split_Suffix (SAN, In_Parts);
      if In_Parts.Overflow then
         return;
      end if;

      Idx := 0;
      while Idx < Count loop
         Move_To_SAN (Pos, Moves (Idx), San_Buf);

         Gen_Len := San_Buf'Length;
         while Gen_Len > 0 and then San_Buf (Gen_Len) = ' ' loop
            Gen_Len := Gen_Len - 1;
         end loop;

         if Gen_Len > 0 then
            Split_Suffix (San_Buf (1 .. Gen_Len), Gen_Parts);
            En_Passant_Base (Pos, Moves (Idx), EP_Buf, EP);

            if Same_Base (In_Parts, Gen_Parts)
              or else (EP and then Base_Eq_Str (In_Parts, EP_Buf))
            then
               if In_Parts.Promo = No_Promotion
                 and then Gen_Parts.Promo = No_Promotion
               then
                  M := Moves (Idx);
                  Success := True;
                  return;
               elsif In_Parts.Promo /= No_Promotion
                 and then Gen_Parts.Promo /= No_Promotion
               then
                  M := Moves (Idx);
                  M.Promotion := In_Parts.Promo;
                  Success := True;
                  return;
               end if;
            end if;
         end if;

         Idx := Idx + 1;
      end loop;
   end SAN_To_Move;

end Chess.SAN;
