------------------------------------------------------------------------------
-- Graphical chess board built on raylib (body).
-- Ported from the Haskell reference UI (app/UI/Gui.hs, UI/Gui/Render.hs,
-- UI/Gui/BoardViewModel.hs):
--   - click-to-move input (no drag-and-drop)
--   - asynchronous engine search on a background task (UI stays
--     responsive while the engine thinks; stale results are discarded
--     via a generation counter)
--   - opening book, undo (history replay), captured-material display,
--     eval bar
--   - top menu bar (Game/View popups) and a modal settings dialog
--
-- Structure mirrors the Haskell modules, adapted to the current engine
-- interface:
--   Ui.Config      -- pure configuration (Run_GUI parameter, closed over
--                    by the nested procedures, the role config plays in
--                    Haskell's runGameLoop)
--   Ui.Resources   -- texture/fonts as a controlled type (declared object,
--                    closed over by the draw routines)
--   Ui.Board_View  -- view-side board model: piece placement as a plain
--                    Square_Ref array plus UI state (orientation,
--                    selection, legal targets, highlights). Depends only
--                    on the shared Chess domain types, not on engine
--                    internals.
--   Ui.Gui (here)  -- window lifecycle (controlled Window_Type), game
--                    state (heap-allocated Game_State), main loop, menu
--                    bar, settings dialog, and Sync_View: the single
--                    translation boundary from engine Position to view
--                    model, run once per move. The view renders and reads
--                    input from the View_Model only; engine internals are
--                    never coupled to it.
------------------------------------------------------------------------------

with Ada.Finalization;
with Ada.Numerics.Elementary_Functions;
with Ada.Strings.Unbounded;
with Interfaces.C;
with Raylib;
with Raylib.GUI;
with Chess;
with Chess.Engine;
with Chess.Engine.Search;
with Chess.Engine.Zobrist;
with Chess.Polyglot;
with Chess.SAN;
with Chess.UCI_Client;
with Ui.Board_View;
with Ui.Resources;

package body Ui.Gui is

   use Chess;
   use Chess.Engine;
   use Raylib;
   use Ui.Board_View;
   use Ui.Config;

   package C renames Interfaces.C;
   package GUI renames Raylib.GUI;

   use type C.C_float;
   use type C.C_bool;
   use type C.int;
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
   Menu_Bar_Bg    : constant Color := (28, 28, 28, 255);
   Coord_Color    : constant Color := (60, 60, 60, 255);

   -- Board coordinate labels (files/ranks) in the border strips,
   -- drawn with the UI font at a small size.
   Coord_Font_Size : constant := 15.0;

   -- Top menu bar layout.
   Menu_Button_Height : constant := 26;
   Menu_Button_Width  : constant := 96;
   Menu_Button_Gap    : constant := 6;
   Menu_Item_Height   : constant := 28;
   Menu_Popup_Width   : constant := 160;
   Menu_Popup_Pad     : constant := 6;

   -- Settings dialog layout.
   Dialog_Width     : constant := 320;
   Dialog_Height    : constant := 200;
   New_Game_Dialog_Width  : constant := 420;  -- wider: 5 opponent toggles
   New_Game_Dialog_Height : constant := 192;
   Dialog_Row_Height : constant := 26;
   Dialog_Gap       : constant := 8;
   -- raygui lays toggle groups out with each toggle as wide as the
   -- given bounds plus GROUP_PADDING (16) between them.
   Toggle_Group_Pad : constant := 16;

   -- Side panel layout.
   Panel_Pad           : constant := 10;
   Material_Row_Height : constant := 26;
   Undo_Button_Height  : constant := 28;

   -- Eval bar: a vertical bar at the left edge of the side panel.
   Eval_Bar_Width  : constant := 14;
   Eval_Bar_Gap    : constant := 8;
   -- Quick search behind the eval bar, run once per position.
   Eval_Budget_MS  : constant := 60;
   Eval_Max_Depth  : constant := 4;
   -- Scores at or beyond this magnitude are displayed as mate.
   Eval_Mate_Min   : constant := 99_000;

   -- Hint search (run on demand from the Hint button / H key).
   Hint_Budget_MS  : constant := 250;
   Hint_Max_Depth  : constant := 6;
   Hint_Color      : constant Color := (46, 160, 98, 190);

   -- Arrow rendering (hint arrow and user-drawn analysis arrows).
   -- Wide shafts with pointy triangular heads, drawn as filled polygons
   -- that share edges only (never overlap), so the transparency stays
   -- uniform. All user arrows share one muted, slightly transparent
   -- color.
   Arrow_Line_Width   : constant := 11.0;
   Arrow_Head_Len     : constant := 30.0;
   Arrow_Head_Width   : constant := 22.0;  -- full barb span
   User_Arrow_Color   : constant Color := (88, 110, 130, 170);
   Arrow_Preview_Color : constant Color := (88, 110, 130, 100);

   -- User-drawn analysis arrows (right-drag or Ctrl+click).
   Max_User_Arrows : constant := 12;

   type User_Arrow_Type is record
      From  : Square_Type := (File => A, Rank => 1);
      To    : Square_Type := (File => A, Rank => 1);
   end record;

   type User_Arrow_Array is
     array (Positive range 1 .. Max_User_Arrows) of User_Arrow_Type;

   Max_Plies : constant := 2048;  -- move history capacity

   -- Which popup menu of the top menu bar is open.
   type Menu_Id is (No_Menu, Game_Menu, View_Menu);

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
      Y := Cfg.Menu_Height + Cfg.Border_Size + Row * Cfg.Square_Size;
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
      BY := MY - C.C_float (Cfg.Menu_Height + Cfg.Border_Size);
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

   type Move_History_Array is
     array (Natural range 0 .. Max_Plies - 1) of Move_Type;

   -- Captured pieces per color and kind: Captured (C)(K) counts how
   -- many pieces of color C and kind K have been taken off the board.
   type Kind_Counts is array (Kind_Type) of Natural;
   type Captured_Array is array (Color_Type) of Kind_Counts;

   -- Standard material values, used for the advantage indicator.
   function Kind_Value (K : Kind_Type) return Natural is
     (case K is
        when Pawn   => 1,
        when Knight => 3,
        when Bishop => 3,
        when Rook   => 5,
        when Queen  => 9,
        when King   => 0);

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
      Move_History  : Move_History_Array;
      History_Count : Natural := 0;
      Rep_Tracker   : Repetition_Tracker;
      Captured      : Captured_Array := [others => [others => 0]];
      Result        : Game_Result_Type := Ongoing;
      -- Evaluation for the eval bar, in centipawns from Light's
      -- perspective (positive = Light is ahead).
      Eval_CP       : Integer := 0;
      Eval_Valid    : Boolean := False;
      -- Hint: the engine's suggested move for the side to move, shown
      -- as an arrow on the board until the next move.
      Hint_Move     : Move_Type :=
        (Source    => (File => A, Rank => 1),
         Target    => (File => A, Rank => 1),
         Promotion => No_Promotion);
      Hint_Valid    : Boolean := False;
      -- User-drawn analysis arrows (right-drag / Ctrl+click).
      User_Arrows       : User_Arrow_Array;
      User_Arrow_Count  : Natural := 0;
      Resigned      : Boolean := False;  -- set by the Resign menu item
      Resign_Loser  : Player_Type := Player_A;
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

   procedure Run_GUI (Initial_Cfg : Config_Type := Default_Config) is
      -- Declaration order is significant: the window initializes first
      -- (resources need its GL context), and finalization runs in reverse
      -- order at scope exit, so the resources are unloaded before the
      -- window closes -- on normal exit and on exception exit alike.
      Title : aliased constant String := "Ada Chess";
      -- Mutable copy of the initial configuration: the control panel
      -- updates the engine mode, strength and book settings at runtime,
      -- and the engine turn reads them fresh on every move.
      Cfg   : Config_Type := Initial_Cfg;
      Win   : Window_Type
        (Width  => C.int (Window_Width (Cfg)),
         Height => C.int (Window_Height (Cfg)),
         Title  => Title'Access);
      Res   : Ui.Resources.Resources_Type;
      State : constant Game_State_Access := new Game_State;

      -- Best-effort reverse mapping of the initial engine settings to
      -- a strength level for the spinner: the level whose preset
      -- matches the initial depth/time/book, defaulting to 5 (club
      -- player) when nothing matches exactly.
      function Detect_Level return Positive is
      begin
         for L in 1 .. 10 loop
            declare
               Preset : constant Config_Type := Level_Config (L);
            begin
               if Preset.Engine_Depth = Cfg.Engine_Depth
                 and then Preset.Engine_Time_MS = Cfg.Engine_Time_MS
                 and then Preset.Use_Book = Cfg.Use_Book
               then
                  return L;
               end if;
            end;
         end loop;
         return 5;
      end Detect_Level;

      -- raygui control state, persistent across frames: the controls
      -- read and update these through access parameters while drawing.
      Engine_Toggle : aliased C.C_bool := C.C_bool (Cfg.Vs_Engine);
      Book_Toggle   : aliased C.C_bool := C.C_bool (Cfg.Use_Book);
      Level_Value   : aliased C.int := C.int (Detect_Level);
      Spinner_Edit  : C.C_bool := C.C_bool (False);

      -- Menu bar and settings dialog state.
      Open_Menu     : Menu_Id := No_Menu;
      Settings_Open : Boolean := False;

      -- View toggles (View menu): show/hide board coordinates, eval bar,
      -- move animation, and arrows (hint + user-drawn).
      Show_Coordinates : Boolean := True;
      Show_Eval_Bar    : Boolean := True;
      Show_Animation   : Boolean := True;
      Show_Arrows      : Boolean := True;

      -- Help overlay state (? key toggles).
      Help_Open : Boolean := False;

      -- Game review state: after game over, step through moves with
      -- Left/Right arrows. Review_Ply is the ply being viewed (0 = start).
      Review_Mode : Boolean := False;
      Review_Ply  : Natural := 0;

      -- New Game dialog state: pending opponent (0 = engine, 1 = human)
      -- and side (0 = Light, 1 = Dark) selections.
      New_Game_Open : Boolean := False;
      Ng_Opponent   : aliased C.int := 0;
      Ng_Side       : aliased C.int := 0;

      -- Promotion picker state: the pending pawn move awaiting the
      -- human's choice of promotion piece. Promo_Armed becomes True
      -- after the dialog has been drawn for one full frame, so the
      -- click that opened it cannot immediately cancel or choose.
      Promo_Open  : Boolean := False;
      Promo_Armed : Boolean := False;
      Promo_From  : Square_Type := (File => A, Rank => 1);
      Promo_To    : Square_Type := (File => A, Rank => 1);

      -- User arrow input state: right-button drag in progress, and a
      -- pending Ctrl+click arrow source.
      Right_Drag_Active  : Boolean := False;
      Right_Drag_From    : Square_Type := (File => A, Rank => 1);
      Ctrl_Arrow_Pending : Boolean := False;
      Ctrl_Arrow_From    : Square_Type := (File => A, Rank => 1);

      -- Self-play (engine vs engine) pause state.
      Self_Play_Paused : Boolean := False;

      -------------------------------------------------------------------------
      -- Background engine search
      --
      -- The engine's move is computed by a separate task so the UI stays
      -- responsive while it thinks (at high strength levels the search
      -- budget is seconds). The task owns its own transposition table
      -- (Task_TT) -- the main thread never touches it -- and hands the
      -- result back through the protected object Search_Result, whose
      -- procedures never block the caller.
      --
      -- Stale results are discarded with a generation counter:
      -- Search_Gen is incremented on every position change (move, undo,
      -- new game), and a result is applied only when its generation
      -- still matches. Search_Active tracks whether the task is busy;
      -- Start is only called when it is False, so the main thread never
      -- blocks on the rendezvous.
      -------------------------------------------------------------------------

      Search_Active : Boolean := False;
      Search_Gen    : Natural := 0;

      protected type Search_Result_Type is
         procedure Set (M : Move_Type; OK : Boolean; Gen : Natural);
         procedure Get
           (M    : out Move_Type;
            OK   : out Boolean;
            Gen  : out Natural;
            Done : out Boolean);
      private
         Has_Result : Boolean := False;
         Result_M   : Move_Type :=
           (Source    => (File => A, Rank => 1),
            Target    => (File => A, Rank => 1),
            Promotion => No_Promotion);
         Result_OK  : Boolean := False;
         Result_Gen : Natural := 0;
      end Search_Result_Type;

      protected body Search_Result_Type is
         procedure Set (M : Move_Type; OK : Boolean; Gen : Natural) is
         begin
            Result_M   := M;
            Result_OK  := OK;
            Result_Gen := Gen;
            Has_Result := True;
         end Set;

         procedure Get
           (M    : out Move_Type;
            OK   : out Boolean;
            Gen  : out Natural;
            Done : out Boolean)
         is
         begin
            M    := Result_M;
            OK   := Result_OK;
            Gen  := Result_Gen;
            Done := Has_Result;
            if Has_Result then
               Has_Result := False;  -- consume
            end if;
         end Get;
      end Search_Result_Type;

      Search_Result : Search_Result_Type;

      -- The task's private transposition table (heap-allocated: ~2.7 MB).
      type TT_Access is access Chess.Engine.Search.TT_Type;
      Task_TT : constant not null TT_Access :=
        new Chess.Engine.Search.TT_Type;

      -- Generous stack: the search recurses deeply with significant
      -- locals per ply, so the default task stack could overflow.
      task type Engine_Task_Type with Storage_Size => 8 * 1024 * 1024 is
         entry Start
           (Pos       : Position_Type;
            Depth     : Natural;
            Budget_MS : Natural;
            Gen       : Natural;
            Use_UCI   : Boolean;
            UCI_Path  : Ada.Strings.Unbounded.Unbounded_String;
            UCI_Elo   : Natural;
            Threads   : Positive);
      end Engine_Task_Type;

      task body Engine_Task_Type is
         P         : Position_Type;
         P_Depth   : Natural;
         P_Budget  : Natural;
         P_Gen     : Natural;
         P_Use_UCI : Boolean := False;
         P_UCI_Path : Ada.Strings.Unbounded.Unbounded_String;
         P_UCI_Elo : Natural := 0;
         P_Threads : Positive := 1;
         M         : Move_Type;
         OK        : Boolean;
         D         : Natural;
         S         : Integer;
         UCI       : Chess.UCI_Client.Client_Type;
         UCI_Ready : Boolean := False;
      begin
         loop
            select
               accept Start
                 (Pos       : Position_Type;
                  Depth     : Natural;
                  Budget_MS : Natural;
                  Gen       : Natural;
                  Use_UCI   : Boolean;
                  UCI_Path  : Ada.Strings.Unbounded.Unbounded_String;
                  UCI_Elo   : Natural;
                  Threads   : Positive)
               do
                  P         := Pos;
                  P_Depth   := Depth;
                  P_Budget  := Budget_MS;
                  P_Gen     := Gen;
                  P_Use_UCI := Use_UCI;
                  P_UCI_Path := UCI_Path;
                  P_UCI_Elo := UCI_Elo;
                  P_Threads := Threads;
               end Start;
            or
               terminate;
            end select;

            if P_Use_UCI then
               -- External UCI engine (e.g. Stockfish). Spawn on first
               -- use, reuse the process across moves.
               if not UCI_Ready then
                  Chess.UCI_Client.Initialize
                    (UCI,
                     Ada.Strings.Unbounded.To_String (P_UCI_Path),
                     P_UCI_Elo,
                     UCI_Ready);
               end if;
               if UCI_Ready then
                  Chess.UCI_Client.Get_Best_Move
                    (UCI, P, P_Depth, P_Budget, M, OK);
               else
                  OK := False;
               end if;
            else
               if P_Threads > 1 then
                  Chess.Engine.Search.Best_Move_Parallel
                    (P, P_Depth, P_Budget, P_Threads, M, OK, D, S);
               else
                  Chess.Engine.Search.Best_Move_Iterative
                    (Task_TT.all, P, P_Depth, P_Budget, M, OK, D, S);
               end if;
            end if;
            Search_Result.Set (M, OK, P_Gen);
         end loop;

         -- Cleanup: shut down the external engine if one was spawned.
         if UCI_Ready then
            Chess.UCI_Client.Shutdown (UCI);
         end if;
      end Engine_Task_Type;

      Engine_Task : Engine_Task_Type;

      -- The game is over when the engine reports a result or the human
      -- resigned via the control panel.
      function Game_Over return Boolean is
        (State.Result /= Ongoing or else State.Resigned);

      -- Which player the engine controls (the opposite of the human's
      -- chosen side) and which player the human controls. Player_A is
      -- Light, Player_B is Dark.
      function Engine_Side return Player_Type is
        (if Cfg.Human_Color = Light then Player_B else Player_A);
      function Human_Side return Player_Type is
        (if Cfg.Human_Color = Light then Player_A else Player_B);

      -- Whether the engine controls the given player: never in human
      -- vs human, both sides in self-play and engine-vs-UCI, otherwise
      -- the side opposite the human's.
      function Engine_Controls (P : Player_Type) return Boolean is
      begin
         if not Cfg.Vs_Engine then
            return False;
         elsif Cfg.Self_Play or else Cfg.Engine_Vs_UCI then
            return True;
         else
            return P = Engine_Side;
         end if;
      end Engine_Controls;

      -- Add a user-drawn analysis arrow. When the list is full the
      -- oldest arrow is dropped.
      procedure Add_User_Arrow (From, To : Square_Type) is
      begin
         if State.User_Arrow_Count >= Max_User_Arrows then
            for I in 1 .. Max_User_Arrows - 1 loop
               State.User_Arrows (I) := State.User_Arrows (I + 1);
            end loop;
            State.User_Arrow_Count := Max_User_Arrows - 1;
         end if;
         State.User_Arrow_Count := State.User_Arrow_Count + 1;
         State.User_Arrows (State.User_Arrow_Count) :=
           (From => From, To => To);
      end Add_User_Arrow;

      procedure Clear_User_Arrows is
      begin
         State.User_Arrow_Count := 0;
         Ctrl_Arrow_Pending := False;
         Right_Drag_Active  := False;
      end Clear_User_Arrows;

      -- Recompute the game result after each move.
      -- Threefold repetition is detected via the Repetition_Tracker,
      -- which Apply_And_Record fills with pre-move Zobrist hashes.
      procedure Update_Status is
         Current_Hash : Interfaces.Unsigned_64;
      begin
         State.Result := Game_Result (State.Pos);

         Current_Hash := Chess.Engine.Zobrist.Hash (State.Pos);
         if State.Result = Ongoing
           and then Is_Threefold (State.Rep_Tracker, Current_Hash)
         then
            State.Result := Draw_Repetition;
         end if;

         -- Evaluation for the eval bar, from Light's perspective.
         -- Decided games get a fixed score; ongoing positions get a
         -- quick time-budgeted search (a shallow look ahead, so the
         -- bar reflects tactics, not just the static evaluation).
         if State.Result = Ongoing then
            declare
               M  : Move_Type;
               OK : Boolean;
               D  : Natural;
               S  : Integer;
            begin
               Chess.Engine.Search.Best_Move_Iterative
                 (State.TT, State.Pos, Eval_Max_Depth, Eval_Budget_MS,
                  M, OK, D, S);
               if OK then
                  State.Eval_CP :=
                    (if State.Pos.Side_To_Move = Player_A then S else -S);
                  State.Eval_Valid := True;
               end if;
            end;
         else
            case State.Result is
               when Checkmate_Light_Wins => State.Eval_CP := Eval_Mate_Min;
               when Checkmate_Dark_Wins  => State.Eval_CP := -Eval_Mate_Min;
               when others               => State.Eval_CP := 0;
            end case;
            State.Eval_Valid := True;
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

      -- Materialize the move From->To with the given promotion kind
      -- from the engine, once per click. No_Promotion matches ordinary
      -- moves; for promotions the caller picks the kind (the human via
      -- the promotion dialog, the engine via its search result).
      procedure Find_Move
        (From  : Square_Type;
         To    : Square_Type;
         Promo : Promotion_Type;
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
            if Moves (I).Target = To
              and then Moves (I).Promotion = Promo
            then
               M := Moves (I);
               Found := True;
               return;
            end if;
         end loop;
      end Find_Move;

      -- Apply a legal move, record its SAN and the move itself, track
      -- any captured piece, re-sync the view, and refresh derived state.
      -- Sets up a move animation (unless Animate is False, used when
      -- replaying the history during an undo) so the piece slides from
      -- source to target over Move_Animation_Duration seconds.
      procedure Apply_And_Record
        (M       : Move_Type;
         Animate : Boolean := True;
         Update  : Boolean := True)
      is
         SAN_Buf   : SAN_String;
         Pre_Hash  : Interfaces.Unsigned_64;
         Moved_Piece : Piece_Type;
         Piece_Found : Boolean;
         Target_Piece : Piece_Type;
         Target_Found : Boolean;
         Taken_Piece  : Piece_Type;
         Taken_Found  : Boolean := False;
      begin
         Chess.SAN.Move_To_SAN (State.Pos, M, SAN_Buf);
         -- Capture the moving piece before the move is applied, so the
         -- animation knows what to render in flight.
         Get_Square (State.Pos, M.Source, Moved_Piece, Piece_Found);
         -- Determine the captured piece (if any) before applying the
         -- move: a piece standing on the target square, or the en
         -- passant pawn beside the source square when a pawn moves
         -- diagonally onto an empty square.
         Get_Square (State.Pos, M.Target, Target_Piece, Target_Found);
         if Target_Found then
            Taken_Piece := Target_Piece;
            Taken_Found := True;
         elsif Piece_Found
           and then Moved_Piece.Kind = Pawn
           and then M.Source.File /= M.Target.File
         then
            Get_Square
              (State.Pos,
               (File => M.Target.File, Rank => M.Source.Rank),
               Taken_Piece, Taken_Found);
         end if;
         -- Push the pre-move Zobrist hash onto the repetition tracker
         -- so Update_Status can detect threefold repetition.
         Pre_Hash := Chess.Engine.Zobrist.Hash (State.Pos);
         Push_Key (State.Rep_Tracker, Pre_Hash);
         Apply_Move (State.Pos, M);
         if Taken_Found then
            State.Captured (Taken_Piece.Color) (Taken_Piece.Kind) :=
              State.Captured (Taken_Piece.Color) (Taken_Piece.Kind) + 1;
         end if;
         if State.History_Count < Max_Plies then
            State.History (State.History_Count) := SAN_Buf;
            State.Move_History (State.History_Count) := M;
            State.History_Count := State.History_Count + 1;
         end if;
         -- Position changed: any in-flight engine search is now stale,
         -- and any displayed hint or analysis arrows no longer apply.
         Search_Gen := Search_Gen + 1;
         State.Hint_Valid := False;
         Clear_User_Arrows;
         -- Re-translate the view from the new position, then record the
         -- last move for highlighting (applyFullMove in UI/Gui.hs).
         Sync_View (State.View, State.Pos);
         State.View.Last_Move := True;
         State.View.Last_From := M.Source;
         State.View.Last_To := M.Target;
         -- Set up the move animation. The view model now shows the piece
         -- at the target square; Draw_Board skips it there and
         -- Draw_Animating_Piece renders it sliding from source to target.
         if Animate and then Show_Animation and then Piece_Found then
            State.View.Animation_Active := True;
            State.View.Animation :=
              (Piece    => Moved_Piece,
               From     => M.Source,
               To       => M.Target,
               Elapsed  => 0.0,
               Duration => Move_Animation_Duration);
         end if;
         if Update then
            Update_Status;
         end if;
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

      -- Load the opening book on demand: at startup when the book is
      -- enabled, and later whenever the user enables it via the control
      -- panel. Tries Cfg.Book_Path first (settable via --book PATH on
      -- the command line); if that fails, falls back to the builtin
      -- books/openings.bin. Silently ignored if neither loads; the
      -- engine then falls back to search.
      procedure Ensure_Book_Loaded is
         Book_OK : Boolean;
         Path    : constant String :=
           Ada.Strings.Unbounded.To_String (Cfg.Book_Path);
      begin
         if State.Book_Valid then
            return;
         end if;

         -- Try the configured path first.
         if Path'Length > 0
           and then Path /= "books/openings.bin"
         then
            Chess.Polyglot.Read_Book (Path, State.Book, Book_OK);
            if Book_OK and then State.Book.Valid
              and then State.Book.Count > 0
            then
               State.Book_Valid := True;
               return;
            end if;
         end if;

         -- Fall back to the builtin book.
         Chess.Polyglot.Read_Book
           ("books/openings.bin", State.Book, Book_OK);
         State.Book_Valid := Book_OK and then State.Book.Valid
           and then State.Book.Count > 0;
      exception
         when others =>
            State.Book_Valid := False;
      end Ensure_Book_Loaded;

      -- Apply an engine strength level (1-10) to the mutable config,
      -- using the same presets as Ui.Config.Level_Config. Takes effect
      -- on the next engine turn; the book toggle follows the preset.
      procedure Apply_Level (Level : Integer) is
         Clamped : constant Integer :=
           Integer'Max (1, Integer'Min (10, Level));
         Preset  : constant Config_Type :=
           Level_Config (Positive (Clamped));
      begin
         Cfg.Engine_Depth   := Preset.Engine_Depth;
         Cfg.Engine_Time_MS := Preset.Engine_Time_MS;
         Cfg.Use_Book       := Preset.Use_Book;
         Book_Toggle        := C.C_bool (Preset.Use_Book);
         if Cfg.Use_Book then
            Ensure_Book_Loaded;
         end if;
      end Apply_Level;

      -- Flip the board orientation (F key and Flip Board button).
      procedure Flip_Orientation is
      begin
         case State.View.Orientation is
            when Light_Bottom => State.View.Orientation := Dark_Bottom;
            when Dark_Bottom  => State.View.Orientation := Light_Bottom;
         end case;
      end Flip_Orientation;

      -- New Game: back to the start position, clear the move history,
      -- the captured-piece counts, the repetition history (part of Pos)
      -- and the transposition table. The opening book is static data and
      -- stays loaded. Against the engine the board orients itself to the
      -- human's side; in human vs human it keeps its orientation.
      procedure Reset_Game is
      begin
         Search_Gen := Search_Gen + 1;  -- invalidate in-flight searches
         State.Hint_Valid := False;
         Clear_User_Arrows;
         Review_Mode := False;
         Help_Open   := False;
         State.Pos           := Start_Position;
         State.History_Count := 0;
         Reset_Tracker (State.Rep_Tracker);
         State.Captured      := [others => [others => 0]];
         State.Result        := Ongoing;
         State.Resigned      := False;
         State.Resign_Loser  := Player_A;
         Chess.Engine.Search.Init_TT (State.TT);
         if Cfg.Self_Play then
            State.View.Orientation := Light_Bottom;
         elsif Cfg.Vs_Engine then
            State.View.Orientation :=
              (if Cfg.Human_Color = Light
               then Light_Bottom else Dark_Bottom);
         end if;
         Sync_View (State.View, State.Pos);
         Update_Status;
      end Reset_Game;

      -- Resign: end the game immediately, showing the result overlay.
      -- In engine mode the human resigns (whichever side they play);
      -- in self-play and human vs human the side to move resigns.
      procedure Do_Resign is
      begin
         if Game_Over then
            return;
         end if;
         State.Resigned := True;
         if Cfg.Vs_Engine and then not Cfg.Self_Play then
            State.Resign_Loser := Human_Side;
         else
            State.Resign_Loser := State.Pos.Side_To_Move;
         end if;
         State.View.Animation_Active := False;
         Clear_Selection (State.View);
      end Do_Resign;

      function Resign_Message return String is
      begin
         if State.Resign_Loser = Player_A then
            return "Light resigns - Dark wins";
         else
            return "Dark resigns - Light wins";
         end if;
      end Resign_Message;

      -- Whether there is a move to take back right now. Against the
      -- engine, playing Dark, there is nothing of the human's to take
      -- back until the human has made a first move (two plies played).
      function Can_Undo return Boolean is
        (State.History_Count > 0
         and then not State.View.Animation_Active
         and then (not Cfg.Vs_Engine
                   or else Cfg.Self_Play
                   or else Cfg.Human_Color = Light
                   or else State.History_Count >= 2));

      -- Take back the last move (human vs human) or the last full round
      -- (engine mode, so the human is to move again). The position is
      -- rebuilt by replaying the remaining move history from the start
      -- position through the same Apply_And_Record path used for live
      -- moves, which keeps the position, SAN list and captured-piece
      -- counts consistent by construction.
      procedure Undo_Move is
         N : constant Natural := State.History_Count;
         R : Natural := 1;
      begin
         if not Can_Undo then
            return;
         end if;
         Search_Gen := Search_Gen + 1;  -- invalidate in-flight searches
         State.Hint_Valid := False;
         -- In engine mode (but not self-play), take back a second ply
         -- when removing just one would leave the engine to move again:
         -- after R plies are removed, Player_A is to move when (N - R)
         -- is even. We want the human to move. In self-play a single
         -- ply is taken back.
         if Cfg.Vs_Engine and then not Cfg.Self_Play and then N >= 2
           and then (if (N - 1) mod 2 = 0 then Player_A else Player_B)
                     /= Human_Side
         then
            R := 2;
         end if;
         State.Pos           := Start_Position;
         State.History_Count := 0;
         Reset_Tracker (State.Rep_Tracker);
         State.Captured      := [others => [others => 0]];
         State.Result        := Ongoing;
         State.Resigned      := False;
         State.Resign_Loser  := Player_A;
         State.View.Animation_Active := False;
         Sync_View (State.View, State.Pos);
         if N > R then
            for I in 0 .. N - R - 1 loop
               Apply_And_Record
                 (State.Move_History (Natural (I)),
                  Animate => False, Update => False);
            end loop;
         end if;
         Update_Status;
      end Undo_Move;

      -------------------------------------------------------------------------
      -- Game review: after game over, step through moves with Left/Right
      -- arrows. The board shows the position at Review_Ply by replaying
      -- from the start position. State.Pos is never modified — only the
      -- view model is updated for display.
      -------------------------------------------------------------------------

      -- Replay from start to the given ply and sync the view.
      procedure Replay_To_Ply (Ply : Natural) is
         Review_Pos : Position_Type := Start_Position;
      begin
         for I in 0 .. Ply - 1 loop
            exit when I >= State.History_Count;
            Apply_Move (Review_Pos, State.Move_History (Natural (I)));
         end loop;
         State.View.Animation_Active := False;
         Sync_View (State.View, Review_Pos);
         -- Highlight the last move played at this ply.
         if Ply > 0 and then Ply <= State.History_Count then
            State.View.Last_Move := True;
            State.View.Last_From :=
              State.Move_History (Natural (Ply - 1)).Source;
            State.View.Last_To :=
              State.Move_History (Natural (Ply - 1)).Target;
         else
            State.View.Last_Move := False;
         end if;
      end Replay_To_Ply;

      -- Enter review mode at the final position.
      procedure Enter_Review is
      begin
         if not Game_Over or else State.History_Count = 0 then
            return;
         end if;
         Review_Mode := True;
         Review_Ply  := State.History_Count;
         Replay_To_Ply (Review_Ply);
      end Enter_Review;

      -- Navigate review by Step plies (-1 = back, +1 = forward).
      procedure Review_Navigate (Step : Integer) is
         New_Ply : Integer;
      begin
         if not Review_Mode then
            return;
         end if;
         New_Ply := Integer (Review_Ply) + Step;
         if New_Ply < 0 then
            New_Ply := 0;
         elsif New_Ply > Integer (State.History_Count) then
            New_Ply := Integer (State.History_Count);
         end if;
         Review_Ply := Natural (New_Ply);
         Replay_To_Ply (Review_Ply);
      end Review_Navigate;

      -- Exit review mode, restoring the view to the current position.
      procedure Exit_Review is
      begin
         if not Review_Mode then
            return;
         end if;
         Review_Mode := False;
         State.View.Animation_Active := False;
         Sync_View (State.View, State.Pos);
      end Exit_Review;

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
         -- Modal dialogs, open menus, help overlay, and review mode
         -- swallow all board input.
         if Settings_Open or else New_Game_Open or else Promo_Open
           or else Open_Menu /= No_Menu
           or else Help_Open
           or else Review_Mode
         then
            return;
         end if;

         Mouse := GetMousePosition;

         -- Right-click analysis arrows: press on a square starts a
         -- drag, release on another square draws the arrow. Works even
         -- when the game is over or the engine is thinking. A click
         -- without drag (same square) clears all arrows.
         --
         -- Safety: if a drag is marked active but the button is no
         -- longer held (e.g. the release was missed because a modal
         -- opened mid-drag or the window lost focus), reset the state
         -- so the next press starts a fresh drag.
         if Right_Drag_Active
           and then not Boolean (IsMouseButtonDown (MOUSE_BUTTON_RIGHT))
         then
            Right_Drag_Active := False;
         end if;

         if Boolean (IsMouseButtonPressed (MOUSE_BUTTON_RIGHT)) then
            Screen_To_Square
              (Cfg, State.View.Orientation, Mouse.x, Mouse.y, Sq, Valid);
            Right_Drag_Active := Valid;
            if Valid then
               Right_Drag_From := Sq;
            end if;
         end if;
         if Boolean (IsMouseButtonReleased (MOUSE_BUTTON_RIGHT))
           and then Right_Drag_Active
         then
            Right_Drag_Active := False;
            Screen_To_Square
              (Cfg, State.View.Orientation, Mouse.x, Mouse.y, Sq, Valid);
            if Valid then
               if Sq = Right_Drag_From then
                  Clear_User_Arrows;
               else
                  Add_User_Arrow (Right_Drag_From, Sq);
               end if;
            end if;
         end if;

         -- Ctrl+click analysis arrows: first click picks the source,
         -- the second click on another square draws the arrow. Like
         -- right-drag, works even when the game is over or the engine
         -- is thinking.
         if Boolean (IsMouseButtonPressed (MOUSE_BUTTON_LEFT))
           and then
             (Boolean (IsKeyDown (KEY_LEFT_CONTROL))
              or else Boolean (IsKeyDown (KEY_RIGHT_CONTROL)))
         then
            if Mouse.y >= C.C_float (Cfg.Menu_Height) then
               Screen_To_Square
                 (Cfg, State.View.Orientation, Mouse.x, Mouse.y, Sq, Valid);
               if Valid then
                  if Ctrl_Arrow_Pending and then Sq /= Ctrl_Arrow_From then
                     Add_User_Arrow (Ctrl_Arrow_From, Sq);
                     Ctrl_Arrow_Pending := False;
                  else
                     Ctrl_Arrow_From := Sq;
                     Ctrl_Arrow_Pending := True;
                  end if;
               end if;
            end if;
            return;
         end if;

         if Game_Over then
            return;  -- game over
         end if;
         if State.View.Animation_Active then
            return;  -- animation in progress
         end if;
         if Engine_Controls (State.Pos.Side_To_Move) then
            return;  -- engine's turn (either side in self-play)
         end if;
         if not IsMouseButtonPressed (MOUSE_BUTTON_LEFT) then
            return;
         end if;

         if Mouse.y < C.C_float (Cfg.Menu_Height) then
            return;  -- menu bar area, not the board
         end if;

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
            -- A pawn reaching the last rank must promote: open the
            -- promotion picker instead of moving immediately.
            Slot := Slot_At (State.View, State.View.Selected_Sq);
            if Slot.Is_Occupied
              and then Slot.Piece.Kind = Pawn
              and then
                ((Slot.Piece.Color = Light and then Sq.Rank = 8)
                 or else (Slot.Piece.Color = Dark and then Sq.Rank = 1))
            then
               Promo_From := State.View.Selected_Sq;
               Promo_To   := Sq;
               Promo_Open := True;
               Promo_Armed := False;
               Clear_Selection (State.View);
            else
               Find_Move
                 (State.View.Selected_Sq, Sq, No_Promotion, M, OK);
               if OK then
                  Apply_And_Record (M);
               end if;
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
      -- Apply the background search's result when it arrives. Waits for
      -- any move animation to finish first (as the synchronous version
      -- did). A result whose generation no longer matches (the position
      -- changed while searching: undo, new game) is discarded; the next
      -- frame re-evaluates whether a fresh search is needed.
      procedure Poll_Engine_Result is
         M    : Move_Type;
         OK   : Boolean;
         Gen  : Natural;
         Done : Boolean;
      begin
         if not Search_Active
           or else State.View.Animation_Active
           or else (Cfg.Self_Play and then Self_Play_Paused)
         then
            return;
         end if;
         Search_Result.Get (M, OK, Gen, Done);
         if not Done then
            return;
         end if;
         Search_Active := False;
         if Gen /= Search_Gen then
            return;  -- stale result
         end if;
         if OK
           and then Cfg.Vs_Engine
           and then not Game_Over
           and then Engine_Controls (State.Pos.Side_To_Move)
         then
            Apply_And_Record (M);
         end if;
      end Poll_Engine_Result;

      -- Engine turn: check the opening book on the main thread (fast:
      -- hash + binary search), then hand the search to the background
      -- task. The rendezvous returns as soon as the task has copied the
      -- parameters; the result is applied by Poll_Engine_Result on a
      -- later frame.
      procedure Handle_Engine_Turn is
         M  : Move_Type;
         OK : Boolean;
      begin
         if not Cfg.Vs_Engine
           or else not Engine_Controls (State.Pos.Side_To_Move)
           or else Game_Over
           or else State.View.Animation_Active
           or else Search_Active
           or else Self_Play_Paused
         then
            return;
         end if;

         -- Determine whether the side to move uses the external UCI
         -- engine. In human-vs-UCI mode the UCI engine always plays;
         -- in engine-vs-UCI mode only the designated UCI side does.
         declare
            Use_UCI : constant Boolean :=
              Cfg.Vs_UCI_Engine
              or else (Cfg.Engine_Vs_UCI
                       and then Player_Color (State.Pos.Side_To_Move)
                               = Cfg.UCI_Side);
         begin
            -- Check the opening book first (internal engine only;
            -- external UCI engines manage their own books).
            OK := False;
            if not Use_UCI
              and then Cfg.Use_Book
              and then State.Book_Valid
            then
               Chess.Polyglot.Lookup_Book_Move
                 (State.Pos, State.Book, M, OK,
                  Randomize => Cfg.Book_Random);
               if OK and then not Is_Legal_Move (State.Pos, M) then
                  OK := False;  -- corrupt book entry: fall back to search
               end if;
            end if;

            if OK then
               Apply_And_Record (M);
            else
               Engine_Task.Start
                 (State.Pos, Cfg.Engine_Depth, Cfg.Engine_Time_MS,
                  Search_Gen,
                  Use_UCI, Cfg.UCI_Engine_Path, Cfg.UCI_Elo,
                  Cfg.Search_Threads);
               Search_Active := True;
            end if;
         end;
      end Handle_Engine_Turn;

      -- Whether a hint can be shown right now: game ongoing, no
      -- animation or search in flight, no modal open, not self-play,
      -- and (in engine mode) it is the human's own turn.
      function Can_Hint return Boolean is
        (not Game_Over
         and then not State.View.Animation_Active
         and then not Search_Active
         and then not Settings_Open
         and then not New_Game_Open
         and then not Promo_Open
         and then Open_Menu = No_Menu
         and then not Cfg.Self_Play
         and then (not Cfg.Vs_Engine
                   or else State.Pos.Side_To_Move /= Engine_Side));

      -- Compute and show the engine's suggested move for the side to
      -- move. Runs a short search on the main thread (a brief pause on
      -- click); the arrow stays on the board until the next move.
      procedure Show_Hint is
         M : Move_Type;
         OK : Boolean;
         D : Natural;
         S : Integer;
      begin
         if not Can_Hint then
            return;
         end if;
         Chess.Engine.Search.Best_Move_Iterative
           (State.TT, State.Pos, Hint_Max_Depth, Hint_Budget_MS,
            M, OK, D, S);
         if OK then
            State.Hint_Move  := M;
            State.Hint_Valid := True;
         end if;
      end Show_Hint;

      -- Source rectangle of a piece within the sprite sheet.
      function Sprite_Src (P : Piece_Type) return Rectangle is
        (Rect (Kind_Type'Pos (P.Kind) * Cfg.Sprite_Size,
               Color_Type'Pos (P.Color) * Cfg.Sprite_Size,
               Cfg.Sprite_Size, Cfg.Sprite_Size));

      -- Draw one piece centered in its square. The sprite is scaled by an
      -- integer factor so pixels stay crisp (as in the Haskell UI).
      procedure Draw_Piece_At (X, Y : Integer; P : Piece_Type) is
         Factor : constant Integer :=
           Integer'Max (1, Cfg.Square_Size / Cfg.Sprite_Size);
         Size   : constant Integer := Factor * Cfg.Sprite_Size;
         Dest   : constant Rectangle := Rect
           (X + (Cfg.Square_Size - Size) / 2,
            Y + (Cfg.Square_Size - Size) / 2,
            Size, Size);
      begin
         DrawTexturePro (Res.Sheet, Sprite_Src (P), Dest, Vec (0, 0), 0.0, WHITE);
      end Draw_Piece_At;

      -- Total material value of the pieces of color C that have been
      -- captured (standard piece values, king excluded).
      function Material_Score (C : Color_Type) return Natural is
         S : Natural := 0;
      begin
         for K in Kind_Type loop
            S := S + State.Captured (C) (K) * Kind_Value (K);
         end loop;
         return S;
      end Material_Score;

      -- One material row in the panel: the label for Side, the pieces
      -- of the opposite color that Side has captured (small sprites,
      -- most valuable first), and the material advantage "+N" when
      -- Side is ahead.
      procedure Draw_Material_Row (Y : Integer; Side : Color_Type) is
         PX      : constant Integer := Board_Dim (Cfg);
         CXI     : constant Integer := PX + Eval_Bar_Width + Eval_Bar_Gap;
         Lost    : constant Color_Type := Flip_Color (Side);
         Total   : Natural := 0;
         Adv     : Integer;
         Label   : constant String :=
           (case Side is when Light => "Light", when Dark => "Dark");
         Label_W : constant Integer := 44;
         Adv_W   : constant Integer := 30;
         Icons_X : constant Integer := CXI + Panel_Pad + Label_W;
         Avail_W : constant Integer :=
           Cfg.Panel_Width - Eval_Bar_Width - Eval_Bar_Gap
           - 2 * Panel_Pad - Label_W - Adv_W;
         Icon    : Integer := 20;
         X       : Integer;
         Order   : constant array (Positive range <>) of Kind_Type :=
           [Queen, Rook, Bishop, Knight, Pawn];

         procedure Draw_Icon (IX, IY, ISize : Integer; P : Piece_Type) is
            Dest : constant Rectangle := Rect (IX, IY, ISize, ISize);
         begin
            DrawTexturePro
              (Res.Sheet, Sprite_Src (P), Dest, Vec (0, 0), 0.0, WHITE);
         end Draw_Icon;
      begin
         for K in Kind_Type loop
            Total := Total + State.Captured (Lost) (K);
         end loop;

         -- Side label.
         DrawTextEx (Res.UI_Font, Label,
                     Vec (CXI + Panel_Pad,
                          Y + (Material_Row_Height - 13) / 2),
                     13.0, 1.0, GRAY);

         -- Captured pieces; the icons shrink when many were taken.
         if Total > 0 then
            Icon := Integer'Max
              (8, Integer'Min (20, (Avail_W - 2 * (Total - 1)) / Total));
            X := Icons_X;
            for I in Order'Range loop
               for J in 1 .. State.Captured (Lost) (Order (I)) loop
                  Draw_Icon
                    (X, Y + (Material_Row_Height - Icon) / 2,
                     Icon, (Color => Lost, Kind => Order (I)));
                  X := X + Icon + 2;
               end loop;
            end loop;
         end if;

         -- Material advantage for Side, right-aligned.
         Adv := Integer (Material_Score (Lost))
           - Integer (Material_Score (Side));
         if Adv > 0 then
            declare
               Txt : constant String := "+" & Num_Image (Natural (Adv));
               W   : constant C.C_float :=
                 MeasureTextEx (Res.UI_Font, Txt, 13.0, 1.0).x;
            begin
               DrawTextEx
                 (Res.UI_Font, Txt,
                  Vec (PX + Cfg.Panel_Width - Panel_Pad - Integer (W),
                       Y + (Material_Row_Height - 13) / 2),
                  13.0, 1.0, LIGHTGRAY);
            end;
         end if;
      end Draw_Material_Row;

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
         Dest := Rect
           (Integer (PX) + (Size - Piece_Size) / 2,
            Integer (PY) + (Size - Piece_Size) / 2,
            Piece_Size, Piece_Size);

         DrawTexturePro
           (Res.Sheet, Sprite_Src (State.View.Animation.Piece),
            Dest, Vec (0, 0), 0.0, WHITE);
      end Draw_Animating_Piece;

      -- Draw the hint arrow from the suggested move's source square to
      -- its target square, over the pieces: a thick line plus a
      -- triangular head at the target end.
      -- Draw an arrow between two squares. Straight for ordinary
      -- moves; knight-geometry moves (1x2 or 2x1) get an L-shaped path
      -- along the squares, longer leg first, with a joint dot smoothing
      -- the corner. The head sits slightly before the target center so
      -- the piece stays visible.
      procedure Draw_Arrow (From, To : Square_Type; Tint : Color) is
         X1, Y1, X2, Y2 : C.C_float;
         Half_Sq : constant C.C_float :=
           C.C_float (Cfg.Square_Size) / 2.0;
         W  : constant C.C_float := Arrow_Line_Width / 2.0;
         Wh : constant C.C_float := Arrow_Head_Width / 2.0;
         DF, DR : Integer;

         procedure Center (Sq : Square_Type; CX, CY : out C.C_float) is
            X, Y : Integer;
         begin
            Square_Position (Cfg, State.View.Orientation, Sq, X, Y);
            CX := C.C_float (X) + Half_Sq;
            CY := C.C_float (Y) + Half_Sq;
         end Center;

         -- Unit vector from A to B, plus the distance.
         procedure Unit
           (AX, AY, BX, BY : C.C_float;
            UX, UY, Len   : out C.C_float)
         is
            DX, DY : C.C_float;
         begin
            DX := BX - AX;
            DY := BY - AY;
            Len := C.C_float
              (Ada.Numerics.Elementary_Functions.Sqrt
                 (Float (DX * DX + DY * DY)));
            if Len < 1.0 then
               UX := 0.0;
               UY := 0.0;
            else
               UX := DX / Len;
               UY := DY / Len;
            end if;
         end Unit;

         -- Fill a quad (corners in order) as two triangles.
         -- Vertices are wound counter-clockwise on screen (Y-down)
         -- as required by raylib's DrawTriangle.
         procedure Quad
           (P1x, P1y, P2x, P2y, P3x, P3y, P4x, P4y : C.C_float)
         is
         begin
            DrawTriangle
              ((x => P1x, y => P1y), (x => P3x, y => P3y),
               (x => P2x, y => P2y), Tint);
            DrawTriangle
              ((x => P1x, y => P1y), (x => P4x, y => P4y),
               (x => P3x, y => P3y), Tint);
         end Quad;

         -- Pointy head: triangle from the barb line to the tip.
         -- Wound counter-clockwise on screen for raylib.
         procedure Head
           (TipX, TipY, BCx, BCy, Nx, Ny : C.C_float)
         is
         begin
            DrawTriangle
              ((x => TipX, y => TipY),
               (x => BCx - Nx * Wh, y => BCy - Ny * Wh),
               (x => BCx + Nx * Wh, y => BCy + Ny * Wh),
               Tint);
         end Head;
      begin
         Center (From, X1, Y1);
         Center (To, X2, Y2);
         DF := abs (File_Type'Pos (To.File) - File_Type'Pos (From.File));
         DR := abs (Integer (To.Rank) - Integer (From.Rank));

         if (DF = 1 and then DR = 2) or else (DF = 2 and then DR = 1) then
            -- Knight move: L-shaped path along the squares, longer leg
            -- first, with a mitered corner. The two leg quads share the
            -- miter diagonal as an edge, and the head triangle shares
            -- the barb line with the leg-2 quad, so no polygon ever
            -- overlaps another and the alpha stays uniform.
            declare
               WP             : Square_Type;
               WX, WY         : C.C_float;
               U1x, U1y, Len1 : C.C_float;
               U2x, U2y, Len2 : C.C_float;
               Mox, Moy       : C.C_float;
               Mix, Miy       : C.C_float;
               N1x, N1y       : C.C_float;
               N2x, N2y       : C.C_float;
               TAx, TAy       : C.C_float;
               TipX, TipY     : C.C_float;
               BCx, BCy       : C.C_float;
            begin
               if DF > DR then
                  WP := (File => To.File, Rank => From.Rank);
               else
                  WP := (File => From.File, Rank => To.Rank);
               end if;
               Center (WP, WX, WY);
               Unit (X1, Y1, WX, WY, U1x, U1y, Len1);
               Unit (WX, WY, X2, Y2, U2x, U2y, Len2);
               if Len1 < 1.0 or else Len2 < 1.0 then
                  return;
               end if;
               -- For a 90-degree turn the outer normal of leg 1 is -U2
               -- and of leg 2 is U1; the miter points lie W off the
               -- corner along the diagonal.
               N1x := -U2x;
               N1y := -U2y;
               N2x := U1x;
               N2y := U1y;
               Mox := WX + (U1x - U2x) * W;
               Moy := WY + (U1y - U2y) * W;
               Mix := WX + (U2x - U1x) * W;
               Miy := WY + (U2y - U1y) * W;
               -- Leg 1: trimmed tail to the miter diagonal.
               TAx := X1 + U1x * Half_Sq * 0.4;
               TAy := Y1 + U1y * Half_Sq * 0.4;
               Quad (TAx + N1x * W, TAy + N1y * W,
                     TAx - N1x * W, TAy - N1y * W,
                     Mix, Miy,
                     Mox, Moy);
               -- Leg 2: miter diagonal to the head's barb line.
               TipX := X2 - U2x * Half_Sq * 0.15;
               TipY := Y2 - U2y * Half_Sq * 0.15;
               BCx := TipX - U2x * Arrow_Head_Len;
               BCy := TipY - U2y * Arrow_Head_Len;
               Quad (Mix, Miy,
                     Mox, Moy,
                     BCx + N2x * W, BCy + N2y * W,
                     BCx - N2x * W, BCy - N2y * W);
               Head (TipX, TipY, BCx, BCy, N2x, N2y);
            end;
         else
            declare
               UX, UY, Len : C.C_float;
               Nx, Ny      : C.C_float;
               TAx, TAy    : C.C_float;
               TipX, TipY  : C.C_float;
               BCx, BCy    : C.C_float;
            begin
               Unit (X1, Y1, X2, Y2, UX, UY, Len);
               if Len < 1.0 then
                  return;
               end if;
               Nx := -UY;
               Ny := UX;
               TAx := X1 + UX * Half_Sq * 0.4;
               TAy := Y1 + UY * Half_Sq * 0.4;
               TipX := X2 - UX * Half_Sq * 0.15;
               TipY := Y2 - UY * Half_Sq * 0.15;
               BCx := TipX - UX * Arrow_Head_Len;
               BCy := TipY - UY * Arrow_Head_Len;
               Quad (TAx + Nx * W, TAy + Ny * W,
                     TAx - Nx * W, TAy - Ny * W,
                     BCx - Nx * W, BCy - Ny * W,
                     BCx + Nx * W, BCy + Ny * W);
               Head (TipX, TipY, BCx, BCy, Nx, Ny);
            end;
         end if;
      end Draw_Arrow;

      -- The hint arrow: the engine's suggested move.
      procedure Draw_Hint is
      begin
         if State.Hint_Valid then
            Draw_Arrow (State.Hint_Move.Source, State.Hint_Move.Target,
                        Hint_Color);
         end if;
      end Draw_Hint;

      -- User-drawn analysis arrows, plus the live preview while
      -- right-dragging and the marker for a pending Ctrl+click source.
      procedure Draw_User_Arrows is
         Mouse : Vector2;
         Sq    : Square_Type;
         Valid : Boolean;
         CX, CY : C.C_float;
         X, Y   : Integer;
      begin
         for I in 1 .. State.User_Arrow_Count loop
            Draw_Arrow (State.User_Arrows (I).From,
                        State.User_Arrows (I).To,
                        User_Arrow_Color);
         end loop;

         if Right_Drag_Active then
            Mouse := GetMousePosition;
            Screen_To_Square
              (Cfg, State.View.Orientation, Mouse.x, Mouse.y, Sq, Valid);
            if Valid and then Sq /= Right_Drag_From then
               Draw_Arrow (Right_Drag_From, Sq, Arrow_Preview_Color);
            end if;
         end if;

         if Ctrl_Arrow_Pending then
            Square_Position (Cfg, State.View.Orientation,
                             Ctrl_Arrow_From, X, Y);
            CX := C.C_float (X) + C.C_float (Cfg.Square_Size) / 2.0;
            CY := C.C_float (Y) + C.C_float (Cfg.Square_Size) / 2.0;
            DrawCircleV ((x => CX, y => CY),
                         C.C_float (Cfg.Square_Size) * 0.12,
                         User_Arrow_Color);
         end if;
      end Draw_User_Arrows;

      -- Rank numbers on the left strip, file letters on the bottom strip,
      -- following the board orientation (borderRankRect/borderFileRect).
      -- Drawn with the dedicated board font at a small size, centered in
      -- the border strips.
      procedure Draw_Borders is
         X, Y     : Integer;
         Col, Row : Integer;

         -- Draw a single coordinate label centered on (CX, CY).
         procedure Draw_Coord (S : String; CX, CY : Integer) is
            W : constant C.C_float :=
              MeasureTextEx (Res.UI_Font, S, Coord_Font_Size, 1.0).x;
         begin
            DrawTextEx
              (Res.UI_Font, S,
               Vec (CX - Integer (W) / 2,
                    CY - Integer (Coord_Font_Size) / 2),
               Coord_Font_Size, 1.0, Coord_Color);
         end Draw_Coord;
      begin
         for Rnk in 1 .. 8 loop
            case State.View.Orientation is
               when Light_Bottom => Row := 8 - Rnk;
               when Dark_Bottom  => Row := Rnk - 1;
            end case;
            Y := Cfg.Menu_Height + Cfg.Border_Size + Row * Cfg.Square_Size;
            Draw_Coord
              ([1 => Character'Val (Character'Pos ('0') + Rnk)],
               Cfg.Border_Size / 2,
               Y + Cfg.Square_Size / 2);
         end loop;
         for Fil in File_Type loop
            case State.View.Orientation is
               when Light_Bottom => Col := File_Type'Pos (Fil);
               when Dark_Bottom  => Col := 7 - File_Type'Pos (Fil);
            end case;
            X := Cfg.Border_Size + Col * Cfg.Square_Size;
            Draw_Coord
              ([1 => File_Char (Fil)],
               X + Cfg.Square_Size / 2,
               Cfg.Menu_Height + Board_Dim (Cfg) - Cfg.Border_Size / 2);
         end loop;
      end Draw_Borders;

      -- Bounds of the Index-th menu bar button (1 = Game, 2 = View,
      -- 3 = Settings).
      function Menu_Button_Rect (Index : Positive) return Rectangle is
        (Rect (8 + (Index - 1) * (Menu_Button_Width + Menu_Button_Gap),
               (Cfg.Menu_Height - Menu_Button_Height) / 2,
               Menu_Button_Width, Menu_Button_Height));

      -- Bounds of the popup list belonging to a menu, dropping down
      -- from its button into the board area.
      function Menu_Popup_Rect (Menu : Menu_Id) return Rectangle is
         Items : constant Integer :=
           (case Menu is
               when Game_Menu => (if Cfg.Self_Play then 3 else 2),
               when View_Menu => 5,
               when No_Menu   => 0);
         Button : constant Positive :=
           (case Menu is
               when Game_Menu => 1,
               when View_Menu => 2,
               when No_Menu   => 1);
      begin
         return Rect
           (8 + (Button - 1) * (Menu_Button_Width + Menu_Button_Gap),
            Cfg.Menu_Height,
            Menu_Popup_Width,
            Items * Menu_Item_Height + 2 * Menu_Popup_Pad);
      end Menu_Popup_Rect;

      -- Top menu bar: Game and View popup menus plus a Settings button
      -- that opens the modal settings dialog. raygui controls are
      -- immediate-mode: each call both renders the control and processes
      -- its input, so the actions below take effect the same frame the
      -- user clicks. Drawn after the board and panel; the open popup is
      -- drawn on top of everything by Draw_Menu_Popup.
      procedure Draw_Menu_Bar is
      begin
         DrawRectangleRec
           (Rect (0, 0, Window_Width (Cfg), Cfg.Menu_Height), Menu_Bar_Bg);

         -- While a modal dialog is open the menu bar is inert.
         if Settings_Open or else New_Game_Open or else Promo_Open then
            GUI.GuiLock;
         end if;

         if GUI.GuiButton (Menu_Button_Rect (1), "Game") = 1 then
            case Open_Menu is
               when Game_Menu => Open_Menu := No_Menu;
               when others    => Open_Menu := Game_Menu;
            end case;
         end if;
         if GUI.GuiButton (Menu_Button_Rect (2), "View") = 1 then
            case Open_Menu is
               when View_Menu => Open_Menu := No_Menu;
               when others    => Open_Menu := View_Menu;
            end case;
         end if;
         if GUI.GuiButton (Menu_Button_Rect (3), "Settings") = 1 then
            Open_Menu     := No_Menu;
            New_Game_Open := False;
            Settings_Open := True;
            Spinner_Edit  := C.C_bool (False);
         end if;

         if Settings_Open or else New_Game_Open or else Promo_Open then
            GUI.GuiUnlock;
         end if;
      end Draw_Menu_Bar;

      -- The open popup menu, drawn last so it overlays the board and
      -- panel. A click outside the popup and outside the menu bar
      -- buttons closes the menu without reaching the board.
      procedure Draw_Menu_Popup is
         R      : Rectangle;
         Mouse  : Vector2;
         Item_Y : Integer;
         Unused : C.int;
         pragma Unreferenced (Unused);
      begin
         if Open_Menu = No_Menu then
            return;
         end if;
         R := Menu_Popup_Rect (Open_Menu);

         if IsMouseButtonPressed (MOUSE_BUTTON_LEFT) then
            Mouse := GetMousePosition;
            if not CheckCollisionPointRec (Mouse, R)
              and then not CheckCollisionPointRec
                (Mouse, Menu_Button_Rect (1))
              and then not CheckCollisionPointRec
                (Mouse, Menu_Button_Rect (2))
              and then not CheckCollisionPointRec
                (Mouse, Menu_Button_Rect (3))
            then
               Open_Menu := No_Menu;
               return;
            end if;
         end if;

         Unused := GUI.GuiPanel (R, "");
         Item_Y := Integer (R.y) + Menu_Popup_Pad;
         case Open_Menu is
            when Game_Menu =>
               if GUI.GuiButton
                 (Rect (Integer (R.x) + Menu_Popup_Pad, Item_Y,
                        Menu_Popup_Width - 2 * Menu_Popup_Pad,
                        Menu_Item_Height),
                  "New Game...") = 1
               then
                  -- Open the new-game dialog, pre-filled with the
                  -- current opponent and side.
                  Ng_Opponent   :=
                    C.int (if Cfg.Engine_Vs_UCI then 4
                           elsif Cfg.Self_Play then 2
                           elsif Cfg.Vs_UCI_Engine then 3
                           elsif Cfg.Vs_Engine then 0 else 1);
                  Ng_Side       :=
                    C.int (if Cfg.Human_Color = Light then 0 else 1);
                  Settings_Open := False;
                  New_Game_Open := True;
                  Open_Menu     := No_Menu;
               end if;
               Item_Y := Item_Y + Menu_Item_Height;
               if Cfg.Self_Play then
                  if GUI.GuiButton
                    (Rect (Integer (R.x) + Menu_Popup_Pad, Item_Y,
                           Menu_Popup_Width - 2 * Menu_Popup_Pad,
                           Menu_Item_Height),
                     (if Self_Play_Paused then "Resume" else "Pause")) = 1
                  then
                     Self_Play_Paused := not Self_Play_Paused;
                     Open_Menu := No_Menu;
                  end if;
                  Item_Y := Item_Y + Menu_Item_Height;
               end if;
               if GUI.GuiButton
                 (Rect (Integer (R.x) + Menu_Popup_Pad, Item_Y,
                        Menu_Popup_Width - 2 * Menu_Popup_Pad,
                        Menu_Item_Height),
                  "Resign") = 1
               then
                  Do_Resign;
                  Open_Menu := No_Menu;
               end if;
            when View_Menu =>
               if GUI.GuiButton
                 (Rect (Integer (R.x) + Menu_Popup_Pad, Item_Y,
                        Menu_Popup_Width - 2 * Menu_Popup_Pad,
                        Menu_Item_Height),
                  "Flip Board") = 1
               then
                  Flip_Orientation;
                  Open_Menu := No_Menu;
               end if;
               Item_Y := Item_Y + Menu_Item_Height;
               if GUI.GuiButton
                 (Rect (Integer (R.x) + Menu_Popup_Pad, Item_Y,
                        Menu_Popup_Width - 2 * Menu_Popup_Pad,
                        Menu_Item_Height),
                  (if Show_Coordinates then "Hide Coordinates"
                   else "Show Coordinates")) = 1
               then
                  Show_Coordinates := not Show_Coordinates;
               end if;
               Item_Y := Item_Y + Menu_Item_Height;
               if GUI.GuiButton
                 (Rect (Integer (R.x) + Menu_Popup_Pad, Item_Y,
                        Menu_Popup_Width - 2 * Menu_Popup_Pad,
                        Menu_Item_Height),
                  (if Show_Eval_Bar then "Hide Eval Bar"
                   else "Show Eval Bar")) = 1
               then
                  Show_Eval_Bar := not Show_Eval_Bar;
               end if;
               Item_Y := Item_Y + Menu_Item_Height;
               if GUI.GuiButton
                 (Rect (Integer (R.x) + Menu_Popup_Pad, Item_Y,
                        Menu_Popup_Width - 2 * Menu_Popup_Pad,
                        Menu_Item_Height),
                  (if Show_Animation then "Disable Animation"
                   else "Enable Animation")) = 1
               then
                  Show_Animation := not Show_Animation;
               end if;
               Item_Y := Item_Y + Menu_Item_Height;
               if GUI.GuiButton
                 (Rect (Integer (R.x) + Menu_Popup_Pad, Item_Y,
                        Menu_Popup_Width - 2 * Menu_Popup_Pad,
                        Menu_Item_Height),
                  (if Show_Arrows then "Hide Arrows"
                   else "Show Arrows")) = 1
               then
                  Show_Arrows := not Show_Arrows;
               end if;
            when No_Menu =>
               null;
         end case;
      end Draw_Menu_Popup;

      -- Modal settings dialog: engine mode, strength level and opening
      -- book, opened on demand from the menu bar. Drawn last, over a
      -- dimmed window; board and menu input are locked while it is open.
      procedure Draw_Settings_Dialog is
         R       : constant Rectangle :=
           Rect ((Board_Dim (Cfg) - Dialog_Width) / 2,
                 Cfg.Menu_Height + (Board_Dim (Cfg) - Dialog_Height) / 2,
                 Dialog_Width, Dialog_Height);
         Inner_X : constant Integer := Integer (R.x) + 16;
         Inner_W : constant Integer := Dialog_Width - 32;
         Y       : Integer := Integer (R.y) + 36;
         Old_Level : C.int;
         Unused  : C.int;
         pragma Unreferenced (Unused);
      begin
         if not Settings_Open then
            return;
         end if;

         -- Dim the window behind the dialog.
         DrawRectangleRec
           (Rect (0, 0, Window_Width (Cfg), Window_Height (Cfg)),
            (0, 0, 0, 120));

         -- Window box with close button; returns 1 when closed.
         if GUI.GuiWindowBox (R, "Settings") = 1 then
            Settings_Open := False;
            Spinner_Edit  := C.C_bool (False);
            return;
         end if;

         -- Engine mode toggle. raygui flips Engine_Toggle through the
         -- access parameter on click; sync the config. The side is
         -- chosen in the New Game dialog.
         if GUI.GuiToggle
           (Rect (Inner_X, Y, Inner_W, Dialog_Row_Height),
            "Play vs Engine", Engine_Toggle'Access) = 1
         then
            Cfg.Vs_Engine := Boolean (Engine_Toggle);
            if not Cfg.Vs_Engine then
               Cfg.Self_Play := False;
               Self_Play_Paused := False;
            end if;
         end if;
         Y := Y + Dialog_Row_Height + Dialog_Gap;

         -- Strength spinner and book toggle only apply in engine mode;
         -- lock them otherwise. The level label is drawn separately
         -- above the spinner — GuiSpinner renders its text label to the
         -- LEFT of the control bounds, which would overflow the dialog.
         if not Cfg.Vs_Engine then
            GUI.GuiLock;
         end if;

         Unused := GUI.GuiLabel (Rect (Inner_X, Y, Inner_W, 18), "Level");
         Y := Y + 20;
         Old_Level := Level_Value;
         if GUI.GuiSpinner
           (Rect (Inner_X, Y, Inner_W, Dialog_Row_Height),
            "", Level_Value'Access, 1, 10, Spinner_Edit) = 1
         then
            Spinner_Edit := not Spinner_Edit;
         end if;
         if Level_Value /= Old_Level then
            Apply_Level (Integer (Level_Value));
         end if;
         Y := Y + Dialog_Row_Height + Dialog_Gap;

         if GUI.GuiToggle
           (Rect (Inner_X, Y, Inner_W, Dialog_Row_Height),
            "Opening book", Book_Toggle'Access) = 1
         then
            Cfg.Use_Book := Boolean (Book_Toggle);
            if Cfg.Use_Book then
               Ensure_Book_Loaded;
            end if;
         end if;
         Y := Y + Dialog_Row_Height + Dialog_Gap;

         if not Cfg.Vs_Engine then
            GUI.GuiUnlock;
         end if;

         if GUI.GuiButton
           (Rect (Inner_X, Y, Inner_W, Dialog_Row_Height), "Close") = 1
         then
            Settings_Open := False;
            Spinner_Edit  := C.C_bool (False);
         end if;
      end Draw_Settings_Dialog;

      -- Modal new-game dialog: pick the opponent and, against the
      -- engine, which side to play. Opened from the Game menu,
      -- pre-filled with the current settings. Starting a game applies
      -- the selections and resets the board.
      procedure Draw_New_Game_Dialog is
         R       : constant Rectangle :=
           Rect ((Board_Dim (Cfg) - New_Game_Dialog_Width) / 2,
                 Cfg.Menu_Height
                 + (Board_Dim (Cfg) - New_Game_Dialog_Height) / 2,
                 New_Game_Dialog_Width, New_Game_Dialog_Height);
         Inner_X : constant Integer := Integer (R.x) + 16;
         Inner_W : constant Integer := New_Game_Dialog_Width - 32;
         -- Each toggle in a group is as wide as the bounds passed to
         -- GuiToggleGroup; five toggles plus the padding must fit.
         Tgl_W   : constant Integer :=
           (Inner_W - 4 * Toggle_Group_Pad) / 5;
         Side_Tgl_W : constant Integer :=
           (Inner_W - Toggle_Group_Pad) / 2;
         Half_W  : constant Integer := (Inner_W - Dialog_Gap) / 2;
         Y       : Integer := Integer (R.y) + 36;
         Unused  : C.int;
         pragma Unreferenced (Unused);
      begin
         if not New_Game_Open then
            return;
         end if;

         -- Dim the window behind the dialog.
         DrawRectangleRec
           (Rect (0, 0, Window_Width (Cfg), Window_Height (Cfg)),
            (0, 0, 0, 120));

         if GUI.GuiWindowBox (R, "New Game") = 1 then
            New_Game_Open := False;
            return;
         end if;

         -- Opponent: internal engine, a second human, self-play,
         -- an external UCI engine (e.g. Stockfish), or internal
         -- engine vs external UCI engine.
         Unused := GUI.GuiLabel
           (Rect (Inner_X, Y, Inner_W, 18), "Opponent");
         Y := Y + 20;
         Unused := GUI.GuiToggleGroup
           (Rect (Inner_X, Y, Tgl_W, Dialog_Row_Height),
            "Engine;Human;Self;UCI;E-v-UCI", Ng_Opponent'Access);
         Y := Y + Dialog_Row_Height + Dialog_Gap;

         -- Side to play; only meaningful when a human plays against
         -- an engine. Locked for human-vs-human, self-play, and
         -- engine-vs-UCI (no human side).
         if Ng_Opponent = 1 or else Ng_Opponent = 2
           or else Ng_Opponent = 4
         then
            GUI.GuiLock;
         end if;
         Unused := GUI.GuiLabel
           (Rect (Inner_X, Y, Inner_W, 18), "Play as");
         Y := Y + 20;
         Unused := GUI.GuiToggleGroup
           (Rect (Inner_X, Y, Side_Tgl_W, Dialog_Row_Height),
            "Light;Dark", Ng_Side'Access);
         Y := Y + Dialog_Row_Height + Dialog_Gap;
         if Ng_Opponent = 1 or else Ng_Opponent = 2
           or else Ng_Opponent = 4
         then
            GUI.GuiUnlock;
         end if;

         -- Start applies the selections; Cancel just closes.
         if GUI.GuiButton
           (Rect (Inner_X, Y, Half_W, Dialog_Row_Height), "Start") = 1
         then
            Cfg.Self_Play     := Ng_Opponent = 2 or else Ng_Opponent = 4;
            Cfg.Vs_Engine     := Ng_Opponent /= 1;
            Cfg.Vs_UCI_Engine := Ng_Opponent = 3;
            Cfg.Engine_Vs_UCI := Ng_Opponent = 4;
            Cfg.UCI_Side      := Dark;
            Cfg.Human_Color   := (if Ng_Side = 0 then Light else Dark);
            Self_Play_Paused := False;
            Engine_Toggle   := C.C_bool (Cfg.Vs_Engine);
            if Cfg.Vs_Engine and then not Cfg.Vs_UCI_Engine
              and then not Cfg.Engine_Vs_UCI
              and then Cfg.Use_Book
            then
               Ensure_Book_Loaded;
            end if;
            Reset_Game;
            New_Game_Open := False;
         end if;
         if GUI.GuiButton
           (Rect (Inner_X + Half_W + Dialog_Gap, Y,
                  Inner_W - Half_W - Dialog_Gap, Dialog_Row_Height),
            "Cancel") = 1
         then
            New_Game_Open := False;
         end if;
      end Draw_New_Game_Dialog;

      -- Modal promotion picker: shown when a human pawn move reaches
      -- the last rank. Four piece icons of the promoting color;
      -- clicking one applies the move with that promotion, clicking
      -- outside the dialog or closing the window cancels the move.
      procedure Draw_Promotion_Dialog is
         Icon_Size : constant := 60;
         Icon_Gap  : constant := 10;
         Pad       : constant := 16;
         W         : constant Integer :=
           4 * Icon_Size + 3 * Icon_Gap + 2 * Pad;
         H         : constant Integer := 36 + Icon_Size + 2 * Pad;
         R         : constant Rectangle :=
           Rect ((Board_Dim (Cfg) - W) / 2,
                 Cfg.Menu_Height + (Board_Dim (Cfg) - H) / 2,
                 W, H);
         -- The side to move is the promoter: the move is not applied yet.
         Promoter  : constant Color_Type :=
           Player_Color (State.Pos.Side_To_Move);
         Order     : constant array (Positive range <>) of Kind_Type :=
           [Queen, Rook, Bishop, Knight];
         Mouse     : Vector2;
         X         : Integer;
         M         : Move_Type;
         OK        : Boolean;
         Unused    : C.int;
         pragma Unreferenced (Unused);

         -- Promotion choice matching a board piece kind.
         function Promo_Of (K : Kind_Type) return Promotion_Type is
           (case K is
              when Queen   => Promote_To_Queen,
              when Rook    => Promote_To_Rook,
              when Bishop  => Promote_To_Bishop,
              when Knight  => Promote_To_Knight,
              when others  => No_Promotion);
      begin
         if not Promo_Open then
            return;
         end if;

         -- Dim the window behind the dialog.
         DrawRectangleRec
           (Rect (0, 0, Window_Width (Cfg), Window_Height (Cfg)),
            (0, 0, 0, 120));

         if GUI.GuiWindowBox (R, "Promote to") = 1 then
            Promo_Open := False;
            return;
         end if;

         Mouse := GetMousePosition;
         X := Integer (R.x) + Pad;
         for I in Order'Range loop
            declare
               K  : constant Kind_Type := Order (I);
               IR : constant Rectangle :=
                 Rect (X, Integer (R.y) + 36, Icon_Size, Icon_Size);
            begin
               if CheckCollisionPointRec (Mouse, IR) then
                  DrawRectangleRec (IR, (255, 255, 255, 40));
               end if;
               DrawTexturePro
                 (Res.Sheet,
                  Sprite_Src ((Color => Promoter, Kind => K)),
                  IR, Vec (0, 0), 0.0, WHITE);
               if Promo_Armed
                 and then Boolean
                   (IsMouseButtonPressed (MOUSE_BUTTON_LEFT))
                 and then Boolean (CheckCollisionPointRec (Mouse, IR))
               then
                  Find_Move (Promo_From, Promo_To, Promo_Of (K), M, OK);
                  if OK then
                     Apply_And_Record (M);
                  end if;
                  Promo_Open := False;
                  return;
               end if;
            end;
            X := X + Icon_Size + Icon_Gap;
         end loop;

         -- Click outside the dialog cancels the move. Not on the
         -- opening frame: the click that opened the dialog is still
         -- pressed then and would cancel it immediately.
         if Promo_Armed
           and then Boolean (IsMouseButtonPressed (MOUSE_BUTTON_LEFT))
           and then not Boolean (CheckCollisionPointRec (Mouse, R))
         then
            Promo_Open := False;
         end if;
         Promo_Armed := True;
      end Draw_Promotion_Dialog;

      -- Text label for the eval bar: pawns from Light's perspective
      -- ("+1.2", "-0.5"), "M" when a mate score was found.
      function Eval_Label return String is
         CP : constant Integer := State.Eval_CP;
         A  : constant Integer := abs CP;
      begin
         if not State.Eval_Valid then
            return "";
         elsif CP >= Eval_Mate_Min then
            return "M";
         elsif CP <= -Eval_Mate_Min then
            return "-M";
         elsif CP = 0 then
            return "0.0";
         else
            return (if CP < 0 then "-" else "+")
              & Num_Image (Natural (A / 100))
              & "." & Num_Image (Natural ((A mod 100) / 10));
         end if;
      end Eval_Label;

      -- Vertical eval bar at the left edge of the side panel: Light's
      -- share rises from the bottom. Centipawns are mapped with a
      -- smooth sigmoid in integer arithmetic: half the bar at equality,
      -- 75% at +300 (three pawns), approaching full as the advantage
      -- grows.
      procedure Draw_Eval_Bar is
         PX      : constant Integer := Board_Dim (Cfg);
         Top     : constant Integer := Cfg.Menu_Height;
         H       : constant Integer := Board_Dim (Cfg);
         CP      : Integer := State.Eval_CP;
         White_H : Integer;
      begin
         if not State.Eval_Valid then
            return;
         end if;
         CP := Integer'Max (-1500, Integer'Min (1500, CP));
         White_H := H / 2 + (H * CP) / (2 * (abs CP + 300));
         White_H := Integer'Max (0, Integer'Min (H, White_H));

         -- Dark background, then Light's share rising from the bottom.
         DrawRectangleRec
           (Rect (PX, Top, Eval_Bar_Width, H), (25, 25, 25, 255));
         if White_H > 0 then
            DrawRectangleRec
              (Rect (PX, Top + H - White_H, Eval_Bar_Width, White_H),
               (235, 235, 235, 255));
         end if;
      end Draw_Eval_Bar;

      -- Right-hand panel: game mode and turn indicator at the top,
      -- captured material below, the move list filling the middle, and
      -- the Undo button at the bottom.
      procedure Draw_Panel is
         Line_Height : constant := 24;
         Font_Size   : constant := 18.0;
         PX          : constant Integer := Board_Dim (Cfg);
         -- Panel content starts right of the eval bar (or at the panel
         -- edge when the eval bar is hidden).
         CXI         : constant Integer :=
           (if Show_Eval_Bar
            then PX + Eval_Bar_Width + Eval_Bar_Gap
            else PX);
         Top         : constant Integer := Cfg.Menu_Height;
         Bottom_Y    : constant Integer :=
           Top + Board_Dim (Cfg) - Panel_Pad - Undo_Button_Height;
         Start_Y     : Integer;
         Max_Lines   : Integer;
         Pair_Count  : Natural;
         First_Pair  : Natural;
         Y           : Integer := Top + Panel_Pad;
         LY          : Integer;
      begin
         DrawRectangleRec
           (Rect (PX, Top, Cfg.Panel_Width, Board_Dim (Cfg)), Panel_Bg);
         if Show_Eval_Bar then
            Draw_Eval_Bar;
         end if;

         -- Header: game mode and engine settings.
         if Cfg.Vs_Engine then
            if Cfg.Self_Play then
               DrawTextEx (Res.UI_Font, "Engine vs Engine",
                           Vec (CXI + Panel_Pad, Y), 14.0, 1.0, GRAY);
            else
               declare
                  Human_Str  : constant String :=
                    (case Cfg.Human_Color is
                       when Light => "Light", when Dark => "Dark");
                  Engine_Str : constant String :=
                    (case Cfg.Human_Color is
                       when Light => "Dark", when Dark => "Light");
               begin
                  DrawTextEx (Res.UI_Font,
                              "You (" & Human_Str & ") vs Engine ("
                              & Engine_Str & ")",
                              Vec (CXI + Panel_Pad, Y), 14.0, 1.0, GRAY);
               end;
            end if;
            Y := Y + 20;
            declare
               Info : constant String :=
                 "Depth " & Num_Image (Cfg.Engine_Depth)
                 & " " & Num_Image (Cfg.Engine_Time_MS) & "ms"
                 & (if Cfg.Use_Book then " book" else "");
            begin
               DrawTextEx (Res.UI_Font, Info,
                           Vec (CXI + Panel_Pad, Y), 13.0, 1.0,
                           DARKGRAY);
            end;
            Y := Y + 19;
         else
            DrawTextEx (Res.UI_Font, "Human vs Human",
                        Vec (CXI + Panel_Pad, Y), 14.0, 1.0, GRAY);
            Y := Y + 22;
         end if;

         -- Turn indicator, with the eval label right-aligned.
         declare
            Turn : constant String :=
              (if Review_Mode
               then "Review " & Num_Image (Review_Ply) & "/"
                    & Num_Image (State.History_Count) & "  </>"
               elsif Cfg.Self_Play
               then (if Self_Play_Paused
                     then "Paused"
                     elsif Search_Active
                     then "Engine thinking..."
                     else (case State.Pos.Side_To_Move is
                             when Player_A => "Light to move",
                             when Player_B => "Dark to move"))
               elsif Cfg.Vs_Engine
               then (if State.Pos.Side_To_Move = Engine_Side
                     then (if Search_Active
                           then "Engine thinking..."
                           else "Engine to move")
                     else "Your move")
               else (case State.Pos.Side_To_Move is
                       when Player_A => "Light to move",
                       when Player_B => "Dark to move"));
            Lbl : constant String :=
              (if Review_Mode then "" else Eval_Label);
         begin
            DrawTextEx (Res.UI_Font, Turn,
                        Vec (CXI + Panel_Pad, Y), 14.0, 1.0, LIGHTGRAY);
            if Lbl'Length > 0 then
               declare
                  W : constant C.C_float :=
                    MeasureTextEx (Res.UI_Font, Lbl, 14.0, 1.0).x;
               begin
                  DrawTextEx
                    (Res.UI_Font, Lbl,
                     Vec (PX + Cfg.Panel_Width - Panel_Pad - Integer (W),
                          Y),
                     14.0, 1.0, LIGHTGRAY);
               end;
            end if;
         end;
         Y := Y + 26;

         -- Captured material, one row per side.
         Draw_Material_Row (Y, Light);
         Y := Y + Material_Row_Height;
         Draw_Material_Row (Y, Dark);
         Y := Y + Material_Row_Height + 8;

         -- Move pairs, scrolled to show the most recent. The list fills
         -- the space between the material rows and the Undo button.
         Start_Y := Y;
         Max_Lines := (Bottom_Y - 8 - Start_Y) / Line_Height;
         if Max_Lines < 1 then
            Max_Lines := 1;
         end if;
         Pair_Count := (State.History_Count + 1) / 2;
         if Pair_Count > Max_Lines then
            First_Pair := Pair_Count - Max_Lines;
         else
            First_Pair := 0;
         end if;

         if Pair_Count > First_Pair then
            for P in First_Pair .. Pair_Count - 1 loop
               LY := Start_Y + (P - First_Pair) * Line_Height;
               DrawTextEx
                 (Res.UI_Font, Num_Image (Natural (P + 1)) & ".",
                  Vec (CXI + Panel_Pad, LY), Font_Size, 1.0, LIGHTGRAY);
               if 2 * P < State.History_Count then
                  DrawTextEx
                    (Res.UI_Font, Trim_SAN (State.History (2 * P)),
                     Vec (CXI + 48, LY), Font_Size, 1.0, WHITE);
               end if;
               if 2 * P + 1 < State.History_Count then
                  DrawTextEx
                    (Res.UI_Font, Trim_SAN (State.History (2 * P + 1)),
                     Vec (CXI + 140, LY), Font_Size, 1.0, WHITE);
               end if;
            end loop;
         end if;

         -- Bottom row: Undo | Hint. Each button is locked when its
         -- action is unavailable or a modal dialog or menu is open
         -- (the dimmed panel must not stay clickable).
         declare
            Row_W : constant Integer :=
              Cfg.Panel_Width
              - (if Show_Eval_Bar
                 then Eval_Bar_Width + Eval_Bar_Gap else 0)
              - 2 * Panel_Pad;
            Half  : constant Integer := (Row_W - Dialog_Gap) / 2;
         begin
            if Can_Undo
              and then not Settings_Open
              and then not New_Game_Open
              and then not Promo_Open
              and then Open_Menu = No_Menu
            then
               GUI.GuiUnlock;
            else
               GUI.GuiLock;
            end if;
            if GUI.GuiButton
              (Rect (CXI + Panel_Pad, Bottom_Y, Half, Undo_Button_Height),
               "Undo") = 1
            then
               Undo_Move;
            end if;

            if Can_Hint then
               GUI.GuiUnlock;
            else
               GUI.GuiLock;
            end if;
            if GUI.GuiButton
              (Rect (CXI + Panel_Pad + Half + Dialog_Gap, Bottom_Y,
                     Row_W - Half - Dialog_Gap, Undo_Button_Height),
               "Hint") = 1
            then
               Show_Hint;
            end if;
            GUI.GuiUnlock;
         end;
      end Draw_Panel;

      -- Game over message centered over the board: the engine-reported
      -- result, or the resignation from the Game menu.
      procedure Draw_Result_Overlay is
         Font_Size : constant := 28.0;
      begin
         if not Game_Over then
            return;
         end if;
         declare
            Msg    : constant String :=
              (if State.Resigned
               then Resign_Message
               else Result_Message (State.Result));
            Text_W : constant Integer := Msg'Length * 17;
            X      : constant Integer := (Board_Dim (Cfg) - Text_W) / 2;
            Y      : constant Integer :=
              Cfg.Menu_Height + Board_Dim (Cfg) / 2 - 24;
         begin
            DrawRectangleRec
              (Rect (0, Y - 10, Board_Dim (Cfg), 48), Overlay_Bg);
            DrawTextEx (Res.UI_Font, Msg, Vec (X, Y), Font_Size, 1.0, WHITE);
         end;
      end Draw_Result_Overlay;

      -- Keyboard shortcut help overlay, toggled with ? and dismissed
      -- with Escape or ?. Drawn over a dimmed window like the modal
      -- dialogs.
      procedure Draw_Help_Overlay is
         Overlay_W   : constant := 440;
         Overlay_H   : constant := 340;
         X           : constant Integer :=
           (Window_Width (Cfg) - Overlay_W) / 2;
         Y           : constant Integer :=
           (Window_Height (Cfg) - Overlay_H) / 2;
         Line_H      : constant := 26;
         FY          : Integer := Y + 50;
         FX          : constant Integer := X + 24;

         procedure Shortcut (Key, Desc : String) is
         begin
            DrawTextEx (Res.UI_Font, Key, Vec (FX, FY), 15.0, 1.0, YELLOW);
            DrawTextEx (Res.UI_Font, Desc, Vec (FX + 150, FY), 15.0, 1.0,
                        LIGHTGRAY);
            FY := FY + Line_H;
         end Shortcut;
      begin
         if not Help_Open then
            return;
         end if;

         -- Dim the window behind the overlay.
         DrawRectangleRec
           (Rect (0, 0, Window_Width (Cfg), Window_Height (Cfg)),
            (0, 0, 0, 140));

         -- Overlay panel.
         DrawRectangleRec
           (Rect (X, Y, Overlay_W, Overlay_H), (30, 30, 35, 255));
         DrawRectangleLinesEx
           (Rect (X, Y, Overlay_W, Overlay_H), 2.0, (80, 80, 90, 255));

         DrawTextEx (Res.UI_Font, "Keyboard Shortcuts",
                     Vec (FX, Y + 16), 20.0, 1.0, WHITE);

         Shortcut ("Click piece",  "Select / show legal targets");
         Shortcut ("Click target", "Make move");
         Shortcut ("F",            "Flip board orientation");
         Shortcut ("Ctrl+Z / BkSp", "Undo last move");
         Shortcut ("H",            "Show hint (best move arrow)");
         Shortcut ("Right-drag",   "Draw analysis arrow");
         Shortcut ("Ctrl+click",   "Draw arrow (source, then target)");
         Shortcut ("Space",        "Pause/resume self-play");
         Shortcut ("Left/Right",   "Review moves (after game over)");
         Shortcut ("?",            "Toggle this help");
         Shortcut ("Esc",          "Close dialog / exit review");

         DrawTextEx (Res.UI_Font, "Press ? or Esc to close",
                     Vec (FX, Y + Overlay_H - 30), 13.0, 1.0, DARKGRAY);
      end Draw_Help_Overlay;

   begin
      Chess.Engine.Search.Init_TT (State.TT);
      Chess.Engine.Search.Init_TT (Task_TT.all);
      Sync_View (State.View, State.Pos);
      -- Against the engine, start with the board oriented to the
      -- human's side; in self-play, Light at the bottom.
      if Cfg.Self_Play then
         State.View.Orientation := Light_Bottom;
      elsif Cfg.Vs_Engine then
         State.View.Orientation :=
           (if Cfg.Human_Color = Light then Light_Bottom else Dark_Bottom);
      end if;
      Update_Status;

      -- Load the opening book if enabled. Silently ignored if the
      -- file does not exist or fails to parse.
      if Cfg.Use_Book then
         Ensure_Book_Loaded;
      end if;

      -- Without a ready window there is nothing to show; skip the loop
      -- rather than calling into a half-initialized raylib. The window
      -- and resources still finalize (as no-ops) at scope exit.
      if Win.Ready then
         -- raygui default style, once at startup; use the UI font so
         -- the controls match the rest of the panel text.
         GUI.GuiLoadStyleDefault;
         if Res.Loaded then
            GUI.GuiSetFont (Res.UI_Font);
         end if;
         GUI.GuiSetStyle (GUI.DEFAULT, GUI.TEXT_SIZE, 17);

         while not WindowShouldClose loop
            Update_Animation;

            -- Escape closes any open dialog, menu, or overlay; with
            -- nothing open it clears the analysis arrows.
            if Boolean (IsKeyPressed (KEY_ESCAPE)) then
               if Help_Open then
                  Help_Open := False;
               elsif Review_Mode then
                  Exit_Review;
               elsif Settings_Open then
                  Settings_Open := False;
                  Spinner_Edit  := C.C_bool (False);
               elsif New_Game_Open then
                  New_Game_Open := False;
               elsif Promo_Open then
                  Promo_Open := False;
               elsif Open_Menu /= No_Menu then
                  Open_Menu := No_Menu;
               else
                  Clear_User_Arrows;
               end if;
            end if;

            -- ? toggles the keyboard shortcut help overlay.
            if Boolean (IsKeyPressed (KEY_SLASH))
              and then (Boolean (IsKeyDown (KEY_LEFT_SHIFT))
                        or else Boolean (IsKeyDown (KEY_RIGHT_SHIFT)))
            then
               Help_Open := not Help_Open;
            end if;

            -- Game review: Left/Right arrows step through moves after
            -- game over. Enter review on first arrow press.
            if Game_Over
              and then not Settings_Open
              and then not New_Game_Open
              and then not Promo_Open
              and then not Help_Open
            then
               if Boolean (IsKeyPressed (KEY_LEFT)) then
                  if not Review_Mode then
                     Enter_Review;
                  end if;
                  Review_Navigate (-1);
               elsif Boolean (IsKeyPressed (KEY_RIGHT)) then
                  if not Review_Mode then
                     Enter_Review;
                  end if;
                  Review_Navigate (1);
               end if;
            end if;

            -- Flip board orientation with the F key.
            if Boolean (IsKeyPressed (KEY_F))
              and then not Settings_Open
              and then not New_Game_Open
              and then not Promo_Open
              and then not Help_Open
            then
               Flip_Orientation;
            end if;

            -- Undo with Ctrl+Z or Backspace.
            if not Settings_Open
              and then not New_Game_Open
              and then not Promo_Open
              and then not Help_Open
              and then
                (((Boolean (IsKeyDown (KEY_LEFT_CONTROL))
                   or else Boolean (IsKeyDown (KEY_RIGHT_CONTROL)))
                  and then Boolean (IsKeyPressed (KEY_Z)))
                 or else Boolean (IsKeyPressed (KEY_BACKSPACE)))
            then
               Undo_Move;
            end if;

            -- Hint with the H key.
            if Boolean (IsKeyPressed (KEY_H))
              and then not Help_Open
            then
               Show_Hint;
            end if;

            -- Pause/resume self-play with Space.
            if Boolean (IsKeyPressed (KEY_SPACE))
              and then Cfg.Self_Play
              and then not Settings_Open
              and then not New_Game_Open
              and then not Promo_Open
              and then not Help_Open
              and then Open_Menu = No_Menu
            then
               Self_Play_Paused := not Self_Play_Paused;
            end if;

            Handle_Input;
            Poll_Engine_Result;
            Handle_Engine_Turn;

            BeginDrawing;
            ClearBackground (LIGHTGRAY);
            Draw_Board;
            if Show_Animation then
               Draw_Animating_Piece;
            end if;
            if Show_Arrows then
               Draw_Hint;
               Draw_User_Arrows;
            end if;
            if Show_Coordinates then
               Draw_Borders;
            end if;
            Draw_Panel;
            Draw_Result_Overlay;
            Draw_Menu_Bar;
            Draw_Menu_Popup;
            Draw_Settings_Dialog;
            Draw_New_Game_Dialog;
            Draw_Promotion_Dialog;
            Draw_Help_Overlay;
            EndDrawing;
         end loop;
      end if;
   end Run_GUI;

end Ui.Gui;
