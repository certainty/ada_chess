with Ada.Text_IO;
with Ada.Command_Line;
with Ada.Strings.Unbounded;
with Ada.Real_Time;
with Chess;
with Chess.Engine;
with Chess.Engine.Eval;
with Chess.Engine.Search;
with Chess.Engine.Zobrist;
with Chess.FEN;
with Chess.Polyglot;
with Chess.UCI;
with Chess.Benchmark;
with Ui.Gui;
with Ui.Config;
with Interfaces;

procedure Ada_Chess is
   use Chess;
   use Chess.Engine;
   use Interfaces;

   Pos   : Position_Type;
   Moves : Move_Array;
   Count : Natural;

   -- Minimal en passant test:
   -- White: king a1, pawn e5. Black: king h8, pawn d7.
   -- White plays e5-e6 (not a double push). Then black plays d7-d5 (double push).
   -- Now white can capture en passant: e5xd6 e.p.
   -- perft from the position after d7-d5 should include the EP capture.
   procedure Test_En_Passant is
      P : Position_Type := Empty_Position (Player_A);
      M : Move_Type;
   begin
      -- Set up: white king a1, white pawn e5, black king h8, black pawn d7
      Set_Piece (P, (A, 1), WHT (King));
      Set_Piece (P, (E, 5), WHT (Pawn));
      Set_Piece (P, (H, 8), BLK (King));
      Set_Piece (P, (D, 7), BLK (Pawn));
      P.Side_To_Move := Player_A;
      P.Castling := No_Castling_Rights;
      P.En_Passant_Valid := False;

      -- White plays some waiting move (king a1-a2)
      M := Mk_Move ((A, 1), (A, 2));
      Apply_Move (P, M);
      -- Now black to move. Black plays d7-d5 (double push).
      M := Mk_Move ((D, 7), (D, 5));
      Apply_Move (P, M);
      -- Now white to move. En passant target should be d6.
      -- White pawn on e5 can capture en passant on d6.

      if P.En_Passant_Valid then
         Ada.Text_IO.Put_Line ("EP target set: "
           & File_Char (P.En_Passant_Target.File)
           & Rank_Type'Image (P.En_Passant_Target.Rank));
      else
         Ada.Text_IO.Put_Line ("EP target NOT set (BUG!)");
      end if;

      -- Count legal moves - should include exd6 e.p.
      Legal_Moves (P, Moves, Count);
      Ada.Text_IO.Put_Line ("Legal moves:" & Natural'Image (Count));
      for I in 0 .. Count - 1 loop
         Ada.Text_IO.Put_Line ("  "
           & File_Char (Moves (I).Source.File)
           & Rank_Type'Image (Moves (I).Source.Rank)
           & " -> "
           & File_Char (Moves (I).Target.File)
           & Rank_Type'Image (Moves (I).Target.Rank));
      end loop;

      -- The EP capture e5xd6 should be in the list
      declare
         Found_EP : Boolean := False;
      begin
         for I in 0 .. Count - 1 loop
            if Moves (I).Source = (E, 5) and then Moves (I).Target = (D, 6) then
               Found_EP := True;
            end if;
         end loop;
         if Found_EP then
            Ada.Text_IO.Put_Line ("EP capture e5xd6 found: OK");
         else
            Ada.Text_IO.Put_Line ("EP capture e5xd6 NOT found (BUG!)");
         end if;
      end;
   end Test_En_Passant;

   -- Minimal promotion test:
   -- White: king a1, pawn a7. Black: king h8.
   -- White to move. Pawn can promote on a8 (4 moves) or capture on b8 (empty, can't).
   procedure Test_Promotion is
      P : Position_Type := Empty_Position (Player_A);
      N : Unsigned_64;
   begin
      Set_Piece (P, (A, 1), WHT (King));
      Set_Piece (P, (A, 7), WHT (Pawn));
      Set_Piece (P, (H, 8), BLK (King));
      P.Side_To_Move := Player_A;
      P.Castling := No_Castling_Rights;
      P.En_Passant_Valid := False;

      Legal_Moves (P, Moves, Count);
      Ada.Text_IO.Put_Line ("Promotion test - legal moves:" & Natural'Image (Count));
      for I in 0 .. Count - 1 loop
         Ada.Text_IO.Put_Line ("  "
           & File_Char (Moves (I).Source.File)
           & Rank_Type'Image (Moves (I).Source.Rank)
           & " -> "
           & File_Char (Moves (I).Target.File)
           & Rank_Type'Image (Moves (I).Target.Rank)
           & " promo=" & Promotion_Type'Image (Moves (I).Promotion));
      end loop;

      -- Should have: 3 king moves (a1-a2, a1-b1, a1-b2) + 4 promotions (a7-a8=Q/R/B/N) = 7
      -- But wait: a8 promotion - is a8 empty? Yes. So 4 promotion moves.
      -- King on a1: can go to a2, b1, b2. But b2 is attacked by... nothing. So 3 king moves.
      -- Total: 7 moves.
      N := Perft (P, 1);
      Ada.Text_IO.Put_Line ("perft(1) =" & Unsigned_64'Image (N) & " (expect 7)");
   end Test_Promotion;

   procedure Test_Eval is
      Score : Integer;
   begin
      Pos := Start_Position;
      Score := Chess.Engine.Eval.Evaluate (Pos);
      Ada.Text_IO.Put_Line ("Eval startpos:" & Integer'Image (Score));
   end Test_Eval;

   procedure Test_Search is
      TT_Access : constant access Chess.Engine.Search.TT_Type :=
        new Chess.Engine.Search.TT_Type;
      M       : Move_Type;
      OK      : Boolean;
      S       : Integer;
      PV      : Move_Array;
      PV_Len  : Natural;
   begin
      Chess.Engine.Search.Init_TT (TT_Access.all);
      Pos := Start_Position;

      Ada.Text_IO.Put_Line ("Searching depth 3...");
      Chess.Engine.Search.Best_Move (TT_Access.all, Pos, 3, M, OK, S);
      if OK then
         Ada.Text_IO.Put_Line ("Score:" & Integer'Image (S));
         Ada.Text_IO.Put_Line ("Best move: "
           & File_Char (M.Source.File)
           & Rank_Type'Image (M.Source.Rank)
           & " -> "
           & File_Char (M.Target.File)
           & Rank_Type'Image (M.Target.Rank));

         -- Verify it's a legal move
         if Is_Legal_Move (Pos, M) then
            Ada.Text_IO.Put_Line ("Move is legal: OK");
         else
            Ada.Text_IO.Put_Line ("Move is legal: FAIL");
         end if;

         -- Extract PV
         Chess.Engine.Search.Extract_PV (TT_Access.all, Pos, 10, PV, PV_Len);
         Ada.Text_IO.Put_Line ("PV length:" & Natural'Image (PV_Len));
         for I in 0 .. PV_Len - 1 loop
            Ada.Text_IO.Put ("  "
              & File_Char (PV (I).Source.File)
              & Rank_Type'Image (PV (I).Source.Rank)
              & File_Char (PV (I).Target.File)
              & Rank_Type'Image (PV (I).Target.Rank));
         end loop;
         Ada.Text_IO.New_Line;
      else
         Ada.Text_IO.Put_Line ("No best move found (FAIL)");
      end if;
   end Test_Search;

   procedure Test_Parallel_Scaling is
      use type Ada.Real_Time.Time;
      use type Ada.Real_Time.Time_Span;
      M       : Move_Type;
      OK      : Boolean;
      D       : Natural;
      S       : Integer;
      Start_T : Ada.Real_Time.Time;
      Elapsed : Duration;
   begin
      Pos := Start_Position;
      -- Use a middlegame position for meaningful search.
      Chess.FEN.Parse
        ("r1bqkbnr/pppp1ppp/2n5/4p3/2B1P3/5N2/PPPP1PPP/RNBQK2R b KQkq - 3 3",
         Pos, OK);
      if not OK then
         Ada.Text_IO.Put_Line ("FEN parse failed");
         return;
      end if;

      Ada.Text_IO.Put_Line ("Parallel scaling test (depth 99, 2000ms time budget)");
      Ada.Text_IO.Put_Line ("Higher depth reached = better scaling");
      Ada.Text_IO.New_Line;

      for T in 1 .. 8 loop
         Start_T := Ada.Real_Time.Clock;
         Chess.Engine.Search.Best_Move_Parallel
           (Pos, 99, 2000, T, M, OK, D, S);
         Elapsed := Ada.Real_Time.To_Duration
           (Ada.Real_Time.Clock - Start_T);
         Ada.Text_IO.Put_Line
           ("Threads:" & Natural'Image (T) &
            "  Time:" & Duration'Image (Elapsed) & "s" &
            "  Depth:" & Natural'Image (D) &
            "  Score:" & Integer'Image (S) &
            "  OK:" & Boolean'Image (OK));
      end loop;
   end Test_Parallel_Scaling;

   procedure Test_Zobrist is
      H1, H2 : Unsigned_64;
   begin
      Pos := Start_Position;
      H1 := Chess.Engine.Zobrist.Hash (Pos);
      H2 := Chess.Engine.Zobrist.Hash (Pos);
      if H1 = H2 then
         Ada.Text_IO.Put_Line ("Zobrist deterministic: OK");
      else
         Ada.Text_IO.Put_Line ("Zobrist deterministic: FAIL");
      end if;
   end Test_Zobrist;

   procedure Test_Polyglot is
      Raw   : Unsigned_16;
      M     : Move_Type;
      OK    : Boolean;
      M2    : Move_Type;
      OK2   : Boolean;
   begin
      M := Mk_Move ((E, 2), (E, 4));
      Chess.Polyglot.Encode_Book_Move (M, Raw, OK);
      if OK then
         Chess.Polyglot.Decode_Book_Move (Raw, M2, OK2);
         if OK2 and then M2.Source = M.Source and then M2.Target = M.Target then
            Ada.Text_IO.Put_Line ("Polyglot roundtrip: OK");
         else
            Ada.Text_IO.Put_Line ("Polyglot roundtrip: FAIL");
         end if;
      end if;
   end Test_Polyglot;

   ---------------------------------------------------------------------------
   -- Command-line argument parsing
   --
   -- Usage: ada_chess [MODE] [--flag value]...
   --
   -- Modes (at most one):
   --   --gui        Launch GUI (default when no mode is given)
   --   --uci        Run as UCI engine for external GUIs
   --   --benchmark  Headless benchmark games
   --   --perft      Count leaf nodes
   --   --help, -h   Show help
   --
   -- GUI options:
   --   --player-light human|engine|uci-engine   (default: human)
   --   --player-dark  human|engine|uci-engine   (default: human)
   --   --level N       Strength preset 1-10 for the internal engine
   --   --book PATH     Polyglot opening book
   --   --threads N     Parallel search threads
   --   --uci-engine PATH   External UCI engine binary
   --   --uci-elo N         Elo cap for the external engine (0 = full)
   --
   -- Benchmark options:
   --   --games N       Number of games (default: 10)
   --   --depth N       Search depth (default: 5)
   --   --time MS       Time per move in ms (default: 1000)
   --   --opponent PATH UCI engine opponent (default: self-play)
   --   --opponent-elo N  Opponent Elo cap (default: 0 = full)
   --   --book PATH     Opening book
   --   --threads N     Search threads
   --
   -- Perft options:
   --   --depth N       Depth (default: 5)
   ---------------------------------------------------------------------------

   type Player_Kind is (Human, Internal_Engine, UCI_Engine);

   -- Scan all arguments for a flag and return its value.
   -- Returns an empty string if the flag is not present or has no value.
   function Find_Arg (Flag : String) return String is
   begin
      for I in 1 .. Ada.Command_Line.Argument_Count loop
         if Ada.Command_Line.Argument (I) = Flag
           and then I < Ada.Command_Line.Argument_Count
         then
            return Ada.Command_Line.Argument (I + 1);
         end if;
      end loop;
      return "";
   end Find_Arg;

   -- True if the flag is present anywhere in the arguments.
   function Has_Flag (Flag : String) return Boolean is
   begin
      for I in 1 .. Ada.Command_Line.Argument_Count loop
         if Ada.Command_Line.Argument (I) = Flag then
            return True;
         end if;
      end loop;
      return False;
   end Has_Flag;

   -- Parse a player kind string. Raises Constraint_Error on invalid input.
   function Parse_Player_Kind (S : String) return Player_Kind is
   begin
      if S = "human" then
         return Human;
      elsif S = "engine" then
         return Internal_Engine;
      elsif S = "uci-engine" then
         return UCI_Engine;
      else
         raise Constraint_Error with
           "invalid player kind: '" & S & "' (expected human|engine|uci-engine)";
      end if;
   end Parse_Player_Kind;

   -- Parse a positive integer argument. Raises Constraint_Error on failure.
   function Parse_Positive (Flag, S : String) return Positive is
   begin
      return Positive'Value (S);
   exception
      when Constraint_Error =>
         raise Constraint_Error with
           "invalid value for " & Flag & ": '" & S & "' (expected positive integer)";
   end Parse_Positive;

   -- Parse a natural integer argument. Raises Constraint_Error on failure.
   function Parse_Natural (Flag, S : String) return Natural is
   begin
      return Natural'Value (S);
   exception
      when Constraint_Error =>
         raise Constraint_Error with
           "invalid value for " & Flag & ": '" & S & "' (expected non-negative integer)";
   end Parse_Natural;

   -- Apply --player-light / --player-dark to the config's existing fields.
   -- The config uses overlapping booleans (Vs_Engine, Self_Play, etc.);
   -- we derive them from the two player assignments.
   procedure Apply_Players
     (C           : in out Ui.Config.Config_Type;
      Light_Kind  : Player_Kind;
      Dark_Kind   : Player_Kind)
   is
      use Chess;
   begin
      -- Reset all player-related fields.
      C.Vs_Engine     := False;
      C.Self_Play     := False;
      C.Vs_UCI_Engine := False;
      C.Engine_Vs_UCI := False;
      C.Human_Color   := Light;
      C.UCI_Side      := Dark;

      -- Determine if any side uses an engine.
      declare
         Light_Engine : constant Boolean := Light_Kind /= Human;
         Dark_Engine  : constant Boolean := Dark_Kind /= Human;
      begin
         if not Light_Engine and then not Dark_Engine then
            -- Human vs human: all defaults are correct.
            null;
         elsif Light_Engine and then Dark_Engine then
            -- Both sides engine-controlled.
            C.Vs_Engine := True;
            C.Self_Play := True;
            if Light_Kind = UCI_Engine and then Dark_Kind = Internal_Engine then
               C.Engine_Vs_UCI := True;
               C.UCI_Side      := Light;
            elsif Light_Kind = Internal_Engine and then Dark_Kind = UCI_Engine then
               C.Engine_Vs_UCI := True;
               C.UCI_Side      := Dark;
            elsif Light_Kind = UCI_Engine and then Dark_Kind = UCI_Engine then
               C.Vs_UCI_Engine := True;
               C.UCI_Side      := Dark;  -- arbitrary; both are UCI
            end if;
            -- engine vs engine: Self_Play=True, no UCI flags needed.
         else
            -- Exactly one side is engine-controlled, the other is human.
            C.Vs_Engine := True;
            if Light_Kind = Human then
               C.Human_Color := Light;
            else
               C.Human_Color := Dark;
            end if;
            if Light_Kind = UCI_Engine then
               C.Vs_UCI_Engine := True;
               C.UCI_Side      := Light;
            elsif Dark_Kind = UCI_Engine then
               C.Vs_UCI_Engine := True;
               C.UCI_Side      := Dark;
            end if;
         end if;
      end;
   end Apply_Players;

   -- Print help text.
   procedure Print_Help is
   begin
      Ada.Text_IO.Put_Line ("ada_chess - Ada chess engine with raylib GUI");
      Ada.Text_IO.New_Line;
      Ada.Text_IO.Put_Line ("Usage: ada_chess [MODE] [--flag value]...");
      Ada.Text_IO.New_Line;
      Ada.Text_IO.Put_Line ("Modes:");
      Ada.Text_IO.Put_Line ("  --gui          Launch GUI (default)");
      Ada.Text_IO.Put_Line ("  --uci          Run as UCI engine for external GUIs");
      Ada.Text_IO.Put_Line ("  --benchmark    Headless benchmark games");
      Ada.Text_IO.Put_Line ("  --perft        Count leaf nodes from startpos");
      Ada.Text_IO.Put_Line ("  --help, -h     Show this help");
      Ada.Text_IO.New_Line;
      Ada.Text_IO.Put_Line ("GUI options:");
      Ada.Text_IO.Put_Line ("  --player-light KIND   human|engine|uci-engine (default: human)");
      Ada.Text_IO.Put_Line ("  --player-dark KIND    human|engine|uci-engine (default: human)");
      Ada.Text_IO.Put_Line ("  --level N             Strength preset 1-10 for internal engine");
      Ada.Text_IO.Put_Line ("  --book PATH           Polyglot opening book");
      Ada.Text_IO.Put_Line ("  --threads N           Parallel search threads (default: 1)");
      Ada.Text_IO.Put_Line ("  --uci-engine PATH     External UCI engine binary");
      Ada.Text_IO.Put_Line ("  --uci-elo N           Elo cap for external engine (0 = full)");
      Ada.Text_IO.New_Line;
      Ada.Text_IO.Put_Line ("Benchmark options:");
      Ada.Text_IO.Put_Line ("  --games N             Number of games (default: 10)");
      Ada.Text_IO.Put_Line ("  --depth N             Search depth (default: 5)");
      Ada.Text_IO.Put_Line ("  --time MS             Time per move in ms (default: 1000)");
      Ada.Text_IO.Put_Line ("  --opponent PATH       UCI engine opponent (default: self-play)");
      Ada.Text_IO.Put_Line ("  --opponent-elo N      Opponent Elo cap (default: 0 = full)");
      Ada.Text_IO.Put_Line ("  --book PATH           Opening book");
      Ada.Text_IO.Put_Line ("  --threads N           Search threads (default: 1)");
      Ada.Text_IO.New_Line;
      Ada.Text_IO.Put_Line ("Perft options:");
      Ada.Text_IO.Put_Line ("  --depth N             Depth (default: 5)");
      Ada.Text_IO.New_Line;
      Ada.Text_IO.Put_Line ("Examples:");
      Ada.Text_IO.Put_Line ("  ada_chess                                        # human vs human");
      Ada.Text_IO.Put_Line ("  ada_chess --player-dark engine                   # human vs engine");
      Ada.Text_IO.Put_Line ("  ada_chess --player-light engine --player-dark engine  # self-play");
      Ada.Text_IO.Put_Line ("  ada_chess --player-dark engine --level 7         # engine at expert level");
      Ada.Text_IO.Put_Line ("  ada_chess --player-light engine --player-dark uci-engine \\");
      Ada.Text_IO.Put_Line ("      --uci-engine /usr/bin/stockfish --uci-elo 2000");
      Ada.Text_IO.Put_Line ("  ada_chess --benchmark --games 20 --depth 6 --opponent /usr/bin/stockfish \\");
      Ada.Text_IO.Put_Line ("      --opponent-elo 2100 --threads 8");
      Ada.Text_IO.New_Line;
      Ada.Text_IO.Put_Line ("Strength levels (--level N):");
      Ada.Text_IO.Put_Line ("   1  depth 1,   50ms, no book   (beginner)");
      Ada.Text_IO.Put_Line ("   3  depth 2,  200ms, no book   (casual)");
      Ada.Text_IO.Put_Line ("   5  depth 3,  500ms, book      (club)");
      Ada.Text_IO.Put_Line ("   7  depth 5, 1000ms, book      (expert)");
      Ada.Text_IO.Put_Line ("  10  depth 99, 5000ms, book     (full strength)");
   end Print_Help;

begin
   Initialize;

   -- Help takes priority over everything.
   if Has_Flag ("--help") or else Has_Flag ("-h") then
      Print_Help;
      return;
   end if;

   -- Determine mode from first argument.
   declare
      Mode : constant String :=
        (if Ada.Command_Line.Argument_Count >= 1
         then Ada.Command_Line.Argument (1) else "");
   begin
      if Mode = "--uci" then
         Chess.UCI.Run_UCI;

      elsif Mode = "--perft" then
         declare
            Depth_Str : constant String := Find_Arg ("--depth");
            Depth     : Natural := 5;
            Nodes     : Unsigned_64;
         begin
            if Depth_Str'Length > 0 then
               Depth := Parse_Natural ("--depth", Depth_Str);
            end if;
            Pos := Start_Position;
            Nodes := Perft (Pos, Depth);
            Ada.Text_IO.Put_Line ("perft(" & Natural'Image (Depth) & ") ="
                                  & Unsigned_64'Image (Nodes));
         exception
            when Constraint_Error =>
               Ada.Text_IO.Put_Line ("Error: invalid --depth value");
         end;

      elsif Mode = "--benchmark" then
         declare
            Games_Str : constant String := Find_Arg ("--games");
            Depth_Str : constant String := Find_Arg ("--depth");
            Time_Str  : constant String := Find_Arg ("--time");
            Opp_Str   : constant String := Find_Arg ("--opponent");
            Elo_Str   : constant String := Find_Arg ("--opponent-elo");
            Book_Str  : constant String := Find_Arg ("--book");
            Thr_Str   : constant String := Find_Arg ("--threads");
            Games     : Positive := 10;
            Depth     : Positive := 5;
            Time_MS   : Positive := 1000;
            Elo       : Natural := 0;
            Threads   : Positive := 1;
            Bench_Res : Chess.Benchmark.Benchmark_Result;
         begin
            if Games_Str'Length > 0 then
               Games := Parse_Positive ("--games", Games_Str);
            end if;
            if Depth_Str'Length > 0 then
               Depth := Parse_Positive ("--depth", Depth_Str);
            end if;
            if Time_Str'Length > 0 then
               Time_MS := Parse_Positive ("--time", Time_Str);
            end if;
            if Elo_Str'Length > 0 then
               Elo := Parse_Natural ("--opponent-elo", Elo_Str);
            end if;
            if Thr_Str'Length > 0 then
               Threads := Parse_Positive ("--threads", Thr_Str);
            end if;

            Chess.Benchmark.Run
              (Games       => Games,
               Depth       => Depth,
               Time_MS     => Time_MS,
               Book_Path   => Book_Str,
               Book_Random => True,
               Opp_Path    => Opp_Str,
               Opp_Elo     => Elo,
               Opp_Depth   => Depth,
               Opp_Time_MS => Time_MS,
               Threads     => Threads,
               Result      => Bench_Res);

            Chess.Benchmark.Print_Result
              (Bench_Res, Games,
               (if Opp_Str'Length > 0 then Opp_Str else "self-play"));
         exception
            when Constraint_Error =>
               Ada.Text_IO.Put_Line ("Error: invalid benchmark arguments");
         end;

      elsif Mode = "--bench-threads" then
         Test_Parallel_Scaling;

      elsif Mode = "--test-ep" then
         Test_En_Passant;
      elsif Mode = "--test-promo" then
         Test_Promotion;
      elsif Mode = "--test-search" then
         Test_Search;
      elsif Mode = "--test-modules" then
         Test_Eval;
         Test_Zobrist;
         Test_Polyglot;

      else
         -- GUI mode (default, --gui, or anything unrecognized).
         declare
            C            : Ui.Config.Config_Type := Ui.Config.Default_Config;
            Light_Str    : constant String := Find_Arg ("--player-light");
            Dark_Str     : constant String := Find_Arg ("--player-dark");
            Level_Str    : constant String := Find_Arg ("--level");
            Book_Str     : constant String := Find_Arg ("--book");
            Thr_Str      : constant String := Find_Arg ("--threads");
            UCI_Path     : constant String := Find_Arg ("--uci-engine");
            UCI_Elo_Str  : constant String := Find_Arg ("--uci-elo");
            Light_Kind   : Player_Kind := Human;
            Dark_Kind    : Player_Kind := Human;
         begin
            -- Parse player assignments. When --level is given without
            -- explicit player flags, default to human vs engine (Light
            -- human, Dark engine) — the common case for strength presets.
            if Light_Str'Length > 0 then
               Light_Kind := Parse_Player_Kind (Light_Str);
            elsif Level_Str'Length > 0 then
               Light_Kind := Human;
            end if;
            if Dark_Str'Length > 0 then
               Dark_Kind := Parse_Player_Kind (Dark_Str);
            elsif Level_Str'Length > 0 and then Light_Str'Length = 0 then
               Dark_Kind := Internal_Engine;
            end if;

            -- Apply level preset first (sets depth/time/book defaults).
            if Level_Str'Length > 0 then
               declare
                  Level : constant Positive :=
                    Parse_Positive ("--level", Level_Str);
               begin
                  if Level > 10 then
                     Ada.Text_IO.Put_Line
                       ("Error: --level must be 1-10, got" & Positive'Image (Level));
                     return;
                  end if;
                  C := Ui.Config.Level_Config (Level);
               end;
            end if;

            -- Apply player assignments (derives Vs_Engine, Self_Play, etc.).
            -- Only override when at least one player flag or level was given;
            -- otherwise keep the Default_Config (human vs human).
            if Light_Str'Length > 0 or else Dark_Str'Length > 0
              or else Level_Str'Length > 0
            then
               Apply_Players (C, Light_Kind, Dark_Kind);
            end if;

            -- Apply remaining options.
            if Book_Str'Length > 0 then
               C.Book_Path := Ada.Strings.Unbounded.To_Unbounded_String (Book_Str);
            end if;
            if Thr_Str'Length > 0 then
               C.Search_Threads := Parse_Positive ("--threads", Thr_Str);
            end if;
            if UCI_Path'Length > 0 then
               C.UCI_Engine_Path :=
                 Ada.Strings.Unbounded.To_Unbounded_String (UCI_Path);
            end if;
            if UCI_Elo_Str'Length > 0 then
               C.UCI_Elo := Parse_Natural ("--uci-elo", UCI_Elo_Str);
            end if;

            Ui.Gui.Run_GUI (C);
         exception
            when Constraint_Error =>
               Ada.Text_IO.Put_Line ("Error: invalid arguments. Use --help for usage.");
         end;
      end if;
   end;
end Ada_Chess;
