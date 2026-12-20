------------------------------------------------------------------------------
-- UCI protocol client body.
--
-- Uses GNAT.Expect for process spawning and pipe I/O. The protocol
-- exchange is line-based: commands are sent with Send (which appends
-- LF), and replies are matched with Expect using simple regexps.
------------------------------------------------------------------------------

with Chess.FEN;
with Chess.UCI;
with GNAT.OS_Lib;
with GNAT.Regpat;

package body Chess.UCI_Client is

   package GEX renames GNAT.Expect;
   package GOS renames GNAT.OS_Lib;

   use type GEX.Expect_Match;
   use type GNAT.Regpat.Match_Location;

   -- Generous timeout for engine replies (milliseconds). Stockfish
   -- can take a while to initialize on slow systems.
   Handshake_Timeout_MS : constant := 15_000;
   Bestmove_Timeout_MS  : constant := 30_000;

   ---------------------------------------------------------------------------
   -- Availability check
   ---------------------------------------------------------------------------

   function Is_Available (Engine_Path : String) return Boolean is
   begin
      return GOS.Is_Executable_File (Engine_Path);
   end Is_Available;

   ---------------------------------------------------------------------------
   -- Initialization: spawn + UCI handshake
   ---------------------------------------------------------------------------

   procedure Initialize
     (C           : in out Client_Type;
      Engine_Path : String;
      Elo         : Natural := 0;
      Success     : out Boolean)
   is
      Result  : GEX.Expect_Match;
      No_Args : GOS.Argument_List (1 .. 0);
   begin
      Success := False;

      if C.Spawned then
         Shutdown (C);
      end if;

      if not Is_Available (Engine_Path) then
         return;
      end if;

      begin
         GEX.Non_Blocking_Spawn
           (Descriptor  => C.Descriptor,
            Command     => Engine_Path,
            Args        => No_Args,
            Buffer_Size => 8192,
            Err_To_Out  => False);
         C.Spawned := True;
      exception
         when others =>
            C.Spawned := False;
            return;
      end;

      -- Handshake: send "uci", wait for "uciok".
      GEX.Send (C.Descriptor, "uci");
      GEX.Expect
        (Descriptor => C.Descriptor,
         Result     => Result,
         Regexp     => "uciok",
         Timeout    => Handshake_Timeout_MS);
      if Result = GEX.Expect_Timeout then
         Shutdown (C);
         return;
      end if;

      -- Optional strength cap (Stockfish: UCI_LimitStrength/UCI_Elo).
      -- Engines that do not implement these options ignore them.
      if Elo > 0 then
         GEX.Send (C.Descriptor,
                   "setoption name UCI_LimitStrength value true");
         declare
            Elo_Str : constant String := Natural'Image (Elo);
         begin
            GEX.Send (C.Descriptor,
                      "setoption name UCI_Elo value"
                      & Elo_Str);
         end;
      end if;

      -- Send "isready", wait for "readyok".
      GEX.Send (C.Descriptor, "isready");
      GEX.Expect
        (Descriptor => C.Descriptor,
         Result     => Result,
         Regexp     => "readyok",
         Timeout    => Handshake_Timeout_MS);
      if Result = GEX.Expect_Timeout then
         Shutdown (C);
         return;
      end if;

      Success := True;
   exception
      when others =>
         C.Spawned := False;
         Success   := False;
   end Initialize;

   ---------------------------------------------------------------------------
   -- New game
   ---------------------------------------------------------------------------

   procedure New_Game (C : in out Client_Type) is
      Result : GEX.Expect_Match;
   begin
      if not C.Spawned then
         return;
      end if;
      GEX.Send (C.Descriptor, "ucinewgame");
      GEX.Send (C.Descriptor, "isready");
      GEX.Expect
        (Descriptor => C.Descriptor,
         Result     => Result,
         Regexp     => "readyok",
         Timeout    => Handshake_Timeout_MS);
   exception
      when others => null;
   end New_Game;

   ---------------------------------------------------------------------------
   -- Get best move
   ---------------------------------------------------------------------------

   procedure Get_Best_Move
     (C        : in out Client_Type;
      Pos      : Position_Type;
      Depth    : Natural;
      Time_MS  : Natural;
      M        : out Move_Type;
      Success  : out Boolean)
   is
      FEN_Str  : constant String := Chess.FEN.Position_To_FEN (Pos);
      Result   : GEX.Expect_Match;
      Matched  : GNAT.Regpat.Match_Array (0 .. 1);
      Out_Str  : GOS.String_Access;
      Move_Str : GOS.String_Access;
      OK_Parse : Boolean;
   begin
      M       := (Source    => (File => A, Rank => 1),
                  Target    => (File => A, Rank => 1),
                  Promotion => No_Promotion);
      Success := False;

      if not C.Spawned then
         return;
      end if;

      -- Send the position.
      GEX.Send (C.Descriptor, "position fen " & FEN_Str);

      -- Send the go command. Use both depth and movetime bounds;
      -- the engine stops at whichever comes first.
      declare
         Depth_Str : constant String := Natural'Image (Depth);
         Time_Str  : constant String := Natural'Image (Time_MS);
         Go_Cmd    : constant String :=
           "go depth" & Depth_Str & " movetime" & Time_Str;
      begin
         GEX.Send (C.Descriptor, Go_Cmd);
      end;

      -- Wait for "bestmove <move>". The regexp captures the move
      -- (e.g. "e2e4" or "e7e8q") in group 1. Parentheses are regexp
      -- capture groups, not literal characters.
      GEX.Expect
        (Descriptor => C.Descriptor,
         Result     => Result,
         Regexp     => "bestmove ([a-h][1-8][a-h][1-8][qrbn]?)",
         Matched    => Matched,
         Timeout    => Bestmove_Timeout_MS + Integer (Time_MS));

      if Result = GEX.Expect_Timeout or else Result /= 1 then
         return;
      end if;

      -- Extract the captured move string.
      Out_Str := new String'(GEX.Expect_Out (C.Descriptor));
      if Matched (1) /= GNAT.Regpat.No_Match
        and then Matched (1).Last >= Matched (1).First
        and then Matched (1).Last <= Out_Str'Length
      then
         Move_Str := new String'
           (Out_Str.all (Matched (1).First .. Matched (1).Last));
         Chess.UCI.UCI_To_Move (Move_Str.all, M, OK_Parse);
         GOS.Free (Move_Str);
         if OK_Parse then
            Success := True;
         end if;
      end if;
      GOS.Free (Out_Str);

   exception
      when others =>
         Success := False;
   end Get_Best_Move;

   ---------------------------------------------------------------------------
   -- Shutdown
   ---------------------------------------------------------------------------

   procedure Shutdown (C : in out Client_Type) is
   begin
      if C.Spawned then
         begin
            GEX.Send (C.Descriptor, "quit");
         exception
            when others => null;
         end;
         begin
            GEX.Close (C.Descriptor);
         exception
            when others => null;
         end;
         C.Spawned := False;
      end if;
   end Shutdown;

end Chess.UCI_Client;
