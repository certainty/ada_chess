with Interfaces;  use Interfaces;
with System.Machine_Code;

package body Chess.Engine.Bitboards
   with SPARK_Mode => Off
is

   ---------------------------------------------------------------------------
   -- Popcount and bitscan — hardware instructions via inline assembly.
   -- POPCNT: single cycle on x86-64 (SSE4.2+).
   -- BSF:    single cycle on x86-64 (always available, input must be /= 0).
   ---------------------------------------------------------------------------

   function Popcount (BB : Bitboard) return Natural is
      use System.Machine_Code;
      Result : Unsigned_64 := 0;
   begin
      -- AT&T syntax: popcnt src, dest. %1 = input (BB), %0 = output (Result).
      Asm ("popcnt %1, %0",
           Outputs => (Unsigned_64'Asm_Output ("=r", Result)),
           Inputs  => (Unsigned_64'Asm_Input ("r", BB)),
           Volatile => False);
      return Natural (Result);
   end Popcount;

   function Bitscan_Forward (BB : Bitboard) return Natural is
      use System.Machine_Code;
      Result : Unsigned_64 := 0;
   begin
      -- AT&T syntax: bsf src, dest. %1 = input (BB), %0 = output (Result).
      Asm ("bsf %1, %0",
           Outputs => (Unsigned_64'Asm_Output ("=r", Result)),
           Inputs  => (Unsigned_64'Asm_Input ("r", BB)),
           Volatile => False);
      return Natural (Result);
   end Bitscan_Forward;

   procedure Iterate_Bits (BB : Bitboard) is
      B : Bitboard := BB;
   begin
      while B /= 0 loop
         declare
            Idx : constant Natural := Bitscan_Forward (B);
         begin
            Process (Idx);
            B := Clear_Lowest_Bit (B);
         end;
      end loop;
   end Iterate_Bits;

   ---------------------------------------------------------------------------
   -- Direction delta
   ---------------------------------------------------------------------------

   function Dir_Delta (D : Direction_Index) return Integer is
     (Dir_Deltas (D).DR * 8 + Dir_Deltas (D).DF);

   ---------------------------------------------------------------------------
   -- Step attack tables
   ---------------------------------------------------------------------------

   function Knight_Attacks (Idx : Natural) return Bitboard is
     (Knight_Table (Idx));

   function King_Attacks (Idx : Natural) return Bitboard is
     (King_Table (Idx));

   function Pawn_Attacks_Light (Idx : Natural) return Bitboard is
     (Pawn_Light_Table (Idx));

   function Pawn_Attacks_Dark (Idx : Natural) return Bitboard is
     (Pawn_Dark_Table (Idx));

   function Pawn_Attacks (Color : Color_Type; Idx : Natural) return Bitboard is
     (case Color is
         when Light => Pawn_Light_Table (Idx),
         when Dark  => Pawn_Dark_Table (Idx));

   ---------------------------------------------------------------------------
   -- Ray tables
   ---------------------------------------------------------------------------

   function Ray (Idx : Natural; D : Direction_Index) return Bitboard is
     (Ray_Table (Idx * 8 + D));

   function First_Along (BB : Bitboard; D : Direction_Index) return Natural is
   begin
      if Dir_Delta (D) > 0 then
         return Bitscan_Forward (BB);
      else
         -- Find highest set bit: 63 - count_leading_zeros
         declare
            B   : Bitboard := BB;
            Idx : Natural := 63;
         begin
            while (B and Shift_Left (Bitboard'(1), 63)) = 0 loop
               B := Shift_Left (B, 1);
               Idx := Idx - 1;
            end loop;
            return Idx;
         end;
      end if;
   end First_Along;

   function Ray_Attacks
     (Occ : Bitboard; Idx : Natural; D : Direction_Index) return Bitboard
   is
      R       : constant Bitboard := Ray (Idx, D);
      Blocked : constant Bitboard := R and Occ;
   begin
      if Blocked = 0 then
         return R;
      else
         declare
            Blocker_Idx : constant Natural := First_Along (Blocked, D);
            Beyond      : constant Bitboard := Ray (Blocker_Idx, D);
         begin
            -- XOR away squares beyond the blocker, leaving ray up to
            -- and including the blocker.
            return R xor Beyond;
         end;
      end if;
   end Ray_Attacks;

   function Slider_Attacks
     (Occ  : Bitboard;
      Idx  : Natural;
      Dirs : Direction_List) return Bitboard
   is
      Result : Bitboard := 0;
   begin
      for I in Dirs'Range loop
         Result := Result or Ray_Attacks (Occ, Idx, Dirs (I));
      end loop;
      return Result;
   end Slider_Attacks;

   ---------------------------------------------------------------------------
   -- File and rank masks
   ---------------------------------------------------------------------------

   function File_Mask (F : Natural) return Bitboard is
     (File_Masks (F));

   function Adjacent_Files_Mask (F : Natural) return Bitboard is
     (Adjacent_Masks (F));

   function Rank_Mask (R : Natural) return Bitboard is
     (Rank_Masks (R));

   function Ranks_Up_To_Mask (R : Natural) return Bitboard is
     (Ranks_Up_To (R));

   function Ranks_From_Mask (R : Natural) return Bitboard is
     (Ranks_From (R));

   ---------------------------------------------------------------------------
   -- Table initialization
   ---------------------------------------------------------------------------

   -- Knight movement offsets.
   Knight_Offsets : constant array (Natural range 0 .. 7) of Delta_Type :=
     [0 => (DF =>  1, DR =>  2),
      1 => (DF =>  2, DR =>  1),
      2 => (DF =>  2, DR => -1),
      3 => (DF =>  1, DR => -2),
      4 => (DF => -1, DR => -2),
      5 => (DF => -2, DR => -1),
      6 => (DF => -2, DR =>  1),
      7 => (DF => -1, DR =>  2)];

   -- King movement offsets (all 8 adjacent squares).
   King_Offsets : constant array (Natural range 0 .. 7) of Delta_Type :=
     [0 => (DF =>  1, DR =>  1),
      1 => (DF =>  1, DR =>  0),
      2 => (DF =>  1, DR => -1),
      3 => (DF =>  0, DR =>  1),
      4 => (DF =>  0, DR => -1),
      5 => (DF => -1, DR =>  1),
      6 => (DF => -1, DR =>  0),
      7 => (DF => -1, DR => -1)];

   type Delta_List is array (Natural range <>) of Delta_Type;

   -- Build a 64-entry step attack table from offset definitions.
   procedure Build_Step_Table
     (Offsets : Delta_List;
      Table   : out Attack_Table)
   is
      SQ    : Square_Type;
      Dest  : Square_Type;
      Valid : Boolean;
      BB    : Bitboard;
   begin
      for Idx in 0 .. 63 loop
         BB := 0;
         SQ := Index_To_Square (Idx);
         for I in Offsets'Range loop
            Offset_Square (SQ, Offsets (I).DF, Offsets (I).DR, Dest, Valid);
            if Valid then
               BB := BB or Square_To_Bit (Dest);
            end if;
         end loop;
         Table (Idx) := BB;
      end loop;
   end Build_Step_Table;

   -- Build the ray table: for each square and direction, the bitboard
   -- of all squares along that ray (excluding the origin square).
   procedure Build_Ray_Table is
      SQ      : Square_Type;
      Current : Square_Type;
      Dest    : Square_Type;
      Valid   : Boolean;
      BB      : Bitboard;
   begin
      for Idx in 0 .. 63 loop
         SQ := Index_To_Square (Idx);
         for D in Direction_Index loop
            BB := 0;
            Current := SQ;
            loop
               Offset_Square
                 (Current, Dir_Deltas (D).DF, Dir_Deltas (D).DR, Dest, Valid);
               exit when not Valid;
               BB := BB or Square_To_Bit (Dest);
               Current := Dest;
            end loop;
            Ray_Table (Idx * 8 + D) := BB;
         end loop;
      end loop;
   end Build_Ray_Table;

   procedure Build_Mask_Tables is
      BB : Bitboard;
   begin
      -- File masks: 0x0101010101010101 << F
      for F in 0 .. 7 loop
         File_Masks (F) := Shift_Left (16#0101_0101_0101_0101#, F);
      end loop;

      -- Adjacent file masks
      for F in 0 .. 7 loop
         BB := 0;
         if F > 0 then
            BB := BB or File_Masks (F - 1);
         end if;
         if F < 7 then
            BB := BB or File_Masks (F + 1);
         end if;
         Adjacent_Masks (F) := BB;
      end loop;

      -- Rank masks: 0xFF << (R * 8)
      for R in 0 .. 7 loop
         Rank_Masks (R) := Shift_Left (16#FF#, R * 8);
      end loop;

      -- Ranks up to R (inclusive)
      for R in 0 .. 7 loop
         BB := 0;
         for R2 in 0 .. R loop
            BB := BB or Rank_Masks (R2);
         end loop;
         Ranks_Up_To (R) := BB;
      end loop;

      -- Ranks from R (inclusive) to 7
      for R in 0 .. 7 loop
         BB := 0;
         for R2 in R .. 7 loop
            BB := BB or Rank_Masks (R2);
         end loop;
         Ranks_From (R) := BB;
      end loop;
   end Build_Mask_Tables;

   procedure Initialize_Tables is
      Pawn_Light_Offsets : constant array (Natural range 0 .. 1) of Delta_Type :=
        [0 => (DF => -1, DR => 1), 1 => (DF => 1, DR => 1)];
      Pawn_Dark_Offsets  : constant array (Natural range 0 .. 1) of Delta_Type :=
        [0 => (DF => -1, DR => -1), 1 => (DF => 1, DR => -1)];
   begin
      if Tables_Initialized then
         return;
      end if;

      Build_Step_Table (Delta_List (Knight_Offsets), Knight_Table);
      Build_Step_Table (Delta_List (King_Offsets), King_Table);
      Build_Step_Table (Delta_List (Pawn_Light_Offsets), Pawn_Light_Table);
      Build_Step_Table (Delta_List (Pawn_Dark_Offsets), Pawn_Dark_Table);
      Build_Ray_Table;
      Build_Mask_Tables;

      Tables_Initialized := True;
   end Initialize_Tables;

end Chess.Engine.Bitboards;
