------------------------------------------------------------------------------
-- Graphical chess board built on raylib (body).
-- Ported from the Haskell reference UI (app/UI/Gui.hs, UI/Gui/Render.hs,
-- UI/Gui/BoardViewModel.hs), simplified for a first version:
--   - click-to-move input (no drag-and-drop, no move animation)
--   - synchronous engine search (UI pauses briefly during the engine turn)
--   - no opening book, no PGN/FEN loading from the GUI
--
-- Structure mirrors the Haskell modules, adapted to the current engine
-- interface:
--   Ui.Config      -- pure configuration (Run_GUI parameter, closed over
--                    by the nested procedures, the role config plays in
--                    Haskell's runGameLoop)
--   Ui.Resources   -- texture/font as a controlled type (declared object,
--                    closed over by the draw routines)
--   Ui.Board_View  -- view-side board model: piece placement as a plain
--                    Square_Ref array plus UI state (orientation,
--                    selection, legal targets, highlights). Depends only
--                    on the shared Chess domain types, not on engine
--                    internals.
--   Ui.Gui (here)  -- window lifecycle (controlled Window_Type), game
--                    state (heap-allocated Game_State), main loop, and
--                    Sync_View: the single translation boundary from
--                    engine Position to view model, run once per move.
--                    The view renders and reads input from the View_Model
--                    only; engine internals are never coupled to it.
------------------------------------------------------------------------------

with Ada.Finalization;
with Interfaces.C;
with Raylib;
with Chess;
with Chess.Engine;
with Chess.Engine.Search;
with Chess.Engine.Zobrist;
with Chess.Polyglot;
with Chess.SAN;
with Ui.Board_View;
with Ui.Resources;

package body Ui.Gui is

   use Chess;
   use Chess.Engine;
   use Raylib;
   use Ui.Board_View;
   use Ui.Config;

   package C renames Interfaces.C;

   use type C.C_float;
   use type C.C_bool;
   use type Interfaces.Unsigned_64;

   ---------------------------------------------------------------------------
   -- Render constants (the inline highlight colors of UI/Gui/Render.hs)
   ---------------------------------------------------------------------------

   Last_Move_Tint : constant Color := (255, 255, 0, 60);
   Selected_Tint  : constant Color := (255, 215, 0, 100);
   Check_Tint     : constant Color := (255, 40, 40, 150);
   Dot_Color      : constant Color := (30, 50, 30, 120);
   Ring_Color     : constant Color := (180, 60, 60, 140);
   Panel_Bg       : constant Color := (40, 40, 40, 255);
   Overlay_Bg     : constant Color := (0, 0, 0, 180);

   Max_Plies : constant := 2048;  -- move history capacity

   ---------------------------------------------------------------------------
   -- Window: a limited controlled type wrapping the raylib window
   -- lifecycle. Initialize opens the window; Finalize closes it, so the
   -- window is released automatically when the enclosing scope exits --
   -- normally or via an exception.
   ---------------------------------------------------------------------------

   type Window_Type
     (Width, Height : C.int;
      Title         : not null access constant String)
   is limited new Ada.Finalization.Limited_Controlled
   with record
      Ready : Boolean := False;
   end record;

   -- Controlled-type primitives must be declared immediately after the
   -- type; the bodies follow below.
   overriding procedure Initialize (W : in out Window_Type);
   overriding procedure Finalize (W : in out Window_Type);

   overriding procedure Initialize (W : in out Window_Type) is
   begin
      InitWindow (W.Width, W.Height, W.Title.all);
      SetTargetFPS (60);
      -- raylib's InitWindow has no failure return; remember whether the
      -- platform actually came up so that Finalize and the main loop can
      -- avoid calling into a half-initialized raylib.
      W.Ready := Boolean (IsWindowReady);
   end Initialize;

   overriding procedure Finalize (W : in out Window_Type) is
   begin
      if W.Ready then
         CloseWindow;
         W.Ready := False;
      end if;
   end Finalize;

   ---------------------------------------------------------------------------
   -- Small helpers
   ---------------------------------------------------------------------------

   function Rect (X, Y, W, H : Integer) return Rectangle is
     (x => C.C_float (X), y => C.C_float (Y),
      width => C.C_float (W), height => C.C_float (H));

   function Vec (X, Y : Integer) return Vector2 is
     (x => C.C_float (X), y => C.C_float (Y));

   -- Screen position of the top-left corner of a square, handling
   -- orientation (ported from squareRect in UI/Gui/Render.hs).
   procedure Square_Position
     (Cfg    : Config_Type;
      Orient : Orientation_Type;
      Sq     : Square_Type;
      X, Y   : out Integer)
   is
      Col, Row : Integer;
   begin
      Col := File_Type'Pos (Sq.File);
      Row := 8 - Integer (Sq.Rank);
      case Orient is
         when Light_Bottom => null;
         when Dark_Bottom  =>
            Col := 7 - Col;
            Row := 7 - Row;
      end case;
      X := Cfg.Border_Size + Col * Cfg.Square_Size;
      Y := Cfg.Border_Size + Row * Cfg.Square_Size;
   end Square_Position;

   -- Inverse of Square_Position (ported from screenToSquare).
   -- Valid is False outside the 8x8 board area.
   procedure Screen_To_Square
     (Cfg    : Config_Type;
      Orient : Orientation_Type;
      MX     : C.C_float;
      MY     : C.C_float;
      Sq     : out Square_Type;
      Valid  : out Boolean)
   is
      BX, BY   : C.C_float;
      Col, Row : Integer;
      Board_Px : constant C.C_float := C.C_float (Cfg.Square_Size * 8);
   begin
      BX := MX - C.C_float (Cfg.Border_Size);
      BY := MY - C.C_float (Cfg.Border_Size);
      if BX < 0.0 or else BY < 0.0
        or else BX >= Board_Px or else BY >= Board_Px
      then
         Sq := (File => A, Rank => 1);
         Valid := False;
      else
         Col := Integer (C.C_float'Floor (BX / C.C_float (Cfg.Square_Size)));
         Row := Integer (C.C_float'Floor (BY / C.C_float (Cfg.Square_Size)));
         case Orient is
            when Light_Bottom => null;
            when Dark_Bottom  =>
               Col := 7 - Col;
               Row := 7 - Row;
         end case;
         Sq := (File => File_Type'Val (Col),
                Rank => Rank_Type (8 - Row));
         Valid := True;
      end if;
   end Screen_To_Square;

   subtype SAN_String is String (1 .. Chess.SAN.Max_SAN_Len);

   type SAN_History_Array is
     array (Natural range 0 .. Max_Plies - 1) of SAN_String;

   ---------------------------------------------------------------------------
   -- Game state (heap-allocated: the transposition table is about 2 MB).
   -- Engine state (Pos, Result, TT, move history) and view state (View)
   -- are separate components; the view model is the only thing the
   -- rendering and input code reads for board contents.
   ---------------------------------------------------------------------------

   type Game_State is record
      Pos           : Position_Type := Start_Position;
      View          : View_Model := (others => <>);
      History       : SAN_History_Array;
      History_Count : Natural := 0;
      Result        : Game_Result_Type := Ongoing;
      TT            : Chess.Engine.Search.TT_Type;
      Book          : Chess.Polyglot.Book_Data;
      Book_Valid    : Boolean := False;
   end record;

   type Game_State_Access is access Game_State;

   ---------------------------------------------------------------------------
   -- Sync_View: the single translation boundary between engine internals
   -- and the view. Runs once per move (and once at startup); the view
   -- only ever reads the resulting View_Model, never the Position.
   -- Ported from positionToViewModel in UI/Gui/BoardViewModel.hs, using
   -- the current Get_Square interface.
   ---------------------------------------------------------------------------

   procedure Sync_View (VM : in out View_Model; Pos : Position_Type) is
      Sq    : Square_Type;
      Piece : Piece_Type;
      Found : Boolean;
      King  : Square_Type;
      OK    : Boolean;
   begin
      -- Translate the piece placement into the view's square array.
      for I in Board_Index loop
         Sq := Index_To_Square (I);
         Get_Square (Pos, Sq, Piece, Found);
         if Found then
            VM.Pieces (I) := (Is_Occupied => True, Piece => Piece);
         else
            VM.Pieces (I) := (Is_Occupied => False);
         end if;
      end loop;

      -- King in check highlight.
      VM.Check_Valid := False;
      if Is_In_Check (Pos, Light) then
         Find_King_Square (Pos, Light, King, OK);
         if OK then
            VM.Check_Valid := True;
            VM.Check_Sq := King;
         end if;
      elsif Is_In_Check (Pos, Dark) then
         Find_King_Square (Pos, Dark, King, OK);
         if OK then
            VM.Check_Valid := True;
            VM.Check_Sq := King;
         end if;
      end if;

      -- Transient UI state resets on every position change.
      Clear_Selection (VM);
      VM.Last_Move := False;
      VM.Animation_Active := False;
   end Sync_View;

   -- Strip the trailing spaces that Move_To_SAN pads its buffer with.
   function Trim_SAN (S : SAN_String) return String is
      Last : Integer := S'Last;
   begin
      while Last >= S'First and then S (Last) = ' ' loop
         Last := Last - 1;
      end loop;
      if Last < S'First then
         return "";
      else
         return S (S'First .. Last);
      end if;
   end Trim_SAN;

   -- Integer image without the leading space of 'Image.
   function Num_Image (N : Natural) return String is
      Img : constant String := Natural'Image (N);
   begin
      return Img (Img'First + 1 .. Img'Last);
   end Num_Image;

   function Result_Message (R : Game_Result_Type) return String is
   begin
      case R is
         when Ongoing =>
            return "";
         when Checkmate_Light_Wins =>
            return "Checkmate! Light wins";
         when Checkmate_Dark_Wins =>
            return "Checkmate! Dark wins";
         when Stalemate =>
            return "Stalemate - Draw";
         when Draw_50_Move =>
            return "Draw - 50-move rule";
         when Draw_Repetition =>
            return "Draw - threefold repetition";
         when Draw_Insufficient_Material =>
            return "Draw - insufficient material";
      end case;
   end Result_Message;

   ---------------------------------------------------------------------------
   -- Main entry point
   ---------------------------------------------------------------------------

   procedure Run_GUI (Cfg : Config_Type := Default_Config) is
      -- Declaration order is significant: the window initializes first
      -- (resources need its GL context), and finalization runs in reverse
      -- order at scope exit, so the resources are unloaded before the
      -- window closes -- on normal exit and on exception exit alike.
      Title : aliased constant String := "Ada Chess";
      Win   : Window_Type
        (Width  => C.int (Window_Width (Cfg)),
         Height => C.int (Window_Height (Cfg)),
         Title  => Title'Access);
      Res   : Ui.Resources.Resources_Type;
      State : constant Game_State_Access := new Game_State;

      -- Recompute the game result after each move.
      --
      -- Note on repetition: the engine's Threefold_Repetition is a
      -- placeholder that counts zero history slots (Apply_Move records
      -- slots whose hashes are "computed lazily by the caller via
      -- Zobrist", but no caller ever filled them). Apply_And_Record
      -- therefore fills each slot with the real pre-move hash, and the
      -- actual threefold detection is done here against the current
      -- position's hash.
      procedure Update_Status is
         Current_Hash : Interfaces.Unsigned_64;
         Repetitions  : Natural := 0;
      begin
         State.Result := Game_Result (State.Pos);

         Current_Hash := Chess.Engine.Zobrist.Hash (State.Pos);
         for I in 0 .. State.Pos.History_Count - 1 loop
            if State.Pos.History (I) = Current_Hash then
               Repetitions := Repetitions + 1;
            end if;
         end loop;
         -- Two prior occurrences plus the current one = threefold.
         if State.Result = Ongoing and then Repetitions >= 2 then
            State.Result := Draw_Repetition;
         end if;
      end Update_Status;

      -- Select a square and compute its legal targets. The engine is
      -- queried once here; the view only stores the resulting target
      -- squares for display.
      procedure Select_Square (Sq : Square_Type) is
         Moves : Move_Array;
         Count : Natural;
      begin
         Legal_Moves_From (State.Pos, Sq, Moves, Count);
         State.View.Selected := True;
         State.View.Selected_Sq := Sq;
         State.View.Target_Squares := [others => False];
         for I in 0 .. Count - 1 loop
            State.View.Target_Squares (Square_Index (Moves (I).Target)) := True;
         end loop;
      end Select_Square;

      -- Materialize the move From->To from the engine, once per click.
      -- When several moves share a target (promotions), prefer the queen.
      procedure Find_Move
        (From  : Square_Type;
         To    : Square_Type;
         M     : out Move_Type;
         Found : out Boolean)
      is
         Moves : Move_Array;
         Count : Natural;
      begin
         Legal_Moves_From (State.Pos, From, Moves, Count);
         M := Mk_Move (From, To);
         Found := False;
         for I in 0 .. Count - 1 loop
            if Moves (I).Target = To then
               if not Found
                 or else Moves (I).Promotion = Promote_To_Queen
               then
                  M := Moves (I);
                  Found := True;
               end if;
            end if;
         end loop;
      end Find_Move;

      -- Apply a legal move, record its SAN, re-sync the view, and refresh
      -- derived state. Sets up a move animation so the piece slides from
      -- source to target over Move_Animation_Duration seconds.
      procedure Apply_And_Record (M : Move_Type) is
         SAN_Buf   : SAN_String;
         Pre_Hash  : Interfaces.Unsigned_64;
         Old_Count : Natural;
         Moved_Piece : Piece_Type;
         Piece_Found : Boolean;
      begin
         Chess.SAN.Move_To_SAN (State.Pos, M, SAN_Buf);
         -- Capture the moving piece before the move is applied, so the
         -- animation knows what to render in flight.
         Get_Square (State.Pos, M.Source, Moved_Piece, Piece_Found);
         -- Apply_Move pushes a placeholder (0) history slot for the
         -- pre-move position; replace it with the real Zobrist hash so
         -- the engine's zero-counting repetition check stays quiet and
         -- Update_Status can do real threefold detection.
         Pre_Hash := Chess.Engine.Zobrist.Hash (State.Pos);
         Old_Count := State.Pos.History_Count;
         Apply_Move (State.Pos, M);
         if State.Pos.History_Count > Old_Count then
            State.Pos.History (State.Pos.History_Count - 1) := Pre_Hash;
         end if;
         if State.History_Count < Max_Plies then
            State.History (State.History_Count) := SAN_Buf;
            State.History_Count := State.History_Count + 1;
         end if;
         -- Re-translate the view from the new position, then record the
         -- last move for highlighting (applyFullMove in UI/Gui.hs).
         Sync_View (State.View, State.Pos);
         State.View.Last_Move := True;
         State.View.Last_From := M.Source;
         State.View.Last_To := M.Target;
         -- Set up the move animation. The view model now shows the piece
         -- at the target square; Draw_Board skips it there and
         -- Draw_Animating_Piece renders it sliding from source to target.
         if Piece_Found then
            State.View.Animation_Active := True;
            State.View.Animation :=
              (Piece    => Moved_Piece,
               From     => M.Source,
               To       => M.Target,
               Elapsed  => 0.0,
               Duration => Move_Animation_Duration);
         end if;
         Update_Status;
      end Apply_And_Record;

      -- Advance the move animation by one frame. Clears it when the
      -- duration elapses (ported from updateAnimation in UI/Gui.hs).
      procedure Update_Animation is
         DT : constant Float := Float (GetFrameTime);
      begin
         if not State.View.Animation_Active then
            return;
         end if;
         State.View.Animation.Elapsed :=
           State.View.Animation.Elapsed + DT;
         if State.View.Animation.Elapsed
           >= State.View.Animation.Duration
         then
            State.View.Animation_Active := False;
         end if;
      end Update_Animation;

      -- Click-to-move input (ported from handleInput in UI/Gui.hs,
      -- without the drag-and-drop part). Board contents are read from
      -- the view model; the engine is only consulted to materialize moves.
      procedure Handle_Input is
         Mouse : Vector2;
         Sq    : Square_Type;
         Valid : Boolean;
         Slot  : Square_Ref;
         M     : Move_Type;
         OK    : Boolean;
      begin
         if State.Result /= Ongoing then
            return;  -- game over
         end if;
         if State.View.Animation_Active then
            return;  -- animation in progress
         end if;
         if Cfg.Vs_Engine and then State.Pos.Side_To_Move = Player_B then
            return;  -- engine's turn
         end if;
         if not IsMouseButtonPressed (MOUSE_BUTTON_LEFT) then
            return;
         end if;

         Mouse := GetMousePosition;
         Screen_To_Square
           (Cfg, State.View.Orientation, Mouse.x, Mouse.y, Sq, Valid);
         if not Valid then
            Clear_Selection (State.View);
            return;
         end if;

         if State.View.Selected and then Sq = State.View.Selected_Sq then
            Clear_Selection (State.View);  -- toggle off
            return;
         end if;

         if State.View.Selected and then Is_Target (State.View, Sq) then
            Find_Move (State.View.Selected_Sq, Sq, M, OK);
            if OK then
               Apply_And_Record (M);
            end if;
            return;
         end if;

         -- Otherwise select the clicked piece if it belongs to the side
         -- to move (read from the view model), or deselect.
         Slot := Slot_At (State.View, Sq);
         if Slot.Is_Occupied
           and then Slot.Piece.Color = Player_Color (State.Pos.Side_To_Move)
         then
            Select_Square (Sq);
         else
            Clear_Selection (State.View);
         end if;
      end Handle_Input;

      -- Engine turn: check the opening book first, then fall back to
      -- time-budgeted iterative deepening. Waits for any in-progress
      -- move animation to finish first.
      procedure Handle_Engine_Turn is
         M            : Move_Type;
         OK           : Boolean;
         Depth_Reached : Natural;
      begin
         if not Cfg.Vs_Engine
           or else State.Pos.Side_To_Move /= Player_B
           or else State.Result /= Ongoing
           or else State.View.Animation_Active
         then
            return;
         end if;

         -- Check the opening book first.
         OK := False;
         if Cfg.Use_Book and then State.Book_Valid then
            Chess.Polyglot.Lookup_Book_Move (State.Pos, State.Book, M, OK);
            if OK and then not Is_Legal_Move (State.Pos, M) then
               OK := False;  -- corrupt book entry: fall back to search
            end if;
         end if;

         -- Fall back to time-budgeted iterative deepening.
         if not OK then
            Chess.Engine.Search.Best_Move_Iterative
              (State.TT, State.Pos, Cfg.Engine_Depth,
               Cfg.Engine_Time_MS, M, OK, Depth_Reached);
         end if;

         if OK then
            Apply_And_Record (M);
         end if;
      end Handle_Engine_Turn;

      -- Draw one piece centered in its square. The sprite is scaled by an
      -- integer factor so pixels stay crisp (as in the Haskell UI).
      procedure Draw_Piece_At (X, Y : Integer; P : Piece_Type) is
         Src    : constant Rectangle := Rect
           (Kind_Type'Pos (P.Kind) * Cfg.Sprite_Size,
            Color_Type'Pos (P.Color) * Cfg.Sprite_Size,
            Cfg.Sprite_Size, Cfg.Sprite_Size);
         Factor : constant Integer :=
           Integer'Max (1, Cfg.Square_Size / Cfg.Sprite_Size);
         Size   : constant Integer := Factor * Cfg.Sprite_Size;
         Dest   : constant Rectangle := Rect
           (X + (Cfg.Square_Size - Size) / 2,
            Y + (Cfg.Square_Size - Size) / 2,
            Size, Size);
      begin
         DrawTexturePro (Res.Sheet, Src, Dest, Vec (0, 0), 0.0, WHITE);
      end Draw_Piece_At;

      -- Draw all 64 squares from the view model: no engine queries here.
      -- The piece at the animation target square is skipped -- it is
      -- rendered in flight by Draw_Animating_Piece.
      procedure Draw_Board is
         X, Y  : Integer;
         Sq    : Square_Type;
         Slot  : Square_Ref;
         R     : Rectangle;
         CX    : C.C_float;
         CY    : C.C_float;
      begin
         for Rnk in 1 .. 8 loop
            for Fil in 0 .. 7 loop
               Sq := (File => File_Type'Val (Fil),
                      Rank => Rank_Type (Rnk));
               Square_Position (Cfg, State.View.Orientation, Sq, X, Y);
               R := Rect (X, Y, Cfg.Square_Size, Cfg.Square_Size);

               if Square_Color (Sq) = Dark then
                  DrawRectangleRec (R, Cfg.Dark_Color);
               else
                  DrawRectangleRec (R, Cfg.Light_Color);
               end if;

               -- last move highlight (source + target squares)
               if State.View.Last_Move
                 and then (Sq = State.View.Last_From
                           or else Sq = State.View.Last_To)
               then
                  DrawRectangleRec (R, Last_Move_Tint);
               end if;

               -- selected square highlight
               if State.View.Selected and then Sq = State.View.Selected_Sq then
                  DrawRectangleRec (R, Selected_Tint);
               end if;

               -- king in check highlight
               if State.View.Check_Valid and then Sq = State.View.Check_Sq then
                  DrawRectangleRec (R, Check_Tint);
               end if;

               Slot := Slot_At (State.View, Sq);

               -- legal target indicator (lichess-style dot or ring)
               if State.View.Selected
                 and then Sq /= State.View.Selected_Sq
                 and then Is_Target (State.View, Sq)
               then
                  CX := C.C_float (X) + C.C_float (Cfg.Square_Size) / 2.0;
                  CY := C.C_float (Y) + C.C_float (Cfg.Square_Size) / 2.0;
                  if Slot.Is_Occupied then
                     -- capture: ring around the square edge
                     DrawRing
                       ((x => CX, y => CY),
                        C.C_float (Cfg.Square_Size) * 0.38,
                        C.C_float (Cfg.Square_Size) * 0.45,
                        0.0, 360.0, 64, Ring_Color);
                  else
                     -- empty target: filled dot in the center
                     DrawCircleV
                       ((x => CX, y => CY),
                        C.C_float (Cfg.Square_Size) * 0.12,
                        Dot_Color);
                  end if;
               end if;

               -- Skip the piece at the animation target square; it is
               -- rendered in flight by Draw_Animating_Piece.
               if Slot.Is_Occupied
                 and then not (State.View.Animation_Active
                               and then Sq = State.View.Animation.To)
               then
                  Draw_Piece_At (X, Y, Slot.Piece);
               end if;
            end loop;
         end loop;
      end Draw_Board;

      -- Render the animating piece at its interpolated position between
      -- the source and target squares. Uses ease-out cubic for natural
      -- deceleration (ported from drawAnimatingPiece in UI/Gui/Render.hs).
      procedure Draw_Animating_Piece is
         FX, FY : Integer;
         TX, TY : Integer;
         T      : C.C_float;
         Eased  : C.C_float;
         PX, PY : C.C_float;
         Size   : constant Integer := Cfg.Square_Size;
         Factor : constant Integer :=
           Integer'Max (1, Cfg.Square_Size / Cfg.Sprite_Size);
         Piece_Size : constant Integer := Factor * Cfg.Sprite_Size;
         Src    : Rectangle;
         Dest   : Rectangle;
      begin
         if not State.View.Animation_Active then
            return;
         end if;

         Square_Position (Cfg, State.View.Orientation,
                          State.View.Animation.From, FX, FY);
         Square_Position (Cfg, State.View.Orientation,
                          State.View.Animation.To, TX, TY);

         -- ease-out cubic: fast start, smooth deceleration
         T := C.C_float'Min
           (1.0, C.C_float (State.View.Animation.Elapsed)
                 / C.C_float (State.View.Animation.Duration));
         Eased := 1.0 - (1.0 - T) ** 3;

         PX := C.C_float (FX) + (C.C_float (TX) - C.C_float (FX)) * Eased;
         PY := C.C_float (FY) + (C.C_float (TY) - C.C_float (FY)) * Eased;

         -- Center the sprite within the square, same as Draw_Piece_At.
         Src := Rect
           (Kind_Type'Pos (State.View.Animation.Piece.Kind)
              * Cfg.Sprite_Size,
            Color_Type'Pos (State.View.Animation.Piece.Color)
              * Cfg.Sprite_Size,
            Cfg.Sprite_Size, Cfg.Sprite_Size);
         Dest := Rect
           (Integer (PX) + (Size - Piece_Size) / 2,
            Integer (PY) + (Size - Piece_Size) / 2,
            Piece_Size, Piece_Size);

         DrawTexturePro (Res.Sheet, Src, Dest, Vec (0, 0), 0.0, WHITE);
      end Draw_Animating_Piece;

      -- Rank numbers on the left strip, file letters on the bottom strip,
      -- following the board orientation (borderRankRect/borderFileRect).
      procedure Draw_Borders is
         X, Y     : Integer;
         Col, Row : Integer;
      begin
         for Rnk in 1 .. 8 loop
            case State.View.Orientation is
               when Light_Bottom => Row := 8 - Rnk;
               when Dark_Bottom  => Row := Rnk - 1;
            end case;
            Y := Cfg.Border_Size + Row * Cfg.Square_Size;
            DrawText
              ([1 => Character'Val (Character'Pos ('0') + Rnk)],
               C.int ((Cfg.Border_Size - 20) / 2),
               C.int (Y + (Cfg.Square_Size - 20) / 2),
               20, BLACK);
         end loop;
         for Fil in File_Type loop
            case State.View.Orientation is
               when Light_Bottom => Col := File_Type'Pos (Fil);
               when Dark_Bottom  => Col := 7 - File_Type'Pos (Fil);
            end case;
            X := Cfg.Border_Size + Col * Cfg.Square_Size;
            DrawText
              ([1 => File_Char (Fil)],
               C.int (X + (Cfg.Square_Size - 20) / 2),
               C.int (Board_Dim (Cfg) - Cfg.Border_Size
                      + (Cfg.Border_Size - 20) / 2),
               20, BLACK);
         end loop;
      end Draw_Borders;

      -- Move history panel on the right side of the board.
      procedure Draw_Panel is
         Line_Height : constant := 22;
         Font_Size   : constant := 16.0;
         Start_Y     : constant := 40;
         Max_Lines   : constant Integer :=
           (Board_Dim (Cfg) - Start_Y - 60) / Line_Height;
         Pair_Count  : Natural;
         First_Pair  : Natural;
         Y           : Integer;
      begin
         DrawRectangleRec
           (Rect (Board_Dim (Cfg), 0, Cfg.Panel_Width, Board_Dim (Cfg)),
            Panel_Bg);

         -- header: game mode
         if Cfg.Vs_Engine then
            DrawTextEx (Res.UI_Font, "Human (Light) vs Engine (Dark)",
                        Vec (Board_Dim (Cfg) + 10, 12), 14.0, 1.0, GRAY);
            declare
               Info : constant String :=
                 "Depth " & Num_Image (Cfg.Engine_Depth)
                 & " " & Num_Image (Cfg.Engine_Time_MS) & "ms"
                 & (if Cfg.Use_Book then " book" else "");
            begin
               DrawTextEx (Res.UI_Font, Info,
                           Vec (Board_Dim (Cfg) + 10, 30), 12.0, 1.0, DARKGRAY);
            end;
         else
            DrawTextEx (Res.UI_Font, "Human vs Human",
                        Vec (Board_Dim (Cfg) + 10, 12), 14.0, 1.0, GRAY);
         end if;

         -- move pairs, scrolled to show the most recent
         Pair_Count := (State.History_Count + 1) / 2;
         if Pair_Count > Max_Lines then
            First_Pair := Pair_Count - Max_Lines;
         else
            First_Pair := 0;
         end if;

         for P in First_Pair .. Pair_Count - 1 loop
            Y := Start_Y + (P - First_Pair) * Line_Height;
            DrawTextEx (Res.UI_Font, Num_Image (Natural (P + 1)) & ".",
                        Vec (Board_Dim (Cfg) + 10, Y), Font_Size, 1.0,
                        LIGHTGRAY);
            if 2 * P < State.History_Count then
               DrawTextEx (Res.UI_Font, Trim_SAN (State.History (2 * P)),
                           Vec (Board_Dim (Cfg) + 45, Y), Font_Size, 1.0,
                           WHITE);
            end if;
            if 2 * P + 1 < State.History_Count then
               DrawTextEx (Res.UI_Font, Trim_SAN (State.History (2 * P + 1)),
                           Vec (Board_Dim (Cfg) + 125, Y), Font_Size, 1.0,
                           WHITE);
            end if;
         end loop;

         -- hint at the bottom of the panel
         DrawTextEx (Res.UI_Font, "Click a piece to select,",
                     Vec (Board_Dim (Cfg) + 10, Board_Dim (Cfg) - 44),
                     12.0, 1.0, GRAY);
         DrawTextEx (Res.UI_Font, "click a target to move.",
                     Vec (Board_Dim (Cfg) + 10, Board_Dim (Cfg) - 28),
                     12.0, 1.0, GRAY);
         DrawTextEx (Res.UI_Font, "Press F to flip board.",
                     Vec (Board_Dim (Cfg) + 10, Board_Dim (Cfg) - 12),
                     12.0, 1.0, GRAY);
      end Draw_Panel;

      -- Game over message centered over the board.
      procedure Draw_Result_Overlay is
         Font_Size : constant := 28.0;
      begin
         if State.Result = Ongoing then
            return;
         end if;
         declare
            Msg    : constant String := Result_Message (State.Result);
            Text_W : constant Integer := Msg'Length * 17;
            X      : constant Integer := (Board_Dim (Cfg) - Text_W) / 2;
            Y      : constant Integer := Board_Dim (Cfg) / 2 - 24;
         begin
            DrawRectangleRec
              (Rect (0, Y - 10, Board_Dim (Cfg), 48), Overlay_Bg);
            DrawTextEx (Res.UI_Font, Msg, Vec (X, Y), Font_Size, 1.0, WHITE);
         end;
      end Draw_Result_Overlay;

   begin
      Chess.Engine.Search.Init_TT (State.TT);
      Sync_View (State.View, State.Pos);
      Update_Status;

      -- Load the opening book if enabled. Silently ignored if the
      -- file does not exist or fails to parse.
      if Cfg.Use_Book then
         declare
            Book_OK : Boolean;
         begin
            Chess.Polyglot.Read_Book ("books/openings.bin", State.Book, Book_OK);
            State.Book_Valid := Book_OK and then State.Book.Valid
              and then State.Book.Count > 0;
         exception
            when others =>
               State.Book_Valid := False;
         end;
      end if;

      -- Without a ready window there is nothing to show; skip the loop
      -- rather than calling into a half-initialized raylib. The window
      -- and resources still finalize (as no-ops) at scope exit.
      if Win.Ready then
         while not WindowShouldClose loop
            Update_Animation;

            -- Flip board orientation with the F key.
            if IsKeyPressed (KEY_F) then
               case State.View.Orientation is
                  when Light_Bottom => State.View.Orientation := Dark_Bottom;
                  when Dark_Bottom  => State.View.Orientation := Light_Bottom;
               end case;
            end if;

            Handle_Input;
            Handle_Engine_Turn;

            BeginDrawing;
            ClearBackground (LIGHTGRAY);
            Draw_Board;
            Draw_Animating_Piece;
            Draw_Borders;
            Draw_Panel;
            Draw_Result_Overlay;
            EndDrawing;
         end loop;
      end if;
   end Run_GUI;

end Ui.Gui;
